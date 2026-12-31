//
//  NSTextStorage+Font.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-12-31.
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

import AppKit

extension NSTextStorage {
    
    /// Adds the font to the entire text.
    ///
    /// - Parameters:
    ///   - font: The font to add.
    final func addFont(_ font: NSFont) {
        
        // add from the end by chunks
        // -> Otherwise, the font runs are merged one by one from the head while moving
        //    all the runs that follow each time, which takes quadratic time
        //    in a large document full of fallback fonts (2026-12, macOS 27).
        let chunkLength = 1024
        
        self.beginEditing()
        for location in stride(from: 0, to: self.length, by: chunkLength).reversed() {
            let range = NSRange(location..<min(location + chunkLength, self.length))
            self.addAttribute(.font, value: font, range: range)
        }
        self.endEditing()
    }
}
