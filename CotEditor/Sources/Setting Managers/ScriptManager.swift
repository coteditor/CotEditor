//
//  ScriptManager.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by nakamuxu on 2005-03-12.
//
//  ---------------------------------------------------------------------------
//
//  © 2004-2007 nakamuxu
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
import Shortcut
import URLUtils

// NSObject-based NSAppleEventDescriptor must be used but not sendable
// -> According to the documentation, NSAppleEventDescriptor is just a wrapper of AEDesc,
//    so seems safe to conform to Sendable. (macOS 12, Xcode 14.0, FB12571431)
extension NSAppleEventDescriptor: @retroactive @unchecked Sendable { }


@MainActor final class ScriptManager: NSObject, NSFilePresenter {
    
    // MARK: Public Properties
    
    static let shared = ScriptManager()
    
    var menu: NSMenu?  { didSet { self.scheduleMenuUpdate() } }
    private(set) var currentScriptName: String?
    
    
    // MARK: Private Properties
    
    private let scriptsDirectoryURL: URL?
    private var scope: String?
    private var scriptHandlersTable: [ScriptingEventType: [any EventScript]] = [:]
    
    private var isUpdatingMenu = false
    private var scopeObserver: Task<Void, Never>?
    private var menuUpdateTask: Task<Void, any Error>?
    
    
    // MARK: Lifecycle
    
    private override init() {
        
        // -> The application scripts folder will be created automatically by the first launch.
        //    In addition, individual applications cannot create its script folder for in case
        //    when user explicitly delete the folder.
        //    cf. https://developer.apple.com/forums/thread/79384
        self.scriptsDirectoryURL = try? URL(for: .applicationScriptsDirectory, in: .userDomainMask)
        
        super.init()
        
        guard self.presentedItemURL != nil else { return }
        
        NSFileCoordinator.addFilePresenter(self)
        
        self.scopeObserver = Task { [unowned self] in
            let scopes = Observations { (DocumentController.shared as! DocumentController).currentSyntaxName }
            for await scope in scopes where scope != self.scope {
                self.scope = scope
                self.applyShortcuts()
            }
        }
    }
    
    
    isolated deinit {
        self.scopeObserver?.cancel()
    }
    
    
    // MARK: File Presenter Protocol
    
    nonisolated let presentedItemOperationQueue: OperationQueue = .init()
    
    nonisolated var presentedItemURL: URL?  { self.scriptsDirectoryURL }
    
    
    /// Contents of the script folder did change.
    nonisolated func presentedItemDidChange() {
        
        Task { @MainActor in
            self.scheduleMenuUpdate(afterFileChange: true)
        }
    }
    
    
    // MARK: Public Methods
    
    /// Dispatches an Apple event that notifies the given document was opened.
    ///
    /// - Parameters:
    ///   - eventType: The event trigger to perform script.
    ///   - documentSpecifier: The script object specifier of the target document.
    func dispatch(event eventType: ScriptingEventType, document documentSpecifier: NSScriptObjectSpecifier) async {
        
        // wait for the ongoing script scan before reading scriptHandlersTable
        while self.isUpdatingMenu, let menuUpdateTask = self.menuUpdateTask {
            try? await menuUpdateTask.value
        }
        
        guard let scripts = self.scriptHandlersTable[eventType], !scripts.isEmpty else { return }
        
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(code: "cEd1"),
                                           eventID: eventType.eventID,
                                           targetDescriptor: .currentProcess(),
                                           returnID: AEReturnID(kAutoGenerateReturnID),
                                           transactionID: AETransactionID(kAnyTransactionID))
        
        if let documentDescriptor = documentSpecifier.descriptor {
            event.setParam(documentDescriptor, forKeyword: AEKeyword(keyDirectObject))
        } else {
            assertionFailure()
        }
        
        await self.dispatch(event, handlers: scripts)
    }
    
    
    // MARK: Action Messages
    
    /// Launches a script (invoked by menu item).
    @IBAction func launchScript(_ sender: NSMenuItem) {
        
        guard let script = sender.representedObject as? any Script else { return assertionFailure() }
        
        let modifierFlags = sender.isInvokedByShortcut
            ? []
            : NSEvent.modifierFlags.intersection([.shift, .control, .option, .command])
        
        Task {
            do {
                // change behavior if modifier key is pressed
                switch modifierFlags {
                    case [.option]:  // open
                        guard NSWorkspace.shared.open(script.url) else {
                            throw ScriptFileError(.open, url: script.url)
                        }
                        
                    case [.option, .shift]:  // reveal
                        guard script.url.isReachable else {
                            throw ScriptFileError(.existence, url: script.url)
                        }
                        NSWorkspace.shared.activateFileViewerSelecting([script.url])
                        
                    default:  // execute
                        self.currentScriptName = script.name
                        defer {
                            if self.currentScriptName == script.name {
                                self.currentScriptName = nil
                            }
                        }
                        try await script.run()
                }
            } catch {
                Self.presentError(error, scriptName: script.name)
            }
        }
    }
    
    
    /// Opens the Script menu folder in the Finder.
    @IBAction func openScriptFolder(_ sender: Any?) {
        
        guard let directoryURL = self.scriptsDirectoryURL else { return }
        
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: directoryURL.path(percentEncoded: false))
    }
    
    
    // MARK: Private Methods
    
    /// Schedules building the Script menu.
    ///
    /// - Parameters:
    ///   - afterFileChange: Whether the update is triggered by a change in the script folder.
    private func scheduleMenuUpdate(afterFileChange: Bool = false) {

        let waitsForActivation = afterFileChange && !NSApp.isActive
        self.isUpdatingMenu = !waitsForActivation
        
        self.menuUpdateTask?.cancel()
        self.menuUpdateTask = Task.immediate(priority: .medium) {
            if waitsForActivation {
                for await _ in NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification) {
                    break
                }
                try Task.checkCancellation()
                self.isUpdatingMenu = true
            } else if afterFileChange {
                try await Task.sleep(for: .seconds(0.2), tolerance: .seconds(0.1))
            }

            defer {
                if !Task.isCancelled {
                    self.isUpdatingMenu = false
                }
            }

            try await self.updateMenu()
        }
    }


    /// Builds the Script menu and scan script handlers.
    ///
    /// - Throws: `CancellationError`.
    private func updateMenu() async throws(CancellationError) {
        
        guard let directoryURL = self.scriptsDirectoryURL else { return }
        
        let scriptMenuItems = try await Self.scriptMenuItems(at: directoryURL)
        
        guard !Task.isCancelled else { throw CancellationError() }
        
        self.scriptHandlersTable.removeAll()
        
        let eventScripts = scriptMenuItems.flatMap(\.scripts)
            .compactMap { $0 as? any EventScript }
        for type in ScriptingEventType.allCases {
            self.scriptHandlersTable[type] = eventScripts.filter { $0.eventTypes.contains(type) }
        }
        
        let menuItems = scriptMenuItems.map { $0.menuItem(action: #selector(launchScript), target: self) }
        
        let openMenuItem = NSMenuItem(title: String(localized: "Open Scripts Folder", table: "MainMenu", comment: "verb; menu item"),
                                      systemImage: "folder",
                                      action: #selector(openScriptFolder), keyEquivalent: "")
        openMenuItem.target = self
        
        self.menu?.items = menuItems + [.separator(), openMenuItem]
        self.applyShortcuts()
    }
    
    
    /// Presents the given error in the ordinary way by taking the error type in the consideration.
    ///
    /// - Parameters:
    ///   - error: The error to present.
    ///   - scriptName: The name of script.
    private static func presentError(_ error: some Error, scriptName: String) {
        
        switch error {
            case is ScriptError:
                let log = Console.Log(message: error.localizedDescription, title: scriptName)
                ConsolePanelController.shared.append(log: log)
                ConsolePanelController.shared.showWindow(nil)
                AccessibilityNotification.Announcement(log.message).post()
            default:
                NSApp.presentError(error)
        }
    }
    
    
    /// Causes the given Apple event to be dispatched to AppleScripts at given URLs.
    ///
    /// - Parameters:
    ///   - event: The Apple event to be dispatched.
    ///   - scripts: AppleScripts handling the given Apple event.
    private func dispatch(_ event: NSAppleEventDescriptor, handlers scripts: [any EventScript]) async {
        
        await withTaskGroup { group in
            for script in scripts {
                group.addTask {
                    do {
                        try await script.run(withAppleEvent: event)
                    } catch {
                        await Self.presentError(error, scriptName: script.name)
                    }
                }
            }
        }
    }
    
    
    /// Reads files recursively and creates menu items.
    ///
    /// - Parameters:
    ///   - directoryURL: The directory where to find files recursively.
    /// - Returns: An array of `ScriptMenuItem` that represents scripts.
    /// - Throws: `CancellationError`.
    @concurrent private static func scriptMenuItems(at directoryURL: URL) async throws(CancellationError) -> [ScriptMenuItem] {
        
        guard !Task.isCancelled else { throw CancellationError() }
        
        guard let directoryContents = try? FileManager.default
            .contentsOfDirectory(at: directoryURL,
                                 includingPropertiesForKeys: [.contentTypeKey, .isExecutableKey],
                                 options: [.skipsHiddenFiles])
        else { return [] }
        
        let urls = directoryContents
            .filter { !$0.lastPathComponent.hasPrefix("_") }  // ignore files/folders of which name starts with "_"
            .sorted(using: KeyPathComparator(\.lastPathComponent))
        
        var items: [ScriptMenuItem] = []
        
        for url in urls {
            guard !Task.isCancelled else { throw CancellationError() }
            
            let name = url.deletingPathExtension().lastPathComponent
                .replacing(/^[0-9]+\)/, with: "", maxReplacements: 1)  // remove ordering prefix
            
            let item: ScriptMenuItem? = if name == "-" {
                .separator
            } else if let script = try? ScriptDescriptor(contentsOf: url, name: name)?.makeScript() {
                // -> Check script possibility before folder because a script can be a directory, e.g. .scptd.
                .script(script.name, script)
            } else if url.hasDirectoryPath {
                .folder(name, try await Self.scriptMenuItems(at: url))
            } else {
                nil
            }
            
            guard let item else { continue }
            
            items.append(item)
        }
        
        return items
    }
    
    
    /// Applies the keyboard shortcuts to the Script menu items.
    private func applyShortcuts() {
        
        guard let menu else { return assertionFailure() }
        
        // clear all shortcuts
        menu.items.forEach { $0.removeAllShortcuts() }
        
        // apply shortcuts for prioritized domain
        let usedShortcuts = if let scope = self.scope, let submenu = menu.item(withTitle: scope)?.submenu {
            submenu.items.flatMap { $0.applyShortcut(recursively: true) }
        } else {
            menu.items.flatMap { $0.applyShortcut(recursively: false) }
        }
        
        // apply shortcuts for the rest
        menu.items.forEach { $0.applyShortcut(recursively: true, exclude: usedShortcuts) }
    }
}


private extension NSMenuItem {
    
    /// Whether the receiver is performed with its keyboard shortcut.
    @MainActor var isInvokedByShortcut: Bool {
        
        guard
            !self.keyEquivalent.isEmpty,
            let event = NSApp.currentEvent,
            event.type == .keyDown
        else { return false }
        
        // -> The Return, Enter, and Space keys choose the item in the open menu.
        return !["\r", "\u{3}", " "].contains(event.charactersIgnoringModifiers)
    }
    
    
    /// Removes all keyboard shortcuts recursively.
    func removeAllShortcuts() {
        
        self.shortcut = nil
        self.submenu?.items.forEach { $0.removeAllShortcuts() }
    }
    
    
    /// Applies the keyboard shortcut determined in `Script` struct stored in the receiver's `.representedObject`.
    ///
    /// - Parameters:
    ///   - recursively: When `true`, apply shortcuts also to the menu items in the `submenu` recursively.
    ///   - exclude: The list of shortcuts not to apply.
    /// - Returns: The shortcuts actually applied.
    @discardableResult func applyShortcut(recursively: Bool, exclude: [Shortcut] = []) -> [Shortcut] {
        
        guard self.keyEquivalent.isEmpty else { return [] }
        
        if let script = self.representedObject as? any Script {
            guard
                let shortcut = script.shortcut,
                !exclude.contains(shortcut)
            else { return [] }
            
            self.shortcut = shortcut
            
            return [shortcut]
            
        } else if recursively, let submenu = self.submenu {
            return submenu.items.flatMap { $0.applyShortcut(recursively: true, exclude: exclude) }
            
        } else {
            return []
        }
    }
}


private enum ScriptMenuItem: Sendable {
    
    case script(_ name: String, _ script: any Script)
    case folder(_ name: String, _ items: [Self])
    case separator
    
    
    /// Creates NSMenuItem instance from ScriptMenuItem.
    ///
    /// - Parameters:
    ///   - action: The action selector to launch the script.
    ///   - target: The action target to launch the script.
    /// - Returns: An NSMenuItem.
    func menuItem(action: Selector, target: AnyObject?) -> NSMenuItem {
        
        switch self {
            case .script(let name, let script):
                let item = NSMenuItem(title: name, action: action, keyEquivalent: "")
                // -> Shortcut will be applied later in `applyShortcuts()`.
                item.representedObject = script
                item.target = target
                item.toolTip = String(localized: "Option-click to open script in editor.", table: "MainMenu",
                                      comment: "tooltip for script menu item")
                return item
                
            case .folder(let name, let items):
                let menu = NSMenu(title: name)
                menu.items = items.map { $0.menuItem(action: action, target: target) }
                let item = NSMenuItem(title: name, action: nil, keyEquivalent: "")
                item.submenu = menu
                return item
                
            case .separator:
                return .separator()
        }
    }
    
    
    /// All scripts including the scripts in the child folders.
    var scripts: [any Script] {
        
        switch self {
            case .script(_, let script):
                [script]
                
            case .folder(_, let items):
                items.flatMap(\.scripts)
                
            case .separator:
                []
        }
    }
}
