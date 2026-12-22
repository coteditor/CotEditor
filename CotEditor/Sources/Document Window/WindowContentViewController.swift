//
//  WindowContentViewController.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2016-06-05.
//
//  ---------------------------------------------------------------------------
//
//  © 2016-2026 1024jp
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
import ControlUI
import Defaults

final class WindowContentViewController: NSSplitViewController, NSToolbarItemValidation {
    
    // MARK: Public Properties
    
    var document: DataDocument?  { didSet { self.updateDocument() } }
    var documentViewController: DocumentViewController?  { self.contentViewController.hostedViewController as? DocumentViewController }
    
    
    // MARK: Private Properties
    
    private let directoryDocument: DirectoryDocument?
    
    private var sidebarStateCache: Bool?
    private let statusBarModel: StatusBar.Model
    
    private var sidebarViewItem: NSSplitViewItem?
    @ViewLoading private var contentViewItem: NSSplitViewItem
    @ViewLoading private var inspectorViewItem: NSSplitViewItem
    
    private var versionBrowserObservers: [any NSObjectProtocol] = []
    
    private var defaultsObserver: DefaultsObservation?
    
    
    // MARK: Split View Controller Methods
    
    init(document: DataDocument?, directoryDocument: DirectoryDocument?) {
        
        assert(document != nil || directoryDocument != nil)
        
        self.document = document
        self.directoryDocument = directoryDocument
        self.statusBarModel = .init(document: document)
        
        super.init(nibName: nil, bundle: nil)
    }
    
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        
        fatalError("init(coder:) has not been implemented")
    }
    
    
    isolated deinit {
        self.versionBrowserObservers.forEach(NotificationCenter.default.removeObserver)
    }
    
    
    override func loadView() {
        
        self.view = HoleContentView<BidiScrollView>()
        self.view.frame.size = NSSize(width: 640, height: 720)
        
        self.splitView.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(self.splitView)
    }
    
    
    override func viewDidLoad() {
        
        super.viewDidLoad()
        
        if let directoryDocument {
            let viewController = SidebarViewController(document: directoryDocument)
            let sidebarViewItem = NSSplitViewItem(sidebarWithViewController: viewController)
            sidebarViewItem.addTopAlignedAccessoryViewController(viewController.makeAccessoryViewController())
            self.addSplitViewItem(sidebarViewItem)
            self.sidebarViewItem = sidebarViewItem
        }
        
        let contentViewController = ContentViewController(document: self.document)
        self.contentViewItem = NSSplitViewItem(viewController: contentViewController)
        self.statusBarModel.splitState = self.documentViewController?.splitState
        let statusBarController = NSSplitViewItemAccessoryViewController()
        statusBarController.view = NSHostingView(rootView: StatusBar(model: self.statusBarModel))
        statusBarController.isHidden = !UserDefaults.standard[.showStatusBar]
        statusBarController.automaticallyAppliesContentInsets = false
        self.contentViewItem.addBottomAlignedAccessoryViewController(statusBarController)
        self.addSplitViewItem(self.contentViewItem)
        
        if self.directoryDocument != nil {
            contentViewController.view.setAccessibilityElement(true)
            contentViewController.view.setAccessibilityRole(.group)
            contentViewController.view.setAccessibilityLabel(self.document?.displayName ?? "")
        }
        
        let inspectorViewController = InspectorViewController(document: self.document)
        self.inspectorViewItem = NSSplitViewItem(inspectorWithViewController: inspectorViewController)
        self.inspectorViewItem.minimumThickness = 200
        self.inspectorViewItem.maximumThickness = NSSplitViewItem.unspecifiedDimension
        self.inspectorViewItem.isCollapsed = true
        self.inspectorViewItem.titlebarSeparatorStyle = .none
        self.addSplitViewItem(self.inspectorViewItem)
        
        // observe user defaults for status bar
        self.defaultsObserver = UserDefaults.standard.observe(.showStatusBar) {
            statusBarController.animator().isHidden = !$0
        }
    }
    
    
    override func viewWillAppear() {
        
        super.viewWillAppear()
        
        // set up only at the first appearance
        if self.splitView.autosaveName == nil {
            // -> Set the `autosaveName` first after the view is placed in the window.
            //    Otherwise, the last state won’t be applied (2025-07, macOS 26).
            // -> Need to set *both* identifier and autosaveName to make autosaving work.
            let autosaveName = (self.directoryDocument == nil) ? "WindowContentSplitView" : "DirectoryWindowContentSplitView"
            self.splitView.identifier = NSUserInterfaceItemIdentifier(autosaveName)
            self.splitView.autosaveName = autosaveName
            
            // keep open sidebar at the beginning
            self.sidebarViewItem?.isCollapsed = false
            
            // move focus to the editor
            // -> The editor doesn’t automatically receive focus
            //    when keyboard navigation is enabled in system settings. (2025-11, macOS 26)
            self.focusEditor()
        }
        
        // forcibly collapse sidebar while version browse
        self.versionBrowserObservers.forEach(NotificationCenter.default.removeObserver)
        self.versionBrowserObservers = if self.sidebarViewItem != nil, let window = self.view.window {
            [
                NotificationCenter.default.addObserver(forName: NSWindow.willEnterVersionBrowserNotification, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard
                            let self,
                            let sidebarViewItem = self.sidebarViewItem
                        else { return }
                        
                        self.sidebarStateCache = sidebarViewItem.isCollapsed
                        sidebarViewItem.isCollapsed = true
                    }
                },
                NotificationCenter.default.addObserver(forName: NSWindow.didExitVersionBrowserNotification, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard
                            let self,
                            let sidebarViewItem = self.sidebarViewItem,
                            let sidebarStateCache = self.sidebarStateCache
                        else { return }
                        
                        sidebarViewItem.isCollapsed = sidebarStateCache
                        self.sidebarStateCache = nil
                    }
                },
            ]
        } else {
            []
        }
    }
    
    
    override func viewDidDisappear() {
        
        super.viewDidDisappear()
        
        self.versionBrowserObservers.forEach(NotificationCenter.default.removeObserver)
        self.versionBrowserObservers.removeAll()
        
        if let sidebarStateCache {
            self.sidebarViewItem?.isCollapsed = sidebarStateCache
            self.sidebarStateCache = nil
        }
    }
    
    
    override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        
        // reel responders from the ideal first responder in the content view
        // for when the actual first responder is on the sidebar/inspector
        if let endResponder = self.documentViewController?.focusedTextView,
           let responder = sequence(first: endResponder, next: \.nextResponder).first(where: { $0.responds(to: action) }) {
            return responder
        } else {
            return super.supplementalTarget(forAction: action, sender: sender)
        }
    }
    
    
    func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
        
        switch item.action {
            case #selector(toggleSidebar):
                // validation of `toggleSidebar` is implemented in `validateToolbarItem`
                return self.canToggleSidebar
            default:
                break
        }
        
        return true
    }
    
    
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        
        switch item.action {
            case #selector(toggleSidebar):
                // The menu item is not validated when the responder has no sidebar (2025-03, macOS 15).
                (item as? NSMenuItem)?.title = self.sidebarViewItem?.isCollapsed == false
                    ? String(localized: "Hide Sidebar", table: "MainMenu", comment: "verb; menu item")
                    : String(localized: "Show Sidebar", table: "MainMenu", comment: "verb; menu item")
                (item as? NSMenuItem)?.toolTip = self.sidebarAvailabilityHint
                return self.canToggleSidebar
                
            case #selector(showFileBrowser):
                (item as? NSMenuItem)?.state = self.isSidebarShown(pane: .fileBrowser) ? .on : .off
                (item as? NSMenuItem)?.toolTip = self.sidebarAvailabilityHint
                return self.canToggleSidebar
                
            case #selector(showFolderFinder):
                (item as? NSMenuItem)?.state = self.isSidebarShown(pane: .find) ? .on : .off
                (item as? NSMenuItem)?.toolTip = self.sidebarAvailabilityHint
                return self.canToggleSidebar
                
            case #selector(toggleInspector):
                (item as? NSMenuItem)?.title = self.inspectorViewItem.isCollapsed == false
                    ? String(localized: "Hide Inspector", table: "MainMenu", comment: "verb; menu item")
                    : String(localized: "Show Inspector", table: "MainMenu", comment: "verb; menu item")
                
            case #selector(showDocumentInspector):
                (item as? NSMenuItem)?.state = self.isInspectorShown(pane: .document) ? .on : .off
                
            case #selector(showOutlineInspector):
                (item as? NSMenuItem)?.state = self.isInspectorShown(pane: .outline) ? .on : .off
                
            case #selector(showWarningsInspector):
                (item as? NSMenuItem)?.state = self.isInspectorShown(pane: .warnings) ? .on : .off
                
            case #selector(toggleStatusBar):
                (item as? NSMenuItem)?.title = UserDefaults.standard[.showStatusBar]
                    ? String(localized: "Hide Status Bar", table: "MainMenu", comment: "verb; menu item")
                    : String(localized: "Show Status Bar", table: "MainMenu", comment: "verb; menu item")
                
            default: break
        }
        
        return super.validateUserInterfaceItem(item)
    }
    
    
    // MARK: Public Methods
    
    /// Opens the desired sidebar pane.
    ///
    /// - Parameter pane: The sidebar pane to open.
    private func showSidebar(pane: SidebarPane) {
        
        guard
            let sidebarViewItem,
            let tabViewController = sidebarViewItem.viewController as? NSTabViewController
        else { return assertionFailure() }
        
        sidebarViewItem.animator().isCollapsed = false
        tabViewController.selectedTabViewItemIndex = pane.rawValue
        
        // move focus
        if let paneView = tabViewController.tabViewItems[tabViewController.selectedTabViewItemIndex].viewController?.view,
           let window = self.view.window
        {
            window.discardMarkedTextIfNeeded()
            window.selectKeyView(following: paneView)
        }
    }
    
    
    /// Opens the desired inspector pane.
    ///
    /// - Parameter pane: The inspector pane to open.
    func showInspector(pane: InspectorPane) {
        
        self.inspectorViewItem.animator().isCollapsed = false
        self.inspectorViewController.selectedTabViewItemIndex = pane.rawValue
    }
    
    
    // MARK: Action Messages
    
    /// Moves the focus to the editor.
    ///
    /// - Note: The selector name should be the same as one in `DocumentViewController`.
    @IBAction func focusNextEditor(_ sender: Any?) {
        
        self.focusEditor()
    }
    
    
    /// Moves the focus to the editor.
    ///
    /// - Note: The selector name should be the same as one in `DocumentViewController`.
    @IBAction func focusPreviousEditor(_ sender: Any?) {
        
        self.focusEditor()
    }
    
    
    /// Moves the focus to the file browser.
    @IBAction func showFileBrowser(_ sender: Any?) {
        
        self.showSidebar(pane: .fileBrowser)
    }
    
    
    /// Moves the focus to the folder finder.
    @IBAction func showFolderFinder(_ sender: Any?) {
        
        self.showSidebar(pane: .find)
    }
    
    
    /// Shows the document inspector pane.
    @IBAction func showDocumentInspector(_ sender: Any?) {
        
        self.showInspector(pane: .document)
    }
    
    
    /// Shows the outline pane.
    @IBAction func showOutlineInspector(_ sender: Any?) {
        
        self.showInspector(pane: .outline)
    }
    
    
    /// Shows the warnings pane.
    @IBAction func showWarningsInspector(_ sender: Any?) {
        
        self.showInspector(pane: .warnings)
    }
    
    
    /// Toggles the visibility of status bar with fancy animation (sync all documents).
    @IBAction func toggleStatusBar(_ sender: Any?) {
        
        UserDefaults.standard[.showStatusBar].toggle()
    }
    
    
    // MARK: Private Methods
    
    /// Whether the sidebar can currently be toggled.
    private var canToggleSidebar: Bool {
        
        self.sidebarViewItem != nil && self.sidebarStateCache == nil
    }
    
    
    /// The localized tooltip to show when sidebar commands are unavailable.
    private var sidebarAvailabilityHint: String? {
        
        (self.sidebarViewItem == nil)
            ? String(localized: "The sidebar is only available when a folder is opened as a document.",
                     table: "MainMenu", comment: "tooltip for the “Show Sidebar” menu item")
            : nil
    }
    
    
    /// The view controller for the content view.
    private var contentViewController: ContentViewController {
        
        self.contentViewItem.viewController as! ContentViewController
    }
    
    
    /// The view controller for the sidebar.
    private var sidebarViewController: SidebarViewController? {
        
        self.sidebarViewItem?.viewController as? SidebarViewController
    }
    
    
    /// The view controller for the inspector.
    private var inspectorViewController: InspectorViewController {
        
        self.inspectorViewItem.viewController as! InspectorViewController
    }
    
    
    /// Returns whether the given pane in the sidebar is currently shown.
    ///
    /// - Parameter pane: The sidebar pane to check.
    /// - Returns: `true` when the pane is currently visible.
    private func isSidebarShown(pane: SidebarPane) -> Bool {
        
        self.sidebarViewItem?.isCollapsed != true && (self.sidebarViewController?.selectedPane == pane)
    }
    
    
    /// Returns whether the given pane in the inspector is currently shown.
    ///
    /// - Parameter pane: The inspector pane to check.
    /// - Returns: `true` when the pane is currently visible.
    private func isInspectorShown(pane: InspectorPane) -> Bool {
        
        !self.inspectorViewItem.isCollapsed && (self.inspectorViewController.selectedPane == pane)
    }
    
    
    /// Moves the focus to the editor.
    private func focusEditor() {
        
        guard
            let window = self.viewIfLoaded?.window,
            let textView = self.documentViewController?.focusedTextView
        else { return }
        
        window.makeFirstResponderDiscardingMarkedText(textView)
    }
    
    
    /// Updates the document in children.
    private func updateDocument() {
        
        self.contentViewController.document = self.document
        self.inspectorViewController.document = self.document
        self.statusBarModel.document = self.document
        self.statusBarModel.splitState = self.documentViewController?.splitState
        
        if self.directoryDocument != nil {
            self.contentViewController.view.setAccessibilityLabel(self.document?.displayName ?? "")
        }
    }
}
