//
//  FileBrowserViewController.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2024-05-01.
//
//  ---------------------------------------------------------------------------
//
//  © 2024-2026 1024jp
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
import QuickLookUI
import AudioToolbox
import Defaults
import DocumentFile
import ControlUI
import GitClient
import URLUtils

final class FileBrowserViewController: NSViewController, NSMenuItemValidation {
    
    let document: DirectoryDocument
    
    @ViewLoading private(set) var outlineView: NSOutlineView
    @ViewLoading private var bottomSeparator: NSView
    @ViewLoading private var messageField: NSTextField
    @ViewLoading private var filterField: FilterSearchField
    @ViewLoading private var filterProgressIndicator: NSProgressIndicator
    @ViewLoading private var gitFilterButton: NSButton
    @ViewLoading private var gitFilterButtonWidthConstraint: NSLayoutConstraint
    
    private var showsHiddenFiles: Bool
    private var expandedItems: [Any]?
    
    private var expandingNodes: [FileNode: [FileNode]] = [:]
    private var draggedNodes: [FileNode] = []
    
    private var contextMenuSession = 0
    private var isContextMenuShown = false
    private var needsFilterExpansion = false
    
    private var filterTask: Task<Void, any Error>?
    private var gitStatusObserver: Task<Void, Never>?
    private var defaultObservers: Set<DefaultsObservation> = []
    private var scrollObservers: [any NSObjectProtocol] = []
    
    
    // MARK: Lifecycle
    
    init(document: DirectoryDocument) {
        
        self.document = document
        self.showsHiddenFiles = UserDefaults.standard[.fileBrowserShowsHiddenFiles]
        
        super.init(nibName: nil, bundle: nil)
        
        document.fileBrowserViewController = self
    }
    
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        
        fatalError("init(coder:) has not been implemented")
    }
    
    
    override func loadView() {
        
        let outlineView = NSOutlineView()
        outlineView.headerView = nil
        outlineView.addTableColumn(NSTableColumn())
        outlineView.setAccessibilityLabel(String(localized: "Files", table: "Document", comment: "accessibility label"))
        outlineView.target = self
        outlineView.doubleAction = #selector(outlineViewDoubleClicked)
        
        let scrollView = NSScrollView()
        scrollView.documentView = outlineView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        
        // workaround the issue where the tableCellViews don't follow the outlineView's width
        // when the scroller knob is shown (2025-09, macOS 26, FB20309978)
        outlineView.tableColumns.first?.width = scrollView.contentView.frame.width
        
        let message = String(localized: "No Filter Results", table: "Document", comment: "filtering result message")
        let messageField = NSTextField(labelWithString: message)
        messageField.textColor = .secondaryLabelColor
        messageField.isHidden = true
        messageField.translatesAutoresizingMaskIntoConstraints = false
        
        outlineView.addSubview(messageField)
        NSLayoutConstraint.activate([
            messageField.centerXAnchor.constraint(equalTo: outlineView.centerXAnchor),
            messageField.centerYAnchor.constraint(equalTo: outlineView.centerYAnchor),
        ])
        
        let bottomSeparator = NSBox()
        bottomSeparator.boxType = .separator
        
        // use custom MenuButton to apply Liquid Glass style (2026-07, macOS 27)
        let addMenu = NSMenu()
        addMenu.items = [
            NSMenuItem(title: String(localized: "New File", table: "Document", comment: "noun; menu item"),
                       systemImage: "document.badge.plus",
                       action: #selector(addFile), keyEquivalent: ""),
            NSMenuItem(title: String(localized: "New Folder", table: "Document", comment: "noun; menu item"),
                       systemImage: "folder.badge.plus",
                       action: #selector(addFolder), keyEquivalent: ""),
        ]
        addMenu.items.forEach { $0.target = self }
        let addButton = MenuButton()
        addButton.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
        addButton.bezelStyle = .glass
        addButton.borderShape = .circle
        if #unavailable(macOS 27) {
            addButton.isBordered = false
        }
        addButton.menu = addMenu
        addButton.setAccessibilityLabel(String(localized: "Action.add.label", defaultValue: "Add"))
        
        let filterField = FilterSearchField()
        filterField.focusRingType = .none
        filterField.target = self
        filterField.action = #selector(filterTextDidChange)
        filterField.recentsAutosaveName = "FileBrowserSearch"
        filterField.setAccessibilityLabel(String(localized: "File browser filter", table: "Document", comment: "accessibility label"))
        
        let filterProgressIndicator = NSProgressIndicator()
        filterProgressIndicator.style = .spinning
        filterProgressIndicator.isDisplayedWhenStopped = false
        filterProgressIndicator.controlSize = .small
        filterProgressIndicator.setAccessibilityLabel(String(localized: "Searching in folder…", table: "Document"))
        filterProgressIndicator.translatesAutoresizingMaskIntoConstraints = false
        
        let gitFilterLabel = String(localized: "Show only files with Git changes", table: "Document", comment: "tooltip")
        let gitFilterButton = NSButton()
        gitFilterButton.setButtonType(.toggle)
        gitFilterButton.image = NSImage(systemSymbolName: "plusminus.circle", accessibilityDescription: nil)
        gitFilterButton.alternateImage = NSImage(systemSymbolName: "plusminus.circle.fill", accessibilityDescription: nil)?
            .tinted(with: .controlAccentColor)
        gitFilterButton.isBordered = false
        gitFilterButton.contentTintColor = .secondaryLabelColor
        gitFilterButton.target = self
        gitFilterButton.action = #selector(gitFilterDidChange)
        gitFilterButton.toolTip = gitFilterLabel
        gitFilterButton.setAccessibilityLabel(gitFilterLabel)
        gitFilterButton.isHidden = true
        gitFilterButton.translatesAutoresizingMaskIntoConstraints = false
        let gitFilterButtonWidthConstraint = gitFilterButton.widthAnchor.constraint(equalToConstant: 0)
        
        let footerView = NSStackView(views: [addButton, filterField])
        footerView.setHuggingPriority(.required, for: .vertical)
        footerView.edgeInsets = NSEdgeInsets(top: 6, left: 7, bottom: 6, right: 7)
        footerView.alignment = .centerY
        
        filterField.addSubview(filterProgressIndicator)
        footerView.addSubview(gitFilterButton)
        NSLayoutConstraint.activate([
            filterProgressIndicator.centerYAnchor.constraint(equalTo: filterField.centerYAnchor),
            filterProgressIndicator.trailingAnchor.constraint(equalTo: gitFilterButton.leadingAnchor, constant: -20),
            filterProgressIndicator.heightAnchor.constraint(equalTo: filterField.heightAnchor, multiplier: 0.6),
            gitFilterButton.centerYAnchor.constraint(equalTo: filterField.centerYAnchor),
            gitFilterButton.trailingAnchor.constraint(equalTo: filterField.trailingAnchor, constant: -4),
            gitFilterButtonWidthConstraint,
        ])
        
        let footerContainer = NSGlassEffectContainerView()
        footerContainer.contentView = footerView
        
        let stackView = NSStackView(views: [scrollView, bottomSeparator, footerContainer])
        stackView.orientation = .vertical
        stackView.spacing = 0
        footerContainer.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
        
        self.view = stackView
        self.outlineView = outlineView
        self.bottomSeparator = bottomSeparator
        self.messageField = messageField
        self.filterField = filterField
        self.filterProgressIndicator = filterProgressIndicator
        self.gitFilterButton = gitFilterButton
        self.gitFilterButtonWidthConstraint = gitFilterButtonWidthConstraint
    }
    
    
    override func viewDidLoad() {
        
        super.viewDidLoad()
        
        self.outlineView.allowsMultipleSelection = true
        self.outlineView.dataSource = self
        self.outlineView.delegate = self
        self.outlineView.autosaveName = "FileBrowserOutlineView"
        self.outlineView.autosaveExpandedItems = true
        
        self.outlineView.registerForDraggedTypes([.fileURL])
        self.outlineView.setDraggingSourceOperationMask([.copy, .move, .delete], forLocal: false)
        
        let contextMenu = NSMenu()
        contextMenu.delegate = self
        contextMenu.items = [
            NSMenuItem(title: String(localized: "Show in Finder", table: "Document", comment: "verb; menu item"),
                       systemImage: "finder",
                       action: #selector(showInFinder), keyEquivalent: ""),
            .separator(),
            
            NSMenuItem(title: String(localized: "Open in New Window", table: "Document", comment: "verb; menu item"),
                       systemImage: "macwindow.badge.plus",
                       action: #selector(openInNewWindow), keyEquivalent: ""),
            NSMenuItem(title: String(localized: "Open with External Editor", table: "Document", comment: "verb; menu item"),
                       systemImage: "arrow.up.forward.square",
                       action: #selector(openWithExternalEditor), keyEquivalent: ""),
            .separator(),
            
            NSMenuItem(title: String(localized: "Move to Trash", table: "Document", comment: "verb; menu item"),
                       systemImage: "trash",
                       action: #selector(moveToTrash), keyEquivalent: ""),
            NSMenuItem(title: String(localized: "Action.duplicate.label", defaultValue: "Duplicate"),
                       systemImage: "plus.square.on.square",
                       action: #selector(duplicate), keyEquivalent: ""),
            .separator(),
            
            NSMenuItem(title: String(localized: "New File", table: "Document", comment: "noun; menu item"),
                       systemImage: "document.badge.plus",
                       action: #selector(addFile), keyEquivalent: ""),
            NSMenuItem(title: String(localized: "New Folder", table: "Document", comment: "noun; menu item"),
                       systemImage: "folder.badge.plus",
                       action: #selector(addFolder), keyEquivalent: ""),
            .separator(),
            
            NSMenuItem(title: String(localized: "Action.share.ellipsis.label", defaultValue: "Share…"),
                       systemImage: "square.and.arrow.up",
                       action: #selector(share), keyEquivalent: ""),
            .separator(),
            
            NSMenuItem(title: String(localized: "Show Hidden Files", table: "Document", comment: "verb; menu item"),
                       systemImage: "eye",
                       action: #selector(toggleHiddenFileVisibility), keyEquivalent: ""),
        ]
        for item in contextMenu.items where !item.isSeparatorItem {
            item.target = self
        }
        self.outlineView.menu = contextMenu
        
        // set accessibility
        self.view.setAccessibilityElement(true)
        self.view.setAccessibilityRole(.group)
        self.view.setAccessibilityLabel(SidebarPane.fileBrowser.label)
    }
    
    
    override func viewWillAppear() {
        
        super.viewWillAppear()
        
        // apply the changes also while the view was hidden
        self.defaultObservers = [
            UserDefaults.standard.observe(.fileBrowserShowsHiddenFiles, initial: true) { [unowned self] showsHiddenFiles in
                self.showsHiddenFiles = showsHiddenFiles
                if self.isFiltering {
                    self.invalidateFilter()
                } else {
                    // -> Keep the pending task that ends filtering after the filter field was cleared.
                    self.outlineView.reloadData()
                }
            },
        ]
        self.invalidateSeparatorVisibility()
        
        self.gitStatusObserver?.cancel()
        self.gitStatusObserver = Task { [weak self, scanner = self.document.gitStatusScanner] in
            for await _ in Observations({ scanner.workingTreeStatus }) {
                self?.invalidateGitStatus()
            }
        }
        
        let scrollView = self.outlineView.enclosingScrollView!
        self.scrollObservers.forEach(NotificationCenter.default.removeObserver)
        self.scrollObservers = [
            NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scrollView.contentView, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.invalidateSeparatorVisibility()
                }
            },
            NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: scrollView.documentView, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.invalidateSeparatorVisibility()
                }
            },
        ]
    }
    
    
    override func viewDidDisappear() {
        
        super.viewDidDisappear()
        
        self.defaultObservers.removeAll()
        self.gitStatusObserver?.cancel()
        
        self.scrollObservers.forEach(NotificationCenter.default.removeObserver)
        self.scrollObservers.removeAll()
    }
    
    
    // MARK: Responder Methods
    
    override func keyDown(with event: NSEvent) {
        
        let hasNoModifier = event.modifierFlags.isDisjoint(with: [.shift, .control, .option, .command])
        
        if hasNoModifier, event.charactersIgnoringModifiers == " " {
            // open the Quick Look panel by pressing the Space key
            self.quickLook(with: event)
            
        } else if hasNoModifier, event.specialKey == .delete, self.targetNodes(for: nil).contains(where: \.isMovable) {
            // delete selected items by pressing the Delete key
            self.delete(self)
            
        } else {
            super.keyDown(with: event)
        }
    }
    
    
    override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?) -> Any? {
        
        guard sendType == .fileURL, returnType == nil else {
            return super.validRequestor(forSendType: sendType, returnType: returnType)
        }
        
        let fileURLs = self.targetRows(isContextMenu: self.isContextMenuShown)
            .compactMap { self.outlineView.item(atRow: $0) as? FileNode }
            .map(\.file.fileURL)
        
        guard !fileURLs.isEmpty else {
            return super.validRequestor(forSendType: sendType, returnType: returnType)
        }
        
        return FileBrowserServicesRequestor(fileURLs: fileURLs)
    }
    
    
    // MARK: Public Methods
    
    /// Selects the current document in the outline view.
    func selectCurrentDocument() {
        
        guard
            let fileURL = self.document.currentDocument?.fileURL,
            let node = self.document.fileNode?.node(at: fileURL)
        else { return }
        
        self.select(node: node)
    }
    
    
    /// Reveals the given file in the outline view.
    ///
    /// - Parameter fileURL: The file URL to reveal.
    /// - Returns: `true` if the file was found and selected.
    @discardableResult func revealFile(at fileURL: URL) -> Bool {
        
        guard let node = self.document.fileNode?.node(at: fileURL) else { return false }
        
        if self.isFiltering {
            self.clearFilter()
        }
        
        guard let row = self.select(node: node) else { return false }
        
        self.outlineView.scrollRowToVisible(row)
        
        return true
    }
    
    
    /// Invoked when the file node did updated externally.
    ///
    /// - Parameter node: The file node whose children were changed.
    func didUpdateNode(at node: FileNode) {
        
        // -> reload later in viewWillAppear
        guard self.viewIfLoaded?.isHiddenOrHasHiddenAncestor == false else { return }
        
        self.outlineView.reloadItem(self.outlineParentItem(for: node), reloadChildren: true)
        
        // apply the filter also to the updated nodes
        if self.isFiltering {
            self.invalidateFilter(after: .seconds(0.5))  // wait for successive changes
        }
    }
    
    
    // MARK: Actions
    
    override func responds(to aSelector: Selector!) -> Bool {
        
        switch aSelector {
            case #selector(copy(_:)):
                MainActor.assumeIsolated {
                    !self.outlineView.selectedRowIndexes.isEmpty
                }
            default:
                super.responds(to: aSelector)
        }
    }
    
    
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        
        switch menuItem.action {
            case #selector(copy(_:)):
                return !self.targetRows(for: menuItem).isEmpty
                
            case #selector(delete):
                return self.targetNodes(for: menuItem).contains(where: \.isMovable)
                
            case #selector(showInFinder):
                menuItem.isHidden = self.targetRows(for: menuItem).isEmpty
                
            case #selector(openWithExternalEditor):
                menuItem.isHidden = !self.targetNodes(for: menuItem).contains { !$0.file.isFolder }
                
            case #selector(openInNewWindow):
                menuItem.isHidden = self.targetRows(for: menuItem).isEmpty
                
            case #selector(addFile):
                return self.targetFolderNode(for: menuItem)?.file.isWritable == true
                
            case #selector(addFolder):
                return self.targetFolderNode(for: menuItem)?.file.isWritable == true
                
            case #selector(duplicate):
                let targetNodes = self.targetNodes(for: menuItem)
                menuItem.isHidden = if targetNodes.count == 1 {
                    self.isFiltering ? targetNodes[0].file.isDirectory : false
                } else {
                    true
                }
                return targetNodes.first?.parent?.file.isWritable == true
                
            case #selector(moveToTrash):
                let targetNodes = self.targetNodes(for: menuItem)
                menuItem.isHidden = targetNodes.isEmpty
                return targetNodes.contains(where: \.isMovable)
                
            case #selector(share):
                menuItem.isHidden = self.targetRows(for: menuItem).isEmpty
                
            case #selector(toggleHiddenFileVisibility):
                menuItem.state = self.showsHiddenFiles ? .on : .off
                
            case nil:
                return false
                
            default:
                break
        }
        
        return true
    }
    
    
    /// Copies the target file URLs to the pasteboard.
    @IBAction func copy(_ sender: Any?) {
        
        let fileURLs = self.targetNodes(for: sender).map(\.file.fileURL)
        
        guard !fileURLs.isEmpty else { return }
        
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(fileURLs as [NSURL])
    }
    
    
    /// Prompts for confirmation and deletes the target items.
    @IBAction func delete(_ sender: Any?) {
        
        let nodes = self.topLevelNodes(in: self.targetNodes(for: sender))
        let filenames = nodes.map(\.file.fileURL.lastPathComponent)
        
        guard !filenames.isEmpty else { return }
        
        let alert = NSAlert()
        alert.messageText = (filenames.count == 1)
            ? String(localized: "MoveToTrashConfirmation.title",
                     defaultValue: "Do you want to move “\(filenames[0])” to the Trash?",
                     table: "Document")
            : String(localized: "MoveToTrashConfirmation.title.many",
                     defaultValue: "Do you want to move \(filenames.count) selected items to the Trash?",
                     table: "Document")
        alert.informativeText = String(localized: "MoveToTrashConfirmation.message",
                                       defaultValue: "This operation cannot be undone.",
                                       table: "Document",
                                       comment: "refer to Apple’s translation")
        alert.addButton(withTitle: String(localized: "Move to Trash", table: "Document", comment: "verb; button"))
        alert.addButton(withTitle: String(localized: .cancel))
        alert.buttons.first?.keyEquivalent = ""
        
        guard let window = self.document.windowForSheet else { return }
        
        Task {
            let returnCode = await alert.beginSheetModal(for: window)
            if returnCode == .alertFirstButtonReturn {  // == Move to Trash
                self.trashNodes(nodes)
            }
        }
    }
    
    
    /// Reveals the target items in the Finder.
    @IBAction func showInFinder(_ sender: Any?) {
        
        let fileURLs = self.targetNodes(for: sender).map(\.file.fileURL)
        
        guard !fileURLs.isEmpty else { return }
        
        NSWorkspace.shared.activateFileViewerSelecting(fileURLs)
    }
    
    
    /// Opens the target items with an external editor app.
    @IBAction func openWithExternalEditor(_ sender: Any?) {
        
        let nodes = self.targetNodes(for: sender)
        
        guard !nodes.isEmpty else { return }
        
        NSWorkspace.shared.openWithOtherApplication(nodes.map(\.file.fileURL))
    }
    
    
    /// Opens the selected items in new CotEditor windows.
    @IBAction func openInNewWindow(_ sender: Any?) {
        
        let nodes = self.targetNodes(for: sender)
        
        for node in nodes {
            self.document.openInWindow(at: node)
        }
    }
    
    
    /// Creates a new file under the target folder.
    @IBAction func addFile(_ sender: NSMenuItem) {
        
        guard let folderNode = self.targetFolderNode(for: sender) else { return }
        
        if self.isFiltering {
            self.clearFilter()
        }
        
        let node: FileNode
        do {
            node = try self.document.addFile(at: folderNode)
        } catch {
            return self.presentErrorAsSheet(error)
        }
        
        // update UI
        if let index = self.index(of: node, in: folderNode) {
            let parent = self.outlineParentItem(for: folderNode)
            self.outlineView.insertItems(at: [index], inParent: parent, withAnimation: .slideDown)
        }
        self.select(node: node, edit: true)
    }
    
    
    /// Creates a new folder under the target folder.
    @IBAction func addFolder(_ sender: NSMenuItem) {
        
        guard let folderNode = self.targetFolderNode(for: sender) else { return }
        
        if self.isFiltering {
            self.clearFilter()
        }
        
        let node: FileNode
        do {
            node = try self.document.addFolder(at: folderNode)
        } catch {
            return self.presentErrorAsSheet(error)
        }
        
        // update UI
        if let index = self.index(of: node, in: folderNode) {
            let parent = self.outlineParentItem(for: folderNode)
            self.outlineView.insertItems(at: [index], inParent: parent, withAnimation: .slideDown)
        }
        self.select(node: node, edit: true)
    }
    
    
    /// Duplicates the target item.
    @IBAction func duplicate(_ sender: Any?) {
        
        let nodes = self.targetNodes(for: sender)
        
        // accept only single item
        guard nodes.count == 1, let node = nodes.first else { return }
        
        let newNode: FileNode
        do {
            newNode = try self.document.duplicateItem(at: node)
        } catch {
            return self.presentErrorAsSheet(error)
        }
        
        // update filter
        if self.isFiltering {
            assert(!newNode.file.isFolder, "accept only a file for duplication while filtering")
            newNode.updateFilter(with: self.filterQuery, hasMatchedDescendant: false)
        }
        
        // update UI
        if let index = self.index(of: newNode, in: newNode.parent) {
            let parent = self.outlineParentItem(for: newNode.parent)
            self.outlineView.insertItems(at: [index], inParent: parent, withAnimation: .slideDown)
        }
        self.select(node: newNode)
    }
    
    
    /// Moves the target items to the Trash.
    @IBAction func moveToTrash(_ sender: Any?) {
        
        let nodes = self.targetNodes(for: sender)
        
        self.trashNodes(nodes)
    }
    
    
    /// Presents the system share sheet for the target items.
    @IBAction func share(_ menuItem: NSMenuItem) {
        
        let fileURLs = self.targetNodes(for: menuItem).map(\.file.fileURL)
        
        guard
            !fileURLs.isEmpty,
            let view = self.outlineView.rowView(atRow: self.outlineView.clickedRow, makeIfNecessary: false)
        else { return }
        
        let picker = NSSharingServicePicker(items: fileURLs)
        picker.show(relativeTo: .zero, of: view, preferredEdge: .minX)
    }
    
    
    /// Toggles the visibility of hidden files in the file browser.
    @IBAction func toggleHiddenFileVisibility(_ sender: Any?) {
        
        UserDefaults.standard[.fileBrowserShowsHiddenFiles].toggle()
    }
    
    
    @objc private func outlineViewDoubleClicked(_ outlineView: NSOutlineView) {
        
        guard let item = outlineView.item(atRow: outlineView.clickedRow) else { return }
        
        if outlineView.isItemExpanded(item) {
            outlineView.animator().collapseItem(item)
        } else {
            outlineView.animator().expandItem(item)
        }
    }
    
    
    @objc private func filterTextDidChange(_ sender: NSSearchField) {
        
        self.needsFilterExpansion = true
        
        // -> Only typing needs to wait for further input.
        let event = NSApp.currentEvent
        let isReturn = (event?.type == .keyDown) && (event?.specialKey == .carriageReturn || event?.specialKey == .enter)
        
        self.invalidateFilter(after: (isReturn || self.filterQuery.isEmpty) ? .zero : .seconds(0.3))
    }
    
    
    @objc private func gitFilterDidChange(_ sender: NSButton) {
        
        self.needsFilterExpansion = true
        self.invalidateFilter()
    }
    
    
    // MARK: Private Methods
    
    /// The text in the filter field.
    private var filterQuery: String {
        
        self.filterField.stringValue
    }
    
    
    /// Whether the file browser shows only the items with changes in the Git repository.
    private var filtersGitChanges: Bool {
        
        self.gitFilterButton.state == .on
    }
    
    
    /// Whether the file browser is currently in the filtering mode.
    private var isFiltering: Bool {
        
        !self.filterQuery.isEmpty || self.filtersGitChanges
    }
    
    
    /// Immediately clears the filter conditions and cancels current filtering.
    private func clearFilter() {
        
        self.filterField.stringValue = ""
        self.gitFilterButton.state = .off
        self.filterTask?.cancel()
        self.endFilter()
    }
    
    
    /// Applies the current filter conditions to the outline view.
    ///
    /// - Parameters:
    ///   - delay: The time to wait for further changes before filtering.
    private func invalidateFilter(after delay: Duration = .zero) {
        
        self.filterTask?.cancel()
        
        guard self.isFiltering else {
            self.endFilter()
            return
        }
        
        self.filterTask = Task { [weak self] in
            try await Task.sleep(for: delay)
            
            guard let self else { return }
            
            if self.isFiltering {
                try await self.updateFilter()
            } else {
                self.endFilter()
            }
        }
    }
    
    
    /// Filters nodes in the outline view.
    ///
    /// - Throws: `CancellationError`.
    private func updateFilter() async throws(CancellationError) {
        
        assert(self.isFiltering)
        
        let filterQuery = self.filterQuery
        let filtersGitChanges = self.filtersGitChanges
        let showsHiddenFiles = self.showsHiddenFiles
        
        guard let rootNode = self.document.fileNode else { return assertionFailure() }
        
        let selectedItem = self.outlineView.item(atRow: self.outlineView.selectedRow)
        
        self.filterProgressIndicator.startAnimation(nil)
        defer { self.filterProgressIndicator.stopAnimation(nil) }
        
        // store item expansion states
        if self.expandedItems == nil {
            self.outlineView.autosaveExpandedItems = false
            self.expandedItems = (0..<self.outlineView.numberOfRows)
                .compactMap(self.outlineView.item(atRow:))
                .filter(self.outlineView.isItemExpanded)
        }
        
        // filter
        let matchedNodes: [FileNode]
        do throws(CancellationError) {
            matchedNodes = try await rootNode.filter(with: filterQuery, includesHiddenFiles: showsHiddenFiles, isIncluded: { !filtersGitChanges || self.gitMark(for: $0) != nil })
                .filter { $0 != rootNode }
            guard !Task.isCancelled else { throw CancellationError() }
        } catch {
            if !self.isFiltering {
                rootNode.removeFilterStates()
            }
            throw error
        }
        
        guard
            self.filterQuery == filterQuery,
            self.filtersGitChanges == filtersGitChanges,
            self.showsHiddenFiles == showsHiddenFiles
        else { return }
        
        // update UI
        self.outlineView.reloadData()
        self.messageField.isHidden = !matchedNodes.isEmpty
        
        // announce only for the filter change by the user
        if matchedNodes.isEmpty, self.needsFilterExpansion {
            AccessibilityNotification.Announcement(self.messageField.stringValue).post()
        }
        
        // select item again
        let row = self.outlineView.row(forItem: selectedItem)
        if row >= 0 {
            self.outlineView.selectRowIndexes([row], byExtendingSelection: false)
        }
        
        if self.needsFilterExpansion {
            var seenNodeKeys: Set<FileNode.IdentityKey> = []
            let nodesToExpand = matchedNodes.flatMap(\.parents)
                .filter { seenNodeKeys.insert($0.identityKey).inserted }
                .sorted(using: KeyPathComparator(\.parents.count))
                .prefix(1_000)  // limit the number of items to avoid getting stuck
            
            self.outlineView.beginUpdates()
            for node in nodesToExpand {
                self.outlineView.expandItem(node)
            }
            self.outlineView.endUpdates()
            self.needsFilterExpansion = false
        }
    }
    
    
    /// Ends filtering in the outline view.
    private func endFilter() {
        
        assert(!self.isFiltering)
        
        self.needsFilterExpansion = false
        
        guard let rootNode = self.document.fileNode else { return assertionFailure() }
        
        let selectedItem = self.outlineView.item(atRow: self.outlineView.selectedRow)
        let selectedItems = self.outlineView.selectedRowIndexes
            .compactMap(self.outlineView.item(atRow:))
        
        // -> Collapse first not to reload the whole contents of the folders expanded for filtering.
        if self.expandedItems != nil {
            self.outlineView.collapseItem(nil, collapseChildren: true)
        }
        
        rootNode.removeFilterStates()
        
        // update UI
        self.outlineView.reloadData()
        self.messageField.isHidden = true
        
        // restore item expansion states
        if let expandedItems {
            self.outlineView.beginUpdates()
            for item in expandedItems + selectedItems {
                self.outlineView.expandItem(item)
            }
            self.outlineView.endUpdates()
            self.expandingNodes.removeAll()
            
            self.expandedItems = nil
            self.outlineView.autosaveExpandedItems = true
        }
        
        // select item again, or the current document if the filter hid the selection
        if let fileURL = (selectedItem as? FileNode)?.file.fileURL ?? self.document.currentDocument?.fileURL {
            self.revealFile(at: fileURL)
        }
    }
    
    
    /// Returns the target outline rows for the menu action.
    ///
    /// - Parameter sender: The sender of the action.
    /// - Returns: The outline row indexes.
    private func targetRows(for sender: Any?) -> IndexSet {
        
        self.targetRows(isContextMenu: ((sender as? NSMenuItem)?.menu == self.outlineView.menu))
    }
    
    
    /// Returns the target outline rows.
    ///
    /// - Parameter isContextMenu: Whether the action is performed from the contextual menu.
    /// - Returns: The outline row indexes.
    private func targetRows(isContextMenu: Bool) -> IndexSet {
        
        let clickedRow = self.outlineView.clickedRow
        let selectedRows = self.outlineView.selectedRowIndexes
        
        return if isContextMenu {
            if clickedRow >= 0 {
                selectedRows.contains(clickedRow) ? selectedRows : [clickedRow]
            } else {
                []
            }
        } else {
            selectedRows
        }
    }
    
    
    /// Returns the target file nodes to perform the for the menu action.
    ///
    /// - Parameter sender: The sender of the action.
    /// - Returns: File nodes.
    private func targetNodes(for sender: Any?) -> [FileNode] {
        
        self.targetRows(for: sender)
            .compactMap { self.outlineView.item(atRow: $0) as? FileNode }
    }
    
    
    /// Returns the folder node to perform the menu item action.
    ///
    /// - Parameter sender: The sender of the action.
    /// - Returns: A file node, or `nil` if the target is multiple nodes.
    private func targetFolderNode(for sender: NSMenuItem) -> FileNode? {
        
        let targetNodes = self.targetNodes(for: sender)
        
        if targetNodes.isEmpty {
            return self.document.fileNode
        }
        
        guard
            targetNodes.count == 1,
            let targetNode = targetNodes.first
        else { return nil }
        
        return targetNode.file.isDirectory ? targetNode : targetNode.parent
    }
    
    
    /// Selects the specified item in the outline view.
    ///
    /// - Parameters:
    ///   - node: The node item to select.
    ///   - edit: If `true`, the text field will be in the editing mode.
    /// - Returns: The selected row, or `nil` if the item was not selectable.
    @discardableResult private func select(node: FileNode, edit: Bool = false) -> Int? {
        
        let node = self.document.fileNode?.node(at: node.file.fileURL) ?? node
        
        self.outlineView.reloadItem(node)
        
        node.parents.reversed().forEach { self.outlineView.expandItem($0) }
        
        let row = self.outlineView.row(forItem: node)
        
        guard row >= 0 else { return nil }  // row can be -1 when the node is filtered
        
        self.outlineView.selectRowIndexes([row], byExtendingSelection: false)
        
        if edit {
            self.outlineView.editColumn(0, row: row, with: nil, select: false)
        }
        
        return row
    }
    
    
    /// Moves the given nodes to the Trash.
    ///
    /// - Parameter nodes: The file nodes to move to the Trash.
    private func trashNodes(_ nodes: [FileNode]) {
        
        let nodes = self.topLevelNodes(in: nodes)
        
        guard !nodes.isEmpty else { return }
        
        self.outlineView.beginUpdates()
        for node in nodes {
            do {
                try self.document.trashItem(node)
            } catch {
                self.presentErrorAsSheet(error)
                continue
            }
            
            let parent = self.outlineView.parent(forItem: node)
            let index = self.outlineView.childIndex(forItem: node)
            
            guard index >= 0 else { continue }
            
            self.outlineView.removeItems(at: [index], inParent: parent, withAnimation: .slideUp)
        }
        self.outlineView.endUpdates()
        AudioServicesPlaySystemSound(.moveToTrash)
    }
    
    
    /// Returns nodes excluding descendants of another node in the collection.
    ///
    /// - Parameter nodes: The nodes to filter.
    /// - Returns: The nodes that do not have an ancestor in the given collection.
    private func topLevelNodes(in nodes: [FileNode]) -> [FileNode] {
        
        let nodesSet = Set(nodes)
        
        return nodes.filter { node in
            !node.parents.contains { nodesSet.contains($0) }
        }
    }
    
    
    /// Updates the visibility of the separators by considering the outline scroll state.
    private func invalidateSeparatorVisibility() {
        
        guard let clipView = self.outlineView.enclosingScrollView?.contentView else { return assertionFailure() }
        
        let showsSeparator = (clipView.documentVisibleRect.maxY < clipView.documentRect.maxY)
        
        self.bottomSeparator.animator().alphaValue = showsSeparator ? 1 : 0
    }
    
    
    /// Reflects the current status of the Git repository to the outline view and the filter.
    private func invalidateGitStatus() {
        
        self.updateGitMarks()
        
        // -> The filter by the changes makes sense only for a folder in a Git repository.
        let isAvailable = (self.document.gitStatusScanner.workingTreeStatus != nil)
        self.gitFilterButton.isHidden = !isAvailable
        self.gitFilterButtonWidthConstraint.constant = isAvailable ? 20 : 0
        self.filterField.trailingAccessoryWidth = isAvailable ? 20 : 0
        
        guard self.filtersGitChanges else { return }
        
        if !isAvailable {
            self.gitFilterButton.state = .off
        }
        self.invalidateFilter()
    }
    
    
    /// Updates the marks for the changes in the Git repository in the existing rows.
    private func updateGitMarks() {
        
        self.outlineView.enumerateAvailableRowViews { rowView, row in
            guard
                let node = self.outlineView.item(atRow: row) as? FileNode,
                let cellView = rowView.view(atColumn: 0) as? FileBrowserTableCellView
            else { return }
            
            cellView.gitMark = self.rowGitMark(for: node)
        }
    }
    
    
    /// Updates the mark for the changes in the Git repository in the row of the given node.
    ///
    /// - Parameters:
    ///   - node: The file node.
    private func updateGitMark(for node: FileNode) {
        
        let row = self.outlineView.row(forItem: node)
        
        guard
            row >= 0,
            let cellView = self.outlineView.view(atColumn: 0, row: row, makeIfNecessary: false) as? FileBrowserTableCellView
        else { return }
        
        cellView.gitMark = self.rowGitMark(for: node)
    }
    
    
    /// Returns the mark for the changes of the given node in the Git repository.
    ///
    /// - Parameters:
    ///   - node: The file node.
    /// - Returns: The mark, or `nil` if the node has no changes.
    private func gitMark(for node: FileNode) -> GitWorkingTreeStatus.Mark? {
        
        self.document.gitStatusScanner.workingTreeStatus?.mark(forItemAt: node.pathFromRoot, isDirectory: node.file.isDirectory)
    }
    
    
    /// Returns the mark to display in the row of the given node.
    ///
    /// - Parameters:
    ///   - node: The file node.
    /// - Returns: The mark, or `nil` if the row needs no mark.
    private func rowGitMark(for node: FileNode) -> GitWorkingTreeStatus.Mark? {
        
        let mark = self.gitMark(for: node)
        
        // -> A folder has the mark only while its contents are hidden.
        if mark == .containsChanges, self.outlineView.isItemExpanded(node) { return nil }
        
        return mark
    }
}


// MARK: Outline View Data Source

extension FileBrowserViewController: NSOutlineViewDataSource {
    
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        
        self.children(of: item as? FileNode)?.count ?? 0
    }
    
    
    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        
        (item as! FileNode).file.isDirectory
    }
    
    
    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        
        let node = item as? FileNode
        
        // use available cache when expanding a folder
        if let node, let children = self.expandingNodes[node] {
            return children[index]
        }
        
        return self.children(of: node)![index]
    }
    
    
    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> any NSPasteboardWriting? {
        
        (item as? FileNode)?.file.fileURL as? NSURL
    }
    
    
    func outlineView(_ outlineView: NSOutlineView, validateDrop info: any NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
        
        guard
            !self.isFiltering,
            index == NSOutlineViewDropOnItemIndex,
            let fileURLs = info.draggingPasteboard.readObjects(forClasses: [NSURL.self]) as? [URL],
            let rootNode = self.document.fileNode
        else { return [] }
        
        var destNode = item as? FileNode ?? rootNode
        
        // avoid dropping on a leaf
        if !destNode.file.isDirectory {
            let parent = outlineView.parent(forItem: item)
            outlineView.setDropItem(parent, dropChildIndex: NSOutlineViewDropOnItemIndex)
            destNode = parent as? FileNode ?? rootNode
        }
        
        guard
            destNode.file.isWritable,
            !fileURLs.contains(destNode.file.fileURL),
            !fileURLs.contains(where: { (try? $0.isDirectory) == true && $0.isAncestor(of: destNode.file.fileURL) })
        else { return [] }
        
        if info.draggingSourceOperationMask == .copy { return .copy }
        
        let isInternal = info.draggingSource as? NSOutlineView == outlineView
        
        guard isInternal else { return .copy }
        
        // avoid moving items that cannot be moved, such as items in a read-only folder
        guard self.draggedNodes.contains(where: \.isMovable) else { return [] }
        
        return .move
    }
    
    
    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: any NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        
        guard
            !self.isFiltering,
            let fileURLs = info.draggingPasteboard.readObjects(forClasses: [NSURL.self]) as? [URL],
            let destNode = item as? FileNode ?? self.document.fileNode
        else { return false }
        
        let isInternal = info.draggingSource as? NSOutlineView == outlineView
        let operation: NSDragOperation = (info.draggingSourceOperationMask == .copy || !isInternal) ? .copy : .move
        
        var didProcess = false
        
        self.outlineView.beginUpdates()
        for fileURL in fileURLs {
            if operation == .move {
                guard let node = self.document.fileNode?.node(at: fileURL) else { continue }
                
                let isSameLocation = if let parent = node.parent {
                    parent === destNode || parent.identityKey == destNode.identityKey
                } else {
                    false
                }
                guard !isSameLocation else { continue }  // ignore same location
                
                do {
                    try self.document.moveItem(at: node, to: destNode)
                } catch {
                    self.presentErrorAsSheet(error)
                    continue
                }
                
                let oldIndex = self.outlineView.childIndex(forItem: node)
                let oldParent = self.outlineView.parent(forItem: node)
                let childIndex = self.index(of: node, in: destNode)
                self.outlineView.moveItem(at: oldIndex, inParent: oldParent, to: childIndex ?? 0, inParent: item)
                
            } else {
                let node: FileNode
                do {
                    node = try self.document.copyItem(at: fileURL, to: destNode)
                } catch {
                    self.presentErrorAsSheet(error)
                    continue
                }
                
                let childIndex = self.index(of: node, in: destNode)
                self.outlineView.insertItems(at: [childIndex ?? 0], inParent: item, withAnimation: .slideDown)
            }
            
            didProcess = true
        }
        self.outlineView.endUpdates()
        
        return didProcess
    }
    
    
    func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forItems draggedItems: [Any]) {
        
        self.draggedNodes = draggedItems.compactMap { $0 as? FileNode }
    }
    
    
    func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        
        self.draggedNodes = []
        
        switch operation {
            case .delete:  // ended at the Trash
                guard let fileURLs = session.draggingPasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] else { return }
                
                let nodes = fileURLs.compactMap { self.document.fileNode?.node(at: $0) }
                self.trashNodes(nodes)
                
            default:
                break
        }
    }
    
    
    func outlineView(_ outlineView: NSOutlineView, itemForPersistentObject object: Any) -> Any? {
        
        guard
            let rootURL = self.document.fileURL,
            let path = object as? String
        else { return nil }
        
        // -> File nodes for folders have the trailing slash in their URL.
        let url = rootURL.appending(path: path, directoryHint: .checkFileSystem)
        
        return self.document.fileNode?.node(at: url)
    }
    
    
    func outlineView(_ outlineView: NSOutlineView, persistentObjectForItem item: Any?) -> Any? {
        
        guard
            let rootURL = self.document.fileURL,
            let node = item as? FileNode
        else { return nil }
        
        return node.file.fileURL.path(relativeTo: rootURL)
    }
    
    
    /// Returns the casted children of the given item to display.
    ///
    /// - Parameter node: An item in the data source, or `nil` for the root.
    /// - Returns: An array of file nodes, or `nil` if no data source is provided yet.
    private func children(of node: FileNode?) -> [FileNode]? {
        
        (node ?? self.document.fileNode)?.filteredChildren(includesHiddenNodes: self.showsHiddenFiles)
    }
    
    
    /// Returns the parent item representation for the outline view.
    ///
    /// Top-level items use `nil` as parent.
    ///
    /// - Parameter parentNode: The parent node to convert, or `nil` for root.
    /// - Returns: `nil` for top-level/root items; otherwise the given `parentNode`.
    private func outlineParentItem(for parentNode: FileNode?) -> FileNode? {
        
        guard let parentNode else { return nil }
        
        return (parentNode.parent == nil) ? nil : parentNode
    }
    
    
    /// Returns the child index for the given node in the given parent.
    ///
    /// This lookup prefers object identity for NSOutlineView consistency and
    /// falls back to semantic identity to tolerate recreated node instances.
    ///
    /// - Parameters:
    ///   - targetNode: The child node whose index should be resolved.
    ///   - parentNode: The parent node that contains the target node, or `nil` for root.
    /// - Returns: The zero-based index in the displayed children, or `nil` if unresolved.
    private func index(of targetNode: FileNode, in parentNode: FileNode?) -> Int? {
        
        guard let children = self.children(of: parentNode) else { return nil }
        
        if let index = children.firstIndex(where: { $0 === targetNode }) {
            return index
        }
        
        let targetKey = targetNode.identityKey
        
        return children.firstIndex { $0.identityKey == targetKey }
    }
}


// MARK: Outline View Delegate

extension FileBrowserViewController: NSOutlineViewDelegate {
    
    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        
        FileBrowserTableRowView()
    }
    
    
    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        
        let node = item as! FileNode
        let cellView = outlineView.makeView(withIdentifier: .node, owner: self) as? FileBrowserTableCellView ?? .init()
        cellView.textField?.delegate = self
        
        cellView.imageView!.image = NSImage(systemSymbolName: node.file.kind.symbolName, accessibilityDescription: node.file.kind.label)!
        cellView.imageView!.alphaValue = node.file.isHidden ? 0.5 : 1
        cellView.isAlias = node.file.isAlias
        cellView.tags = node.file.tags
        cellView.gitMark = self.rowGitMark(for: node)
        
        cellView.textField!.stringValue = node.file.name
        cellView.textField!.textColor = if node.file.isHidden {
            .tertiaryLabelColor
        } else if node.filterState != nil, !self.filterQuery.isEmpty {
            .secondaryLabelColor
        } else {
            .labelColor
        }
        cellView.matchedRange = node.filterState?.matchedRange
        
        return cellView
    }
    
    
    func outlineViewSelectionDidChange(_ notification: Notification) {
        
        if QLPreviewPanel.sharedPreviewPanelExists(),
           QLPreviewPanel.shared().delegate is FileBrowserViewController
        {
            QLPreviewPanel.shared().reloadData()
        }
        
        let outlineView = notification.object as! NSOutlineView
        
        guard
            outlineView.numberOfSelectedRows == 1,
            let node = outlineView.item(atRow: outlineView.selectedRow) as? FileNode,
            !node.file.isDirectory
        else { return }
        
        Task {
            await self.document.openDocument(at: node.file.fileURL, prefersOriginal: node.file.isAlias && !node.file.isFolder)
        }
    }
    
    
    func outlineViewItemWillExpand(_ notification: Notification) {
        
        guard
            let node = notification.userInfo?["NSObject"] as? FileNode,
            let children = self.children(of: node)
        else { return }
        
        // cache filtered children to avoid taking time for expanding a folder with large number of items
        // cf. [#1711](https://github.com/coteditor/CotEditor/issues/1711)
        self.expandingNodes[node] = children
    }
    
    
    func outlineViewItemDidExpand(_ notification: Notification) {
        
        if let node = notification.userInfo?["NSObject"] as? FileNode {
            self.updateGitMark(for: node)
            
            Task {
                self.expandingNodes[node] = nil
            }
        }
    }
    
    
    func outlineViewItemDidCollapse(_ notification: Notification) {
        
        if let node = notification.userInfo?["NSObject"] as? FileNode {
            self.updateGitMark(for: node)
        }
    }
}


// MARK: Text Field Delegate

extension FileBrowserViewController: NSTextFieldDelegate {
    
    func control(_ control: NSControl, textShouldBeginEditing fieldEditor: NSText) -> Bool {
        
        let row = self.outlineView.row(for: control)
        
        guard let node = self.outlineView.item(atRow: row) as? FileNode else { return false }
        
        // avoid renaming unsaved document
        guard self.document.openedDocument(at: node)?.isDocumentEdited != true else { return false }
        
        return node.isRenamable
    }
    
    
    func control(_ control: NSControl, textShouldEndEditing fieldEditor: NSText) -> Bool {
        
        let row = self.outlineView.row(for: control)
        
        guard let node = self.outlineView.item(atRow: row) as? FileNode else { return false }
        
        if fieldEditor.string == node.file.name { return true }  // not changed
        
        do {
            try self.document.renameItem(at: node, with: fieldEditor.string)
        } catch {
            fieldEditor.string = node.file.name
            self.presentErrorAsSheet(error)
            return false
        }
        
        if self.isFiltering {
            node.updateFilter(with: self.filterQuery, hasMatchedDescendant: node.filterState?.hasMatchedDescendant ?? false)
            self.invalidateFilter()
            return true
        }
        
        // sort
        let parent = self.outlineView.parent(forItem: node)
        let oldIndex = self.outlineView.childIndex(forItem: node)
        if let newIndex = self.index(of: node, in: node.parent), newIndex != oldIndex {
            self.outlineView.moveItem(at: oldIndex, inParent: parent, to: newIndex, inParent: parent)
        }
        
        return true
    }
    
    
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        
        guard self.outlineView.row(for: control) >= 0 else { return false }
        
        switch commandSelector {
            case #selector(NSTextView.insertTabIgnoringFieldEditor):
                // avoid inserting tab
                textView.insertTab(nil)
                return true
                
            default:
                return false
        }
    }
}


// MARK: Menu Delegate

extension FileBrowserViewController: NSMenuDelegate {
    
    func menuNeedsUpdate(_ menu: NSMenu) {
        
        guard menu == self.outlineView.menu else { return }
        
        self.isContextMenuShown = true
        self.contextMenuSession += 1
    }
    
    
    func menuDidClose(_ menu: NSMenu) {
        
        guard menu == self.outlineView.menu else { return }
        
        // -> Services can request the pasteboard contents just after the contextual menu closes.
        //    (2026-05, macOS 26.5)
        let session = self.contextMenuSession
        DispatchQueue.main.async { [weak self] in
            guard self?.contextMenuSession == session else { return }
            
            self?.isContextMenuShown = false
        }
    }
}


// MARK: -

/// Column identifiers for outline view.
private extension NSUserInterfaceItemIdentifier {
    
    static let node = NSUserInterfaceItemIdentifier("node")
}


private final class FileBrowserServicesRequestor: NSObject, NSServicesMenuRequestor {
    
    private let fileURLs: [URL]
    
    
    init(fileURLs: [URL]) {
        
        self.fileURLs = fileURLs
    }
    
    
    nonisolated func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        
        guard types.contains(.fileURL) else { return false }
        
        pboard.clearContents()
        
        return pboard.writeObjects(self.fileURLs as [NSURL])
    }
}


private final class FileBrowserTableRowView: NSTableRowView {
    
    override var isSelected: Bool {
        
        didSet {
            self.subviews
                .compactMap { $0 as? FileBrowserTableCellView }
                .forEach { $0.isSelected = isSelected }
        }
    }
    
    
    override func didAddSubview(_ subview: NSView) {
        
        super.didAddSubview(subview)
        
        // -> The cell view can be reused from another row.
        (subview as? FileBrowserTableCellView)?.isSelected = self.isSelected
    }
}


private final class FileBrowserTableCellView: NSTableCellView {
    
    var isAlias: Bool = false  { didSet { self.aliasArrowView?.isHidden = !isAlias } }
    var tags: [FinderTag] = []  { didSet { self.updateTagsView() } }
    var gitMark: GitWorkingTreeStatus.Mark?  { didSet { self.updateGitMarkField() } }
    var isSelected = false  { didSet { self.updateTagsView() } }
    var matchedRange: NSRange?  { didSet { self.needsDisplay = true } }
    
    private var aliasArrowView: NSImageView?
    private var tagsView: NSHostingView<TagsView>?
    private var tagsLayoutConstraint: NSLayoutConstraint?
    private var gitMarkField: NSTextField?
    private var gitMarkWidthConstraint: NSLayoutConstraint?
    
    
    override init(frame frameRect: NSRect) {
        
        super.init(frame: frameRect)
        
        self.identifier = .node
        self.setupSubviews()
    }
    
    
    required init?(coder: NSCoder) {
        
        super.init(coder: coder)
        
        self.identifier = .node
        self.setupSubviews()
    }
    
    
    override func viewWillDraw() {
        
        super.viewWillDraw()
        
        // apply after super since it resets the text attributes in the source list style
        self.highlightMatchedRange()
    }
    
    
    /// Highlights the part of the filename matched by the filter.
    private func highlightMatchedRange() {
        
        guard
            let matchedRange,
            let textField,
            textField.currentEditor() == nil
        else { return }
        
        // build on the current attributes to inherit the font and color for the row state
        let name = NSMutableAttributedString(attributedString: textField.attributedStringValue)
        
        guard matchedRange.upperBound <= name.length else { return }
        
        name.addAttribute(.foregroundColor, value: NSColor.labelColor, range: matchedRange)
        name.applyFontTraits(.boldFontMask, range: matchedRange)
        
        textField.attributedStringValue = name
    }
    
    
    /// Sets up subviews.
    private func setupSubviews() {
        
        let imageView = NSImageView()
        imageView.alignment = .center
        imageView.setAccessibilityRoleDescription(nil)  // omit "image" automatically added after the label utterance
        
        let textField = FilenameTextField()
        textField.usesSingleLineMode = true
        textField.allowsExpansionToolTips = true
        textField.drawsBackground = false
        textField.isBordered = false
        textField.lineBreakMode = .byTruncatingMiddle
        textField.isEditable = true
        
        let aliasArrowView = NSImageView()
        aliasArrowView.alignment = .center
        aliasArrowView.image = .arrowAliasFill
        aliasArrowView.symbolConfiguration = .init(paletteColors: [.labelColor, .controlBackgroundColor])
        aliasArrowView.setAccessibilityLabel(String(localized: "Alias", table: "Document", comment: "accessibility label"))
        aliasArrowView.setAccessibilityRoleDescription(nil)
        
        let tagsView = NSHostingView(rootView: TagsView(tags: self.tags))
        tagsView.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        
        let gitMarkField = GitMarkField(labelWithString: "")
        gitMarkField.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        gitMarkField.textColor = .secondaryLabelColor
        gitMarkField.alignment = .center
        gitMarkField.setAccessibilityRoleDescription(nil)  // omit "image" automatically added after the label utterance
        
        textField.translatesAutoresizingMaskIntoConstraints = false
        imageView.translatesAutoresizingMaskIntoConstraints = false
        aliasArrowView.translatesAutoresizingMaskIntoConstraints = false
        tagsView.translatesAutoresizingMaskIntoConstraints = false
        gitMarkField.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(textField)
        self.addSubview(imageView)
        self.addSubview(aliasArrowView)
        self.addSubview(tagsView)
        self.addSubview(gitMarkField)
        self.textField = textField
        self.imageView = imageView
        self.aliasArrowView = aliasArrowView
        self.tagsView = tagsView
        self.gitMarkField = gitMarkField
        
        let textFieldTrailingAnchor = textField.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -2)
        textFieldTrailingAnchor.priority = .defaultLow
        self.tagsLayoutConstraint = tagsView.leadingAnchor.constraint(equalToSystemSpacingAfter: textField.trailingAnchor, multiplier: 1)
        let gitMarkWidthConstraint = gitMarkField.widthAnchor.constraint(equalToConstant: 0)
        self.gitMarkWidthConstraint = gitMarkWidthConstraint
        
        NSLayoutConstraint.activate([
            imageView.firstBaselineAnchor.constraint(equalTo: textField.firstBaselineAnchor),
            aliasArrowView.firstBaselineAnchor.constraint(equalTo: textField.firstBaselineAnchor),
            textField.centerYAnchor.constraint(equalTo: self.centerYAnchor),
            tagsView.centerYAnchor.constraint(equalTo: self.centerYAnchor),
            gitMarkField.centerYAnchor.constraint(equalTo: self.centerYAnchor),
            imageView.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 2),
            imageView.widthAnchor.constraint(equalToConstant: 17),  // the value used in a sample code by Apple
            aliasArrowView.centerXAnchor.constraint(equalTo: imageView.centerXAnchor),
            textField.leadingAnchor.constraint(equalToSystemSpacingAfter: imageView.trailingAnchor, multiplier: 1),
            textFieldTrailingAnchor,
            textField.trailingAnchor.constraint(lessThanOrEqualTo: gitMarkField.leadingAnchor),
            tagsView.trailingAnchor.constraint(equalTo: gitMarkField.leadingAnchor),
            gitMarkField.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -2),
            gitMarkWidthConstraint,
            
            // fix the height for the case when the file name contains line breaks
            textField.heightAnchor.constraint(lessThanOrEqualToConstant: textField.fittingSize.height),
        ])
    }
    
    
    /// Updates the tags view.
    private func updateTagsView() {
        
        self.tagsView?.rootView = TagsView(tags: self.tags, isSelected: self.isSelected)
        self.tagsLayoutConstraint?.isActive = !self.tags.isEmpty
        self.imageView?.contentTintColor = self.tags.last?.color.color
    }
    
    
    /// Updates the mark for the changes in the Git repository.
    private func updateGitMarkField() {
        
        self.gitMarkField?.stringValue = self.gitMark?.symbol ?? ""
        self.gitMarkField?.toolTip = self.gitMark?.label
        self.gitMarkField?.setAccessibilityLabel(self.gitMark?.label)
        self.gitMarkField?.isHidden = (self.gitMark == nil)
        self.gitMarkWidthConstraint?.constant = (self.gitMark == nil) ? 0 : 16
    }
}


private final class GitMarkField: NSTextField {
    
    override func accessibilityRole() -> NSAccessibility.Role? {
        
        .image  // to be read after the filename
    }
    
    
    override func accessibilityValue() -> String? {
        
        nil  // read the label without the symbol
    }
    
    
    override func accessibilityHelp() -> String? {
        
        nil  // the tooltip duplicates the label
    }
}


private extension GitWorkingTreeStatus.Mark {
    
    var symbol: String {
        
        switch self {
            case .modified, .containsChanges: "M"
            case .added: "A"
            case .renamed: "R"
            case .untracked: "?"
            case .conflicted: "C"
        }
    }
    
    
    var label: String {
        
        switch self {
            case .modified:
                String(localized: "GitWorkingTreeStatus.Mark.modified.label", defaultValue: "Modified", table: "Document")
            case .added:
                String(localized: "GitWorkingTreeStatus.Mark.added.label", defaultValue: "Added", table: "Document")
            case .renamed:
                String(localized: "GitWorkingTreeStatus.Mark.renamed.label", defaultValue: "Renamed", table: "Document")
            case .untracked:
                String(localized: "GitWorkingTreeStatus.Mark.untracked.label", defaultValue: "Untracked", table: "Document")
            case .conflicted:
                String(localized: "GitWorkingTreeStatus.Mark.conflicted.label", defaultValue: "Conflicted", table: "Document")
            case .containsChanges:
                String(localized: "GitWorkingTreeStatus.Mark.containsChanges.label", defaultValue: "Contains changes", table: "Document")
        }
    }
}


private extension FinderTag.Color {
    
    var color: NSColor? {
        
        switch self {
            case .none: nil
            case .gray: .systemGray
            case .green: .systemGreen
            case .purple: .systemPurple
            case .blue: .systemBlue
            case .yellow: .systemYellow
            case .red: .systemRed
            case .orange: .systemOrange
        }
    }
}


private extension File.Kind {
    
    /// The system symbol name for label image.
    var symbolName: String {
        
        switch self {
            case .folder: "folder"
            case .general: "document"
            case .archive: "zipper.page"
            case .image: "photo"
            case .movie: "film"
            case .audio: "music.note"
            case .executable: "apple.terminal.fill"
        }
    }
    
    
    /// The localized label.
    var label: String {
        
        switch self {
            case .folder:
                String(localized: "File.Kind.folder.label", defaultValue: "Folder", table: "Document")
            case .general:
                String(localized: "File.Kind.general.label", defaultValue: "Document", table: "Document")
            case .archive:
                String(localized: "File.Kind.archive.label", defaultValue: "Archive", table: "Document")
            case .image:
                String(localized: "File.Kind.image.label", defaultValue: "Image", table: "Document")
            case .movie:
                String(localized: "File.Kind.movie.label", defaultValue: "Movie", table: "Document")
            case .audio:
                String(localized: "File.Kind.audio.label", defaultValue: "Audio", table: "Document")
            case .executable:
                String(localized: "File.Kind.executable.label", defaultValue: "Unix executable", table: "Document")
        }
    }
}
