//
//  URL.swift
//  URLUtils
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2016-07-03.
//
//  ---------------------------------------------------------------------------
//
//  © 2016-2026 1024jp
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

public extension URL {
    
    /// Simply checks the reachability of the URL by ignoring errors.
    var isReachable: Bool {
        
        (try? self.checkResourceIsReachable()) == true
    }
    
    
    /// Returns whether the URL points to a directory.
    ///
    /// - Note: This property uses cached resource if available.
    /// - Throws: An error if the resource values cannot be read.
    var isDirectory: Bool {
        
        get throws {
            try self.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
        }
    }
    
    
    /// Returns the path string relative to the given URL.
    ///
    /// - Note: The `baseURL` is assumed its `directoryHint` is properly set.
    ///
    /// - Parameter baseURL: The URL the relative path based on.
    /// - Returns: A path string.
    func path(relativeTo baseURL: URL) -> String {
        
        assert(self.isFileURL)
        assert(baseURL.isFileURL)
        
        let isDirectory = (try? baseURL.isDirectory) ?? baseURL.hasDirectoryPath
        
        if baseURL == self, !isDirectory {
            return self.lastPathComponent
        }
        
        let filename = self.lastPathComponent
        let pathComponents = self.pathComponents.dropLast()
        let basePathComponents = baseURL.pathComponents.dropLast(isDirectory ? 0 : 1)
        
        // the root directory has no name to append
        if self.pathComponents == ["/"] {
            let parentComponents = basePathComponents.dropFirst().map { _ in ".." }
            
            return parentComponents.isEmpty ? "." : parentComponents.joined(separator: "/")
        }
        
        let sameCount = zip(basePathComponents, pathComponents).prefix(while: { $0.0 == $0.1 }).count
        let parentCount = basePathComponents.count - sameCount
        let parentComponents = [String](repeating: "..", count: parentCount)
        let diffComponents = pathComponents[sameCount...]
        let components = parentComponents + diffComponents + [filename]
        
        return components.joined(separator: "/")
    }
    
    
    /// Checks whether the receiver is an ancestor of the given URL.
    ///
    /// - Parameter url: The descendant candidate URL.
    /// - Returns: `true` if the receiver is an ancestor of the given URL.
    func isAncestor(of url: URL) -> Bool {
        
        let ancestorComponents = self.resolvedPathComponents
        let childComponents = url.resolvedPathComponents
        
        guard ancestorComponents.count < childComponents.count else { return false }
        
        return zip(ancestorComponents, childComponents).allSatisfy(==)
    }
    
    
    /// The path components after resolving symbolic links.
    ///
    /// Unlike `resolvingSymlinksInPath()`, this property also resolves the existing part of the path to a missing item.
    private var resolvedPathComponents: [String] {
        
        var url = self.standardizedFileURL
        var missingComponents: [String] = []
        
        for _ in url.pathComponents.dropFirst() {
            guard !FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { break }
            
            missingComponents.insert(url.lastPathComponent, at: 0)
            url.deleteLastPathComponent()
        }
        
        return url.resolvingSymlinksInPath().pathComponents + missingComponents
    }
    
    
    /// Returns the URL of the first unique directory among the given URLs.
    ///
    /// - Parameter urls: The file URLs to find.
    /// - Returns: A directory URL.
    func firstUniqueDirectoryURL(in urls: [URL]) -> URL? {
        
        let duplicatedURLs = urls
            .filter { $0 != self }
            .filter { $0.lastPathComponent == self.lastPathComponent }
        
        guard !duplicatedURLs.isEmpty else { return nil }
        
        let components = duplicatedURLs
            .map { Array($0.pathComponents.reversed()) }
        
        let offset = self.pathComponents
            .reversed()
            .enumerated()
            .dropFirst()  // last path component is already checked
            .first { index, component in
                !components
                    .filter { $0.indices.contains(index) }
                    .map { $0[index] }
                    .contains(component)
            }?
            .offset
        
        guard let offset else { return nil }
        
        return (0..<offset).reduce(into: self) { url, _ in url.deleteLastPathComponent() }
    }
}


// MARK: User Domain

public extension FileManager {
    
    /// Creates intermediate directories to the given URL if not available.
    ///
    /// - Parameter fileURL: The file URL.
    /// - Throws: An error if the directory cannot be created.
    final func createIntermediateDirectories(to fileURL: URL) throws {
        
        try self.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    }
}


// MARK: Sandboxing

public extension URL {
    
    private static let homeDirectory = if let home = unsafe getpwuid(getuid())?.pointee.pw_dir {
        unsafe FileManager.default.string(withFileSystemRepresentation: home, length: Int(strlen(home)))
    } else {
        NSHomeDirectory()
    }
    
    /// The user's home directory, which is not the container even in the sandbox.
    static let userHomeDirectory = URL(filePath: Self.homeDirectory, directoryHint: .isDirectory)
    
    /// A path string that replaces the user's home directory with a tilde (~) character.
    var pathAbbreviatingWithTilde: String {
        
        let path = self.path(percentEncoded: false)
        
        guard path == Self.homeDirectory || path.hasPrefix(Self.homeDirectory + "/") else { return path }
        
        return path.replacingOccurrences(of: Self.homeDirectory, with: "~", options: .anchored)
    }
}
