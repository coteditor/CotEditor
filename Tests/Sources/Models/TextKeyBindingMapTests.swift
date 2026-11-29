//
//  TextKeyBindingMapTests.swift
//  Tests
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-10-25.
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
import Testing
import Shortcut
@testable import CotEditor

@MainActor struct TextKeyBindingMapTests {
    
    /// Tests that an uncustomized map leaves interpretation to AppKit.
    @Test func inheritsSystemBindings() {
        
        let map = TextKeyBindingMap()
        
        #expect(!map.isCustomized)
        #expect(map.action(for: Shortcut(.home, modifiers: [])) == nil)
        #expect(map.action(for: Shortcut(.leftArrow, modifiers: .command)) == nil)
        #expect(map.shortcuts(for: .moveToLeftEndOfLine) == [Shortcut(.leftArrow, modifiers: .command), Shortcut(.leftArrow, modifiers: .control)])
    }
    
    
    /// Tests assigning a key that normally belongs to another system command.
    ///
    /// - Throws: If assigning the shortcut fails.
    @Test func replacesDefaultShortcut() throws {
        
        var map = TextKeyBindingMap()
        let home = Shortcut(.home, modifiers: [])
        try map.setShortcuts([home], for: .moveToLeftEndOfLine)
        
        #expect(map.isCustomized)
        #expect(map.action(for: home) == .perform(.moveToLeftEndOfLine))
        #expect(map.action(for: Shortcut(.leftArrow, modifiers: .command)) == .suppress)
        #expect(map.action(for: Shortcut(.end, modifiers: [])) == nil)
        #expect(map.shortcuts(for: .moveToLeftEndOfLine) == [home])
        #expect(map.shortcuts(for: .scrollToBeginningOfDocument).isEmpty)
    }
    
    
    /// Tests that disabling a command suppresses each of its managed default shortcuts.
    ///
    /// - Throws: If disabling the command fails.
    @Test func disablesAllDefaultAliases() throws {
        
        var map = TextKeyBindingMap()
        try map.setShortcuts([], for: .pageDown)
        
        #expect(map.isCustomized)
        #expect(map.shortcuts(for: .pageDown).isEmpty)
        #expect(map.action(for: Shortcut("v", modifiers: .control)) == .suppress)
        #expect(map.action(for: Shortcut(.pageDown, modifiers: .option)) == .suppress)
    }
    
    
    /// Tests that multiple assignments retain their order and discard duplicate keys.
    ///
    /// - Throws: If assigning the shortcuts fails.
    @Test func multipleShortcuts() throws {
        
        var map = TextKeyBindingMap()
        let home = Shortcut(.home, modifiers: [])
        let f6 = Shortcut(.f6, modifiers: [])
        try map.setShortcuts([home, f6, home], for: .pageDown)
        
        #expect(map.shortcuts(for: .pageDown) == [home, f6])
        #expect(map.action(for: home) == .perform(.pageDown))
        #expect(map.action(for: f6) == .perform(.pageDown))
        #expect(map.action(for: Shortcut(.pageDown, modifiers: .option)) == .suppress)
    }
    
    
    /// Tests retaining one default alias while suppressing another.
    ///
    /// - Throws: If updating the shortcuts fails.
    @Test func keepsOneDefaultAlias() throws {
        
        var map = TextKeyBindingMap()
        let controlV: Shortcut = Shortcut("v", modifiers: .control)
        try map.setShortcuts([controlV], for: .pageDown)
        
        #expect(map.isCustomized)
        #expect(map.action(for: controlV) == .perform(.pageDown))
        #expect(map.action(for: Shortcut(.pageDown, modifiers: .option)) == .suppress)
    }
    
    
    /// Tests restoring one command without removing another command's customization.
    ///
    /// - Throws: If updating the shortcuts fails.
    @Test func restoresSingleCommand() throws {
        
        var map = TextKeyBindingMap()
        try map.setShortcuts([Shortcut(.home, modifiers: [])], for: .moveToLeftEndOfLine)
        try map.setShortcuts([Shortcut(.end, modifiers: [])], for: .moveToRightEndOfLine)
        try map.setShortcuts(nil, for: .moveToLeftEndOfLine)
        
        #expect(map.isCustomized)
        #expect(map.action(for: Shortcut(.home, modifiers: [])) == nil)
        #expect(map.action(for: Shortcut(.leftArrow, modifiers: .command)) == nil)
        #expect(map.action(for: Shortcut(.end, modifiers: [])) == .perform(.moveToRightEndOfLine))
        #expect(map.action(for: Shortcut(.rightArrow, modifiers: .command)) == .suppress)
        #expect(map.shortcuts(for: .scrollToBeginningOfDocument) == [Shortcut(.home, modifiers: [])])
    }
    
    
    /// Tests that assigning the default keys, in any order, restores system interpretation.
    ///
    /// - Throws: If updating the shortcuts fails.
    @Test func defaultShortcutsRestoreInheritance() throws {
        
        var map = TextKeyBindingMap()
        try map.setShortcuts([Shortcut(.home, modifiers: [])], for: .pageDown)
        try map.setShortcuts([Shortcut("v", modifiers: .control), Shortcut(.pageDown, modifiers: .option)], for: .pageDown)
        
        #expect(!map.isCustomized)
        #expect(map.action(for: Shortcut(.home, modifiers: [])) == nil)
        #expect(map.action(for: Shortcut("v", modifiers: .control)) == nil)
        #expect(map.action(for: Shortcut(.pageDown, modifiers: .option)) == nil)
    }
    
    
    /// Tests that explicit assignments win over suppression even when a command is restored or disabled.
    ///
    /// - Throws: If updating the shortcuts fails.
    @Test func assignmentTakesPriorityOverSuppression() throws {
        
        var map = TextKeyBindingMap()
        let commandLeft = Shortcut(.leftArrow, modifiers: .command)
        try map.setShortcuts([Shortcut(.home, modifiers: [])], for: .moveToLeftEndOfLine)
        try map.setShortcuts([commandLeft], for: .moveToRightEndOfLine)
        
        #expect(map.action(for: commandLeft) == .perform(.moveToRightEndOfLine))
        
        try map.setShortcuts([], for: .moveToLeftEndOfLine)
        #expect(map.action(for: commandLeft) == .perform(.moveToRightEndOfLine))
        #expect(map.action(for: Shortcut(.home, modifiers: [])) == nil)
        
        try map.setShortcuts(nil, for: .moveToLeftEndOfLine)
        #expect(map.action(for: commandLeft) == .perform(.moveToRightEndOfLine))
    }
    
    
    /// Tests that an assignment takes a default shortcut kept in another customized command, which gets it back on release.
    ///
    /// - Throws: If updating the shortcuts fails.
    @Test func assignmentTakesKeptDefaultShortcut() throws {
        
        var map = TextKeyBindingMap()
        let controlT: Shortcut = Shortcut("t", modifiers: .control)
        let controlJ: Shortcut = Shortcut("j", modifiers: .control)
        try map.setShortcuts([controlJ, controlT], for: .transpose)
        try map.setShortcuts([controlT], for: .yank)
        
        #expect(map.action(for: controlT) == .perform(.yank))
        #expect(map.shortcuts(for: .transpose) == [controlJ])
        
        try map.setShortcuts(nil, for: .yank)
        #expect(map.action(for: controlT) == .perform(.transpose))
        #expect(map.shortcuts(for: .transpose) == [controlJ, controlT])
    }
    
    
    /// Tests that conflicting assignments leave the entire map unchanged.
    ///
    /// - Throws: If creating the initial assignment fails.
    @Test func rejectsConflictingAssignmentAtomically() throws {
        
        var map = TextKeyBindingMap()
        let home = Shortcut(.home, modifiers: [])
        try map.setShortcuts([home], for: .moveToLeftEndOfLine)
        let previous = map
        
        #expect(throws: Shortcut.CustomizationError.self) {
            try map.setShortcuts([Shortcut(.f6, modifiers: []), home], for: .moveToRightEndOfLine)
        }
        #expect(map == previous)
    }
    
    
    /// Tests that equivalent Shift and uppercase-key representations conflict.
    ///
    /// - Throws: If creating the initial assignment fails.
    @Test func rejectsNormalizedDuplicates() throws {
        
        var map = TextKeyBindingMap()
        try map.setShortcuts([Shortcut("H", modifiers: .control)], for: .moveToLeftEndOfLine)
        
        #expect(throws: Shortcut.CustomizationError.self) {
            try map.setShortcuts([Shortcut("h", modifiers: [.control, .shift])], for: .moveToRightEndOfLine)
        }
    }
    
    
    /// Tests that changing an assignment releases the previously customized key.
    ///
    /// - Throws: If updating the shortcuts fails.
    @Test func releasesPreviousShortcut() throws {
        
        var map = TextKeyBindingMap()
        let home = Shortcut(.home, modifiers: [])
        let f6 = Shortcut(.f6, modifiers: [])
        try map.setShortcuts([home], for: .moveToLeftEndOfLine)
        try map.setShortcuts([f6], for: .moveToLeftEndOfLine)
        
        #expect(map.action(for: home) == nil)
        #expect(map.action(for: f6) == .perform(.moveToLeftEndOfLine))
        #expect(map.action(for: Shortcut(.leftArrow, modifiers: .command)) == .suppress)
    }
    
    
    /// Tests that the arrow keys are rotated before being resolved in the vertical orientation, as the text system does.
    ///
    /// - Throws: If assigning the shortcut or creating the event fails.
    @Test func rotatesArrowKeysInVerticalOrientation() throws {
        
        var map = TextKeyBindingMap()
        try map.setShortcuts([Shortcut(.home, modifiers: [])], for: .moveToLeftEndOfLine)
        let upArrow = String(NSEvent.SpecialKey.upArrow.unicodeScalar)
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .function, .numericPad],
                                                  timestamp: 0, windowNumber: 0, context: nil, characters: upArrow,
                                                  charactersIgnoringModifiers: upArrow, isARepeat: false, keyCode: 126))
        
        #expect(map.action(for: event, layoutOrientation: .vertical) == .suppress)
    }
    
    
    /// Tests preserving multiple aliases, disabled commands, and system inheritance through storage.
    ///
    /// - Throws: If configuring, encoding, or decoding the bindings fails.
    @Test func propertyListRoundTrip() throws {
        
        var map = TextKeyBindingMap()
        let home = Shortcut(.home, modifiers: [])
        try map.setShortcuts([home, Shortcut(.f6, modifiers: [])], for: .moveToLeftEndOfLine)
        try map.setShortcuts([], for: .deleteWordBackward)
        try map.setShortcuts([Shortcut(.pageDown, modifiers: .option)], for: .pageDown)
        
        let data = try PropertyListEncoder().encode(map)
        let decoded = try PropertyListDecoder().decode(TextKeyBindingMap.self, from: data)
        let plist = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]])
        let actions = try plist.map { try #require($0["action"] as? String) }
        let movement = try #require(plist.first { $0["action"] as? String == "moveToLeftEndOfLine:" })
        let deletion = try #require(plist.first { $0["action"] as? String == "deleteWordBackward:" })
        
        #expect(actions == actions.sorted())
        #expect(!actions.contains("moveUp:"))
        for entry in plist {
            #expect(Set(entry.keys) == ["action", "shortcuts"])
        }
        #expect(movement["shortcuts"] as? [String] == [home.keySpecChars, Shortcut(.f6, modifiers: []).keySpecChars])
        #expect((deletion["shortcuts"] as? [String])?.isEmpty == true)
        #expect(decoded == map)
        #expect(decoded.action(for: home) == .perform(.moveToLeftEndOfLine))
        #expect(decoded.action(for: Shortcut("v", modifiers: .control)) == .suppress)
        #expect(decoded.action(for: Shortcut(.pageDown, modifiers: .option)) == .perform(.pageDown))
    }
    
    
    /// Tests ignoring command names that this application version does not support.
    ///
    /// - Throws: If encoding or decoding the test data fails.
    @Test func ignoresUnknownStoredCommands() throws {
        
        let entries = [
            TextKeyBinding(action: NSSelectorFromString("unknownCommand:"), shortcuts: [Shortcut("q", modifiers: .control)]),
            TextKeyBinding(action: TextKeyBindingCommand.pageDown.action, shortcuts: []),
        ]
        let data = try PropertyListEncoder().encode(entries)
        let map = try PropertyListDecoder().decode(TextKeyBindingMap.self, from: data)
        
        #expect(map.customizations == [.pageDown: []])
    }
    
    
    /// Tests ignoring stored shortcuts unavailable in the settings and inheriting the defaults when none remains.
    ///
    /// - Throws: If encoding or decoding the test data fails.
    @Test func ignoresUnavailableStoredShortcuts() throws {
        
        let available: [Shortcut] = [Shortcut("k", modifiers: [.control, .option]), Shortcut(.leftArrow, modifiers: [])]
        let entries = [
            TextKeyBinding(action: TextKeyBindingCommand.deleteToEndOfParagraph.action,
                           shortcuts: [Shortcut("a", modifiers: []), Shortcut("a", modifiers: .shift)] + available),
            TextKeyBinding(action: TextKeyBindingCommand.pageDown.action, shortcuts: [Shortcut(.tab, modifiers: .control)]),
        ]
        let data = try PropertyListEncoder().encode(entries)
        let map = try PropertyListDecoder().decode(TextKeyBindingMap.self, from: data)
        
        #expect(map.customizations == [.deleteToEndOfParagraph: available])
        #expect(map.action(for: Shortcut("a", modifiers: [])) == nil)
        #expect(map.shortcuts(for: .pageDown) == TextKeyBindingCommand.pageDown.shortcuts)
    }
    
    
    /// Tests rejecting conflicting shortcuts, malformed shortcuts, and duplicate action records.
    ///
    /// - Parameter entries: The invalid action and shortcut records to decode.
    /// - Throws: If encoding the test data fails.
    @Test(arguments: [
        [("moveToLeftEndOfLine:", ["^q"]), ("moveToRightEndOfLine:", ["^q"])],
        [("moveToLeftEndOfLine:", [""])],
        [("moveToLeftEndOfLine:", []), ("moveToLeftEndOfLine:", ["^q"])],
    ] as [[(String, [String])]])
    func rejectsInvalidStoredBindings(entries: [(action: String, shortcuts: [String])]) throws {
        
        let plist: [[String: Any]] = entries.map { ["action": $0.action, "shortcuts": $0.shortcuts] }
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        
        #expect(throws: (any Error).self) {
            try PropertyListDecoder().decode(TextKeyBindingMap.self, from: data)
        }
    }
    
    
    /// Tests rejecting an Fn customization instead of silently dropping its modifier during encoding.
    ///
    /// - Throws: If configuring the test binding fails.
    @Test func rejectsUnstorableModifier() throws {
        
        var map = TextKeyBindingMap()
        try map.setShortcuts([Shortcut("q", modifiers: .function)], for: .moveToLeftEndOfLine)
        
        #expect(throws: EncodingError.self) {
            try PropertyListEncoder().encode(map)
        }
    }
}
