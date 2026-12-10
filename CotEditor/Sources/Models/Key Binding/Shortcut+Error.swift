//
//  Shortcut+Error.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2023-02-01.
//
//  ---------------------------------------------------------------------------
//
//  © 2014-2026 1024jp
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
import Foundation
import Shortcut

extension Shortcut {
    
    enum CustomizationError: LocalizedError {
        
        case singleType
        case alreadyTaken(Shortcut, name: String)
        case shiftOnlyModifier
        case unsupported(Shortcut)
        
        
        var errorDescription: String? {
            
            switch self {
                case .singleType:
                    String(localized: "Shortcut.CustomizationError.singleType.description",
                           defaultValue: "A single key without a modifier key can’t be used as a shortcut.")
                    
                case .alreadyTaken(let shortcut, let name):
                    String(localized: "Shortcut.CustomizationError.alreadyTaken.description",
                           defaultValue: "“\(shortcut.symbol)” is already taken by the “\(name)” command.")
                    
                case .shiftOnlyModifier:
                    String(localized: "Shortcut.CustomizationError.shiftOnlyModifier.description",
                           defaultValue: "The Shift key can be used only with another modifier key.")
                    
                case .unsupported(let shortcut):
                    String(localized: "Shortcut.CustomizationError.unsupported.description",
                           defaultValue: "The key combination “\(shortcut.symbol)” can’t be used as a shortcut.")
            }
        }
        
        
        /// The error description for assistive technologies, such as VoiceOver.
        var accessibilityDescription: AttributedString {
            
            var description = AttributedString(self.localizedDescription)
            
            switch self {
                case .alreadyTaken(let shortcut, _), .unsupported(let shortcut):
                    if let range = description.range(of: shortcut.symbol) {
                        description.replaceSubrange(range, with: shortcut.accessibilityLabel)
                    }
                case .singleType, .shiftOnlyModifier:
                    break
            }
            
            return description
        }
    }
    
    
    /// Validates whether the key combination itself is available for user customization regardless of existing assignments.
    ///
    /// - Parameter allowsTextEditingKeys: Whether arrow keys and Forward Delete can be assigned without modifiers.
    /// - Throws: If the shortcut is unsupported.
    func checkCustomizationAvailability(allowsTextEditingKeys: Bool) throws(Shortcut.CustomizationError) {
        
        // throw unsupported combinations
        if self.keyEquivalent == "\u{9}" ||  // Tab
            self.keyEquivalent == "\u{19}" ||  // Backtab
            self == Shortcut(.carriageReturn, modifiers: .shift)  // Shift-Return
        {
            throw .unsupported(self)
        }
        
        // avoid Shift-only modifier with a letter
        // -> typing Shift + letter inserting an uppercase letter instead of invoking a shortcut
        if self.modifiers == .shift, self.keyEquivalent.contains(where: \.isLetter) {
            throw .shiftOnlyModifier
        }
        
        // single key is invalid
        // -> Delete alone is reserved to clear the shortcut field.
        let textEditingKeys: [NSEvent.SpecialKey] = [.leftArrow, .rightArrow, .upArrow, .downArrow, .deleteForward]
        if !self.isAssignable,
           !(allowsTextEditingKeys && textEditingKeys.contains { self == Shortcut($0, modifiers: []) })
        {
            throw .singleType
        }
    }
}
