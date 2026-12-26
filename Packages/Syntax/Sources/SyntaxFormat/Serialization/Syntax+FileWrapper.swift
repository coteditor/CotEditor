//
//  Syntax+FileWrapper.swift
//  Syntax
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-01-01.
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

/// Support for reading and writing `Syntax` as a package.
///
/// Package file structure:
///
/// ```
/// Swift.cotsyntax/
/// ├─ Info.json
/// ├─ Edit.json
/// ├─ Completion.json
/// └─ Regex/
///     ├─ Highlights.json
///     └─ Outlines.json
/// ```
extension Syntax {
    
    struct Info: Equatable, Sendable, Codable {
        
        var kind: Kind?
        var fileMap: FileMap?
        var metadata: Metadata?
    }
    
    
    struct Edit: Equatable, Sendable, Codable {
        
        var comment: Comment?
        var stringDelimiters: [PairDelimiter]?
        var characterDelimiters: [PairDelimiter]?
        var indentation: Indentation?
    }
    
    
    private enum Filename {
        
        static let info = "Info.json"
        static let edit = "Edit.json"
        static let completion = "Completion.json"
        
        static let regex = "Regex"
        static let highlights = "Highlights.json"
        static let outlines = "Outlines.json"
    }
    
    
    /// Creates a `Syntax` by decoding a package `FileWrapper`.
    ///
    /// - Parameters:
    ///   - fileWrapper: The root directory wrapper of a `.cotsyntax` package.
    /// - Throws: `CocoaError(.fileReadCorruptFile)` if required files are missing or JSON decoding fails.
    public init(fileWrapper: FileWrapper) throws {
        
        guard fileWrapper.isDirectory, let infoData = fileWrapper.fileWrappers?[Filename.info]?.fileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        
        let decoder = JSONDecoder()
        
        let info = try decoder.decode(Info.self, from: infoData)
        self.kind = info.kind ?? .general
        self.fileMap = info.fileMap ?? .init()
        self.metadata = info.metadata ?? .init()
        
        let edit = try fileWrapper.fileWrappers?[Filename.edit]?.fileContents
            .map { try decoder.decode(Edit.self, from: $0) }
        self.commentDelimiters = edit?.comment ?? .init()
        self.stringDelimiters = edit?.stringDelimiters ?? []
        self.characterDelimiters = edit?.characterDelimiters ?? []
        self.indentation = edit?.indentation ?? .init()
        
        self.completions = try fileWrapper.fileWrappers?[Filename.completion]?.fileContents
            .map { try decoder.decode([CompletionWord].self, from: $0) } ?? []
        
        // load regex-based definition
        if let wrapper = fileWrapper.fileWrappers?[Filename.regex], wrapper.isDirectory {
            self.highlights = try wrapper.fileWrappers?[Filename.highlights]?.fileContents
                .map { try decoder.decode([SyntaxType: [Highlight]].self, from: $0) } ?? [:]
            self.outlines = try wrapper.fileWrappers?[Filename.outlines]?.fileContents
                .map { try decoder.decode([Outline].self, from: $0) } ?? []
        } else {
            self.highlights = [:]
            self.outlines = []
        }
    }
    
    
    /// Serializes the receiver into a package `FileWrapper` representing a `.cotsyntax` package.
    public var fileWrapper: FileWrapper {
        
        get throws {
            let fileWrapper = FileWrapper(directoryWithFileWrappers: [:])
            
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            
            let info = Info(kind: self.kind, fileMap: self.fileMap, metadata: self.metadata)
            let infoData = try encoder.encode(info)
            fileWrapper.addRegularFile(withContents: infoData, preferredFilename: Filename.info)
            
            if !self.commentDelimiters.isEmpty || !self.stringDelimiters.isEmpty || !self.characterDelimiters.isEmpty || !self.indentation.isEmpty {
                let edit = Edit(
                    comment: self.commentDelimiters.isEmpty ? nil : self.commentDelimiters,
                    stringDelimiters: self.stringDelimiters.isEmpty ? nil : self.stringDelimiters,
                    characterDelimiters: self.characterDelimiters.isEmpty ? nil : self.characterDelimiters,
                    indentation: self.indentation.isEmpty ? nil : self.indentation)
                let data = try encoder.encode(edit)
                fileWrapper.addRegularFile(withContents: data, preferredFilename: Filename.edit)
            }
            
            if !self.completions.isEmpty {
                let data = try encoder.encode(self.completions)
                fileWrapper.addRegularFile(withContents: data, preferredFilename: Filename.completion)
            }
            
            let hasHighlights = self.highlights.values.contains { !$0.isEmpty }
            if hasHighlights || !self.outlines.isEmpty {
                let regexWrapper = FileWrapper(directoryWithFileWrappers: [:])
                regexWrapper.preferredFilename = Filename.regex
                
                if hasHighlights {
                    let data = try encoder.encode(self.highlights)
                    regexWrapper.addRegularFile(withContents: data, preferredFilename: Filename.highlights)
                }
                if !self.outlines.isEmpty {
                    let data = try encoder.encode(self.outlines)
                    regexWrapper.addRegularFile(withContents: data, preferredFilename: Filename.outlines)
                }
                fileWrapper.addFileWrapper(regexWrapper)
            }
            
            return fileWrapper
        }
    }
}


private extension FileWrapper {
    
    /// The contents of the regular file, or `nil` for the other types (`regularFileContents` raises an exception for them).
    var fileContents: Data?  { self.isRegularFile ? self.regularFileContents : nil }
}


extension Syntax.FileMap {
    
    public struct InvalidError: Error {
        
        var filename: String
        var underlyingError: any Error
    }
    
    
    /// Creates a `Syntax.FileMap` by reading a `.cotsyntax` package on disk.
    ///
    /// - Parameters:
    ///   - fileURL: The file URL pointing to the root directory of a .cotsyntax package.
    /// - Throws: A `CocoaError` or decoding error if the file cannot be read or the JSON is invalid.
    init?(contentsOf fileURL: URL) throws {
        
        let url = fileURL.appending(component: Syntax.Filename.info)
        let data = try Data(contentsOf: url)
        let info = try JSONDecoder().decode(Syntax.Info.self, from: data)
        
        guard let fileMap = info.fileMap else { return nil }
        
        self = fileMap
    }
    
    
    /// Loads Syntax.FileMap of the given files.
    ///
    /// - Parameters:
    ///   - urls: File URLs of CotEditor's syntax definition files to load.
    ///   - ignoresInvalidData: If `true`, just ignores invalid files and continues scanning, otherwise throws an `InvalidError`.
    /// - Returns: Valid Syntax.FileMaps.
    /// - Throws: `InvalidError` if a file is invalid and `ignoresInvalidData` is `false`.
    public static func load(at urls: [URL], ignoresInvalidData: Bool = false) throws(InvalidError) -> [String: Syntax.FileMap] {
        
        var maps: [String: Syntax.FileMap] = [:]
        for url in urls {
            let map: Syntax.FileMap
            do {
                map = try Syntax.FileMap(contentsOf: url) ?? .init()
            } catch {
                if ignoresInvalidData {
                    continue
                } else {
                    throw InvalidError(filename: url.lastPathComponent, underlyingError: error)
                }
            }
            
            let syntaxName = url.deletingPathExtension().lastPathComponent
            maps[syntaxName] = map
        }
        
        return maps
    }
}
