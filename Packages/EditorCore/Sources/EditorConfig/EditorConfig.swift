//
//  EditorConfig.swift
//  EditorConfig
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-11-28.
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

public struct EditorConfig: Equatable, Sendable {
    
    public enum IndentStyle: String, Sendable {
        
        case tab
        case space
    }
    
    
    public enum IndentSize: Equatable, Sendable {
        
        case width(Int)
        case tab
    }
    
    
    public enum EndOfLine: String, Sendable {
        
        case lf
        case cr
        case crlf
    }
    
    
    public enum Charset: String, Sendable {
        
        case latin1
        case utf8 = "utf-8"
        case utf8BOM = "utf-8-bom"
        case utf16BigEndian = "utf-16be"
        case utf16LittleEndian = "utf-16le"
    }
    
    
    public var indentStyle: IndentStyle?
    public var indentSize: IndentSize?
    public var tabWidth: Int?
    public var endOfLine: EndOfLine?
    public var charset: Charset?
    public var trimTrailingWhitespace: Bool?
    public var insertFinalNewline: Bool?
    public var maxLineLength: Int?
}


public extension EditorConfig {
    
    /// Reads the EditorConfig files that apply to the given file.
    ///
    /// The files are searched in the folder of the file and its ancestors until a file declaring `root = true`.
    ///
    /// - Parameters:
    ///   - fileURL: The location of the file to edit.
    init(for fileURL: URL) {
        
        self.init(for: fileURL) { try? String(contentsOf: $0, encoding: .utf8) }
    }
    
    
    /// The width of an indent level and a tab, in spaces.
    ///
    /// The size of the indentation with the preferred style is used as the width, since the editor uses the same width for both.
    var indentWidth: Int? {
        
        let indentSize: Int? = switch self.indentSize {
            case .width(let width): width
            case .tab, nil: nil
        }
        
        return switch self.indentStyle {
            case .tab: self.tabWidth ?? indentSize
            case .space, nil: indentSize ?? self.tabWidth
        }
    }
}


extension EditorConfig {
    
    enum Key: String {
        
        case root
        case indentStyle = "indent_style"
        case indentSize = "indent_size"
        case tabWidth = "tab_width"
        case endOfLine = "end_of_line"
        case charset
        case trimTrailingWhitespace = "trim_trailing_whitespace"
        case insertFinalNewline = "insert_final_newline"
        case maxLineLength = "max_line_length"
    }
    
    
    /// Reads the EditorConfig files that apply to the given file.
    ///
    /// The files are searched in the folder of the file and its ancestors until a file declaring `root = true`.
    ///
    /// - Parameters:
    ///   - fileURL: The location of the file to edit.
    ///   - read: The closure to read the contents of an EditorConfig file at the given location, which returns `nil` if the file cannot be read.
    init(for fileURL: URL, read: (URL) -> String?) {
        
        let components = fileURL.standardizedFileURL.pathComponents
        
        // -> The pairs in the files closer to the file take precedence.
        var files: [(file: EditorConfigFile, relativePath: String)] = []
        for count in (1..<components.count).reversed() {
            let directoryPath = "/" + components[1..<count].joined(separator: "/")
            let configURL = URL(filePath: directoryPath, directoryHint: .isDirectory)
                .appending(component: ".editorconfig")
            
            guard let string = read(configURL) else { continue }
            
            let file = EditorConfigFile(string: string)
            files.append((file, components[count...].joined(separator: "/")))
            
            if file.isRoot { break }
        }
        
        let pairs = files.reversed().reduce(into: [String: String]()) { pairs, item in
            for section in item.file.sections where section.matches(item.relativePath) {
                pairs.merge(section.pairs) { $1 }
            }
        }
        
        self.init(pairs: pairs)
    }
    
    
    /// Instantiates from the pairs the files define.
    ///
    /// - Parameters:
    ///   - pairs: The values keyed by the lowercased keys.
    init(pairs: [String: String]) {
        
        // -> The values for the defined keys are case-insensitive.
        let values = pairs.reduce(into: [Key: String]()) { values, pair in
            guard let key = Key(rawValue: pair.key) else { return }
            values[key] = pair.value.lowercased()
        }
        
        self.indentStyle = values[.indentStyle].flatMap(IndentStyle.init(rawValue:))
        // -> Numbers outside the ranges the settings accept are ignored.
        self.indentSize = switch values[.indentSize] {
            case "tab": .tab
            case let value?: Int(value, in: 1...99).map(IndentSize.width)
            case nil: nil
        }
        self.tabWidth = values[.tabWidth].flatMap { Int($0, in: 1...99) }
        self.endOfLine = values[.endOfLine].flatMap(EndOfLine.init(rawValue:))
        self.charset = values[.charset].flatMap(Charset.init(rawValue:))
        self.trimTrailingWhitespace = values[.trimTrailingWhitespace].flatMap(Bool.init)
        self.insertFinalNewline = values[.insertFinalNewline].flatMap(Bool.init)
        self.maxLineLength = values[.maxLineLength].flatMap { Int($0, in: 1...999) }
    }
}


private extension Int {
    
    /// Creates an integer from the given string only if the number is in the given range.
    ///
    /// - Parameters:
    ///   - description: The string to parse.
    ///   - range: The range of the acceptable numbers.
    init?(_ description: String, in range: ClosedRange<Int>) {
        
        guard
            let value = Int(description),
            range.contains(value)
        else { return nil }
        
        self = value
    }
}
