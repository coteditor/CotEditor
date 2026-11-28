//
//  EditorConfigFile.swift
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

import Foundation

struct EditorConfigFile: Equatable {
    
    struct Section: Equatable {
        
        var name: String
        var pairs: [String: String] = [:]
    }
    
    
    var isRoot = false
    var sections: [Section] = []
}


extension EditorConfigFile {
    
    /// Parses the contents of an EditorConfig file.
    ///
    /// - Parameters:
    ///   - string: The contents of the file.
    init(string: String) {
        
        let string = string.hasPrefix("\u{FEFF}") ? String(string.dropFirst()) : string
        
        for line in string.split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: .whitespaces)
            
            guard let first = line.first, first != "#", first != ";" else { continue }
            
            if first == "[", line.last == "]", line.count > 1 {
                self.sections.append(Section(name: String(line.dropFirst().dropLast())))
                continue
            }
            
            guard let separator = line.firstIndex(of: "=") else { continue }
            
            let key = line[..<separator].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: separator)...].trimmingCharacters(in: .whitespaces)
            
            guard !key.isEmpty else { continue }
            
            if self.sections.isEmpty {
                // -> Only `root` is defined in the preamble.
                if key == EditorConfig.Key.root.rawValue {
                    self.isRoot = (value.lowercased() == "true")
                }
            } else {
                self.sections[self.sections.endIndex - 1].pairs[key] = value
            }
        }
    }
}


extension EditorConfigFile.Section {
    
    /// Returns whether the section applies to the file at the given path.
    ///
    /// - Parameters:
    ///   - path: The path of the file relative to the folder of the EditorConfig file.
    /// - Returns: `true` if the section name matches the path.
    func matches(_ path: String) -> Bool {
        
        // -> A glob without a slash matches the files at any depth.
        let pattern: String = if self.name.contains("/") {
            self.name.hasPrefix("/") ? String(self.name.dropFirst()) : self.name
        } else {
            "**/" + self.name
        }
        
        return EditorConfigGlob(pattern).matches(path)
    }
}
