//
//  ActionCommand.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2023-11-20.
//
//  ---------------------------------------------------------------------------
//
//  © 2023-2026 1024jp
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
import Shortcut
import StringUtils

struct ActionCommand: Identifiable {
    
    enum Kind {
        
        case command
        case script
    }
    
    
    let id: ObjectIdentifier
    
    var kind: Kind
    var title: String
    var paths: [String] = []
    var shortcut: Shortcut?
    
    var action: Selector
    weak var target: AnyObject?
    var identifier: NSUserInterfaceItemIdentifier?
    var tag: Int = 0
    var representedObject: Any?
    
    
    /// Performs the original menu action.
    ///
    /// - Returns: `true` if the command was performed; otherwise, `false`.
    @MainActor @discardableResult func perform() -> Bool {
        
        let sender = NSMenuItem()
        sender.title = self.title
        sender.action = self.action
        sender.identifier = self.identifier
        sender.tag = self.tag
        sender.representedObject = self.representedObject
        
        return NSApp.sendAction(self.action, to: self.target, from: sender)
    }
}


extension ActionCommand: Equatable {
    
    static func == (lhs: Self, rhs: Self) -> Bool {
        
        // -> `target` and `representedObject` are left out of the comparison
        //    because they are not comparable and remain unchanged as long as `id`,
        //    which represents the identity of the source menu item, is equal.
        lhs.id == rhs.id &&
        lhs.kind == rhs.kind &&
        lhs.title == rhs.title &&
        lhs.paths == rhs.paths &&
        lhs.shortcut == rhs.shortcut &&
        lhs.action == rhs.action &&
        lhs.identifier == rhs.identifier &&
        lhs.tag == rhs.tag
    }
}


extension ActionCommand {
    
    struct MatchedPath: Equatable {
        
        var string: String
        var ranges: [Range<String.Index>]
    }
    
    
    /// Attempts to match the given command string against this action's searchable paths and title.
    ///
    /// - Parameters:
    ///   - command: The user-typed query to match. Must be non-empty.
    /// - Returns: A tuple containing an ordered list of `MatchedPath` (with their highlight ranges) and the total score,
    ///   or `nil` if the command doesn't match.
    func match(command: String) -> (result: [MatchedPath], score: Int)? {
        
        guard !command.isEmpty else { return nil }
        
        var matches: [MatchedPath] = []
        var score = 0
        var remaining = command
        for string in (self.paths[1...] + [self.title]) {
            // treat whitespace after a matched segment as a separator between menu path components
            let searchString = matches.isEmpty
                ? remaining
                : String(remaining.drop(while: \.isWhitespace))
            let match = string.abbreviatedMatch(with: searchString)
            
            if matches.isEmpty, match == nil { continue }
            
            matches.append(.init(string: string, ranges: match?.ranges ?? []))
            score += match?.score ?? 0
            remaining = match?.remaining ?? searchString
        }
        
        guard !matches.isEmpty, remaining.allSatisfy(\.isWhitespace) else { return nil }
        
        return (matches, score)
    }
}


extension NSApplication {
    
    /// All active ActionCommands in the main menu for the Quick Action bar.
    final var actionCommands: [ActionCommand] {
        
        self.mainMenu?.items
            .filter { !$0.title.isEmpty }  // ignore the Debug menu and other unexpected odd menus
            .flatMap(\.actionCommands) ?? []
    }
}


// MARK: - Private Extensions

private extension NSMenuItem {
    
    /// The flat collection of `ActionCommand` representation including descendant items.
    var actionCommands: [ActionCommand] {
        
        if let submenu = self.submenu {
            submenu.update()
            return submenu.items
                .flatMap(\.actionCommands)
                .map {
                    var command = $0
                    command.paths.insert(self.title, at: 0)
                    return command
                }
            
        } else if self.isEnabled,
                  !self.isHidden,
                  let action = self.action,
                  !ActionCommand.unsupportedActions.contains(action)
        {
            return [ActionCommand(id: ObjectIdentifier(self),
                                  kind: (action == #selector(ScriptManager.launchScript)) ? .script : .command,
                                  title: self.actionTitle, paths: [], shortcut: self.shortcut?.normalized, action: action, target: self.target, identifier: self.identifier, tag: self.tag,
                                  representedObject: self.representedObject)]
            
        } else {
            return []
        }
    }
    
    
    /// The title for command action.
    private var actionTitle: String {
        
        // append the device name to the title for "Insert from iPhone/iPad" actions
        guard
            self.action == Selector(("importFromDevice:")),
            let siblings = self.menu?.items,
            let index = siblings.firstIndex(of: self),
            let deviceNameItem = siblings[0..<index].last(where: { !$0.isEnabled && $0.action == Selector(("_importFromDeviceText:")) })
        else { return self.title }
        
        return "\(self.title) (\(deviceNameItem.title))"
    }
}


private extension ActionCommand {
    
    static let unsupportedActions: [Selector] = [
        #selector(AppDelegate.showQuickActions),
        Selector(("_importFromDeviceText:")),
    ]
}
