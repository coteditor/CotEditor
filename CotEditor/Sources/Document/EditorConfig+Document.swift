//
//  EditorConfig+Document.swift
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
import EditorConfig
import FileEncoding
import LineEnding

extension EditorConfig.Charset {
    
    /// The text encoding the charset represents.
    var fileEncoding: FileEncoding {
        
        switch self {
            case .latin1: FileEncoding(encoding: .isoLatin1)
            case .utf8: FileEncoding(encoding: .utf8)
            case .utf8BOM: FileEncoding(encoding: .utf8, withUTF8BOM: true)
            case .utf16BigEndian: FileEncoding(encoding: .utf16BigEndian)
            case .utf16LittleEndian: FileEncoding(encoding: .utf16LittleEndian)
        }
    }
}


extension EditorConfig.EndOfLine {
    
    /// The line ending the value represents.
    var lineEnding: LineEnding {
        
        switch self {
            case .lf: .lf
            case .cr: .cr
            case .crlf: .crlf
        }
    }
}
