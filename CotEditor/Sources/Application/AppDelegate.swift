//
//  AppDelegate.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by nakamuxu on 2004-12-13.
//
//  ---------------------------------------------------------------------------
//
//  © 2004-2007 nakamuxu
//  © 2013-2026 1024jp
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
import SwiftUI
import OSLog
import ControlUI
import Defaults
import FileEncoding
import LineEnding
import StringUtils
import URLUtils

extension Logger {
    
    static let app = Logger(subsystem: "com.coteditor.CotEditor", category: "application")
}


@MainActor @objc protocol EncodingChanging: AnyObject {
    
    func changeEncoding(_ sender: NSMenuItem)
}


@MainActor @objc protocol ThemeChanging: AnyObject {
    
    func changeTheme(_ sender: NSMenuItem)
}


@MainActor @objc protocol SyntaxChanging: AnyObject {
    
    func changeSyntax(_ sender: NSMenuItem)
}


@MainActor @objc protocol TextSizeChanging: AnyObject {
    
    func biggerFont(_ sender: Any?)
    func smallerFont(_ sender: Any?)
    func resetFont(_ sender: Any?)
}


@main
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    
    // MARK: Enums
    
    private enum AppWebURL: String {
        
        case website = "https://coteditor.com"
        case issueTracker = "https://github.com/coteditor/CotEditor/issues"
        
        var url: URL  { URL(string: self.rawValue)! }
    }
    
    
    private enum BundleIdentifier {
        
        static let scriptEditor = "com.apple.ScriptEditor2"
    }
    
    
    // MARK: Public Properties
    
    var needsRelaunch = false
    
    
    // MARK: Private Properties
    
    private var menuUpdateObservers: [Task<Void, Never>] = []
    private var windowRestorationObserver: (any NSObjectProtocol)?
    
    private lazy var settingsWindowController = SettingsWindowController<SettingsPane>()
    private weak var aboutPanel: NSPanel?
    private weak var whatsNewPanel: NSPanel?
    private weak var donationPanel: NSPanel?
    
    @IBOutlet private weak var encodingsMenu: NSMenu?
    @IBOutlet private weak var syntaxesMenu: NSMenu?
    @IBOutlet private weak var lineEndingsMenu: NSMenu?
    @IBOutlet private weak var themesMenu: NSMenu?
    @IBOutlet private weak var normalizationMenu: NSMenu?
    @IBOutlet private weak var snippetMenu: NSMenu?
    @IBOutlet private weak var multipleReplaceMenu: NSMenu?
    @IBOutlet private weak var scriptMenu: NSMenu?
    
    
    // MARK: Lifecycle
    
    override init() {
        
        // register default setting values
        let defaults = DefaultSettings.defaults
            .compactMapValues(\.self)
            .mapKeys(\.rawValue)
        UserDefaults.standard.register(defaults: defaults)
    }
    
    
    // MARK: Application Delegate
    
    func applicationWillFinishLaunching(_ notification: Notification) {
        
        if TextDocument.autosavesInPlace {
            ProcessInfo.processInfo.enableSuddenTermination()
        }
        
        if let lastVersion = UserDefaults.standard[.lastVersion].flatMap(Int.init) {
            // migrate syntax definitions to the format in CotEditor 7.0.0 (2026-04)
            if lastVersion < 809 {
                do {
                    try SyntaxManager.shared.migrateUserSettings()
                } catch {
                    Logger.app.error("Failed syntax definition migration: \(error)")
                }
            }
            
            // reset toolbar customization in CotEditor 7.1.0 (2026-08)
            if lastVersion < 844 {
                for identifier in ["Document", "DirectoryDocument"] {
                    let key = "NSToolbar Configuration " + identifier
                    guard
                        var dictionary = UserDefaults.standard.dictionary(forKey: key),
                        dictionary.removeValue(forKey: "TB Item Identifiers") != nil
                    else { continue }
                    
                    UserDefaults.standard.set(dictionary, forKey: key)
                }
            }
        }
        
        _ = DocumentController.shared
        
        self.windowRestorationObserver = NotificationCenter.default.addObserver(forName: NSApplication.didFinishRestoringWindowsNotification, object: NSApp, queue: nil) { _ in
            MainActor.assumeIsolated {
                guard let documentController = DocumentController.shared as? DocumentController else { return }
                
                // postpone the launch action until the app becomes active in case AppKit doesn't request it
                // -> AppKit requests nothing if the app is not active yet and the saved state has no windows (2026-12, macOS 27).
                documentController.launchActionState = NSAppleEventManager.shared().isOpenEvent ? .pending : .idle
            }
        }
        
        self.prepareMainMenu()
        
        #if SPARKLE
        UpdaterManager.shared.addCheckForUpdatesMenuItem()
        #endif
    }
    
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        
        RemoteEditingController.shared.start()
        KeyBindingManager.shared.applyShortcutsToMainMenu()
        CloudSettingsManager.shared.start()
        
        NSApp.servicesProvider = ServicesProvider()
        NSApp.registerServicesMenuSendTypes([.fileURL], returnTypes: [])
        NSTouchBar.isAutomaticCustomizeTouchBarMenuItemEnabled = true
        
        let lastVersion = UserDefaults.standard[.lastVersion].flatMap(Int.init)
        
        // show What's New panel for the new features since the last launch
        if let lastVersion {
            let releases = FeatureRelease.all.filter { $0.buildNumber > lastVersion }
            if !releases.isEmpty {
                self.showWhatsNew(releases: releases)
            }
        }
        
        // store the latest version
        // -> Migration processes should be completed up to this point.
        let thisVersion = Bundle.main.bundleVersion!
        if lastVersion == nil || Int(thisVersion)! > lastVersion! {
            UserDefaults.standard[.lastVersion] = thisVersion
        }
    }
    
    
    func applicationDidBecomeActive(_ notification: Notification) {
        
        guard
            let documentController = DocumentController.shared as? DocumentController,
            documentController.launchActionState == .pending
        else { return }
        
        documentController.launchActionState = .idle
        
        if documentController.documents.isEmpty {
            documentController.performOnLaunchAction()
        }
    }
    
    
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        
        CloudSettingsManager.shared.savePendingChanges()
        
        guard CloudSettingsManager.shared.hasPendingSave else { return .terminateNow }
        
        Task {
            await CloudSettingsManager.shared.flush()
            sender.reply(toApplicationShouldTerminate: true)
        }
        
        return .terminateLater
    }
    
    
    func applicationWillTerminate(_ notification: Notification) {
        
        RemoteEditingController.shared.removeUnusedWorkingCopies()
        
        if self.needsRelaunch {
            NSApp.relaunch()
        }
    }
    
    
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        
        // be called on the open event when iCloud Drive is disabled (2024-05, macOS 14).
        // -> Otherwise, NSDocumentController.openDocument(_:) is directly called on launch.
        
        (DocumentController.shared as? DocumentController)?.performOnLaunchAction()
        
        return false
    }
    
    
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        
        // only on the *re*-open event (not called on the app launch)
        
        // Because the default reopen behavior varies depending on various conditions,
        // such as NSQuitAlwaysKeepsWindows, the iCloud Drive availability, etc,
        // execute the action directly by self (2024-05, macOS 14).
        if !flag {
            (DocumentController.shared as? DocumentController)?.performOnLaunchAction()
            return false
        } else {
            // -> bring a document in the Dock to the front if any exists.
            return true
        }
    }
    
    
    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        
        let urls = filenames.map { URL(filePath: $0) }
        let isAutomaticTabbing = (DocumentWindow.userTabbingPreference == .inFullScreen) && (urls.count > 1)
        
        Task {
            var reply: NSApplication.DelegateReply = .failure
            var hasNewWindow = false
            
            await withThrowingTaskGroup { group in
                for url in urls {
                    group.addTask {
                        // -> Files to be tabbed are just loaded here and then displayed one by one below.
                        let displays = try !isAutomaticTabbing || url.isDirectory
                        let (_, documentWasAlreadyOpen) = try await NSDocumentController.shared.openDocument(withContentsOf: url, display: displays)
                        return (url, displays, documentWasAlreadyOpen)
                    }
                }
                
                while let result = await group.nextResult() {
                    do {
                        let (url, isDisplayed, documentWasAlreadyOpen) = try result.get()
                        
                        if !isDisplayed {
                            // open the first new window before forcing the rest into tabs
                            _ = try await DocumentWindow.$tabbingPreference.withValue(hasNewWindow ? .always : nil) {
                                try await NSDocumentController.shared.openDocument(withContentsOf: url, display: true)
                            }
                            
                            if !documentWasAlreadyOpen {
                                hasNewWindow = true
                            }
                        }
                        reply = .success
                    } catch CocoaError.userCancelled {
                        if reply == .failure {
                            reply = .cancel
                        }
                    } catch {
                        sender.presentError(error)
                    }
                }
            }
            
            sender.reply(toOpenOrPrint: reply)
        }
    }
    
    
    // MARK: Action Messages
    
    /// Activates self and perform New menu action (from Dock menu).
    @IBAction func newDocumentActivatingApplication(_ sender: Any?) {
        
        NSApp.activate()
        NSDocumentController.shared.newDocument(sender)
    }
    
    
    /// Shows the about panel.
    @IBAction func showAboutPanel(_ sender: Any?) {
        
        let panel = self.aboutPanel ?? NSPanel(view: AboutView(), title: String(localized: "About \(Bundle.main.bundleName)", table: "About", comment: "window title; %@ is app name"))
        self.aboutPanel = panel
        
        panel.makeKeyAndOrderFront(sender)
    }
    
    
    /// Shows the What's New panel.
    @IBAction func showWhatsNew(_ sender: Any?) {
        
        self.showWhatsNew(releases: FeatureRelease.all)
    }
    
    
    /// Shows the Settings window.
    @IBAction func showSettingsWindow(_ sender: Any?) {
        
        self.settingsWindowController.showWindow(sender)
    }
    
    
    /// Shows the Donation window.
    @IBAction func showDonationWindow(_ sender: Any?) {
        
        let panel: NSPanel
        if let donationPanel {
            panel = donationPanel
        } else {
            let viewController = NSHostingController(rootView: DonationView().scenePadding())
            panel = NSPanel(contentViewController: viewController)
            panel.title = String(localized: "Donation", table: "Donation", comment: "window title")
            panel.hidesOnDeactivate = false
            panel.setContentSize(viewController.view.intrinsicContentSize)  // needs for window centering
            panel.center()
        }
        self.donationPanel = panel
        
        panel.makeKeyAndOrderFront(nil)
    }
    
    
    /// Shows the Quick Action command bar.
    @IBAction func showQuickActions(_ sender: Any?) {
        
        if CommandBarWindowController.shared.window?.isVisible == true {
            CommandBarWindowController.shared.close()
        } else {
            CommandBarWindowController.shared.showWindow(sender)
        }
    }
    
    
    /// Shows Snippet pane in the Settings window.
    @IBAction func showSnippetEditor(_ sender: Any?) {
        
        self.settingsWindowController.openPane(.snippets)
    }
    
    
    /// Shows the Encoding List to customize encodings list.
    @IBAction func showEncodingsListEditor(_ sender: Any?) {
        
        self.settingsWindowController.openPane(.format)
        FormatSettingsView.Presentation.shared.requestEncodingList()
    }
    
    
    /// Shows the Color panel with the color code control.
    @IBAction func editColorCode(_ sender: Any?) {
        
        ColorCodePanelController.shared.showWindow()
    }
    
    
    /// Shows console panel.
    @IBAction func showConsolePanel(_ sender: Any?) {
        
        ConsolePanelController.shared.showWindow(sender)
    }
    
    
    /// Opens OSA script dictionary in Script Editor.
    @IBAction func openAppleScriptDictionary(_ sender: Any?) {
        
        guard let scriptEditorURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: BundleIdentifier.scriptEditor) else { return }
        
        let appURL = Bundle.main.bundleURL
        let configuration = NSWorkspace.OpenConfiguration()
        
        NSWorkspace.shared.open([appURL], withApplicationAt: scriptEditorURL, configuration: configuration)
    }
    
    
    /// Opens a specific page in the system Help viewer.
    @IBAction func openHelpAnchor(_ sender: any NSUserInterfaceItemIdentification) {
        
        guard let identifier = sender.identifier else { return assertionFailure() }
        
        NSHelpManager.shared.openHelpAnchor(identifier.rawValue, inBook: Bundle.main.helpBookName)
    }
    
    
    /// Opens the application web site (coteditor.com) in the default web browser.
    @IBAction func openWebSite(_ sender: Any?) {
        
        NSWorkspace.shared.open(AppWebURL.website.url)
    }
    
    
    /// Opens the bug report page in the default web browser.
    @IBAction func reportBug(_ sender: Any?) {
        
        NSWorkspace.shared.open(AppWebURL.issueTracker.url)
    }
    
    
    /// Opens a new bug report window.
    @IBAction func createBugReport(_ sender: Any?) {
        
        let report = IssueReport()
        
        // open as document
        do {
            let document = try (NSDocumentController.shared as! DocumentController).openUntitledDocument(content: report.template, title: report.title)
            document.setSyntax(name: SyntaxName.markdown)
        } catch {
            NSApp.presentError(error)
        }
    }
    
    
    // MARK: Private Methods
    
    /// Prepares the main menu.
    private func prepareMainMenu() {
        
        assert(NSApp.mainMenu != nil)
        assert(self.menuUpdateObservers.isEmpty)
        
        self.syntaxesMenu?.delegate = self
        
        self.updateEncodingMenu(self.encodingsMenu!)
        
        self.lineEndingsMenu?.items = LineEnding.allCases.map { lineEnding in
            let item = NSMenuItem()
            item.title = "\(lineEnding.description) (\(lineEnding.label))"
            item.tag = lineEnding.index
            item.action = #selector(TextDocument.changeLineEnding(_:))
            item.isHidden = !lineEnding.isBasic
            item.keyEquivalentModifierMask = lineEnding.isBasic ? [] : [.option]
            
            return item
        }
        
        self.menuUpdateObservers = [
            Task(priority: .medium) { [menu = self.syntaxesMenu!] in
                for await names in Observations({ SyntaxManager.shared.settingNames }) {
                    let action = #selector((any SyntaxChanging).changeSyntax)
                    let noneItem = NSMenuItem(title: String(localized: "SyntaxName.none", defaultValue: "None"), action: action, keyEquivalent: "")
                    noneItem.representedObject = SyntaxName.none
                    let items = names.map { name in
                        let item = NSMenuItem(title: name, action: action, keyEquivalent: "")
                        item.representedObject = name
                        return item
                    }
                    
                    menu.items = [
                        noneItem,
                        .separator()
                    ] + items
                }
            },
            
            Task(priority: .medium) { [menu = self.themesMenu!] in
                for await names in Observations({ ThemeManager.shared.settingNames }) {
                    menu.items = names
                        .map { NSMenuItem(title: $0, action: #selector((any ThemeChanging).changeTheme), keyEquivalent: "") }
                }
            },
            
            Task(priority: .medium) { [menu = self.multipleReplaceMenu!] in
                for await names in Observations({ ReplacementManager.shared.settingNames }) {
                    menu.items = names.map { name in
                        let item = NSMenuItem()
                        item.title = name
                        item.action = #selector(NSTextView.performTextFinderAction)
                        item.tag = TextFinder.Action.multipleReplace.rawValue
                        item.representedObject = name
                        return item
                    } + [
                        .separator(),
                        menu.items.last!,
                    ]
                }
            },
        ]
        
        SnippetManager.shared.menu = self.snippetMenu!
        ScriptManager.shared.menu = self.scriptMenu!
        
        // name the Script menu by its title for VoiceOver, instead of the description of its image
        if let scriptMenu = self.scriptMenu,
           let menuItem = scriptMenu.supermenu?.items.first(where: { $0.submenu === scriptMenu })
        {
            menuItem.setAccessibilityTitle(menuItem.title)
        }
        
        // build Unicode normalization menu items
        self.normalizationMenu?.items = (UnicodeNormalizationForm.standardForms + [nil] +
                                         UnicodeNormalizationForm.modifiedForms)
        .map { form in
            guard let form else { return .separator() }
            
            let item = NSMenuItem()
            item.title = form.localizedName
            item.action = #selector(EditorTextView.normalizeUnicode(_:))
            item.representedObject = form
            item.tag = form.tag  // for the shortcut customization
            item.toolTip = form.localizedDescription
            return item
        }
    }
    
    
    /// Shows the What's New panel introducing the given releases.
    ///
    /// - Parameters:
    ///   - releases: The releases to introduce, the latest first.
    private func showWhatsNew(releases: [FeatureRelease]) {
        
        let panel = self.whatsNewPanel ?? NSPanel(view: WhatsNewView(releases: releases), title: String(localized: "What’s New in CotEditor", table: "WhatsNew", comment: "window title"))
        self.whatsNewPanel = panel
        
        panel.makeKeyAndOrderFront(nil)
    }
}


extension AppDelegate: NSMenuDelegate {
    
    func menuNeedsUpdate(_ menu: NSMenu) {
        
        switch menu {
            case self.encodingsMenu:
                self.updateEncodingMenu(menu, checksDocument: true)
            case self.syntaxesMenu:
                menu.items.forEach { $0.isHidden = false }
                if NSApp.target(forAction: #selector((any SyntaxChanging).changeSyntax)) == nil {
                    let hiddenSyntaxes = Set(UserDefaults.standard[.hiddenSyntaxes])
                    for item in menu.items {
                        if let name = item.representedObject as? String {
                            item.isHidden = hiddenSyntaxes.contains(name)
                        }
                    }
                }
            default:
                break
        }
    }
    
    
    /// Updates the Text Encoding menu.
    ///
    /// By considering the document, if the document's file encoding isn't already in the list, it is inserted at the top of the list.
    ///
    /// - Parameters:
    ///   - menu: The menu to update.
    ///   - checksDocument: `true` to consider the currently targeted document.
    private func updateEncodingMenu(_ menu: NSMenu, checksDocument: Bool = false) {
        
        let action = #selector((any EncodingChanging).changeEncoding)
        var fileEncodings = EncodingManager.shared.fileEncodings
        
        if checksDocument,
           let document = NSApp.target(forAction: action) as? TextDocument,
           !fileEncodings.contains(document.fileEncoding)
        {
            fileEncodings.insert(contentsOf: [document.fileEncoding, nil], at: 0)
        }
        
        menu.items = fileEncodings.map { fileEncoding in
            switch fileEncoding {
                case .some(let fileEncoding):
                    let item = NSMenuItem()
                    item.title = fileEncoding.localizedName
                    item.action = action
                    item.representedObject = fileEncoding
                    return item
                case .none:
                    return .separator()
            }
        } + [
            .separator(),
            NSMenuItem(title: String(localized: "Customize Encodings List…", table: "MainMenu", comment: "verb; menu item"),
                       systemImage: "square.and.pencil",
                       action: #selector(showEncodingsListEditor), keyEquivalent: ""),
        ]
    }
}


// MARK: - Private Extensions

private extension NSPanel {
    
    /// Instantiates a panel with a SwiftUI view.
    ///
    /// - Parameters:
    ///   - view: The SwiftUI view.
    ///   - title: The window title mainly for the accessibility.
    convenience init(view: some View, title: String) {
        
        let viewController = NSHostingController(rootView: view)
        viewController.safeAreaRegions = []
        
        self.init(contentViewController: viewController)
        
        self.styleMask = [.closable, .titled, .fullSizeContentView]
        self.titleVisibility = .hidden
        self.titlebarAppearsTransparent = true
        self.hidesOnDeactivate = false
        self.setContentSize(viewController.view.intrinsicContentSize)
        self.title = title
        
        self.center()
    }
}


private extension UnicodeNormalizationForm {
    
    /// Unique identifier for menu item.
    var tag: Int {
        
        Self.allCases.firstIndex(of: self)!
    }
}
