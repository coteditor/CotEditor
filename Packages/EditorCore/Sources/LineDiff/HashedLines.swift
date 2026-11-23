//
//  HashedLines.swift
//  LineDiff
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

import Foundation

public struct HashedLines: Equatable, Sendable {
    
    var hashes: [Int]
    
    
    /// Splits the given string into lines and hashes them.
    ///
    /// The lines are split in the same manner as `NSString.lineRange(for:)`, and the line endings are not hashed.
    ///
    /// - Parameters:
    ///   - string: The string to split into lines.
    public init(_ string: String) {
        
        // -> The Unicode scalars in a string bridged from NSString are several times slower to iterate.
        let string = string.data(using: .utf8)
            .flatMap { String(bytes: $0, encoding: .utf8) } ?? string
        
        var hashes: [Int] = []
        var hasher = Hasher()
        var isAfterCR = false
        
        for scalar in string.unicodeScalars {
            switch scalar {
                case "\n" where isAfterCR:
                    isAfterCR = false
                case "\n", "\r", "\u{85}", "\u{2028}", "\u{2029}":
                    hashes.append(hasher.finalize())
                    hasher = Hasher()
                    isAfterCR = (scalar == "\r")
                default:
                    hasher.combine(scalar.value)
                    isAfterCR = false
            }
        }
        hashes.append(hasher.finalize())
        
        self.hashes = hashes
    }
    
    
    /// The number of lines.
    public var count: Int {
        
        self.hashes.count
    }
}
