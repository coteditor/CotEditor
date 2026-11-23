//
//  GitFileRevisions.swift
//  GitClient
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-11-23.
//
//  ---------------------------------------------------------------------------
//
//  © 2026 1024jp
//
//  Licensed under the Apache License, Version 2.0 (the "License");
//  you may not use this file except in compliance with the License.
//  You may obtain a copy of the License at
//
//  https://www.apache.org/licenses/LICENSE-2.0
//
//  Unless required by applicable law or agreed to in writing, software
//  distributed under the License is distributed on an "AS IS" BASIS,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
//  See the License for the specific language governing permissions and
//  limitations under the License.
//

public import Foundation

public struct GitFileRevisions: Equatable, Sendable {
    
    public var head: Data
    public var index: Data?
}


public extension GitExecutable {
    
    /// Reads the contents of the given file at the last commit and in the index.
    ///
    /// - Parameters:
    ///   - fileURL: The location of the file in a working tree.
    /// - Returns: The contents, or `nil` if the file is not found at the last commit or has an attribute that converts the contents other than line endings.
    func revisions(of fileURL: URL) async throws -> GitFileRevisions? {
        
        // -> Git stores a symbolic link as a file that contains the path to its destination.
        let fileURL = fileURL.resolvingSymlinksInPath()
        let directoryURL = fileURL.deletingLastPathComponent()
        let name = fileURL.lastPathComponent
        
        guard !name.contains(where: \.isNewline) else { return nil }
        
        // -> Git stores filenames in the precomposed form by default while the file system may not.
        let precomposedName = name.precomposedStringWithCanonicalMapping
        let names = name.utf8.elementsEqual(precomposedName.utf8) ? [name] : [name, precomposedName]
        
        let input = names
            .map { "HEAD:./\($0)\n:./\($0)\n" }
            .joined()
        
        // -> Both commands only read the repository, so that running them at the same time saves the wait.
        async let attributesOutput = self.run(["check-attr", "-z", "filter", "ident", "working-tree-encoding", "--"] + names, in: directoryURL)
        async let contentsOutput = self.run(["cat-file", "--batch"], input: Data(input.utf8), in: directoryURL)
        let (attributes, output) = try await (attributesOutput, contentsOutput)
        
        // -> Git converts the contents of these files on checkout, so that the stored ones differ from the file even without changes.
        guard
            attributes.status == 0,
            !GitFileRevisions.hasConversion(checkAttrOutput: attributes.data)
        else { return nil }
        
        guard output.status == 0 else { return nil }
        
        let blobs = GitFileRevisions.blobs(batchOutput: output.data)
        
        guard blobs.count == 2 * names.count else { return nil }
        
        return names.indices.lazy
            .compactMap { index in blobs[2 * index].map { GitFileRevisions(head: $0, index: blobs[2 * index + 1]) } }
            .first
    }
}


extension GitFileRevisions {
    
    /// Parses the output of `git cat-file --batch`.
    ///
    /// - Parameters:
    ///   - data: The standard output of the command.
    /// - Returns: The contents of the requested objects, where `nil` stands for the one that is missing or not a file.
    static func blobs(batchOutput data: Data) -> [Data?] {
        
        var blobs: [Data?] = []
        var index = data.startIndex
        
        while let lineEnd = data[index...].firstIndex(of: 0x0A) {
            // <object> SP <type> SP <size> LF <contents> LF, or <name> SP missing LF
            let fields = String(bytes: data[index..<lineEnd], encoding: .utf8)?.split(separator: " ") ?? []
            index = lineEnd + 1
            
            guard
                fields.count == 3,
                let size = Int(fields[2]),
                index + size < data.endIndex
            else {
                blobs.append(nil)
                continue
            }
            
            blobs.append((fields[1] == "blob") ? data.subdata(in: index..<(index + size)) : nil)
            index += size + 1
        }
        
        return blobs
    }
    
    
    /// Parses the output of `git check-attr -z` and checks whether any of the attributes is specified.
    ///
    /// - Parameters:
    ///   - data: The standard output of the command.
    /// - Returns: `true` if any of the attributes has a value or is set.
    static func hasConversion(checkAttrOutput data: Data) -> Bool {
        
        // <path> NUL <attribute> NUL <info> NUL
        data.split(separator: 0, omittingEmptySubsequences: false)
            .enumerated()
            .contains { $0.offset % 3 == 2 && !["unspecified", "unset"].contains(String(bytes: $0.element, encoding: .utf8) ?? "") }
    }
}
