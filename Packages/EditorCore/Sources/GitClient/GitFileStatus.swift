//
//  GitFileStatus.swift
//  GitClient
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-11-24.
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

import Foundation

enum GitFileStatus: Sendable {
    
    case modified
    case added
    case deleted
    case renamed
    case untracked
    case conflicted
}


extension GitFileStatus {
    
    /// Parses the output of `git status --porcelain=v2 -z`.
    ///
    /// - Parameters:
    ///   - data: The standard output of the command.
    ///   - prefix: The path from the top of the working tree to the directory to make the paths relative to, which is either empty or ends with a slash.
    /// - Returns: The statuses keyed by the path relative to the directory.
    static func statuses(porcelainOutput data: Data, prefix: String = "") -> [String: GitFileStatus] {
        
        // -> Compare by Unicode scalars in the same normalization form, since a combining character can follow a space or a slash.
        let prefix = prefix.precomposedStringWithCanonicalMapping
        
        var statuses: [String: GitFileStatus] = [:]
        var entries = data.split(separator: 0).makeIterator()
        
        while let entry = entries.next() {
            // <type> SP <fields> SP <path>, where only the path can contain spaces
            let fieldCount = switch entry.first {
                case UInt8(ascii: "1"): 9
                case UInt8(ascii: "2"): 10
                case UInt8(ascii: "u"): 11
                case UInt8(ascii: "?"): 2
                default: 0  // ignored items and headers
            }
            
            // -> The original path of a renamed file follows as another entry.
            if entry.first == UInt8(ascii: "2") {
                _ = entries.next()
            }
            
            guard
                fieldCount > 0,
                let fields = String(bytes: entry, encoding: .utf8)?.unicodeScalars
                    .split(separator: " ", maxSplits: fieldCount - 1, omittingEmptySubsequences: false)
                    .map(Substring.init),
                fields.count == fieldCount,
                let status = GitFileStatus(type: fields[0], code: (fieldCount > 2) ? fields[1] : "")
            else { continue }
            
            let path = fields[fieldCount - 1].precomposedStringWithCanonicalMapping
            
            if path.unicodeScalars.starts(with: prefix.unicodeScalars) {
                let relativePath = path.unicodeScalars.dropFirst(prefix.unicodeScalars.count)
                statuses[String(relativePath.last == "/" ? relativePath.dropLast() : relativePath)] = status
            } else if path.unicodeScalars.last == "/", prefix.unicodeScalars.starts(with: path.unicodeScalars) {
                // -> The directory is in an untracked folder.
                statuses[""] = status
            }
        }
        
        return statuses
    }
    
    
    /// Creates the options that disable the filter commands of the given setting names.
    ///
    /// - Parameters:
    ///   - data: The output of `git config -z --name-only` with the names of the settings for filter commands.
    /// - Returns: The options to pass before the Git command, or `nil` if any of the settings cannot be overridden.
    static func filterOverrides(configOutput data: Data) -> [String]? {
        
        var options: [String] = []
        for nameData in data.split(separator: 0) {
            // -> Git splits an option at the first equal sign, which the name of a filter can also contain.
            // -> Unicode scalars find the signs also before a combining character, which a `Character` includes.
            guard
                let name = String(bytes: nameData, encoding: .utf8),
                !name.unicodeScalars.contains("="),
                let index = name.unicodeScalars.lastIndex(of: ".")
            else { return nil }
            
            options += ["-c", "\(name)=", "-c", "\(name[..<index]).required=false"]
        }
        
        return options
    }
    
    
    /// Creates a status from the fields of an entry in the output of `git status --porcelain=v2`.
    ///
    /// - Parameters:
    ///   - type: The type of the entry.
    ///   - code: The status of the index followed by the one of the working tree, such as `.M`.
    private init?(type: Substring, code: Substring) {
        
        switch type {
            case "?":
                self = .untracked
            case "u":
                self = .conflicted
            case "1", "2":
                self = if code.contains("D") {
                    .deleted
                } else if code.contains("R") {
                    .renamed
                } else if code.contains("A") || code.contains("C") {
                    .added
                } else {
                    .modified
                }
            default:
                return nil
        }
    }
}
