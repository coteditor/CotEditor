//
//  DocumentController.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by nakamuxu on 2004-12-14.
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
import Combine
import SwiftUI
import UniformTypeIdentifiers
import Defaults
import RMate
import StringUtils
import URLUtils

@Observable final class DocumentController: NSDocumentController {
    
    enum LaunchActionState {
        
        case restoringWindows
        case pending
        case idle
    }
    
    
    // MARK: Public Properties
    
    private(set) var currentSyntaxName: String?
    
    var launchActionState: LaunchActionState = .restoringWindows
    
    
    // MARK: Private Properties
    
    private var mainWindowObserver: AnyCancellable?
    private var fileDocumentObserver: AnyCancellable?
    private var syntaxObserver: Task<Void, Never>?
    
    
    // MARK: Lifecycle
    
    override init() {
        
        super.init()
        
        self.autosavingDelay = 5.0
        
        // observe the frontmost syntax change
        self.mainWindowObserver = NSApp.publisher(for: \.mainWindow)
            .debounce(for: .seconds(0.1), scheduler: RunLoop.main)
            .map { $0?.windowController as? DocumentWindowController }
            .sink { [unowned self] windowController in
                guard let windowController else {
                    self.fileDocumentObserver = nil
                    self.observeSyntax(of: nil)
                    return
                }
                
                self.fileDocumentObserver = windowController.publisher(for: \.fileDocument, options: .initial)
                    .debounce(for: .seconds(0.1), scheduler: RunLoop.main)
                    .sink { [unowned self] in self.observeSyntax(of: $0 as? TextDocument) }
            }
    }
    
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        
        fatalError("init(coder:) has not been implemented")
    }
    
    
    // MARK: Document Controller Methods
    
    override func openDocument(withContentsOf url: URL, display displayDocument: Bool) async throws -> (NSDocument, Bool) {
        
        defer {
            // remove options selected in the open panel after the document opening flow finishes
            PendingOpenOptions.remove(for: url)
        }
        
        // do nothing for DirectoryDocument
        if try url.isDirectory {
            return try await super.openDocument(withContentsOf: url, display: displayDocument)
        }
        
        // ask user before opening a possible binary file as text
        // -> A file previewed in a folder window is opened as text only when displaying it.
        let existingDocument = self.document(for: url)
        if existingDocument == nil || (displayDocument && existingDocument is PreviewDocument) {
            do {
                try self.checkFileType(at: url)
            } catch {
                guard self.presentError(error) else { throw CocoaError(.userCancelled) }
            }
        }
        
        let (openedDocument, documentWasAlreadyOpen) = try await super.openDocument(withContentsOf: url, display: false)
        
        guard displayDocument else { return (openedDocument, documentWasAlreadyOpen) }
        
        // show the file already opened in a folder window there
        let document = try await self.showInFolderWindow(openedDocument) ?? openedDocument
        
        if let document = document as? TextDocument {
            self.display(document)
        } else {
            assertionFailure("The opened document should be a TextDocument.")
            document.makeWindowControllers()
            document.showWindows()
        }
        
        return (document, documentWasAlreadyOpen)
    }
    
    
    override func removeDocument(_ document: NSDocument) {
        
        super.removeDocument(document)
        
        // remove the closed document also from the folder window
        if let member = document as? DataDocument {
            self.directoryDocument(containing: member)?.removeMember(member)
        }
    }
    
    
    override func openUntitledDocumentAndDisplay(_ displayDocument: Bool) throws -> NSDocument {
        
        // keep the transient document when the user creates another new document
        self.transientDocument?.isTransient = false
        
        let document = try super.openUntitledDocumentAndDisplay(displayDocument)
        
        if let document = document as? TextDocument {
            document.setSyntax(name: UserDefaults.standard[.syntax])
        }
        
        return document
    }
    
    
    override func makeDocument(withContentsOf url: URL, ofType typeName: String) throws -> NSDocument {
        
        // [caution] This method may be called from a background thread due to concurrent-opening.
        
        // ask user before opening an enormously large file
        do {
            try self.checkFileSize(at: url)
        } catch {
            try DispatchQueue.syncOnMain {
                guard self.presentError(error) else { throw CocoaError(.userCancelled) }
            }
        }
        
        let document: NSDocument = if RemoteEditingController.fileStore.isBackingFile(url) {
            try RemoteDocument(contentsOf: url, ofType: typeName)
        } else {
            try super.makeDocument(withContentsOf: url, ofType: typeName)
        }
        
        (document as? TextDocument)?.didMakeDocumentForExistingFile(url: url)
        
        return document
    }
    
    
    override func makeDocument(for url: URL?, withContentsOf contentsURL: URL, ofType typeName: String) throws -> NSDocument {
        
        // [caution] This method may be called from a background thread during restoration.
        
        if let url, RemoteEditingController.fileStore.isBackingFile(url) {
            return try RemoteDocument(restoring: url, withContentsOf: contentsURL, ofType: typeName)
        }
        
        return try super.makeDocument(for: url, withContentsOf: contentsURL, ofType: typeName)
    }
    
    
    override func beginOpenPanel(_ openPanel: NSOpenPanel, forTypes inTypes: [String]?) async -> Int {
        
        let model = OpenPanelModel(fileEncodings: EncodingManager.shared.fileEncodings)
        let accessory = OpenPanelAccessory(model: model, openPanel: openPanel).padding()
        let accessoryView = NSHostingView(rootView: accessory)
        accessoryView.sizingOptions = .intrinsicContentSize
        
        openPanel.delegate = model
        openPanel.canChooseDirectories = true
        openPanel.accessoryView = accessoryView
        openPanel.isAccessoryViewDisclosed = true
        
        let result = await super.beginOpenPanel(openPanel, forTypes: inTypes)
        
        if result == NSApplication.ModalResponse.OK.rawValue {
            PendingOpenOptions.register(model.options, for: openPanel.urls)
        }
        
        return result
    }
    
    
    override func openDocument(_ sender: Any?) {
        
        // be called on the open event when iCloud Drive is enabled (2024-05, macOS 14).
        // -> Otherwise, AppDelegate.applicationShouldOpenUntitledFile(_:) is called on launch.
        //    AppKit passes no sender, and may call this after the open event is over (2026-12, macOS 27).
        
        if NSAppleEventManager.shared().isOpenEvent || sender == nil {
            return self.performOnLaunchAction()
        }
        
        super.openDocument(sender)
    }
    
    
    override func noteNewRecentDocumentURL(_ url: URL) {
        
        guard !RemoteEditingController.fileStore.isBackingFile(url) else { return }
        
        super.noteNewRecentDocumentURL(url)
    }
    
    
    override func noteNewRecentDocument(_ document: NSDocument) {
        
        guard !(document is PreviewDocument) else { return }
        
        super.noteNewRecentDocument(document)
    }
    
    
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        
        switch item.action {
            case #selector(newDocumentAsTab):
                return self.currentDocument is TextDocument
            default:
                break
        }
        
        return super.validateUserInterfaceItem(item)
    }
    
    
    // MARK: Public Methods
    
    /// The current `TextDocument`.
    var currentPlainTextDocument: TextDocument? {
        
        switch self.currentDocument {
            case let document as TextDocument:
                document
            case let document as DirectoryDocument:
                document.currentDocument as? TextDocument
            default:
                nil
        }
    }
    
    
    /// Opens an untitled document with the given content or recycles the transient document if available.
    ///
    /// - Parameters:
    ///   - content: The text to fill in the created document.
    ///   - title: The document title to display in the window, or `nil` to leave it as untitled.
    /// - Returns: Returns the new TextDocument object.
    @discardableResult func openUntitledDocument(content: String, title: String? = nil) throws -> TextDocument {
        
        let document = try self.transientDocument ?? self.openUntitledDocumentAndDisplay(false) as! TextDocument
        
        if !content.isEmpty {
            document.textStorage.replaceCharacters(in: document.textStorage.range, with: content)
            document.updateChangeCount(.changeDone)
        }
        
        if let title {
            document.displayName = title
            document.windowController?.synchronizeWindowTitleWithDocumentName()
        }
        
        document.makeWindowControllers()
        document.showWindows()
        
        return document
    }
    
    
    /// Displays the given document, replacing the transient document if available.
    ///
    /// - Parameters:
    ///   - document: The document to display.
    func display(_ document: TextDocument) {
        
        if document.windowController == nil {
            if let transientDocument {
                // take over the window of the transient document
                for controller in transientDocument.windowControllers {
                    document.addWindowController(controller)
                    transientDocument.removeWindowController(controller)
                }
                transientDocument.close()
                
                // move focus on editor
                document.windowController?.window?.makeFirstResponderDiscardingMarkedText(document.textView)
            }
            document.makeWindowControllers()
        }
        document.showWindows()
    }
    
    
    /// Performs the user-defined action on the open/reopen event.
    func performOnLaunchAction() {
        
        // ignore requests until all documents to restore are loaded
        guard self.launchActionState != .restoringWindows else { return }
        
        // wait until the app becomes active so that AppleScript can make a document first
        self.launchActionState = NSApp.isActive ? .idle : .pending
        
        guard NSApp.isActive else { return }
        
        switch UserDefaults.standard[.noDocumentOnLaunchOption] {
            case .untitledDocument:
                self.newDocument(nil)
                if self.documents.count == 1 {
                    (self.documents.first as? TextDocument)?.isTransient = true
                }
            case .openPanel:
                // invoke super to avoid infinite loop
                super.openDocument(nil)
            case .none:
                break
        }
    }
    
    
    // MARK: Action Messages
    
    /// Opens a new document as a new window.
    @IBAction func newDocumentAsWindow(_ sender: Any?) {
        
        DocumentWindow.$tabbingPreference.withValue(.manual) {
            self.newDocument(sender)
        }
    }
    
    
    /// Opens a new document as a tab in the existing frontmost window.
    @IBAction func newDocumentAsTab(_ sender: Any?) {
        
        DocumentWindow.$tabbingPreference.withValue(.always) {
            self.newDocument(sender)
        }
    }
    
    
    // MARK: Private Methods
    
    /// The transient document to be replaced, or `nil` if it is not available.
    private var transientDocument: TextDocument? {
        
        self.documents
            .compactMap { $0 as? TextDocument }
            .first { $0.isTransient && $0.fileURL == nil && $0.textStorage.length == 0 && $0.windowForSheet?.attachedSheet == nil }
    }
    
    
    /// Returns the folder document that has the given document as a member.
    ///
    /// - Parameters:
    ///   - member: The document to find.
    /// - Returns: The folder document, or `nil` if the document is not a member of any folder document.
    private func directoryDocument(containing member: DataDocument) -> DirectoryDocument? {
        
        self.documents
            .compactMap { $0 as? DirectoryDocument }
            .first { $0.documents.contains(member) }
    }
    
    
    /// Shows the given document in the folder window if it is already opened there.
    ///
    /// - Parameters:
    ///   - document: The document to show.
    /// - Returns: The document shown in the folder window, or `nil` if the document is not a member of any folder document.
    /// - Throws: `CocoaError(.userCancelled)` if the document could not be shown as text.
    private func showInFolderWindow(_ document: NSDocument) async throws(CocoaError) -> TextDocument? {
        
        guard
            let member = document as? DataDocument,
            let directoryDocument = self.directoryDocument(containing: member)
        else { return nil }
        
        guard let textDocument = await directoryDocument.showAsText(member) else { throw CocoaError(.userCancelled) }
        
        return textDocument
    }
    
    
    /// Observes the given document's syntax as the current syntax.
    ///
    /// - Parameter document: The document to observe.
    private func observeSyntax(of document: TextDocument?) {
        
        self.syntaxObserver?.cancel()
        
        if let document {
            self.syntaxObserver = Task { [weak self, document] in
                for await syntaxName in Observations({ document.syntaxName }) {
                    self?.currentSyntaxName = syntaxName
                }
            }
        } else {
            self.syntaxObserver = nil
            self.currentSyntaxName = nil
        }
    }
    
    
    /// Checks whether the file is possibly binary.
    ///
    /// - Parameters:
    ///   - url: The location of the file to open.
    /// - Throws: `DocumentOpeningError` if the file is possibly binary.
    private func checkFileType(at url: URL) throws(DocumentOpeningError) {
        
        guard
            SyntaxManager.shared.settingName(documentName: url.lastPathComponent) == nil,
            let typeName = try? self.typeForContents(of: url),
            let type = UTType(typeName),
            !type.isPlainText,
            [.image, .audiovisualContent, .archive].contains(where: type.conforms(to:))
        else { return }
        
        throw DocumentOpeningError(.binaryFile(type: type), url: url)
    }
    
    
    /// Checks whether the file is enormously large.
    ///
    /// - Parameters:
    ///   - url: The location of the file to open.
    /// - Throws: `DocumentOpeningError` if the file is enormously large.
    private func checkFileSize(at url: URL) throws(DocumentOpeningError) {
        
        let fileSizeThreshold = UserDefaults.standard[.largeFileAlertThreshold]
        
        guard
            fileSizeThreshold > 0,
            let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
            fileSize > fileSizeThreshold
        else { return }
        
        throw DocumentOpeningError(.tooLarge(size: Int64(fileSize)), url: url)
    }
}


// MARK: - Error

private struct DocumentOpeningError: LocalizedError, RecoverableError {
    
    enum Code {
        
        case binaryFile(type: UTType)
        case tooLarge(size: Int64)
    }
    
    var code: Code
    var url: URL
    
    
    init(_ code: Code, url: URL) {
        
        self.code = code
        self.url = url
    }
    
    
    var errorDescription: String? {
        
        switch self.code {
            case .binaryFile:
                String(localized: "DocumentOpeningError.binaryFile.description",
                       defaultValue: "The file “\(self.url.lastPathComponent)” doesn’t appear to be text data.")
                
            case .tooLarge(let size):
                String(localized: "DocumentOpeningError.tooLarge.description",
                       defaultValue: "The file “\(self.url.lastPathComponent)” has a size of \(size, format: .byteCount(style: .file)).")
        }
    }
    
    
    var recoverySuggestion: String? {
        
        switch self.code {
            case .binaryFile(let type):
                let localizedTypeName = type.localizedDescription ?? String(
                    localized: "DocumentOpeningError.binaryFile.recoverySuggestion.unknownFileType",
                    defaultValue: "an unknown type",
                    comment: "string that is inserted as the variable (%@) in the binary file alert when the type of file cannot be determined"
                )
                return String(localized: "DocumentOpeningError.binaryFile.recoverySuggestion",
                              defaultValue: "The file appears to be \(localizedTypeName).\n\nDo you really want to open the file?",
                              comment: "%@ is a file type")
                
            case .tooLarge:
                return String(localized: "DocumentOpeningError.tooLarge.recoverySuggestion",
                              defaultValue: "Opening such a large file can make the app slow or unresponsive.\n\nDo you really want to open the file?")
        }
    }
    
    
    var recoveryOptions: [String] {
        
        [String(localized: "DocumentOpeningError.recoveryOption.open", defaultValue: "Open", comment: "verb; button"),
         String(localized: .cancel)]
    }
    
    
    func attemptRecovery(optionIndex recoveryOptionIndex: Int) -> Bool {
        
        (recoveryOptionIndex == 0)
    }
}
