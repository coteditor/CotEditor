//
//  TextDocument.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by nakamuxu on 2004-12-08.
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
import Synchronization
import SwiftUI
import UniformTypeIdentifiers
import OSLog
import ControlUI
import Defaults
import DocumentFile
import EditorConfig
import ExceptionCatching
import FileEncoding
import LineEnding
import StringUtils
import SyntaxFormat
import URLUtils

extension NSTextView: EditorCounter.Source { }


@Observable class TextDocument: DataDocument, EncodingChanging {
    
    // MARK: Notification Messages
    
    struct DidUpdateChangeMessage: NotificationCenter.MainActorMessage {
        
        typealias Subject = TextDocument
    }
    
    
    // MARK: Enums
    
    private enum SerializationKey {
        
        static let allowsLossySaving = "allowsLossySaving"
        static let isEditable = "isEditable"
        static let isTransient = "isTransient"
        static let isVerticalText = "isVerticalText"
        static let suppressesInconsistentLineEndingAlert = "suppressesInconsistentLineEndingAlert"
        static let syntax = "syntax"
        static let originalContentString = "originalContentString"
        static let encoding = "encoding"
    }
    
    
    // MARK: Public Properties
    
    @objc var isEditable = true  { didSet { self.invalidateRestorableState() } }  // @objc for AppleScript support
    var isTransient = false  // untitled & empty document that was created automatically
    
    nonisolated var isVerticalText: Bool {
        
        get { self._isVerticalText.withLock(\.self) }
        set { self._isVerticalText.withLock { $0 = newValue } }
    }
    private let _isVerticalText: Mutex<Bool> = .init(false)
    
    
    // MARK: Readonly Properties
    
    let textStorage = NSTextStorage()
    let syntaxController: SyntaxController
    let lineEndingScanner: LineEndingScanner
    let counter: EditorCounter
    let gitChangeScanner: GitChangeScanner
    private(set) var fileEncoding: FileEncoding  { didSet { if fileEncoding != oldValue { self.gitChangeScanner.invalidate() } } }
    private(set) var lineEnding: LineEnding  { didSet { self.lineEndingScanner.baseLineEnding = lineEnding } }
    private(set) var syntaxName: String
    private(set) var mode: Mode
    private(set) var editorConfig: EditorConfig?
    
    
    // MARK: Private Properties
    
    private let isInitialized: Mutex<Bool> = .init(false)
    private let readingEncoding: Mutex<String.Encoding?> = .init(nil)  // encoding to read document file
    private let fileData: Mutex<Data?> = .init(nil)
    private var shouldSaveEncodingXattr = true
    private var isExecutable = false
    private var isExternalUpdateAlertPending = false
    private var isInconsistentLineEndingAlertPending = false
    private var suppressesInconsistentLineEndingAlert = false
    private var allowsLossySaving = false
    private var saveOptions: SaveOptions?
    private let selectedRanges: Mutex<[NSRange]> = .init([])
    
    // temporal data used only within saving process
    private let pendingFileData: Mutex<Data?> = .init(nil)
    private let lastAdditionalFileAttributes: Mutex<[String: any Sendable]> = .init([:])
    
    private var urlDetector: URLDetector?
    
    private var syntaxUpdateObserver: NotificationCenter.ObservationToken?
    private var textStorageObserver: AnyCancellable?
    private var defaultObservers: Set<DefaultsObservation> = []
    
    
    // MARK: Lifecycle
    
    override init() {
        
        // [caution] This method may be called from a background thread due to concurrent-opening.
        
        let lineEnding = LineEnding.allCases[safe: UserDefaults.standard[.lineEndCharCode]] ?? .lf
        
        self.fileEncoding = UserDefaults.standard.defaultEncoding
        self.lineEnding = lineEnding
        self.syntaxName = SyntaxName.none
        self.mode = .kind(.general)
        
        self.syntaxController = SyntaxController(textStorage: self.textStorage, syntax: Syntax.none, name: SyntaxName.none)
        self.lineEndingScanner = LineEndingScanner(textStorage: self.textStorage, lineEnding: lineEnding)
        self.counter = EditorCounter(lineRangeCalculator: self.lineEndingScanner)
        self.gitChangeScanner = GitChangeScanner(textStorage: self.textStorage)
        
        super.init()
        
        self.counter.source = { [weak self] in self?.textView }
        self.gitChangeScanner.source = { [weak self] in
            guard let self, let fileURL = self.fileURL else { return nil }
            
            return (fileURL, self.fileEncoding.encoding)
        }
        
        // -> Apply the initial settings directly, as the document can be initialized on a background thread.
        self.urlDetector = UserDefaults.standard[.autoLinkDetection] ? URLDetector(textStorage: self.textStorage) : nil
        self.invalidateMode()
        self.defaultObservers = [
            UserDefaults.standard.observe(.autoLinkDetection) { [unowned self] enabled in
                self.urlDetector?.cancel()
                self.urlDetector = enabled ? URLDetector(textStorage: self.textStorage) : nil
            },
            UserDefaults.standard.observe([.modes]) { [weak self] in
                self?.invalidateMode()
            },
        ]
        
        self.syntaxUpdateObserver = NotificationCenter.default.addObserver(of: SyntaxManager.shared, for: DidManagerUpdateSettingMessage.self) { [weak self] message in
            guard message.change.old == self?.syntaxName else { return }
            self?.setSyntax(name: message.change.new ?? SyntaxName.none)
        }
        
        // set default syntax for the `make` command in AppleScript, which doesn't use DocumentController to create documents
        if NSScriptCommand.current() is NSCreateCommand {
            self.setSyntax(name: UserDefaults.standard[.syntax])
        }
    }
    
    
    override func encodeRestorableState(with coder: NSCoder, backgroundQueue queue: OperationQueue) {
        
        super.encodeRestorableState(with: coder, backgroundQueue: queue)
        
        coder.encode(self.allowsLossySaving, forKey: SerializationKey.allowsLossySaving)
        coder.encode(self.isEditable, forKey: SerializationKey.isEditable)
        coder.encode(self.isTransient, forKey: SerializationKey.isTransient)
        coder.encode(self.isVerticalText, forKey: SerializationKey.isVerticalText)
        coder.encode(self.suppressesInconsistentLineEndingAlert, forKey: SerializationKey.suppressesInconsistentLineEndingAlert)
        coder.encode(self.syntaxName, forKey: SerializationKey.syntax)
        
        // store unencoded string but only when incompatible
        if !self.canBeConverted() {
            coder.encode(self.textStorage.string, forKey: SerializationKey.originalContentString)
            coder.encode(Int(self.fileEncoding.encoding.rawValue), forKey: SerializationKey.encoding)
        }
    }
    
    
    override func restoreState(with coder: NSCoder) {
        
        super.restoreState(with: coder)
        
        if coder.containsValue(forKey: SerializationKey.allowsLossySaving) {
            self.allowsLossySaving = coder.decodeBool(forKey: SerializationKey.allowsLossySaving)
        }
        if coder.containsValue(forKey: SerializationKey.isEditable) {
            self.isEditable = coder.decodeBool(forKey: SerializationKey.isEditable)
        }
        if coder.containsValue(forKey: SerializationKey.isTransient) {
            self.isTransient = coder.decodeBool(forKey: SerializationKey.isTransient)
        }
        if coder.containsValue(forKey: SerializationKey.isVerticalText) {
            self.isVerticalText = coder.decodeBool(forKey: SerializationKey.isVerticalText)
        }
        if coder.containsValue(forKey: SerializationKey.suppressesInconsistentLineEndingAlert) {
            self.suppressesInconsistentLineEndingAlert = coder.decodeBool(forKey: SerializationKey.suppressesInconsistentLineEndingAlert)
        }
        if let syntaxName = coder.decodeObject(of: NSString.self, forKey: SerializationKey.syntax) as? String {
            self.setSyntax(name: syntaxName)
        }
        
        if let string = coder.decodeObject(of: NSString.self, forKey: SerializationKey.originalContentString) as? String {
            self.textStorage.replaceCharacters(in: self.textStorage.range, with: string)
        }
        if coder.containsValue(forKey: SerializationKey.encoding) {
            let rawValue = coder.decodeInteger(forKey: SerializationKey.encoding)
            self.fileEncoding = FileEncoding(encoding: String.Encoding(rawValue: UInt(rawValue)))
        }
    }
    
    
    override func restoreWindow(withIdentifier identifier: NSUserInterfaceItemIdentifier, state: NSCoder, completionHandler: @escaping @Sendable (NSWindow?, any Error?) -> Void) {
        
        // apply the syntax before making the window so that the mode applied afterward does not override the restored editor states
        if let syntaxName = state.decodeObject(of: NSString.self, forKey: SerializationKey.syntax) as? String,
           (try? SyntaxManager.shared.setting(name: syntaxName)) != nil
        {
            self.setSyntax(name: syntaxName)
        }
        
        super.restoreWindow(withIdentifier: identifier, state: state, completionHandler: completionHandler)
    }
    
    
    // MARK: Document Methods
    
    override nonisolated static var autosavesInPlace: Bool {
        
        // avoid changing the value while the application is running
        struct InitialValue { static let autosavesInPlace = UserDefaults.standard[.enablesAutosaveInPlace] }
        
        return InitialValue.autosavesInPlace
    }
    
    
    override static func canConcurrentlyReadDocuments(ofType: String) -> Bool {
        
        true
    }
    
    
    override func canAsynchronouslyWrite(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType) -> Bool {
        
        true
    }
    
    
    @ObservationIgnored override nonisolated var fileURL: URL? {
        
        didSet {
            Task { @MainActor in
                if let oldValue, let fileURL = self.fileURL, fileURL != oldValue {
                    self.editorConfig = Self.editorConfig(for: fileURL)
                    self.invalidateSyntax(filename: fileURL.lastPathComponent, oldFilename: oldValue.lastPathComponent)
                }
                self.synchronizeFileType()
                self.gitChangeScanner.invalidate()
                NotificationCenter.default.post(NSDocument.DidChangeFileURLMessage(), subject: self)
            }
        }
    }
    
    
    override func makeWindowControllers() {
        
        // -> The window controller already exists either when:
        //   - The window of a transient document was reused.
        //   - The document is a member of a DirectoryDocument.
        if self.windowController == nil {
            let windowController = DocumentWindowController(document: self)
            self.addWindowController(windowController)
            
            // avoid showing "edited" indicator in the close button when the content is empty
            if !Self.autosavesInPlace {
                self.textStorageObserver = NotificationCenter.default
                    .publisher(for: NSTextStorage.didProcessEditingNotification, object: self.textStorage)
                    .map { $0.object as! NSTextStorage }
                    .map(\.string.isEmpty)
                    .removeDuplicates()
                    .assign(to: \.isWhitePaper, on: windowController)
            }
            
            NotificationCenter.default.post(DidMakeWindowMessage(), subject: self)
        }
        
        self.applyContentToWindow()
    }
    
    
    override func addWindowController(_ windowController: NSWindowController) {
        
        assert(windowController is DocumentWindowController)
        
        super.addWindowController(windowController)
        
        self.windowController = windowController as? DocumentWindowController
    }
    
    
    override func removeWindowController(_ windowController: NSWindowController) {
        
        super.removeWindowController(windowController)
        
        if windowController == self.windowController {
            self.windowController = nil
            self.textStorageObserver = nil
        }
    }
    
    
    override func showWindows() {
        
        super.showWindows()
        
        self.windowController?.showWindow(nil)
    }
    
    
    override var windowForSheet: NSWindow? {
        
        super.windowForSheet ?? self.windowController?.window
    }
    
    
    override func revert(toContentsOf url: URL, ofType typeName: String) throws {
        
        // dismiss the alert sheets whose questions will be outdated by the revert
        // -> Sheets without the `.contentDependentAlert` identifier, such as progress indicators
        //    or save panels, are kept because the revert doesn't invalidate them.
        if let window = self.windowForSheet {
            for sheet in window.sheets where sheet.identifier == .contentDependentAlert {
                window.endSheet(sheet)
            }
        }
        
        let selection = self.editorSelection
        
        try super.revert(toContentsOf: url, ofType: typeName)
        
        self.restoreEditorSelection(selection)
    }
    
    
    override func duplicate() throws -> NSDocument {
        
        let document = try super.duplicate() as! TextDocument
        
        // take over the characters lost in the encoding of the copied file
        if !self.canBeConverted() {
            document.textStorage.replaceCharacters(in: document.textStorage.range, with: self.textStorage.string)
        }
        
        document.setSyntax(name: self.syntaxName)
        document.lineEnding = self.lineEnding
        document.fileEncoding = self.fileEncoding
        document.isVerticalText = self.isVerticalText
        document.viewController?.verticalLayoutOrientation = self.viewController?.verticalLayoutOrientation ?? self.isVerticalText
        document.isExecutable = self.isExecutable
        
        return document
    }
    
    
    override nonisolated func read(from url: URL, ofType typeName: String) throws {
        
        // [caution] This method may be called from a background thread due to concurrent-opening.
        
        let data = try Data(contentsOf: url)  // FILE_READ
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))  // FILE_READ
        let extendedAttributes = ExtendedFileAttributes(dictionary: attributes)
        let isInitialized = self.isInitialized.withLock(\.self)
        let openOptions = PendingOpenOptions.options(for: url)
        let editorConfig = self.fileURL.flatMap(Self.editorConfig(for:))
        let specifiedEncoding = self.readingEncoding.withLock(\.self) ?? openOptions?.encoding
        
        let strategy: String.DecodingStrategy = {
            if let encoding = specifiedEncoding {
                return .specific(encoding)
            }
            
            var encodingCandidates = UserDefaults.standard.fileEncodingCandidates
            if isInitialized {  // prioritize the current encoding
                let currentEncoding = DispatchQueue.syncOnMain { self.fileEncoding.encoding }
                encodingCandidates.insert(currentEncoding, at: 0)
            }
            
            return .automatic(.init(candidates: encodingCandidates,
                                    xattrEncoding: extendedAttributes.encoding,
                                    respectsDeclaration: UserDefaults.standard[.referToEncodingTag]))
        }()
        
        // .readingEncoding is only valid once
        self.readingEncoding.withLock { $0 = nil }
        
        let (string, fileEncoding) = try String.string(data: data, decodingStrategy: strategy)
        
        let configEncoding = (data.isEmpty && specifiedEncoding == nil && extendedAttributes.encoding == nil)
            ? editorConfig?.charset?.fileEncoding
            : nil
        
        // store file data in order to check the file content identity in `presentedItemDidChange()`
        self.fileData.withLock { $0 = data }
        
        // use file attributes only if `fileURL` exists
        // -> The passed-in `url` in this method can point to a file that isn't the real document file,
        //    for example on resuming an unsaved document.
        let fileAttributes = (self.fileURL != nil) ? FileAttributes(dictionary: attributes) : nil
        
        // set read values
        try DispatchQueue.syncOnMain {
            if let fileAttributes {
                self.fileAttributes = fileAttributes
                self.isExecutable = fileAttributes.permissions.user.contains(.execute)
            }
            if let openOptions {
                self.isEditable = !openOptions.isReadOnly
            }
            
            // do not save `com.apple.TextEncoding` extended attribute if it doesn't exists
            self.shouldSaveEncodingXattr = (extendedAttributes.encoding != nil)
            
            // set text orientation state
            // -> Ignore if no metadata found to avoid restoring to the horizontal layout while editing unwontedly.
            if UserDefaults.standard[.savesTextOrientation], extendedAttributes.isVerticalText {
                self.isVerticalText = true
            }
            
            if extendedAttributes.allowsInconsistentLineEndings {
                self.suppressesInconsistentLineEndingAlert = true
            }
            
            self.allowsLossySaving = false
            
            // `NSTextStorage` can still be locked while an IME composition is active during revert/reload.
            for textView in self.textViews where textView.hasMarkedText() {
                textView.inputContext?.discardMarkedText()
            }
            
            // fail reading instead of crashing, as setting some contents can raise an exception for an unknown reason (2026-12, macOS 27.2)
            if let exception = NSException.catching({ self.textStorage.replaceCharacters(in: self.textStorage.range, with: string) }) {
                Logger.app.error("Failed setting the file content: \(exception.name.rawValue): \(exception.reason ?? "")")
                throw CocoaError.error(.fileReadCorruptFile, url: url)
            }
            
            // -> The settings in EditorConfig files apply only when the contents cannot tell.
            self.editorConfig = editorConfig
            self.fileEncoding = configEncoding ?? fileEncoding
            self.lineEnding = self.lineEndingScanner.lineEndings.majorValue() ?? editorConfig?.endOfLine?.lineEnding ?? self.lineEnding  // keep default if no line endings are found
            
            // determine syntax (only on the first file open)
            if !isInitialized {
                if let syntaxName = SyntaxManager.shared.settingName(documentName: url.lastPathComponent, content: string) {
                    self.setSyntax(name: syntaxName)
                }
                self.isInitialized.withLock { $0 = true }
            }
            
            self.viewController?.invalidateStyleInTextStorage()
        }
    }
    
    
    override func data(ofType typeName: String) throws -> Data {
        
        // [caution] Despite lack of the `nonisolated` label, this method can be called from a background thread in async-saving.
        
        let fileEncoding = self.fileEncoding
        
        // get data from string to save
        var data = self.textStorage.string
            .convertYenSign(for: fileEncoding.encoding)
            .lossyData(using: fileEncoding.encoding)
        
        // reset `allowsLossySaving` flag if the compatibility issue is solved
        if self.allowsLossySaving, self.canBeConverted() {
            self.allowsLossySaving = false
        }
        
        self.unblockUserInteraction()
        
        // add UTF-8 BOM if needed
        if fileEncoding.withUTF8BOM {
            data.insert(contentsOf: Unicode.BOM.utf8.sequence, at: 0)
        }
        
        // keep to swap with `fileData` later, but only when succeed
        self.pendingFileData.withLock { $0 = data }
        
        return data
    }
    
    
    override func save(withDelegate delegate: Any?, didSave didSaveSelector: Selector?, contextInfo: UnsafeMutableRawPointer?) {
        
        // adopt the file modification date to avoid the false alert about the external modification
        self.invalidateFileModificationDate()
        
        super.save(withDelegate: delegate, didSave: didSaveSelector, contextInfo: contextInfo)
    }
    
    
    override func autosave(withImplicitCancellability autosavingIsImplicitlyCancellable: Bool, completionHandler: @escaping (any Error?) -> Void) {
        
        // adopt the file modification date to avoid the false alert about the external modification
        if Self.autosavesInPlace {
            self.invalidateFileModificationDate()
        }
        
        super.autosave(withImplicitCancellability: autosavingIsImplicitlyCancellable, completionHandler: completionHandler)
    }
    
    
    override func save(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType, completionHandler: @escaping (any Error?) -> Void) {
        
        // check if the content can be saved with the current text encoding
        guard saveOperation.isAutosaveElsewhere || self.allowsLossySaving || self.canBeConverted() else {
            let error = DocumentSavingError(code: .lossyEncoding(self.fileEncoding), attempter: self) { [unowned self] completionHandler in
                self.allowsLossySaving = true
                self.save(to: url, ofType: typeName, for: saveOperation, completionHandler: completionHandler)
            }
            return completionHandler(error)
        }
        
        // break undo grouping
        for textView in self.textViews {
            textView.breakUndoCoalescing()
        }
        
        // read the EditorConfig files for the new location
        let editorConfig = (saveOperation == .saveAsOperation) ? Self.editorConfig(for: url) : self.editorConfig
        
        // format text if needed
        if self.isEditable, let textView = self.textView as? EditorTextView {
            if !saveOperation.isAutosave, editorConfig?.trimTrailingWhitespace ?? UserDefaults.standard[.autoTrimsTrailingWhitespace] {
                textView.trimTrailingWhitespace()
            }
            
            // -> Changing the text ends the composition in the input method.
            if editorConfig?.insertFinalNewline == true, !textView.hasMarkedText() {
                textView.insertFinalLineEnding()
            }
        }
        
        // apply save panel options
        if let saveOptions {
            self.isExecutable = saveOptions.isExecutable
        }
        
        // modify place to create the elsewhere backup file to `~/Library/Autosaved Information/`
        var url = url
        if saveOperation == .autosaveElsewhereOperation, self.fileURL != nil, self.autosavedContentsFileURL == nil {
            url = Self.autosaveElsewhereURL(for: url)
        }
        
        // obtain the additional file attributes to save while the saving process remains on the main thread (2025-04, macOS 15)
        let additionalFileAttributes = self.additionalFileAttributes(for: saveOperation)
        self.lastAdditionalFileAttributes.withLock { $0 = additionalFileAttributes }
        
        self.saveFile(to: url, ofType: typeName, for: saveOperation) { [unowned self, url] error in
            let data = self.pendingFileData.withLock { value in
                defer { value = nil }
                return value
            }
            if error != nil {
                return completionHandler(error)
            }
            
            // store file data in order to check the file content identity in `presentedItemDidChange()`
            if saveOperation.updatesDocumentFile {
                assert(data != nil)
                self.fileData.withLock { $0 = data }
            }
            
            // apply the EditorConfig settings for the new location
            if saveOperation == .saveAsOperation {
                self.editorConfig = editorConfig
            }
            
            // apply syntax that is inferred from the filename or the shebang
            if saveOperation == .saveAsOperation,
               let syntaxName = SyntaxManager.shared.settingName(documentName: url.lastPathComponent, content: self.textStorage.string)
            {
                // -> Due to the async-saving, self.textStorage can be changed from the actual saved content.
                //    But we don't care about that.
                // -> The fileURL has already updated to the new one.
                self.setSyntax(name: syntaxName)
            }
            
            self.finishSaving(data: data, for: saveOperation, completionHandler: completionHandler)
        }
    }
    
    
    override nonisolated func writeSafely(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType) throws {
        
        try super.writeSafely(to: url, ofType: typeName, for: saveOperation)
        
        if saveOperation != .autosaveElsewhereOperation {
            // set/remove flag for vertical text orientation
            // -> Need to set it directly to the file instead of providing it in `additionalFileAttributes(for:)`
            //    to remove the existing attribute.
            if UserDefaults.standard[.savesTextOrientation] {
                try? url.setExtendedAttribute(data: self.isVerticalText ? Data([1]) : nil, for: ExtendedFileAttributeName.verticalText)
            }
            
            guard saveOperation.updatesDocumentFile else { return }
            
            // get the latest file attributes
            do {
                let attributes = try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))  // FILE_ACCESS
                let fileAttributes = FileAttributes(dictionary: attributes)
                self.continueAsynchronousWorkOnMainActor {
                    self.fileAttributes = fileAttributes
                    self.isExecutable = fileAttributes.permissions.user.contains(.execute)
                }
            } catch {
                Logger.app.error("Failed reading attributes of the saved file: \(error)")
            }
        }
    }
    
    
    override nonisolated func fileAttributesToWrite(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType, originalContentsURL absoluteOriginalContentsURL: URL?) throws -> [String: Any] {
        
        try super.fileAttributesToWrite(to: url, ofType: typeName, for: saveOperation, originalContentsURL: absoluteOriginalContentsURL)
            .merging(self.lastAdditionalFileAttributes.withLock(\.self)) { _, new in new }
    }
    
    
    override func runModalSavePanel(for saveOperation: NSDocument.SaveOperationType, delegate: Any?, didSave didSaveSelector: Selector?, contextInfo: UnsafeMutableRawPointer?) {
        
        // hook the end of the save panel session to invalidate the save options
        // -> Otherwise, the options for a canceled panel would be applied to a subsequent save operation.
        let context = DelegateContext(delegate: delegate, selector: didSaveSelector, contextInfo: contextInfo)
        
        super.runModalSavePanel(for: saveOperation, delegate: self, didSave: #selector(document(_:didSave:contextInfo:)), contextInfo: bridgeWrapped(context))
    }
    
    
    override func prepareSavePanel(_ savePanel: NSSavePanel) -> Bool {
        
        savePanel.allowsOtherFileTypes = true
        
        // workaround the issue that NSDocument cannot resolve the file extension
        // from a dynamic UTType, falling back to .txt (2026-03, macOS 26)
        if let type = self.fileType.flatMap(UTType.init) {
            savePanel.allowedContentTypes.append(type)
            
            // prioritize the user's preferred extension
            if self.fileURL == nil, let fileExtension = self.syntaxController.syntax.fileMap.extensions?.first {
                savePanel.nameFieldStringValue = savePanel.nameFieldStringValue.deletingPathExtension + ".\(fileExtension)"
            }
        }
        
        // set accessory view
        let saveOptions = SaveOptions(isExecutable: self.isExecutable)
        self.saveOptions = saveOptions
        let accessory = SavePanelAccessory(options: saveOptions).padding()
        let accessoryView = NSHostingView(rootView: accessory)
        accessoryView.sizingOptions = .intrinsicContentSize
        savePanel.accessoryView = accessoryView
        
        return true
    }
    
    
    override func canClose(withDelegate delegate: Any, shouldClose shouldCloseSelector: Selector?, contextInfo: UnsafeMutableRawPointer?) {
        
        // suppress save dialog if the content is empty and not saved explicitly
        suppression: if self.isDraft || self.fileURL == nil, self.textStorage.string.isEmpty {
            // delete autosaved file if exists
            // -> An engineer at Apple told there is no need to wrap the file access here with NSFileCoordinator (2023-06).
            if let fileURL = self.fileURL {
                do {
                    try FileManager.default.removeItem(at: fileURL)  // FILE_ACCESS
                } catch {
                    Logger.app.error("Failed empty file deletion: \(error)")
                    break suppression
                }
            }
            
            // tell the document can be closed; then, no need to invoke super anymore
            DelegateContext(delegate: delegate, selector: shouldCloseSelector, contextInfo: contextInfo).perform(from: self, flag: true)
            return
        }
        
        if self.hasUnautosavedChanges, !self.allowsLossySaving, !self.canBeConverted() {
            let alert = NSAlert()
            alert.messageText = String(
                localized: "DocumentClosingAlert.message",
                defaultValue: "Do you want to save the changes made to the document “\(self.displayName!)”?",
                comment: "refer to Apple’s translation in AppKit.framework"
            ) + "\n" + LossyEncodingError(encoding: self.fileEncoding).localizedDescription
            alert.informativeText = String(
                localized: "DocumentClosingAlert.lossyEncoding.informativeText",
                defaultValue: "Your changes will be lost if you don’t save them. Incompatible characters will be replaced or removed when you save.",
                comment: "For the first sentence, refer to Apple’s translation in AppKit.framework. For the latter one, refer to the DocumentSavingError.lossyEncoding.recoverySuggestion.")
            alert.addButton(withTitle: String(
                localized: "DocumentSavingError.lossyEncoding.recoveryOption.save",
                defaultValue: "Save Available Text"))
            alert.addButton(withTitle: String(localized: "Action.dontSave.label", defaultValue: "Don’t Save"))
            alert.addButton(withTitle: String(localized: .cancel))
            alert.buttons[1].hasDestructiveAction = true
            alert.window.identifier = .contentDependentAlert
            
            Task {
                let returnCode = if let window = self.windowForSheet {
                    await alert.beginSheetModal(for: window)
                } else {
                    alert.runModal()
                }
                
                switch returnCode {
                    case .alertFirstButtonReturn:  // Save
                        self.allowsLossySaving = true
                        super.canClose(withDelegate: delegate, shouldClose: shouldCloseSelector, contextInfo: contextInfo)
                    case .alertSecondButtonReturn:  // Don't Save
                        // tell the document can be closed without saving
                        DelegateContext(delegate: delegate, selector: shouldCloseSelector, contextInfo: contextInfo)
                            .perform(from: self, flag: true)
                    default:  // Cancel (or the sheet was dismissed programmatically)
                        DelegateContext(delegate: delegate, selector: shouldCloseSelector, contextInfo: contextInfo)
                            .perform(from: self, flag: false)
                }
            }
            return
        }
        
        super.canClose(withDelegate: delegate, shouldClose: shouldCloseSelector, contextInfo: contextInfo)
    }
    
    
    override func close() {
        
        super.close()
        
        self.syntaxUpdateObserver = nil
        self.textStorageObserver?.cancel()
        self.defaultObservers.removeAll()
        self.counter.cancel()
        self.gitChangeScanner.cancel()
        self.syntaxController.cancel()
        self.urlDetector?.cancel()
        self.lineEndingScanner.cancel()
    }
    
    
    override func printOperation(withSettings printSettings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation {
        
        // -> A document in a folder window has no view controller while another document is displayed.
        guard let viewController = self.viewController else { throw CocoaError(.featureUnsupported) }
        
        let defaults = UserDefaults.standard
        let options = PrintTextView.Options(
            lineHeight: defaults[.lineHeight],
            enablesHangingIndent: defaults[.enablesHangingIndent],
            hangingIndentWidth: defaults[.hangingIndentWidth],
            shownInvisible: defaults.shownInvisible,
            autoLinkDetection: defaults[.autoLinkDetection]
        )
        
        // create printView
        let textStorage = NSTextStorage(string: self.textStorage.string)
        // take over the links already detected in the editor
        // -> The detection below doesn't finish in time when printing without the print panel.
        self.textStorage.enumerateAttribute(.link, in: self.textStorage.range) { value, range, _ in
            guard let value else { return }
            textStorage.addAttribute(.link, value: value, range: range)
        }
        let printView = PrintTextView(textStorage: textStorage, lineEndingScanner: self.lineEndingScanner, info: self.printingDocumentInfo, options: options)
        if let selectedRanges = self.textView?.selectedRanges {
            printView.selectedRanges = selectedRanges
        }
        
        printView.setLayoutOrientation(viewController.verticalLayoutOrientation ? .vertical : .horizontal)
        printView.baseWritingDirection = viewController.writingDirection
        printView.tabWidth = viewController.tabWidth
        printView.ligature = self.textView?.ligature ?? .standard
        printView.font = viewController.font?.withSize(UserDefaults.standard[.printFontSize])
        
        if let highlights = self.textStorage.layoutManagers.first?.syntaxHighlights(), !highlights.isEmpty {
            printView.layoutManager?.apply(highlights: highlights, theme: nil, in: printView.string.range)
        }
        
        // detect URLs manually (2019-05, macOS 10.14).
        // -> TextView links all URLs in the printed PDF, even if the auto URL detection is disabled,
        //    but then, multiline URLs over a page break would be broken. (cf. #958)
        Task { try? await textStorage.linkURLs() }
        
        // create print operation
        let printInfo = self.printInfo.copy() as! NSPrintInfo
        PrintPanelAccessoryController.applyDefaultSettings(to: printInfo)
        printInfo[.printsInvisibles] = viewController.showsInvisibles
        printInfo[.printsLineNumbers] = viewController.showsLineNumber
        printInfo.dictionary().addEntries(from: printSettings)
        let printOperation = NSPrintOperation(view: printView, printInfo: printInfo)
        printOperation.showsProgressPanel = true
        
        let accessoryController: PrintPanelAccessoryController = NSStoryboard(name: "PrintPanelAccessory", bundle: nil).instantiateInitialController()!
        
        // setup print panel
        printOperation.printPanel.addAccessoryController(accessoryController)
        printOperation.printPanel.options.formUnion([.showsPaperSize, .showsOrientation, .showsScaling])
        if printView.selectedRanges.count == 1, !printView.selectedRange.isEmpty {
            printOperation.printPanel.options.formUnion(.showsPrintSelection)
        }
        
        return printOperation
    }
    
    
    override var printInfo: NSPrintInfo {
        
        get {
            let printInfo = super.printInfo
            
            printInfo.isHorizontallyCentered = false  // important for vertical orientation
            printInfo.isVerticallyCentered = false
            printInfo.leftMargin = PrintTextView.margin.left
            printInfo.rightMargin = PrintTextView.margin.right
            printInfo.topMargin = PrintTextView.margin.top
            printInfo.bottomMargin = PrintTextView.margin.bottom
            
            return printInfo
        }
        
        set {
            super.printInfo = newValue
        }
    }
    
    
    override func updateChangeCount(_ change: NSDocument.ChangeType) {
        
        // [caution] Despite lack of the `nonisolated` label, this method can be called
        //           from a background thread when the document is reopened with unsaved contents.
        
        DispatchQueue.syncOnMain {
            self.isTransient = false
        }
        
        super.updateChangeCount(change)
        
        DispatchQueue.syncOnMain {
            NotificationCenter.default.post(DidUpdateChangeMessage(), subject: self)
        }
    }
    
    
    override func updateChangeCount(withToken changeCountToken: Any, for saveOperation: NSDocument.SaveOperationType) {
        
        // [caution] Despite lack of the `nonisolated` label, this method can be called
        //           from a background thread in async-saving.
        
        // This method updates the values in the .isDocumentEdited and .hasUnautosavedChanges properties.
        super.updateChangeCount(withToken: changeCountToken, for: saveOperation)
        
        DispatchQueue.syncOnMain {
            NotificationCenter.default.post(DidUpdateChangeMessage(), subject: self)
        }
    }
    
    
    override func updateUserActivityState(_ userActivity: NSUserActivity) {
        
        super.updateUserActivityState(userActivity)
        
        let selectedRanges = self.selectedRanges.withLock(\.self)
        
        if !selectedRanges.isEmpty {
            userActivity.addUserInfoEntries(from: [
                UserActivityInfo.selectedRanges.key: selectedRanges.map(NSStringFromRange),
            ])
        }
    }
    
    
    override func restoreUserActivityState(_ userActivity: NSUserActivity) {
        
        super.restoreUserActivityState(userActivity)
        
        if let textView = self.textView,
           let ranges = (userActivity.userInfo?[UserActivityInfo.selectedRanges.key] as? [String])?
            .map(NSRangeFromString),
           let upperBound = ranges.map(\.upperBound).max(),
           upperBound <= textView.string.length
        {
            textView.selectedRanges = ranges as [NSValue]
            textView.scrollRangeToVisible(textView.selectedRange)
            self.updateSelectedRanges(ranges)
        }
    }
    
    
    override nonisolated func attemptRecovery(fromError error: any Error, optionIndex recoveryOptionIndex: Int, delegate: Any?, didRecoverSelector: Selector?, contextInfo: UnsafeMutableRawPointer?) {
        
        guard let error = error as? DocumentSavingError else {
            return super.attemptRecovery(fromError: error, optionIndex: recoveryOptionIndex, delegate: delegate, didRecoverSelector: didRecoverSelector, contextInfo: contextInfo)
        }
        
        nonisolated(unsafe) let context = DelegateContext(delegate: delegate, selector: didRecoverSelector, contextInfo: contextInfo)
        
        switch recoveryOptionIndex {
            case 0:  // == Save
                // -> The document is regarded as saved when recovered.
                DispatchQueue.syncOnMain {
                    error.retryHandler { error in
                        if let error {
                            self.presentErrorAsSheet(error) { context.perform(flag: $0) }
                        } else {
                            context.perform(flag: true)
                        }
                    }
                }
                return
            case 1:  // == Show Incompatible Characters
                Task(priority: .userInitiated) {
                    await self.showWarningInspector()
                }
            case 2:  // == Cancel
                break
            default:
                preconditionFailure()
        }
        
        context.perform(flag: false)
    }
    
    
    // MARK: Protocols
    
    override nonisolated func presentedItemDidChange() {
        
        // [caution] DO NOT invoke `super.presentedItemDidChange()` that reverts document automatically if autosavesInPlace is enabled.
//        super.presentedItemDidChange()
        
        let strategy = UserDefaults.standard[.documentConflictOption]
        
        guard strategy != .ignore else { return }
        
        // check if the file content were changed from the stored file data
        let fileModificationDate = self.fileModificationDate
        let didChange: Bool
        let modificationDate: Date?
        do {
            (didChange, modificationDate) = try self.checkFileContentsDidChange()
        } catch {
            Logger.app.error("Error on checking document file change: \(error.localizedDescription)")
            return
        }
        
        guard didChange else {
            // update the document's fileModificationDate for a workaround (2014-03)
            // -> Otherwise, an alert shows up when the user saves the file.
            //    The modification date can also go backward, for example, when a cloud-storage
            //    client adjusts it to the server-side value after uploading (issue #2100).
            if let modificationDate,
               modificationDate != fileModificationDate,
               self.fileModificationDate == fileModificationDate  // check no save operation has intervened
            {
                self.fileModificationDate = modificationDate
            }
            return
        }
        
        // notify about external file update
        self.continueAsynchronousWorkOnMainActor {
            switch strategy {
                case .ignore:
                    fatalError()
                case .notify:
                    self.showUpdatedByExternalProcessAlert()
                case .revert:
                    self.revert()
            }
        }
    }
    
    
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        
        switch item.action {
            case #selector(changeEncoding(_:)):
                if let item = item as? NSMenuItem {
                    item.state = (item.representedObject as? FileEncoding == self.fileEncoding) ? .on : .off
                }
                
            case #selector(changeLineEnding(_:)):
                if let item = item as? NSMenuItem {
                    item.state = (item.tag == self.lineEnding.index) ? .on : .off
                }
                return self.isEditable
                
            case #selector(changeSyntax(_:)):
                if let item = item as? NSMenuItem, let name = item.representedObject as? String {
                    let isSelected = name == self.syntaxName
                    item.state = isSelected ? .on : .off
                    item.isHidden = (!isSelected &&
                                     item.tag != SyntaxMenuTag.recentItem.rawValue &&
                                     UserDefaults.standard[.hiddenSyntaxes].contains(name))
                }
                
            case #selector(toggleEditable):
                if let item = item as? NSMenuItem {
                    item.title = self.isEditable
                        ? String(localized: "Prevent Editing", table: "MainMenu", comment: "verb; menu item")
                        : String(localized: "Allow Editing", table: "MainMenu", comment: "verb; menu item")
                    if #unavailable(macOS 27) {
                        item.image = self.isEditable
                            ? NSImage(systemSymbolName: "pencil.slash", accessibilityDescription: nil)
                            : NSImage(systemSymbolName: "pencil", accessibilityDescription: nil)
                    }
                    
                } else if let item = item as? StatableToolbarItem {
                    item.toolTip = self.isEditable
                        ? String(localized: "Toolbar.editable.tooltip.off",
                                 defaultValue: "Prevent the document from being edited", table: "Document")
                        : String(localized: "Toolbar.editable.tooltip.on",
                                 defaultValue: "Allow editing the document", table: "Document")
                    item.state = self.isEditable ? .off : .on
                }
                
            default: break
        }
        
        return super.validateUserInterfaceItem(item)
    }
    
    
    /// Opens an existing document file (alternative method for `init(contentsOf:ofType:)`).
    ///
    /// - Parameter url: The URL of the opening file.
    nonisolated func didMakeDocumentForExistingFile(url: URL) {
        
        // [caution] This method may be called from a background thread due to concurrent-opening.
        // -> This method won't be invoked on Resume. (2015-01)
        
        Task {
            await ScriptManager.shared.dispatch(event: .documentOpened, document: self.objectSpecifier)
        }
    }
    
    
    // MARK: Public Methods
    
    /// The view controller represents document.
    var viewController: DocumentViewController? {
        
        (self.windowController?.contentViewController as? WindowContentViewController)?.documentViewController
    }
    
    
    /// The text view currently focused.
    var textView: NSTextView? {
        
        self.viewController?.focusedTextView
    }
    
    
    /// All editor text views in the window.
    var textViews: [NSTextView] {
        
        self.viewController?.textViews ?? []
    }
    
    
    /// The document information to display in printed headers and footers.
    var printingDocumentInfo: PrintTextView.DocumentInfo {
        
        // -> Because the last *edited* date is not recorded anywhere, use `.now` if the document was modified since the last save.
        PrintTextView.DocumentInfo(
            name: self.displayName,
            filePath: self.fileURL?.pathAbbreviatingWithTilde,
            lastModifiedDate: self.hasUnautosavedChanges ? .now : self.fileModificationDate,
            syntaxName: self.syntaxName
        )
    }
    
    
    /// Saves the prepared content to disk.
    ///
    /// - Parameters:
    ///   - url: The destination URL.
    ///   - typeName: The document type.
    ///   - saveOperation: The AppKit save operation.
    ///   - completionHandler: The handler called with the result of writing the file.
    func saveFile(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType, completionHandler: @escaping (any Error?) -> Void) {
        
        // workaround the issue that invoking the async version super blocks the save process
        // (2022, macOS 12-27 + Xcode 13-27, FB11203469).
        // To reproduce the issue:
        //     1. Make a document unsaved ("Edited" status in the window subtitle).
        //     2. Open the save panel once and cancel it.
        //     3. Quit the application.
        //     4. Then, the application hangs up.
        super.save(to: url, ofType: typeName, for: saveOperation, completionHandler: completionHandler)
    }
    
    
    /// Completes a successful save operation.
    ///
    /// - Parameters:
    ///   - data: The file content written to disk.
    ///   - operation: The original document save operation.
    ///   - completionHandler: The handler called when saving finishes.
    func finishSaving(data: Data?, for operation: NSDocument.SaveOperationType, completionHandler: @escaping (any Error?) -> Void) {
        
        if !operation.isAutosave {
            Task {
                await ScriptManager.shared.dispatch(event: .documentSaved, document: self.objectSpecifier)
            }
        }
        completionHandler(nil)
    }
    
    
    /// Updates the current selection ranges without touching AppKit views off the main thread.
    ///
    /// - Parameter ranges: The selected ranges.
    func updateSelectedRanges(_ ranges: [NSRange]) {
        
        self.selectedRanges.withLock { $0 = ranges }
        
        self.userActivity?.needsSave = true
    }
    
    
    /// Checks if the content can be converted in the given encoding without loss of information.
    ///
    /// - Parameter fileEncoding: The text encoding to test, or `nil` to test with the current file encoding.
    /// - Returns: `true` if the content can be encoded in encoding without loss of information; otherwise, `false`.
    func canBeConverted(to fileEncoding: FileEncoding? = nil) -> Bool {
        
        self.textStorage.string.canBeConverted(to: (fileEncoding ?? self.fileEncoding).encoding)
    }
    
    
    /// Reinterprets the document file with the desired encoding.
    ///
    /// - Parameter encoding: The text encoding to read.
    func reinterpret(encoding: String.Encoding) throws(ReinterpretationError) {
        
        // do nothing if given encoding is the same as current one
        if encoding == self.fileEncoding.encoding { return }
        
        guard let fileURL = self.fileURL else { throw .noFile }
        
        // reinterpret
        self.readingEncoding.withLock { $0 = encoding }
        do {
            try self.revert(toContentsOf: fileURL, ofType: self.fileType!)
        } catch {
            self.readingEncoding.withLock { $0 = nil }
            throw .reinterpretationFailed(encoding)
        }
    }
    
    
    /// Changes the text encoding and registers the process to the undo manager.
    ///
    /// - Parameters:
    ///   - fileEncoding: The text encoding to change with.
    func changeEncoding(to fileEncoding: FileEncoding) {
        
        assert(Thread.isMainThread)
        
        guard fileEncoding != self.fileEncoding else { return }
        
        guard self.isEditable else {
            return self.presentErrorAsSheet(DocumentError.notEditable)
        }
        
        // register undo
        if let undoManager = self.undoManager {
            undoManager.registerUndo(withTarget: self) { [currentFileEncoding = self.fileEncoding, shouldSaveEncodingXattr = self.shouldSaveEncodingXattr] target in
                target.fileEncoding = currentFileEncoding
                target.shouldSaveEncodingXattr = shouldSaveEncodingXattr
                target.allowsLossySaving = false
                
                // register redo
                target.undoManager?.registerUndo(withTarget: target) { target in
                    target.changeEncoding(to: fileEncoding)
                }
            }
            undoManager.setActionName(String(localized: "Encoding to “\(fileEncoding.localizedName)”",
                                             table: "MainMenu", comment: "undo action name"))
        }
        
        // update encoding
        self.fileEncoding = fileEncoding
        self.shouldSaveEncodingXattr = true
        self.allowsLossySaving = false
    }
    
    
    /// Change line endings and register the process to the undo manager.
    ///
    /// - Parameter lineEnding: The line ending type to change with.
    func changeLineEnding(to lineEnding: LineEnding) {
        
        assert(Thread.isMainThread)
        assert(self.isEditable)
        
        guard
            self.isEditable,
            lineEnding != self.lineEnding || !self.lineEndingScanner.inconsistentLineEndings.isEmpty
        else { return }
        
        // register undo
        if let undoManager = self.undoManager {
            undoManager.registerUndo(withTarget: self) { [currentLineEnding = self.lineEnding, string = self.textStorage.string] target in
                target.replaceLineEndings(with: string)
                target.lineEnding = currentLineEnding
                
                // register redo
                target.undoManager?.registerUndo(withTarget: target) { target in
                    target.changeLineEnding(to: lineEnding)
                }
            }
            undoManager.setActionName(String(localized: "Line Endings to \(lineEnding.label)",
                                             table: "MainMenu", comment: "undo action name"))
        }
        
        // update line ending
        self.lineEnding = lineEnding
        
        // update line endings in text storage
        let string = self.textStorage.string.replacingLineEndings(with: lineEnding)
        self.replaceLineEndings(with: string)
    }
    
    
    /// Changes the syntax to one with the given name.
    ///
    /// - Parameters:
    ///   - name: The name of the syntax to change with.
    func setSyntax(name: String) {
        
        let syntax: Syntax
        do {
            syntax = try SyntaxManager.shared.setting(name: name)
        } catch {
            return self.presentErrorAsSheet(error)
        }
        
        guard name != self.syntaxName || syntax != self.syntaxController.syntax else {
            self.synchronizeFileType()
            return
        }
        
        SyntaxManager.shared.noteRecentSetting(name: name)
        
        // update
        self.syntaxController.update(syntax: syntax, name: name)
        self.syntaxName = name
        self.synchronizeFileType()
        
        self.invalidateMode()
        self.invalidateRestorableState()
    }
    
    
    /// Discards save panel options so canceled choices do not affect subsequent saves.
    func invalidateSaveOptions() {
        
        self.saveOptions = nil
    }
    
    
    // MARK: Action Messages
    
    /// Changes the document text encoding with sender's tag.
    @IBAction func changeEncoding(_ sender: NSMenuItem) {
        
        guard let fileEncoding = sender.representedObject as? FileEncoding else { return assertionFailure() }
        
        self.askChangingEncoding(to: fileEncoding)
    }
    
    
    /// Changes the line ending with sender's tag.
    @IBAction func changeLineEnding(_ sender: NSMenuItem) {
        
        guard let lineEnding = LineEnding.allCases[safe: sender.tag] else { return assertionFailure() }
        
        self.changeLineEnding(to: lineEnding)
    }
    
    
    /// Changes the syntax.
    @IBAction func changeSyntax(_ sender: NSMenuItem) {
        
        guard let name = sender.representedObject as? String else { return assertionFailure() }
        
        self.setSyntax(name: name)
    }
    
    
    /// Toggles the state of the read-only mode.
    @IBAction func toggleEditable(_ sender: Any?) {
        
        self.isEditable.toggle()
    }
    
    
    // MARK: Private Methods
    
    /// Updates syntax according to the given filename and shebang when renaming the document.
    ///
    /// The current syntax is kept if the old filename corresponds to the same syntax, because the user may have chosen another one.
    ///
    /// - Parameters:
    ///   - filename: The new filename.
    ///   - oldFilename: The filename before renaming.
    private func invalidateSyntax(filename: String, oldFilename: String) {
        
        let content = self.textStorage.string
        
        guard
            let syntaxName = SyntaxManager.shared.settingName(documentName: filename, content: content),
            syntaxName != SyntaxManager.shared.settingName(documentName: oldFilename, content: content)
        else { return }
        
        self.setSyntax(name: syntaxName)
    }
    
    
    /// Updates `fileType` to follow the actual filename for saved documents, or the syntax for unsaved ones.
    private func synchronizeFileType() {
        
        let fileExtension: String? = if let fileURL {
            fileURL.lastPathComponent.pathExtension
        } else {
            self.syntaxController.syntax.fileMap.extensions?.first
        }
        let type = fileExtension.flatMap { UTType(filenameExtension: $0) } ?? .plainText
        
        guard self.fileType != type.identifier else { return }
        
        self.fileType = type.identifier
    }
    
    
    /// Reads the EditorConfig files that apply to the given file.
    ///
    /// - Parameters:
    ///   - fileURL: The location of the document file.
    /// - Returns: The settings, or `nil` if the user doesn’t apply them.
    private nonisolated static func editorConfig(for fileURL: URL) -> EditorConfig? {
        
        guard UserDefaults.standard[.prefersEditorConfig] else { return nil }
        
        // -> The sandbox allows reading the files only in the folders the user allowed or opened.
        let scopeURLs = DispatchQueue.syncOnMain { FolderAccessManager.shared.scopeURLs(for: fileURL) }
        let accessingURLs = scopeURLs.filter { $0.startAccessingSecurityScopedResource() }
        defer {
            for url in accessingURLs {
                url.stopAccessingSecurityScopedResource()
            }
        }
        
        return EditorConfig(for: fileURL)
    }
    
    
    /// Creates a unique file URL for `autosavedContentsFileURL` to use in Autosave Elsewhere.
    ///
    /// Let the content backup in `~/Library/Autosaved Information/` directory,
    /// since the default backup URL for the Save Elsewhere is the same directory as the fileURL,
    /// which doesn't work in a Sandbox environment.
    ///
    /// - Parameter url: The original saving URL.
    /// - Returns: A file URL.
    private nonisolated static func autosaveElsewhereURL(for url: URL) -> URL {
        
        var baseFileName = url.deletingPathExtension().lastPathComponent
            .replacing(/^\./, with: "", maxReplacements: 1)  // avoid file to be hidden
        
        // append a unique string to avoid overwriting another backup file with the same filename
        let identifierSuffix = " (\(UUID().uuidString))"
        let maxBaseByteCount = max(Int(NAME_MAX) - (identifierSuffix + "." + url.pathExtension).utf8.count, 0)
        while baseFileName.utf8.count > maxBaseByteCount {
            baseFileName.removeLast()
        }
        let fileName = baseFileName + identifierSuffix
        
        return try! URL(for: .autosavedInformationDirectory, in: .userDomainMask, create: true)
            .appending(component: fileName)
            .appendingPathExtension(url.pathExtension)
    }
    
    
    /// Collects the additional file attributes on the main thread to use in `fileAttributesToWrite(to:ofType:for:originalContentsURL)`.
    ///
    /// - Parameter saveOperation: The save operation.
    /// - Returns: The file attributes.
    private final func additionalFileAttributes(for saveOperation: NSDocument.SaveOperationType) -> [String: any Sendable] {
        
        var attributes: [String: any Sendable] = [:]
        
        // give the execute permission if user requested
        // -> The existing file keeps its permissions, which another process may have changed.
        if self.isExecutable, saveOperation == .saveAsOperation || saveOperation == .saveToOperation {
            var permissions = self.fileAttributes?.permissions ?? FilePermissions(mask: 0o644)  // ???: Is the default permission really always 644?
            permissions.user.insert(.execute)
            attributes[FileAttributeKey.posixPermissions] = permissions.mask
        }
        
        // save document state to the extended file attributes
        // -> Save ExtendedFileAttributeName.verticalText at `super.writeSafely(to:ofType:for:)`
        //     since the xattr already set to the file cannot remove at this point. (2024-06)
        var xattrs: [String: Data] = [:]
        if self.shouldSaveEncodingXattr {
            xattrs[ExtendedFileAttributeName.encoding] = self.fileEncoding.encoding.xattrEncodingData
        }
        if self.suppressesInconsistentLineEndingAlert {
            xattrs[ExtendedFileAttributeName.allowLineEndingInconsistency] = Data([1])
        }
        if !xattrs.isEmpty {
            attributes[FileAttributeKey.extendedAttributes] = xattrs
        }
        
        return attributes
    }
    
    
    /// Invalidates the save options when the save panel session started in `runModalSavePanel(for:delegate:didSave:contextInfo:)` ended.
    ///
    /// - Parameters:
    ///   - document: The document that was saved or not.
    ///   - didSave: Whether the document was saved.
    ///   - contextInfo: The original delegate context wrapped in `runModalSavePanel(for:delegate:didSave:contextInfo:)`.
    @objc private func document(_ document: NSDocument, didSave: Bool, contextInfo: UnsafeRawPointer) {
        
        self.invalidateSaveOptions()
        
        // manually invoke the original delegate
        let context: DelegateContext = bridgeUnwrapped(contextInfo)
        context.perform(from: document, flag: didSave)
    }
    
    
    /// Transfers the file information to UI.
    private func applyContentToWindow() {
        
        guard let viewController = self.viewController else { return }
        
        // update view
        if self.isVerticalText {
            viewController.verticalLayoutOrientation = true
        }
        
        // show alert if line endings are inconsistent
        if !self.lineEndingScanner.inconsistentLineEndings.isEmpty, !self.isBrowsingVersions {
            self.showInconsistentLineEndingAlert()
        }
    }
    
    
    /// Checks whether the on-disk file content has changed since last read.
    ///
    /// - Note: This method must be invoked from within the document's serialized file access.
    ///
    /// - Returns: A boolean whether the file did change and the content modification date if available.
    private nonisolated func checkFileContentsDidChange() throws -> (Bool, Date?) {
        
        guard var fileURL = self.fileURL else { throw CocoaError(.fileReadNoSuchFile) }
        
        let fileModificationDate = self.fileModificationDate
        
        fileURL.removeCachedResourceValue(forKey: .contentModificationDateKey)
        
        // check if the file content was changed from the stored file data
        var didChange = false
        var modificationDate: Date?
        var coordinationError: NSError?
        var readingError: any Error?
        NSFileCoordinator(filePresenter: self).coordinate(readingItemAt: fileURL, options: .withoutChanges, error: &coordinationError) { newURL in  // FILE_ACCESS
            do {
                // ignore if file's modificationDate is the same as document's modificationDate
                modificationDate = try newURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                guard modificationDate != fileModificationDate else { return }
                
                // check if file content was changed from the stored or pending saved file data
                // -> Obtain the stored data here because a save operation can finish while waiting for the coordinated reading.
                let data = try Data(contentsOf: newURL)
                let pendingFileData = self.pendingFileData.withLock(\.self)
                let fileData = self.fileData.withLock(\.self)
                didChange = (data != fileData && data != pendingFileData)
            } catch {
                readingError = error
            }
        }
        if let error = coordinationError ?? readingError {
            throw error
        }
        
        return (didChange, modificationDate)
    }
    
    
    /// Updates the `fileModificationDate` property when the file has been touched
    /// by another process without changing its content.
    ///
    /// - Note:
    ///   The date change is normally adopted in `presentedItemDidChange()`,
    ///   but the invocation can be delayed or even skipped, such as for files on network volumes (issue #2100).
    private func invalidateFileModificationDate() {
        
        guard
            self.fileModificationDate != nil,
            let (didChange, modificationDate) = try? self.checkFileContentsDidChange(),
            !didChange,
            let modificationDate,
            modificationDate != self.fileModificationDate
        else { return }
        
        self.fileModificationDate = modificationDate
    }
    
    
    /// Replaces the entire content with the given string that differs only in line endings,
    /// keeping the selections, insertion points, and their anchors in the text views on the same characters.
    ///
    /// - Parameters:
    ///   - string: The string to replace with, consisting of the same lines as the current content.
    private func replaceLineEndings(with string: String) {
        
        let scanner = self.lineEndingScanner
        let textViews = self.textViews
        let length = self.textStorage.length
        let lineCount = scanner.lineEndings.count
        
        // convert the selections to line-based locations, which do not depend on the line ending lengths
        let selections = textViews.map { textView in
            let ranges = (textView.rangesForUserTextChange ?? textView.selectedRanges)
                .map(\.rangeValue)
                .map { (scanner.lineLocation(at: $0.lowerBound), scanner.lineLocation(at: $0.upperBound)) }
            let origins = (textView as? any MultiCursorEditing)?.selectionOrigins
                .map { scanner.lineLocation(at: min($0, length)) }
            
            return (ranges: ranges, origins: origins)
        }
        
        self.textStorage.replaceCharacters(in: self.textStorage.range, with: string)
        
        // -> The scanner has already updated its line endings for the new content.
        assert(scanner.lineEndings.count == lineCount)
        
        for (textView, selection) in zip(textViews, selections) {
            textView.selectedRanges = selection.ranges
                .map { NSRange(scanner.characterIndex(at: $0)..<scanner.characterIndex(at: $1)) }
                .uniqued as [NSValue]
            
            // keep the anchors for subsequent selection modifications
            if let textView = textView as? any MultiCursorEditing, let origins = selection.origins {
                textView.selectionOrigins = origins.map(scanner.characterIndex(at:))
            }
        }
    }
    
    
    /// Interactively changes the document's text encoding.
    ///
    /// - Parameters:
    ///   - fileEncoding: The text encoding to change.
    ///   - completionHandler: The closure called after the interaction finishes.
    func askChangingEncoding(to fileEncoding: FileEncoding, completionHandler: @escaping () -> Void = { }) {
        
        assert(Thread.isMainThread)
        
        guard fileEncoding != self.fileEncoding else {
            completionHandler()
            return
        }
        
        // change encoding immediately if there is nothing to worry about
        if self.fileURL == nil || self.textStorage.string.isEmpty {
            self.changeEncoding(to: fileEncoding)
            completionHandler()
            return
        }
        
        // change encoding interactively
        self.performActivity(withSynchronousWaiting: false) { [unowned self] activityCompletionHandler in
            let finishActivity = {
                completionHandler()
                activityCompletionHandler()
            }
            
            // ask whether just change the encoding or reinterpret document file
            let alert = NSAlert()
            alert.messageText = String(localized: "EncodingChangeAlert.message",
                                       defaultValue: "Text encoding change")
            alert.informativeText = String(localized: "EncodingChangeAlert.informativeText",
                                           defaultValue: "Do you want to convert or reinterpret this document using “\(fileEncoding.localizedName)”?",
                                           comment: "%@ is an encoding name")
            alert.addButton(withTitle: String(localized: "EncodingChangeAlert.button.convert",
                                              defaultValue: "Convert", comment: "verb; button"))
            alert.addButton(withTitle: String(localized: "EncodingChangeAlert.button.reinterpret",
                                              defaultValue: "Reinterpret", comment: "verb; button"))
            alert.addButton(withTitle: String(localized: .cancel))
            alert.helpAnchor = "howto_change_encoding"
            alert.showsHelp = true
            alert.window.identifier = .contentDependentAlert
            
            guard let documentWindow = self.windowForSheet else {
                finishActivity()
                assertionFailure()
                return
            }
            
            Task {
                let returnCode = await alert.beginSheetModal(for: documentWindow)
                switch returnCode {
                    case .alertFirstButtonReturn:  // = Convert
                        if !self.canBeConverted(to: fileEncoding) {
                            let error = LossyEncodingError(encoding: fileEncoding)
                            self.presentErrorAsSheet(error) { [unowned self] didRecover in
                                if didRecover {
                                    self.changeEncoding(to: fileEncoding)
                                    self.showWarningInspector()
                                }
                                finishActivity()
                            }
                            return
                        }
                        self.changeEncoding(to: fileEncoding)
                        finishActivity()
                        
                    case .alertSecondButtonReturn:  // = Reinterpret
                        // ask whether discard unsaved changes
                        if self.isDocumentEdited {
                            let alert = NSAlert()
                            alert.messageText = String(localized: "UnsavedReinterpretationAlert.message",
                                                       defaultValue: "The document has unsaved changes.")
                            alert.informativeText = String(localized: "UnsavedReinterpretationAlert.informativeText",
                                                           defaultValue: "Are you sure you want to discard your changes and reopen the document using “\(fileEncoding.localizedName)”?", comment: "%@ is an encoding name")
                            alert.addButton(withTitle: String(localized: .cancel))
                            alert.addButton(withTitle: String(localized: "UnsavedReinterpretationAlert.button.discard",
                                                              defaultValue: "Discard Changes",
                                                              comment: "refer to Apple’s translation"))
                            alert.buttons.last?.hasDestructiveAction = true
                            alert.window.identifier = .contentDependentAlert
                            
                            let returnCode = await alert.beginSheetModal(for: documentWindow)
                            
                            guard returnCode == .alertSecondButtonReturn else {  // = Discard Changes
                                finishActivity()
                                return
                            }
                        }
                        
                        // reinterpret
                        do {
                            try self.reinterpret(encoding: fileEncoding.encoding)
                            finishActivity()
                        } catch {
                            NSSound.beep()
                            self.presentErrorAsSheet(error) { _ in finishActivity() }
                        }
                        
                    default:  // = Cancel (or the sheet was dismissed programmatically)
                        finishActivity()
                }
            }
        }
    }
    
    
    /// Displays an alert about inconsistent line endings.
    private func showInconsistentLineEndingAlert() {
        
        guard
            !self.isInconsistentLineEndingAlertPending,
            !UserDefaults.standard[.suppressesInconsistentLineEndingAlert],
            !self.suppressesInconsistentLineEndingAlert
        else { return }
        
        // avoid queuing the same alert twice
        // -> The `makeWindowControllers()` can be invoked multiple times for the same presentation,
        //    for example, when the window restoration and the reopening coincide at the launch.
        self.isInconsistentLineEndingAlertPending = true
        
        self.performActivity(withSynchronousWaiting: false) { [unowned self] activityCompletionHandler in
            guard let documentWindow = self.windowForSheet else {
                self.isInconsistentLineEndingAlertPending = false
                activityCompletionHandler()
                assertionFailure()
                return
            }
            
            let isEditable = self.isEditable
            
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = String(localized: "InconsistentLineEndingAlert.message",
                                       defaultValue: "The document has inconsistent line endings.")
            alert.informativeText = isEditable
                ? String(localized: "InconsistentLineEndingAlert.informativeText",
                         defaultValue: "Do you want to convert all line endings to \(self.lineEnding.label), the most common line ending in this document?")
                : String(localized: "InconsistentLineEndingAlert.informativeText.notEditable",
                         defaultValue: "The most common line ending in this document is \(self.lineEnding.label).")
            if self.isEditable {
                alert.addButton(withTitle: String(localized: "InconsistentLineEndingAlert.button.convert",
                                                  defaultValue: "Convert", comment: "verb; button"))
            }
            alert.addButton(withTitle: String(localized: "InconsistentLineEndingAlert.button.review",
                                              defaultValue: "Review", comment: "verb; button"))
            alert.addButton(withTitle: String(localized: "InconsistentLineEndingAlert.button.ignore",
                                              defaultValue: "Ignore", comment: "verb; button"))
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = String(localized: "InconsistentLineEndingAlert.suppressionButton",
                                                    defaultValue: "Don’t ask again for this document",
                                                    comment: "verb; checkbox; refer to Apple’s translation of “Don’t ask again”")
            alert.helpAnchor = "inconsistent_line_endings"
            alert.showsHelp = true
            alert.window.identifier = .contentDependentAlert
            
            Task {
                let returnCode = await alert.beginSheetModal(for: documentWindow)
                if alert.suppressionButton?.state == .on {
                    self.suppressesInconsistentLineEndingAlert = true
                    self.invalidateRestorableState()
                    
                    // save xattr
                    if let fileURL = self.fileURL {
                        var error: NSError?
                        NSFileCoordinator(filePresenter: self).coordinate(writingItemAt: fileURL, options: .contentIndependentMetadataOnly, error: &error) { newURL in  // FILE_ACCESS
                            try? newURL.setExtendedAttribute(data: Data([1]), for: ExtendedFileAttributeName.allowLineEndingInconsistency)
                        }
                    }
                }
                
                switch (returnCode, isEditable) {
                    case (.alertFirstButtonReturn, true):  // == Convert
                        self.changeLineEnding(to: self.lineEnding)
                    case (.alertSecondButtonReturn, true),
                         (.alertFirstButtonReturn, false):  // == Review
                        self.showWarningInspector()
                    default:  // == Ignore (or the sheet was dismissed programmatically)
                        break
                }
                
                self.isInconsistentLineEndingAlertPending = false
                activityCompletionHandler()
            }
        }
    }
    
    
    /// Displays an alert about file modification by an external process.
    private func showUpdatedByExternalProcessAlert() {
        
        // avoid queuing the same alert twice
        guard !self.isExternalUpdateAlertPending else { return }
        
        self.isExternalUpdateAlertPending = true
        
        self.performActivity(withSynchronousWaiting: false) { [unowned self] activityCompletionHandler in
            guard let documentWindow = self.windowForSheet else {
                self.isExternalUpdateAlertPending = false
                activityCompletionHandler()
                assertionFailure()
                return
            }
            
            let alert = NSAlert()
            alert.messageText = self.isDocumentEdited
                ? String(localized: "UpdatedByExternalProcessAlert.message.edited",
                         defaultValue: "The file has been changed by another application. There are also unsaved changes in CotEditor.")
                : String(localized: "UpdatedByExternalProcessAlert.message",
                         defaultValue: "The file has been changed by another application.",
                         comment: "refer to Apple’s translation")
            alert.informativeText = String(localized: "UpdatedByExternalProcessAlert.informativeText",
                                           defaultValue: "Do you want to keep CotEditor’s version or update it to the modified version?",
                                           comment: "version refers to the document’s contents")
            alert.addButton(withTitle: String(localized: "UpdatedByExternalProcessAlert.button.keep",
                                              defaultValue: "Keep CotEditor’s Version",
                                              comment: "verb; button; version refers to the document’s contents"))
            alert.addButton(withTitle: String(localized: "UpdatedByExternalProcessAlert.button.update",
                                              defaultValue: "Update", comment: "verb; button"))
            
            // mark the alert as critical in order to interrupt other sheets already attached
            if documentWindow.attachedSheet != nil {
                alert.alertStyle = .critical
            }
            alert.window.identifier = .contentDependentAlert
            
            Task {
                let returnCode = await alert.beginSheetModal(for: documentWindow)
                switch returnCode {
                    case .alertFirstButtonReturn:  // == Keep
                        // adopt the file modification date to avoid being asked again about the same change
                        if let modificationDate = try? self.checkFileContentsDidChange().1 {
                            self.fileModificationDate = modificationDate
                        }
                        
                        // mark as unsaved because the content differs from the file even after undoing all changes
                        self.updateChangeCount(.changeReadOtherContents)
                        self.updateChangeCount(.changeDone)
                    case .alertSecondButtonReturn:  // == Revert
                        self.revert()
                    default:  // The sheet was dismissed programmatically.
                        break
                }
                
                self.isExternalUpdateAlertPending = false
                activityCompletionHandler()
            }
        }
    }
    
    
    /// Updates the receiver's mode based on the current syntax.
    private func invalidateMode() {
        
        self.mode = ModeManager.shared.mode(for: self.syntaxName)
    }
    
    
    /// Opens the Warnings inspector pane in the document window.
    private func showWarningInspector() {
        
        (self.windowController?.contentViewController as? WindowContentViewController)?.showInspector(pane: .warnings)
    }
}


// MARK: Editor Selection

private extension TextDocument {
    
    typealias EditorSelection = [[NSValue]]
    
    
    /// The current selection in the text views, or `nil` if no text view exists.
    var editorSelection: EditorSelection {
        
        self.textViews.map(\.selectedRanges)
    }
    
    
    /// Applies the previous selection to the text views by taking diff into account.
    ///
    /// - Parameter state: The selection snapshot to apply.
    func restoreEditorSelection(_ state: EditorSelection) {
        
        guard
            !state.isEmpty,
            state.count == self.textViews.count,
            self.textStorage.length > 0
        else { return }
        
        let length = self.textStorage.length
        
        for (textView, selectedRanges) in zip(self.textViews, state) where !selectedRanges.isEmpty {
            textView.selectedRanges = selectedRanges
                .map(\.rangeValue)
                .map { NSRange(min($0.lowerBound, length)..<min($0.upperBound, length)) }
                .uniqued as [NSValue]
        }
    }
}


// MARK: - Private Extensions

private extension NSUserInterfaceItemIdentifier {
    
    /// The identifier for alert sheets asking questions that depend on the current document contents.
    static let contentDependentAlert = NSUserInterfaceItemIdentifier("contentDependentAlert")
}


// MARK: - Errors

private enum DocumentError: LocalizedError {
    
    case notEditable
    
    
    var errorDescription: String? {
        
        switch self {
            case .notEditable:
                String(localized: "DocumentError.notEditable.description",
                       defaultValue: "The document is not editable.")
        }
    }
    
    
    var recoverySuggestion: String? {
        
        switch self {
            case .notEditable:
                String(localized: "DocumentError.notEditable.recoverySuggestion",
                       defaultValue: "To make changes to the document, allow editing first.")
        }
    }
    
    
    var helpAnchor: String? {
        
        switch self {
            case .notEditable:
                "howto_readonly"
        }
    }
}


enum ReinterpretationError: LocalizedError {
    
    case noFile
    case reinterpretationFailed(String.Encoding)
    
    
    var errorDescription: String? {
        
        switch self {
            case .noFile:
                String(localized: "ReinterpretationError.noFile.description",
                       defaultValue: "The document doesn’t have a file to reinterpret.")
                
            case .reinterpretationFailed(let encoding):
                String(localized: "ReinterpretationError.reinterpretationFailed.description",
                       defaultValue: "The document couldn’t be reinterpreted using the text encoding “\(String.localizedName(of: encoding)).”")
        }
    }
    
    
    var recoverySuggestion: String? {
        
        switch self {
            case .noFile:
                nil
                
            case .reinterpretationFailed:
                String(localized: "ReinterpretationError.reinterpretationFailed.recoverySuggestion",
                       defaultValue: "The document may have been saved using a different text encoding, or it may not be a text file.")
        }
    }
}


struct LossyEncodingError: LocalizedError, RecoverableError {
    
    var encoding: FileEncoding
    
    
    var errorDescription: String? {
        
        String(localized: "LossyEncodingError.description",
               defaultValue: "The document contains characters incompatible with “\(self.encoding.localizedName).”")
    }
    
    
    var recoverySuggestion: String? {
        
        String(localized: "LossyEncodingError.recoverySuggestion",
               defaultValue: "Incompatible characters will be replaced or removed when you save. Do you want to change the text encoding and review the incompatible characters?")
    }
    
    
    var recoveryOptions: [String] {
        
        [String(localized: "LossyEncodingError.recoveryOption.change", defaultValue: "Change Encoding", comment: "verb; button"),
         String(localized: .cancel)]
    }
    
    
    func attemptRecovery(optionIndex recoveryOptionIndex: Int) -> Bool {
        
        (recoveryOptionIndex == 0)
    }
}


private struct DocumentSavingError: LocalizedError, CustomNSError {
    
    enum Code {
        
        case lossyEncoding(FileEncoding)
    }
    
    
    static let errorDomain: String = "CotEditor.DocumentSavingError"
    
    var code: Code
    var attempter: TextDocument
    var retryHandler: @MainActor (_ completionHandler: @escaping (any Error?) -> Void) -> Void
    
    
    var errorDescription: String? {
        
        switch self.code {
            case .lossyEncoding(let fileEncoding):
                LossyEncodingError(encoding: fileEncoding).errorDescription
        }
    }
    
    
    var failureReason: String? {
        
        // shown when an autosave failed
        self.errorDescription
    }
    
    
    var recoverySuggestion: String? {
        
        String(localized: "DocumentSavingError.lossyEncoding.recoverySuggestion",
               defaultValue: "Incompatible characters will be replaced or removed when you save. Do you want to save anyway?",
               comment: "“save anyway” is the standard phrase in macOS. Refer to Apple’s translation.")
    }
    
    
    var recoveryOptions: [String] {
        
        switch self.code {
            case .lossyEncoding:
                [String(localized: "DocumentSavingError.lossyEncoding.recoveryOption.save",
                        defaultValue: "Save Available Text", comment: "verb; button"),
                 String(localized: "DocumentSavingError.lossyEncoding.recoveryOption.review",
                        defaultValue: "Review Incompatible Characters", comment: "verb; button"),
                 String(localized: .cancel)]
        }
    }
    
    
    var errorUserInfo: [String: Any] {
        
        [
            NSRecoveryAttempterErrorKey: self.attempter,
            NSLocalizedDescriptionKey: self.errorDescription!,
            NSLocalizedFailureErrorKey: self.failureReason!,
            NSLocalizedRecoverySuggestionErrorKey: self.recoverySuggestion!,
            NSLocalizedRecoveryOptionsErrorKey: self.recoveryOptions,
        ]
    }
}
