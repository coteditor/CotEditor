//
//  DirectoryDocument.swift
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
import UniformTypeIdentifiers
import Defaults
import DocumentFile
import SyntaxFormat
import URLUtils

final class DirectoryDocument: NSDocument {
    
    private enum SerializationKey {
        
        static let currentDocument = "currentDocument"
    }
    
    
    // MARK: Public Properties
    
    private(set) var fileNode: FileNode?
    private(set) var documents: [DataDocument] = []
    private(set) weak var currentDocument: DataDocument?
    var documentHistory = DocumentHistory()
    
    weak var fileBrowserViewController: FileBrowserViewController?
    
    private(set) lazy var gitStatusScanner = GitStatusScanner { [weak self] in self?.fileURL }
    
    
    // MARK: Private Properties
    
    private var windowController: DocumentWindowController?  { self.windowControllers.first as? DocumentWindowController }
    
    private var documentObserver: NotificationCenter.ObservationToken?
    
    
    // MARK: Document Methods
    
    override nonisolated static var autosavesInPlace: Bool {
        
        true  // for moving location from the proxy icon
    }
    
    
    override nonisolated var fileURL: URL? {
        
        didSet {
            Task { @MainActor in
                self.gitStatusScanner.invalidate()
                NotificationCenter.default.post(NSDocument.DidChangeFileURLMessage(), subject: self)
                
                // workaround the issue that subitem changes are notified only for the location where the presenter was registered (2026-11, macOS 27.2, FB25612177)
                if NSFileCoordinator.filePresenters.contains(where: { $0 === self }) {
                    NSFileCoordinator.removeFilePresenter(self)
                    NSFileCoordinator.addFilePresenter(self)
                }
            }
        }
    }
    
    
    override func encodeRestorableState(with coder: NSCoder, backgroundQueue queue: OperationQueue) {
        
        super.encodeRestorableState(with: coder, backgroundQueue: queue)
        
        if let fileURL = self.currentDocument?.fileURL,
           let bookmarkData = try? fileURL.bookmarkData(options: .withSecurityScope)
        {
            coder.encode(bookmarkData, forKey: SerializationKey.currentDocument)
        }
    }
    
    
    override func restoreState(with coder: NSCoder) {
        
        super.restoreState(with: coder)
        
        // restore the last opened document
        var isStale = false
        guard
            let fileURL,
            let bookmarkData = coder.decodeObject(of: NSData.self, forKey: SerializationKey.currentDocument) as? Data,
            let documentURL = try? URL(resolvingBookmarkData: bookmarkData, options: .withSecurityScope, bookmarkDataIsStale: &isStale),
            fileURL.isAncestor(of: documentURL),
            documentURL.isReachable
        else { return }
        
        Task {
            await self.openDocument(at: documentURL)
            self.fileBrowserViewController?.selectCurrentDocument()
        }
    }
    
    
    override func makeWindowControllers() {
        
        self.addWindowController(DocumentWindowController(directoryDocument: self))
        
        NotificationCenter.default.post(DidMakeWindowMessage(), subject: self)
        
        // observe document updates for the edited marker in the close button
        if self.documentObserver == nil {
            self.documentObserver = NotificationCenter.default.addObserver(for: TextDocument.DidUpdateChangeMessage.self) { [unowned self] _ in
                self.invalidateEditedMarker()
            }
        }
    }
    
    
    override nonisolated func read(from url: URL, ofType typeName: String) throws {
        
        assert(url == self.fileURL)
        
        let file = try File(at: url)
        
        MainActor.assumeIsolated {
            self.fileNode = FileNode(file: file)
            self.windowController?.synchronizeWindowTitleWithDocumentName()
            self.gitStatusScanner.invalidate()
        }
    }
    
    
    @available(*, unavailable)
    override func data(ofType typeName: String) throws -> Data {
        
        fatalError("\(self.className) is readonly")
    }
    
    
    override func move(to url: URL) async throws {
        
        try await super.move(to: url)
        
        // remake node tree
        self.fileNode?.move(to: url)
        self.notifyNodeUpdate(at: self.fileNode)
    }
    
    
    override func revert(toContentsOf url: URL, ofType typeName: String) throws {
        
        try super.revert(toContentsOf: url, ofType: typeName)
        
        self.notifyNodeUpdate(at: self.fileNode)
    }
    
    
    override func shouldCloseWindowController(_ windowController: NSWindowController, delegate: Any?, shouldClose shouldCloseSelector: Selector?, contextInfo: UnsafeMutableRawPointer?) {
        
        Task {
            // save unsaved changes in the file documents before closing
            var canClose = true
            for document in self.documents where document.isDocumentEdited {
                // ask to the user one-by-one
                guard await document.canClose() else {
                    canClose = false
                    break
                }
            }
            
            DelegateContext(delegate: delegate, selector: shouldCloseSelector, contextInfo: contextInfo).perform(from: self, flag: canClose)
        }
    }
    
    
    override func close() {
        
        super.close()
        
        for document in self.documents {
            document.close()
        }
        
        self.documentObserver = nil
        self.gitStatusScanner.cancel()
    }
    
    
    // MARK: File Presenter Methods
    
    override nonisolated func presentedSubitemDidChange(at url: URL) {
        
        // the following APIs are not called correctly:
        // - subitem moved (presentedSubitem(at:didMoveTo:))
        // - new subitem added (presentedSubitemDidAppear(at:))
        
        // remake node tree if needed
        Task { @MainActor in
            self.gitStatusScanner.invalidate()
            
            if url.pathComponents.contains(".git") {
                for case let document as TextDocument in self.documents {
                    document.gitChangeScanner.invalidate(delay: .milliseconds(300))
                }
            }
            
            guard let node = self.fileNode?.invalidateChildren(at: url) else { return }
            
            self.notifyNodeUpdate(at: node)
        }
    }
    
    
    override nonisolated func presentedItemDidMove(to newURL: URL) {
        
        super.presentedItemDidMove(to: newURL)
        
        // remake fileURLs with the new location
        Task { @MainActor in
            self.fileNode?.move(to: newURL)
            self.notifyNodeUpdate(at: self.fileNode)
        }
    }
    
    
    // MARK: Action Messages
    
    /// Opens the selected file as plain text, bypassing type detection.
    @IBAction func openDocumentAsPlainText(_ sender: NSMenuItem) {
        
        guard let fileURL = sender.representedObject as? URL else { return }
        
        Task {
            await self.openDocument(at: fileURL, asPlainText: true)
        }
    }
    
    
    /// Opens the link destination of selected file as plain text.
    @IBAction func openOriginalDocumentAsPlainText(_ sender: NSMenuItem) {
        
        guard let fileURL = sender.representedObject as? URL else { return }
        
        assert((try? fileURL.isDirectory) != true)
        
        var resolvedURL: URL
        do {
            resolvedURL = try URL(resolvingAliasFileAt: fileURL)
            try resolvedURL.grantAccess()
        } catch is CancellationError {
            return
        } catch {
            return self.presentErrorAsSheet(error)
        }
        
        Task {
            await self.openDocument(at: resolvedURL, asPlainText: true)
        }
    }
    
    
    // MARK: Public Methods
    
    /// Returns the opened document at the given file node.
    ///
    /// - Parameter node: The file node to find.
    /// - Returns: A document if found.
    func openedDocument(at node: FileNode) -> DataDocument? {
        
        self.documents.first { $0.fileURL == node.file.fileURL }
    }
    
    
    /// Opens a document as a member.
    ///
    /// This method opens the alias destination instead, only if the URL already has permission.
    ///
    /// - Parameters:
    ///   - fileURL: The file URL of the document to open.
    ///   - asPlainText: If `true`, the document is forcibly opened as a plain text file.
    ///   - prefersOriginal: If `true`, opens the alias destination only if the URL already has permission. Otherwise, opens the original file.
    ///   - recordsHistory: If `true`, records the opened document in the document history.
    /// - Returns: Return `true` if the document of the given file did successfully open.
    @discardableResult func openDocument(at fileURL: URL, asPlainText: Bool = false, prefersOriginal: Bool = false, recordsHistory: Bool = true) async -> Bool {
        
        if let currentDocument,
           fileURL == currentDocument.fileURL,
           !asPlainText || currentDocument is TextDocument
        {
            return true  // already open
        }
        
        // open alias target if the URL already has permission
        var fileURL = fileURL
        if prefersOriginal,
           let resolvedURL = try? URL(resolvingAliasFileAt: fileURL),
           (try? resolvedURL.isReadable) == true
        {
            if let currentDocument,
               resolvedURL == currentDocument.fileURL,
               !asPlainText || currentDocument is TextDocument
            {
                return true  // already open
            }
            
            fileURL = resolvedURL
        }
        
        // existing document
        if let document = NSDocumentController.shared.document(for: fileURL) as? TextDocument {
            if self.documents.contains(document) {
                self.changeFrontmostDocument(to: document)
                if recordsHistory {
                    self.recordDocumentHistory(document: document, opensAsPlainText: asPlainText)
                }
                return true
                
            } else {
                return await withCheckedContinuation { continuation in
                    self.presentErrorAsSheet(DirectoryDocumentError.alreadyOpen(fileURL)) { _ in
                        // bring the window to the front by showing the file there if it is a folder window
                        NSDocumentController.shared.openDocument(withContentsOf: fileURL, display: true) { _, _, _ in
                            continuation.resume(returning: false)
                        }
                    }
                }
            }
        }
        
        let contentType = (try? fileURL.resourceValues(forKeys: [.contentTypeKey]).contentType) ?? .data
        
        // make document
        let document: NSDocument
        do {
            document = (asPlainText || Self.shouldOpen(url: fileURL, ofType: contentType))
                ? try NSDocumentController.shared.makeDocument(withContentsOf: fileURL, ofType: contentType.identifier)
                : try PreviewDocument(contentsOf: fileURL, ofType: contentType.identifier)
        } catch {
            self.presentErrorAsSheet(error)
            return false
        }
        
        guard let document = document as? DataDocument else { return false }
        
        self.documents.append(document)
        NSDocumentController.shared.addDocument(document)
        
        self.changeFrontmostDocument(to: document)
        if recordsHistory {
            self.recordDocumentHistory(document: document, opensAsPlainText: asPlainText)
        }
        
        return true
    }
    
    
    /// Shows the given member document in the window as a text document.
    ///
    /// - Parameters:
    ///   - document: The member document to show.
    /// - Returns: The text document shown, or `nil` if the file could not be opened as text.
    func showAsText(_ document: DataDocument) async -> TextDocument? {
        
        assert(self.documents.contains(document))
        
        guard
            let fileURL = document.fileURL,
            await self.openDocument(at: fileURL, asPlainText: document is PreviewDocument)
        else { return nil }
        
        self.fileBrowserViewController?.selectCurrentDocument()
        
        return self.currentDocument as? TextDocument
    }
    
    
    /// Creates an empty file in the given file node.
    ///
    /// - Parameter parentNode: The file node where creates a new file.
    /// - Returns: The file node created.
    @discardableResult func addFile(at parentNode: FileNode) throws -> FileNode {
        
        assert(parentNode.file.isDirectory)
        
        let name = String(localized: "Untitled", comment: "default name")
        let pathExtension = (try? SyntaxManager.shared.setting(name: UserDefaults.standard[.syntax]))?.fileMap.extensions?.first
        let fileURL = parentNode.file.fileURL.appending(component: name).appendingPathExtension(pathExtension ?? "").appendingUniqueNumber()
        
        var coordinationError: NSError?
        var writingError: any Error?
        NSFileCoordinator(filePresenter: self).coordinate(writingItemAt: fileURL, error: &coordinationError) { newURL in
            do {
                try Data().write(to: newURL, options: .withoutOverwriting)
            } catch {
                writingError = error
            }
        }
        
        if let error = coordinationError ?? writingError {
            throw error
        }
        
        let file = File(at: fileURL, isDirectory: false)
        let node = FileNode(file: file, parent: parentNode)
        parentNode.addNode(node)
        
        return node
    }
    
    
    /// Creates a folder at the same level in the given file node.
    ///
    /// - Parameter parentNode: The file node where creates a new file.
    /// - Returns: The file node created.
    @discardableResult func addFolder(at parentNode: FileNode) throws -> FileNode {
        
        assert(parentNode.file.isDirectory)
        
        let name = String(localized: "untitled folder", comment: "default folder name for new creation")
        let folderURL = parentNode.file.fileURL.appending(component: name).appendingUniqueNumber()
        
        var coordinationError: NSError?
        var writingError: any Error?
        NSFileCoordinator(filePresenter: self).coordinate(writingItemAt: folderURL, error: &coordinationError) { newURL in
            do {
                try FileManager.default.createDirectory(at: newURL, withIntermediateDirectories: true)
            } catch {
                writingError = error
            }
        }
        
        if let error = coordinationError ?? writingError {
            throw error
        }
        
        let file = File(at: folderURL, isDirectory: true)
        let node = FileNode(file: file, parent: parentNode)
        parentNode.addNode(node)
        
        return node
    }
    
    
    /// Renames the file at the given `fileURL` with a new name.
    ///
    /// - Parameters:
    ///   - node: The file node to rename.
    ///   - name: The new filename.
    func renameItem(at node: FileNode, with name: String) throws {
        
        // validate new name
        guard name.utf8.count <= Int(NAME_MAX) else {
            throw InvalidNameError.tooLong
        }
        guard !name.isEmpty else {
            throw InvalidNameError.empty
        }
        guard !name.contains("/") else {
            throw InvalidNameError.invalidCharacter("/")
        }
        guard !name.contains(":") else {
            throw InvalidNameError.invalidCharacter(":")
        }
        guard !name.contains(where: \.isNewline) else {
            throw InvalidNameError.newLine
        }
        
        let newURL = node.file.fileURL.deletingLastPathComponent().appending(component: name)
        
        do {
            try self.moveFile(from: node.file.fileURL, to: newURL)
        } catch let error as CocoaError where error.errorCode == CocoaError.fileWriteFileExists.rawValue {
            throw InvalidNameError.duplicated(name: name)
        } catch {
            throw error
        }
        
        node.rename(with: name)
    }
    
    
    /// Moves the file node to another file node.
    ///
    /// - Parameters:
    ///   - node: The node to move.
    ///   - destinationNode: The new parent node.
    func moveItem(at node: FileNode, to destinationNode: FileNode) throws {
        
        assert(destinationNode.file.isDirectory)
        
        let destinationURL = destinationNode.file.fileURL.appending(component: node.file.name)
            .appendingUniqueNumber()
        try self.moveFile(from: node.file.fileURL, to: destinationURL)
        
        node.move(to: destinationNode, fileURL: destinationURL)
    }
    
    
    /// Copies the file at the given `fileURL` to the given node.
    ///
    /// - Parameters:
    ///   - fileURL: The URL of the source file.
    ///   - destinationNode: The destination parent node.
    /// - Returns: The file node created.
    func copyItem(at fileURL: URL, to destinationNode: FileNode) throws -> FileNode {
        
        assert(destinationNode.file.isDirectory)
        
        let destinationURL = destinationNode.file.fileURL.appending(component: fileURL.lastPathComponent)
            .appendingUniqueNumber()
        
        try self.copyFile(from: fileURL, to: destinationURL)
        
        let file = try File(at: destinationURL)
        let node = FileNode(file: file, parent: destinationNode)
        destinationNode.addNode(node)
        
        return node
    }
    
    
    /// Duplicates the file/folder at the given `fileURL`.
    ///
    /// - Parameters:
    ///   - node: The file node to duplicate.
    /// - Returns: The file node created.
    func duplicateItem(at node: FileNode) throws -> FileNode {
        
        let format = NumberingFormat { base in
            String(localized: "FileCopyFormat.single", defaultValue: "\(base) copy",
                   comment: "duplicated form of filename; refer to Apple’s translation in the Finder")
        } numbered: { base, count in
            // -> `NumberingFormat` reads the number only in ASCII digits without grouping separators.
            String(localized: "FileCopyFormat.numbered", defaultValue: "\(base) copy \(count)",
                   locale: Locale(identifier: "en_US_POSIX"),
                   comment: "duplicated form of filename with number; refer to Apple’s translation in the Finder")
        }
        let duplicatedURL = node.file.fileURL.appendingUniqueNumber(format: format)
        
        try self.copyFile(from: node.file.fileURL, to: duplicatedURL)
        
        let file = try File(at: duplicatedURL)
        let duplicatedNode = FileNode(file: file, parent: node.parent)
        node.parent?.addNode(duplicatedNode)
        
        return duplicatedNode
    }
    
    
    /// Properly moves the item to the trash.
    ///
    /// - Parameters:
    ///   - node: The file node to move to the Trash.
    func trashItem(_ node: FileNode) throws {
        
        let documentsToClose = self.documents.filter { document in
            guard let fileURL = document.fileURL else { return false }
            
            return fileURL == node.file.fileURL || (node.file.isDirectory && node.file.fileURL.isAncestor(of: fileURL))
        }
        
        var trashedURL: NSURL?
        var coordinationError: NSError?
        var trashError: any Error?
        NSFileCoordinator(filePresenter: self).coordinate(writingItemAt: node.file.fileURL, options: .forDeleting, error: &coordinationError) { newURL in
            do {
                try FileManager.default.trashItem(at: newURL, resultingItemURL: &trashedURL)
            } catch {
                trashError = error
            }
        }
        
        if let error = coordinationError ?? trashError {
            throw error
        }
        
        guard trashedURL != nil else {
            assertionFailure("This guard should success.")
            throw CocoaError(.fileWriteUnknown)
        }
        
        for document in documentsToClose {
            document.close()
        }
        
        node.removeFromParent()
    }
    
    
    /// Reveals a file in the file browser.
    ///
    /// - Parameter fileURL: The file URL to reveal.
    func revealInFileBrowser(fileURL: URL) {
        
        guard let fileBrowserViewController else { return assertionFailure() }
        
        (self.windowController?.contentViewController as? WindowContentViewController)?.showFileBrowser(nil)
        
        guard fileBrowserViewController.revealFile(at: fileURL) else {
            return self.presentErrorAsSheet(CocoaError.error(.fileNoSuchFile, url: fileURL))
        }
    }
    
    
    /// Opens the document at a given file URL in a new window.
    ///
    /// - Parameter fileURL: The file URL to open.
    func openInNewWindow(fileURL: URL) {
        
        guard let node = self.fileNode?.node(at: fileURL) else {
            NSDocumentController.shared.openDocument(withContentsOf: fileURL, display: true) { [weak self] _, _, error in
                if let error {
                    self?.presentError(error)
                }
            }
            return
        }
        
        self.openInWindow(at: node)
    }
    
    
    /// Open the document at a given fileURL in a new window.
    ///
    /// If the file is an alias, this method tries to open the linked URL instead.
    ///
    /// - Parameter node: The file node to open.
    func openInWindow(at node: FileNode) {
        
        var fileURL = node.file.fileURL
        
        if node.file.isAlias {
            do {
                fileURL = try URL(resolvingAliasFileAt: fileURL)
                try fileURL.grantAccess(isDirectory: node.file.isFolder)
            } catch is CancellationError {
                return
            } catch {
                // let NSDocumentController handle the error
            }
        }
        
        let document = self.documents.first { $0.fileURL == fileURL }
        
        if let document = document as? TextDocument {
            // detach the document from the receiver and create a new window for it
            self.removeMember(document)
            document.windowController = nil
            document.makeWindowControllers()
            document.showWindows()
            return
        }
        
        // reopen the previewed file as a normal document
        // -> A PreviewDocument cannot create its own window.
        document?.close()
        
        NSDocumentController.shared.openDocument(withContentsOf: fileURL, display: true) { [weak self] _, _, error in
            if let error {
                self?.presentError(error)
                
                // restore the closed preview
                if document != nil {
                    Task {
                        await self?.openDocument(at: fileURL, recordsHistory: false)
                    }
                }
            }
        }
    }
    
    
    /// Opens the item in the document history.
    ///
    /// - Parameter item: The history item to open.
    func openDocumentHistoryItem(_ item: DocumentHistory.Item) async {
        
        let didOpen = await self.openDocument(at: item.url, asPlainText: item.entry.opensAsPlainText, recordsHistory: false)
        
        guard didOpen else { return }
        
        self.documentHistory.select(item)
        self.fileBrowserViewController?.selectCurrentDocument()
    }
    
    
    /// Removes the document from the members by clearing the window if it is the current one.
    ///
    /// This method is invoked also when a member document is closed.
    ///
    /// - Parameters:
    ///   - document: The member document to remove.
    func removeMember(_ document: DataDocument) {
        
        if document == self.currentDocument {
            self.windowController?.fileDocument = nil
            self.currentDocument = nil
        }
        self.documents.removeFirst(element: document)
        self.invalidateEditedMarker()
        self.invalidateRestorableState()
    }
    
    
    // MARK: Private Methods
    
    /// Returns whether the receiver should open a file at the given URL as a text-plain file.
    ///
    /// - Parameters:
    ///   - url: The file URL.
    ///   - type: The file's content type.
    /// - Returns: `true` if the file should be opened as a plain-text.
    private static func shouldOpen(url: URL, ofType type: UTType) -> Bool {
        
        if type.conforms(to: .text) { return true }
        
        // symbolic link and alias file
        if type.conforms(to: .resolvable) { return false }
        
        if type.conforms(to: .unixExecutable) {
            // open only scripts that start with a shebang and contain no binary data
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return false }
            
            return data.starts(with: "#!".utf8) && !data.prefix(8_192).contains(0)
        }
        
        if type.conforms(to: .propertyList) {
            // detect binary property list from the magic number
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return true }
            
            return !data.starts(with: "bplist".utf8)
        }
        
        // check the default app for the file is CotEditor
        if let appURL = NSWorkspace.shared.urlForApplication(toOpen: url),
           let bundleIdentifier = Bundle(url: appURL)?.bundleIdentifier,
           bundleIdentifier == Bundle.main.bundleIdentifier
        {
            return true
        }
        
        if SyntaxManager.shared.settingName(documentName: url.lastPathComponent) != nil { return true }
        
        return url.pathExtension.isEmpty && type == .data
    }
    
    
    /// Notifies file node update to the UI.
    ///
    /// - Parameter node: The node whose children were changed.
    private func notifyNodeUpdate(at node: FileNode?) {
        
        guard let node else { return }
        
        self.fileBrowserViewController?.didUpdateNode(at: node)
    }
    
    
    /// Changes the frontmost document.
    ///
    /// - Parameter document: The document to bring frontmost.
    private func changeFrontmostDocument(to document: DataDocument) {
        
        assert(self.documents.contains(document))
        
        // remove window controller from current document
        self.windowController?.fileDocument?.windowController = nil
        
        document.windowController = self.windowController
        self.windowController?.fileDocument = document
        self.currentDocument = document
        document.makeWindowControllers()
        
        // clean-up
        self.disposeUnusedDocuments()
    }
    
    
    /// Records the document in the document history.
    ///
    /// - Parameters:
    ///   - document: The document to record.
    ///   - opensAsPlainText: Whether the document should be opened as plain text when navigating back to it.
    private func recordDocumentHistory(document: DataDocument, opensAsPlainText: Bool) {
        
        guard let fileURL = document.fileURL else { return }
        
        self.documentHistory.record(fileURL: fileURL, opensAsPlainText: opensAsPlainText, fileType: document.fileType.flatMap(UTType.init))
    }
    
    
    /// Updates the edited marker in the close button of the window.
    private func invalidateEditedMarker() {
        
        self.windowController?.setDocumentEdited(self.documents.contains(where: \.isDocumentEdited))
    }
    
    
    /// Disposes unused documents.
    private func disposeUnusedDocuments() {
        
        // -> postpone closing opened document if edited
        for document in self.documents where !document.isDocumentEdited && document != self.currentDocument {
            document.close()
        }
        self.invalidateRestorableState()
    }
    
    
    /// Copies the file to a new destination inside the directory.
    ///
    /// - Note: This method doesn't update the file node.
    ///
    /// - Parameters:
    ///   - sourceURL: The source file URL.
    ///   - destinationURL: The destination.
    /// - Throws: A file coordination or copying error.
    private func copyFile(from sourceURL: URL, to destinationURL: URL) throws {
        
        var coordinationError: NSError?
        var copyingError: any Error?
        NSFileCoordinator(filePresenter: self).coordinate(readingItemAt: sourceURL, options: .withoutChanges, writingItemAt: destinationURL, error: &coordinationError) { newSourceURL, newDestinationURL in
            do {
                try FileManager.default.copyItem(at: newSourceURL, to: newDestinationURL)
            } catch {
                copyingError = error
            }
        }
        
        if let error = coordinationError ?? copyingError {
            throw error
        }
    }
    
    
    /// Moves the file to a new destination inside the directory.
    ///
    /// - Note: This method doesn't update the file node.
    ///
    /// - Parameters:
    ///   - sourceURL: The current file URL.
    ///   - destinationURL: The destination.
    private func moveFile(from sourceURL: URL, to destinationURL: URL) throws {
        
        var coordinationError: NSError?
        var movingError: any Error?
        NSFileCoordinator(filePresenter: self).coordinate(writingItemAt: sourceURL, options: .forMoving, writingItemAt: destinationURL, options: .forMoving, error: &coordinationError) { newSourceURL, newDestinationURL in
            do {
                try FileManager.default.moveItem(at: newSourceURL, to: newDestinationURL)
            } catch {
                movingError = error
            }
        }
        
        if let error = coordinationError ?? movingError {
            throw error
        }
    }
}


private enum DirectoryDocumentError: LocalizedError {
    
    case alreadyOpen(URL)
    
    
    var errorDescription: String? {
        
        switch self {
            case .alreadyOpen(let fileURL):
                String(localized: "DirectoryDocumentError.alreadyOpen.description",
                       defaultValue: "The file “\(fileURL.lastPathComponent)” is already open in another window.")
        }
    }
    
    
    var recoverySuggestion: String? {
        
        switch self {
            case .alreadyOpen:
                String(localized: "DirectoryDocumentError.alreadyOpen.recoverySuggestion",
                       defaultValue: "To open it in this window, close the existing window first.",
                       comment: "“it” is the file in description.")
        }
    }
}
