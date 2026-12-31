//
//  EditorTextView.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by nakamuxu on 2005-03-30.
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
import Defaults
import Invisible
import LineEnding
import Shortcut
import SyntaxFormat
import StringUtils
import TextEditing

private extension NSAttributedString.Key {
    
    static let autoBalancedClosingBracket = NSAttributedString.Key("autoBalancedClosingBracket")
}


extension NotificationCenter.MessageIdentifier where Self == NotificationCenter.BaseMessageIdentifier<EditorTextView.DidLiveChangeSelectionMessage> {
    
    static var didLiveChangeSelection: Self { .init() }
}


// MARK: -

final class EditorTextView: NSTextView, CurrentLineHighlighting, MultiCursorEditing {
    
    @MainActor protocol Delegate: AnyObject {
        
        func editorTextView(_ textView: EditorTextView, readDroppedURLs URLs: [URL]) -> Bool
    }
    
    
    // MARK: Notification Messages
    
    struct DidBecomeFirstResponderMessage: NotificationCenter.MainActorMessage {
        
        typealias Subject = EditorTextView
        
        var subjectIdentifier: ObjectIdentifier
    }
    
    
    struct DidLiveChangeSelectionMessage: NotificationCenter.MainActorMessage {
        
        typealias Subject = EditorTextView
    }
    
    
    // MARK: Private Types
    
    private enum SerializationKey {
        
        static let font = "font"
        static let scale = "scale"
        static let tabWidth = "tabWidth"
        static let insertionLocations = "insertionLocations"
    }
    
    
    // MARK: Public Properties
    
    var lineEnding: LineEnding = .lf
    
    var theme: Theme?  { didSet { self.applyTheme() } }
    
    var isAutomaticSymbolBalancingEnabled = false
    var isAutomaticCompletionEnabled = false
    var isAutomaticIndentEnabled = false
    var isAutomaticPeriodSubstitutionEnabled = false  { didSet { self.invalidateAutomaticPeriodSubstitution() } }
    var isAutomaticTabExpansionEnabled = false
    var isAutomaticWhitespaceTrimmingEnabled = false
    var isApprovedTextChange = false
    var trimsWhitespaceOnlyLines = true
    var indentsWithTabKey = false
    
    var commentDelimiters: Syntax.Comment = Syntax.Comment()
    var commentsOutAfterIndent: Bool = false
    var appendsCommentSpacer: Bool = false
    var quoteDelimiters: [Syntax.PairDelimiter] = []  { didSet { self.invalidateQuotePairs() } }
    var indentTokens: [IndentToken] = []
    var syntaxCompletionWords: [Syntax.CompletionWord] = []
    var completionWordTypes: CompletionWordTypes = []
    
    var showsPageGuide = false  { didSet { self.setNeedsDisplay(self.bounds, avoidAdditionalLayout: true) } }
    var pageGuideColumn: Int = 80  { didSet { self.setNeedsDisplay(self.bounds, avoidAdditionalLayout: true)} }
    var overscrollRate: Double = 0  { didSet { self.invalidateOverscrollRate() } }
    
    var highlightsBraces = false
    var highlightsSelectionInstance = false  { didSet { self.invalidateInstanceHighlights() } }
    var selectionInstanceHighlightDelay: Double = 0.5  // seconds
    
    var highlightsCurrentLines = false  { didSet { self.setNeedsDisplay(self.bounds, avoidAdditionalLayout: true) } }
    var needsUpdateLineHighlight = true {
        
        didSet {
            guard needsUpdateLineHighlight else { return }
            (self.lineHighlightRects + [self.visibleRect]).forEach { self.setNeedsDisplay($0, avoidAdditionalLayout: true) }
        }
    }
    var lineHighlightRects: [NSRect] = []
    private(set) var lineHighlightColor: NSColor?
    
    var insertionLocations: [Int] = []  { didSet { self.needsUpdateInsertionIndicators = true } }
    var selectionOrigins: [Int] = []
    var insertionIndicators: [NSTextInsertionIndicator] = []
    private(set) var isPerformingRectangularSelection = false
    
    // for Scaling extension
    var initialMagnificationScale: CGFloat = 0
    var deferredMagnification: CGFloat = 0
    
    var customSurroundPair: Pair<String>?
    var numberingRule: NumberingRule = .init()
    
    var accessibilityHelpProvider: (() -> String?)?
    
    
    // MARK: Private Properties
    
    private static let textContainerInset = NSSize(width: 4, height: 6)
    
    private let minimumNonContiguousLayoutLength = 5_000_000
    private let maximumInitialContiguousLayoutLength = 200_000
    private let minimumAutomaticCompletionLength = 3
    private let automaticCompletionDelay: TimeInterval = 0.25
    
    private let textFinder = TextFinder()
    
    private var quotePairRules: [QuotePairRule] = []
    private var matchingSymbolPairs: [SymbolPair]  { SymbolPair.braces + self.quotePairRules.map(\.pair) }
    private var isTypingPairedQuotes = false
    
    private var mouseDownPoint: NSPoint = .zero
    private var needsUpdateInsertionIndicators = false
    
    private lazy var overscrollResizingDebouncer = Debouncer { [weak self] in self?.invalidateOverscrollRate() }
    
    private var textHighlightColor: NSColor = .accent
    private var instanceHighlightTask: Task<Void, any Error>?
    
    private var isShowingCompletion = false
    private var partialCompletionWord: String?
    private lazy var completionDebouncer = Debouncer { [weak self] in self?.performCompletion() }
    
    private lazy var trimTrailingWhitespaceTask = Debouncer { [weak self] in
        guard let self, !self.hasMarkedText() else { return }
        self.trimTrailingWhitespace(keepingEditingPoint: true)
    }
    
    private var fontObservers: Set<DefaultsObservation> = []
    private var windowOpacityObserver: NSKeyValueObservation?
    private var keyStateObservers: [any NSObjectProtocol] = []
    private var undoObserver: any NSObjectProtocol?
    
    
    // MARK: Lifecycle
    
    required init(frame frameRect: NSRect = .zero, textStorage: NSTextStorage, lineEndingScanner: LineEndingScanner) {
        
        let textContainer = TextContainer()
        textContainer.widthTracksTextView = true
        // -> Avoid the default finite container height clipping large wrapped layouts (2026-05, macOS 26.4).
        textContainer.size.height = .greatestFiniteMagnitude
        
        let layoutManager = LayoutManager(lineEndingScanner: lineEndingScanner)
        textStorage.addLayoutManager(layoutManager)
        layoutManager.addTextContainer(textContainer)
        
        super.init(frame: frameRect, textContainer: textContainer)
        
        self.identifier = NSUserInterfaceItemIdentifier("EditorTextView")
        
        self.textFinder.client = self
        
        // set layout values (wraps lines)
        self.maxSize = .infinite
        self.isHorizontallyResizable = false
        self.isVerticallyResizable = true
        self.autoresizingMask = .width
        self.textContainerInset = Self.textContainerInset
        
        layoutManager.allowsNonContiguousLayout = textStorage.length > self.maximumInitialContiguousLayoutLength
        
        layoutManager.tabWidth = self.tabWidth
        textContainer.tabWidth = self.tabWidth
        
        // set NSTextView behaviors
        self.allowsUndo = true
        self.isRichText = false
        self.allowedWritingToolsResultOptions = .plainText
        self.linkTextAttributes?.removeValue(forKey: .foregroundColor)
    }
    
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        
        fatalError("init(coder:) has not been implemented")
    }
    
    
    override func encodeRestorableState(with coder: NSCoder, backgroundQueue queue: OperationQueue) {
        
        super.encodeRestorableState(with: coder, backgroundQueue: queue)
        
        coder.encode(self.font, forKey: SerializationKey.font)
        coder.encode(Double(self.scale), forKey: SerializationKey.scale)
        coder.encode(self.tabWidth, forKey: SerializationKey.tabWidth)
        coder.encode(self.insertionLocations, forKey: SerializationKey.insertionLocations)
    }
    
    
    override func restoreState(with coder: NSCoder) {
        
        super.restoreState(with: coder)
        
        if let font = coder.decodeObject(of: NSFont.self, forKey: SerializationKey.font),
           font != self.font
        {
            self.font = font
        }
        
        let scale = coder.decodeDouble(forKey: SerializationKey.scale)
        if scale != 1, scale > 0 {
            self.scale = scale
        }
        
        let tabWidth = coder.decodeInteger(forKey: SerializationKey.tabWidth)
        if tabWidth > 0 {
            self.tabWidth = tabWidth
        }
        
        if let insertionLocations = (coder.decodeArrayOfObjects(ofClass: NSNumber.self, forKey: SerializationKey.insertionLocations) as? [Int])?
            .filter({ $0 <= self.string.length }),
           !insertionLocations.isEmpty
        {
            self.insertionLocations = insertionLocations
        }
    }
    
    
    // MARK: Text View Methods
    
    override var textContainerOrigin: NSPoint {
        
        // append inset only to the bottom for overscroll
        NSPoint(x: super.textContainerOrigin.x, y: Self.textContainerInset.height)
            .offsetBy(dy: (self.layoutOrientation == .vertical) ? self.bounds.minY.rounded() : 0)
    }
    
    
    override var rangesForUserTextChange: [NSValue]? {
        
        // -> Sorting is costly with a lot of selections, and this is invoked on every draw.
        guard !self.insertionLocations.isEmpty else { return self.selectedRanges }
        
        // use sub-insertion points also for multi-text editing
        return self.insertionRanges as [NSValue]
    }
    
    
    override var isEditable: Bool {
        
        didSet {
            self.invalidateInsertionIndicatorDisplayMode()
        }
    }
    
    
    override func accessibilityHelp() -> String? {
        
        self.accessibilityHelpProvider?() ?? super.accessibilityHelp()
    }
    
    
    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        
        // workaround the issue that NSTextView fixes the attributes and lists the links in the entire text to hit-test (2026-12, macOS 27)
        let hitsLink = MainActor.assumeIsolated {
            let range = self.accessibilityRange(for: point)
            
            return range.length > 0
                && !self.isLargeDocument
                && self.textStorage?.attribute(.link, at: range.location, effectiveRange: nil) != nil
        }
        
        return hitsLink ? super.accessibilityHitTest(point) : self
    }
    
    
    override func becomeFirstResponder() -> Bool {
        
        guard super.becomeFirstResponder() else { return false }
        
        NotificationCenter.default.post(DidBecomeFirstResponderMessage(subjectIdentifier: ObjectIdentifier(self)), subject: self)
        
        defer {
            self.invalidateInsertionIndicatorDisplayMode()
            self.invalidateAutomaticPeriodSubstitution()
        }
        
        return true
    }
    
    
    override func resignFirstResponder() -> Bool {
        
        guard super.resignFirstResponder() else { return false }
        
        // -> The receiver is still the first responder of the window at this point.
        self.invalidateInsertionIndicatorDisplayMode(isResigning: true)
        self.invalidateAutomaticPeriodSubstitution(isResigning: true)
        
        return true
    }
    
    
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        
        super.viewWillMove(toWindow: newWindow)
        
        // -> `resignFirstResponder()` is not invoked when the focused view is removed from the window.
        self.invalidateAutomaticPeriodSubstitution(isResigning: true)
    }
    
    
    override func viewDidMoveToWindow() {
        
        super.viewDidMoveToWindow()
        
        // apply theme to window when attached
        if let window = self.window as? DocumentWindow, let theme = self.theme {
            window.contentBackgroundColor = theme.background.color
        }
        
        if let window {
            // apply window opacity
            self.windowOpacityObserver = window.observe(\.isOpaque, options: [.initial, .new]) { [unowned self] _, change in
                guard let new = change.newValue else { return }
                MainActor.assumeIsolated { [unowned self] in
                    self.drawsBackground = new
                    self.enclosingScrollView?.drawsBackground = new
                }
            }
            
            // observe key window state for insertion points drawing and automatic period substitution
            self.keyStateObservers.forEach(NotificationCenter.default.removeObserver)
            self.keyStateObservers = [
                NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [unowned self] _ in
                    MainActor.assumeIsolated { [unowned self] in
                        self.invalidateInsertionIndicatorDisplayMode()
                        self.invalidateAutomaticPeriodSubstitution()
                    }
                },
                NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [unowned self] _ in
                    MainActor.assumeIsolated { [unowned self] in
                        self.invalidateInsertionIndicatorDisplayMode()
                        self.invalidateAutomaticPeriodSubstitution(isResigning: true)
                    }
                },
            ]
            
            // observe text edits to update the style of the text restored by undo/redo
            self.undoObserver.map(NotificationCenter.default.removeObserver)
            self.undoObserver = NotificationCenter.default.addObserver(forName: NSTextStorage.willProcessEditingNotification, object: self.textStorage, queue: .main) { [unowned self] _ in
                MainActor.assumeIsolated { [unowned self] in
                    if let undoManager = self.undoManager, undoManager.isUndoing || undoManager.isRedoing {
                        self.normalizeTextStyle()
                    }
                }
            }
        } else {
            self.keyStateObservers.forEach(NotificationCenter.default.removeObserver)
            self.keyStateObservers.removeAll()
            self.undoObserver.map(NotificationCenter.default.removeObserver)
            self.undoObserver = nil
            self.windowOpacityObserver = nil
            self.instanceHighlightTask?.cancel()
            self.instanceHighlightTask = nil
        }
    }
    
    
    override func setFrameSize(_ newSize: NSSize) {
        
        let oldSize = self.frame.size
        
        super.setFrameSize(newSize)
        
        guard newSize != oldSize else { return }
        
        if !self.inLiveResize {
            self.overscrollResizingDebouncer.schedule()
        }
        
        self.needsUpdateInsertionIndicators = true
        self.needsUpdateLineHighlight = true
    }
    
    
    override func resize(withOldSuperviewSize oldSize: NSSize) {
        
        super.resize(withOldSuperviewSize: oldSize)
        
        // update the overscroll amount also when only the visible area is resized, such as by splitting the editor
        if !self.inLiveResize {
            self.overscrollResizingDebouncer.schedule()
        }
    }
    
    
    override func viewDidEndLiveResize() {
        
        super.viewDidEndLiveResize()
        
        self.overscrollResizingDebouncer.schedule()
        self.updateTextTouchBarItems()
    }
    
    
    override func updateTextTouchBarItems() {
        
        // skip updates during live resize to avoid the performance issue in #971,
        // then perform a single update in `viewDidEndLiveResize()` (2026-03, macOS 26.3, FB7399413)
        guard !self.inLiveResize else { return }
        
        super.updateTextTouchBarItems()
    }
    
    
    override func mouseDown(with event: NSEvent) {
        
        self.mouseDownPoint = self.convert(event.locationInWindow, from: nil)
        self.isPerformingRectangularSelection = event.modifierFlags.contains(.option)
        self.needsUpdateInsertionIndicators = true  // to draw dummy indicator for proper one while selecting
        
        let selectedRange = self.selectedRange.isEmpty ? self.selectedRange : nil
        
        super.mouseDown(with: event)
        
        // -> After `super.mouseDown(with:)` is actually the timing of `mouseUp(with:)`,
        //    which doesn't work in NSTextView subclasses. (2019-01, macOS 10.14)
        
        guard let window = self.window else { return assertionFailure() }
        
        let pointInWindow = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        let point = self.convert(pointInWindow, from: nil)
        let isDragged = (point != self.mouseDownPoint)
        
        // restore the first empty insertion if it seems to disappear
        if event.modifierFlags.contains(.command),
           !self.selectedRange.isEmpty,
           let selectedRange,
           selectedRange.isEmpty,
           !self.selectedRange.contains(selectedRange.location),
           self.selectedRange.upperBound != selectedRange.location
        {
            self.insertionLocations = (self.insertionLocations + [selectedRange.location]).sorted()
        }
        
        // add/remove insertion point at clicked point
        if event.modifierFlags.contains(.command), event.clickCount == 1, !isDragged {
            self.modifyInsertionPoint(at: point)
        }
        
        self.isPerformingRectangularSelection = false
    }
    
    
    override func keyDown(with event: NSEvent) {
        
        let bindings = KeyBindingManager.shared.textKeyBindings
        
        guard
            bindings.isCustomized,
            !self.hasMarkedText(),
            !self.isShowingCompletion
        else { return super.keyDown(with: event) }
        
        switch bindings.action(for: event, layoutOrientation: self.layoutOrientation) {
            case .perform(let command):
                self.doCommand(by: command.action)
            case .suppress:
                break
            case nil:
                super.keyDown(with: event)
        }
    }
    
    
    /// The Esc key is pressed.
    override func cancelOperation(_ sender: Any?) {
        
        // exit multi-cursor mode
        if self.hasMultipleInsertions {
            self.selectedRange = self.insertionRanges.first!
            self.scrollRangeToVisible(self.selectedRange)
            return
        }
        
        // -> NSTextView doesn't implement `cancelOperation(_:)`. (macOS 10.14)
    }
    
    
    override func didChangeText() {
        
        super.didChangeText()
        
        self.invalidateNonContiguousLayout()
        
        self.needsUpdateLineHighlight = true
        
        self.instanceHighlightTask?.cancel()
        
        if self.isAutomaticWhitespaceTrimmingEnabled {
            self.trimTrailingWhitespaceTask.schedule(delay: .seconds(3))
        }
    }
    
    
    override func insertText(_ string: Any, replacementRange: NSRange) {
        
        // do not use this method for programmatic insertion.
        
        let plainString = String(anyString: string)!
        
        // enter multi-cursor editing
        let insertionRanges = self.insertionRanges
        if insertionRanges.count > 1 {
            self.insertText(plainString, replacementRanges: insertionRanges)
            return
        }
        
        // balance brackets and quotes
        if self.isAutomaticSymbolBalancingEnabled, replacementRange.isEmpty {
            // just move cursor if the automatically inserted closing bracket is already typed (#2121)
            if self.rangeForUserTextChange.isEmpty,
               self.matchingSymbolPairs.contains(where: { String($0.end) == plainString }),
               plainString.unicodeScalars.first == self.string.character(after: self.rangeForUserTextChange),
               self.textStorage?.attribute(.autoBalancedClosingBracket, at: self.selectedRange.location, effectiveRange: nil) as? Bool == true
            {
                self.textStorage?.removeAttribute(.autoBalancedClosingBracket, range: NSRange(location: self.selectedRange.location, length: 1))
                self.selectedRange.location += 1
                return
            }
            
            // with opening symbol input
            if let pair = self.matchingSymbolPairs.first(where: { String($0.begin) == plainString }) {
                // wrap selection with brackets if some text is selected
                if !self.rangeForUserTextChange.isEmpty {
                    self.surroundSelections(begin: String(pair.begin), end: String(pair.end))
                    return
                }
                
                // insert a bracket pair if the insertion point is not in a word
                if self.string.character(after: self.rangeForUserTextChange).map(CharacterSet.alphanumerics.contains) != true,
                   !(pair.begin == pair.end &&
                     self.string.character(before: self.rangeForUserTextChange).map(CharacterSet.alphanumerics.contains) == true)  // for "
                {
                    // raise a flag to adjust the cursor later in `handleTextCheckingResults(_:forRange:types:options:orthography:wordCount:)`
                    // -> The smart quote substitution replaces both double and single quotation marks.
                    if self.isAutomaticQuoteSubstitutionEnabled, pair.begin == "\"" || pair.begin == "'" {
                        self.isTypingPairedQuotes = true
                    }
                    
                    super.insertText(String(pair.begin) + String(pair.end), replacementRange: replacementRange)
                    self.setSelectedRangesWithUndo([NSRange(location: self.selectedRange.location - 1, length: 0)])
                    self.textStorage?.addAttribute(.autoBalancedClosingBracket, value: true,
                                                   range: NSRange(location: self.selectedRange.location, length: 1))
                    return
                }
            }
        }
        
        // smart outdent with certain symbols
        if self.isAutomaticIndentEnabled, replacementRange.isEmpty,
           let deletionRange = self.string.rangeForSmartOutdent(with: plainString, indentWidth: self.tabWidth, tokens: self.indentTokens, in: self.rangeForUserTextChange)
        {
            self.setSelectedRangesWithUndo(self.selectedRanges.map(\.rangeValue))
            self.selectedRange = deletionRange
            self.deleteBackward(nil)
        }
        
        super.insertText(plainString, replacementRange: replacementRange)
        
        // auto completion
        if self.isAutomaticCompletionEnabled {
            if !self.hasMarkedText(),
               self.rangeForUserCompletion.length >= self.minimumAutomaticCompletionLength
            {
                self.completionDebouncer.schedule(delay: .seconds(self.automaticCompletionDelay))
            } else {
                self.completionDebouncer.cancel()
            }
        }
    }
    
    
    override func insertTab(_ sender: Any?) {
        
        // indent with the Tab key
        if self.indentsWithTabKey, !self.rangeForUserTextChange.isEmpty {
            self.indent()
            return
        }
        
        // insert a soft tab
        if self.isAutomaticTabExpansionEnabled,
           let ranges = self.rangesForUserTextChange?.map(\.rangeValue)
        {
            let softTabs = self.string.softTabs(for: ranges, tabWidth: self.tabWidth)
            self.replace(with: softTabs, ranges: ranges, selectedRanges: nil)
            return
        }
        
        super.insertTab(sender)
    }
    
    
    /// The Shift + Tab keys are pressed.
    override func insertBacktab(_ sender: Any?) {
        
        // outdent with the Tab key
        if self.indentsWithTabKey {
            self.outdent()
            return
        }
        
        super.insertBacktab(sender)
    }
    
    
    override func insertNewline(_ sender: Any?) {
        
        guard self.isEditable else { return super.insertNewline(sender) }
        
        // insert newline
        self.insertText(self.lineEnding.string, replacementRange: self.rangeForUserTextChange)
        
        // apply auto indentation
        if self.isAutomaticIndentEnabled {
            self.smartIndent()
        }
    }
    
    
    override func deleteBackward(_ sender: Any?) {
        
        guard self.isEditable else { return super.deleteBackward(sender) }
        
        if self.multipleDelete() { return }
        
        // delete tab
        if self.isAutomaticTabExpansionEnabled,
           let deletionRange = self.string.rangeForSoftTabDeletion(in: self.rangeForUserTextChange, tabWidth: self.tabWidth)
        {
            self.setSelectedRangesWithUndo(self.selectedRanges.map(\.rangeValue))
            self.selectedRange = deletionRange
        }
        
        // balance brackets
        if self.isAutomaticSymbolBalancingEnabled,
           self.rangeForUserTextChange.isEmpty,
           let lastCharacter = self.string.character(before: self.rangeForUserTextChange),
           let nextCharacter = self.string.character(after: self.rangeForUserTextChange),
           self.matchingSymbolPairs.contains(where: { $0.begin == Character(lastCharacter) && $0.end == Character(nextCharacter) }),
           self.textStorage?.attribute(.autoBalancedClosingBracket, at: self.rangeForUserTextChange.location, effectiveRange: nil) as? Bool == true
        {
            self.setSelectedRangesWithUndo(self.selectedRanges.map(\.rangeValue))
            self.selectedRange = NSRange(location: self.rangeForUserTextChange.location - 1, length: 2)
        }
        
        super.deleteBackward(sender)
    }
    
    
    override func cut(_ sender: Any?) {
        
        let insertionRanges = self.insertionRanges
        self.setSelectedRangesWithUndo(insertionRanges)
        
        super.cut(sender)
        
        guard insertionRanges.count > 1 else { return }
        
        // keep insertion points after cut
        let ranges = insertionRanges.enumerated()
            .map { insertionRanges[..<$0.offset].reduce(into: $0.element.location) { $0 -= $1.length } }
            .map { NSRange(location: $0, length: 0) }
        
        guard let set = self.prepareForSelectionUpdate(ranges) else { return }
        
        self.selectedRanges = set.selectedRanges
        self.insertionLocations = set.insertionLocations
    }
    
    
    override func handleTextCheckingResults(_ results: [NSTextCheckingResult], forRange range: NSRange, types checkingTypes: NSTextCheckingTypes, options: [NSSpellChecker.OptionKey: Any] = [:], orthography: NSOrthography, wordCount: Int) {
        
        let selectedRange = self.selectedRange
        
        super.handleTextCheckingResults(results, forRange: range, types: checkingTypes, options: options, orthography: orthography, wordCount: wordCount)
        
        // move the cursor back into the middle of quotes if the paired closing quote was automatically inserted,
        // because the cursor is automatically moved after the close quote by this method (#1384)
        // -> Verify the movement to preserve user input made before this asynchronous callback.
        if self.isTypingPairedQuotes,
           self.isAutomaticQuoteSubstitutionEnabled,
           selectedRange.isEmpty,
           self.selectedRange.isEmpty,
           self.selectedRange.location == selectedRange.location + 1,
           results.contains(where: { $0.resultType.contains(.quote) && $0.range.upperBound == self.selectedRange.location })
        {
            self.selectedRange.location -= 1
        }
        self.isTypingPairedQuotes = false
    }
    
    
    override var selectedRanges: [NSValue] {
        
        willSet {
            // keep only empty ranges that super may discard for subsequent multi-cursor editing
            // -> The ranges received by `setSelectedRanges(_:affinity:stillSelecting:)` are already sanitized in the NSTextView manner.
            self.insertionLocations = newValue
                .map(\.rangeValue)
                .filter(\.isEmpty)
                .map(\.location)
        }
    }
    
    
    /// Changes selections.
    ///
    /// - Note: Update `insertionLocations` manually when you use this method.
    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting stillSelectingFlag: Bool) {
        
        var ranges = ranges
        
        // interrupt rectangular selection
        if self.isPerformingRectangularSelection {
            if let locations = self.insertionLocations(from: self.mouseDownPoint, candidates: ranges, affinity: affinity) {
                ranges = [NSRange(location: locations[0], length: 0)] as [NSValue]
                self.insertionLocations = Array(locations[1...])
            } else {
                // avoid putting range boundaries across CRLF (2025-12, macOS 26.2, #2000)
                ranges = ranges
                    .map(\.rangeValue)
                    .map((self.string as NSString).safeEndingRange(for:)) as [NSValue]
                self.insertionLocations = []
            }
        }
        
        let currentRanges = self.rangesForUserTextChange ?? self.selectedRanges
        
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelectingFlag)
        
        // remove official selectedRanges from the sub insertion points
        let selectedRanges = self.selectedRanges.map(\.rangeValue)
        self.insertionLocations.removeAll { location in selectedRanges.contains { $0.touches(location) } }
        
        if !self.hasMultipleInsertions {
            let selectedRange = self.selectedRange
            let keepsOrigin = !selectedRange.isEmpty
                && self.selectionOrigins.count == 1
                && self.selectionOrigins.contains { $0 == selectedRange.lowerBound || $0 == selectedRange.upperBound }
            
            // update the selection origin
            // -> Record the origin also in the still-selecting state when the selection is empty
            //    (namely, at a drag start), and keep it as long as it stays at either bound
            //    so that the anchor of a selection made backward remains at the upper bound.
            if !keepsOrigin, selectedRange.isEmpty || !stillSelectingFlag {
                self.selectionOrigins = [selectedRange.location]
            }
        }
        
        self.needsUpdateLineHighlight = true
        
        // invalidate current instance highlights
        if self.highlightsSelectionInstance {
            self.instanceHighlightTask?.cancel()
            if let layoutManager = self.layoutManager, layoutManager.hasTemporaryAttribute(.roundedBackgroundColor) {
                layoutManager.removeTemporaryAttribute(.roundedBackgroundColor, forCharacterRange: self.string.range)
            }
        }
        
        if !stillSelectingFlag, !self.isShowingCompletion {
            // highlight matching symbol
            if self.highlightsBraces {
                self.highlightMatchingSymbol(candidates: SymbolPair.braces)
            }
            
            // update instance highlights
            if self.highlightsSelectionInstance {
                let delay: Duration = .seconds(self.selectionInstanceHighlightDelay)
                self.instanceHighlightTask?.cancel()
                self.instanceHighlightTask = Task { [weak self] in
                    try await Task.sleep(for: delay, tolerance: delay * 0.2)  // debounce
                    try await self?.highlightInstances()
                }
            }
        }
        
        // send notification asynchronously
        // -> `self.selectedRange` may not be updated yet at this timing.
        Task { [weak self] in
            guard let self, self.rangesForUserTextChange ?? self.selectedRanges != currentRanges else { return }
            NotificationCenter.default.post(DidLiveChangeSelectionMessage(), subject: self)
        }
    }
    
    
    /// Sets a single selection.
    override func setSelectedRange(_ charRange: NSRange, affinity: NSSelectionAffinity, stillSelecting stillSelectingFlag: Bool) {
        
        self.insertionLocations.removeAll()
        
        super.setSelectedRange(charRange, affinity: affinity, stillSelecting: stillSelectingFlag)
    }
    
    
    override func selectionRange(forProposedRange proposedCharRange: NSRange, granularity: NSSelectionGranularity) -> NSRange {
        
        guard granularity == .selectByWord else {
            return super.selectionRange(forProposedRange: proposedCharRange, granularity: granularity)
        }
        
        // treat additional specific characters as separator (see `wordRange(at:)` for details)
        var wordRange = self.wordRange(at: proposedCharRange.location)
        if proposedCharRange.length > 1 {
            wordRange.formUnion(self.wordRange(at: proposedCharRange.upperBound - 1))
        }
        
        guard
            proposedCharRange.isEmpty,  // not on expanding selection
            wordRange.length == 1  // clicked character can be a symbol
        else { return wordRange }
        
        let characterIndex = String.Index(utf16Offset: wordRange.lowerBound, in: self.string)
        let clickedCharacter = self.string[characterIndex]
        
        // select (syntax-highlighted) quoted text
        if ["\"", "'", "`"].contains(clickedCharacter),
           let syntaxRange = self.layoutManager?.effectiveRange(of: .syntaxType, at: wordRange.location)
        {
            let syntaxCharacterRange = Range(syntaxRange, in: self.string)!
            let firstSyntaxIndex = syntaxCharacterRange.lowerBound
            let lastSyntaxIndex = self.string.index(before: syntaxCharacterRange.upperBound)
            
            if (firstSyntaxIndex == characterIndex && self.string[firstSyntaxIndex] == clickedCharacter) ||  // begin quote
                (lastSyntaxIndex == characterIndex && self.string[lastSyntaxIndex] == clickedCharacter)  // end quote
            {
                return syntaxRange
            }
        }
        
        // limit the search range around the clicked position to avoid scanning the entire text in a large document
        let nsString = self.string as NSString
        let searchMargin = 50_000
        let lowerBound = max(0, wordRange.lowerBound - searchMargin)
        let upperBound = min(nsString.length, wordRange.upperBound + searchMargin)
        let searchRange = Range(nsString.rangeOfComposedCharacterSequences(for: NSRange(lowerBound..<upperBound)), in: self.string)
        
        if let quoteRange = self.string.rangeOfQuotePair(at: characterIndex, candidates: self.quotePairRules, in: searchRange) {
            return NSRange(quoteRange, in: self.string)
        }
        
        // select inside of brackets
        if let pairRange = self.string.rangeOfSymbolPair(at: characterIndex, candidates: SymbolPair.braces + [.ltgt], in: searchRange) {
            return NSRange(pairRange, in: self.string)
        }
        
        return wordRange
    }
    
    
    override func smartInsert(beforeStringFor pasteString: String, replacing charRangeToReplace: NSRange) -> String? {
        
        // avoid adding a space after an additional word separator when replacing a part of a token, such as `bar` in `foo.bar`
        if !charRangeToReplace.isEmpty,
           !(self.string as NSString).rangeOfCharacter(from: Self.additionalWordSeparators, options: [.anchored, .backwards],
                                                       range: NSRange(0..<charRangeToReplace.lowerBound)).isNotFound
        {
            return nil
        }
        
        return super.smartInsert(beforeStringFor: pasteString, replacing: charRangeToReplace)
    }
    
    
    override func menu(for event: NSEvent) -> NSMenu? {
        
        guard let menu = super.menu(for: event) else { return nil }
        
        // remove unwanted menu items
        menu.items.removeAll { item in
            item.submenu?.items.contains {
                $0.action == #selector(changeLayoutOrientation) ||  // Layout Orientation submenu
                $0.action == #selector(NSFontManager.orderFrontFontPanel)  // Font submenu
            } ?? false
        }
        
        // add "Copy as Rich Text" menu item
        let copyIndex = menu.indexOfItem(withTarget: nil, andAction: #selector(copy(_:)))
        if copyIndex >= 0 {  // -1 == not found
            menu.insertItem(withTitle: String(localized: "Copy as Rich Text", table: "MainMenu", comment: "verb; menu item"),
                            action: #selector(copyWithStyle),
                            keyEquivalent: "",
                            at: copyIndex + 1)
        }
        
        // add "Select All" menu item
        let pasteIndex = menu.indexOfItem(withTarget: nil, andAction: #selector(paste))
        if pasteIndex >= 0 {  // -1 == not found
            menu.insertItem(withTitle: String(localized: "Select All", table: "MainMenu", comment: "verb; menu item"),
                            action: #selector(selectAll),
                            keyEquivalent: "",
                            at: pasteIndex + 1)
        }
        
        // add "Straighten Quotes" menu item in Substitutions submenu
        for case let submenu in menu.items.compactMap(\.submenu) {
            let index = submenu.indexOfItem(withTarget: nil, andAction: Selector(("replaceQuotesInSelection:")))
            
            guard index >= 0 else { continue }  // -1 == not found
            
            submenu.insertItem(withTitle: String(localized: "Straighten Quotes", table: "MainMenu", comment: "verb; menu item"),
                               action: #selector(straightenQuotesInSelection),
                               keyEquivalent: "",
                               at: index + 1)
        }
        
        return menu
    }
    
    
    override var font: NSFont? {
        
        get {
            // make sure to return the font defined by user
            (self.layoutManager as? LayoutManager)?.textFont ?? super.font
        }
        
        set {
            guard let font = newValue else { return }
            
            self.willChangeValue(for: \.font)
            defer {
                self.didChangeValue(for: \.font)
            }
            
            (self.textContainer as? TextContainer)?.spaceWidth = font.width(of: " ")
            
            self.textStorage?.beginEditing()
            
            if let textStorage {
                if font.isFixedPitch {
                    textStorage.addAttribute(.kern, value: 0, range: textStorage.range)
                } else {
                    textStorage.removeAttribute(.kern, range: textStorage.range)
                }
            }
            self.typingAttributes[.kern] = font.isFixedPitch ? 0 : nil
            
            // let LayoutManager keep the set font to avoid an inconsistent line height
            // -> Because NSTextView's .font returns the font used for the first character of .string when it exists,
            //    not the font defined by user but a fallback font is returned through this property
            //    when the set font doesn't have a glyph for the first character.
            (self.layoutManager as? LayoutManager)?.textFont = font
            
            self.invalidateDefaultParagraphStyle()
            
            self.textStorage?.addFont(font)
            
            // set to the super after updating textStorage attributes in `.invalidateDefaultParagraphStyle()`
            // to avoid the strange issue that letters change into undefined after specific characters.
            // Change the font in characters.md to reproduce this issue (2022-05, macOS 12)
            super.font = font
            self.textStorage?.endEditing()
            
            self.typingAttributes[.font] = font
            
            self.invalidateRestorableState()
        }
    }
    
    
    override func changeFont(_ sender: Any?) {
        
        guard
            let fontManager = sender as? NSFontManager,
            let currentFont = self.font,
            let textStorage = self.textStorage
        else { return assertionFailure() }
        
        let font = fontManager.convert(currentFont)
        
        // apply to all text views sharing the same textStorage
        for textView in textStorage.layoutManagers.compactMap(\.firstTextView) {
            textView.font = font
        }
    }
    
    
    override func viewWillDraw() {
        
        super.viewWillDraw()
        
        if self.needsUpdateInsertionIndicators {
            self.updateInsertionIndicators()
            self.needsUpdateInsertionIndicators = false
        }
    }
    
    
    override func drawBackground(in rect: NSRect) {
        
        super.drawBackground(in: rect)
        
        guard let range = self.range(for: rect) else { return }
        
        if self.highlightsCurrentLines {
            self.drawCurrentLine(range: range, in: rect)
        }
        
        self.drawRoundedBackground(range: range, in: rect)
    }
    
    
    override func draw(_ dirtyRect: NSRect) {
        
        super.draw(dirtyRect)
        
        // draw page guide
        if self.showsPageGuide,
           let textContainer = self.textContainer as? TextContainer,
           let spaceWidth = textContainer.spaceWidth
        {
            let column = CGFloat(self.pageGuideColumn)
            let inset = self.textContainerInset.width
            let x = spaceWidth * column + inset + textContainer.lineFragmentPadding + 2  // +2 px for an esthetic adjustment
            let isRTL = (self.baseWritingDirection == .rightToLeft)
            
            let guideRect = NSRect(x: isRTL ? self.bounds.width - x : x,
                                   y: dirtyRect.minY,
                                   width: 1.0,
                                   height: dirtyRect.height)
            
            if guideRect.intersects(dirtyRect), let textColor = self.theme?.text.color {
                let isHighContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
                let guideColor = textColor.withAlphaComponent(isHighContrast ? 0.5 : 0.2)
                
                NSGraphicsContext.saveGraphicsState()
                guideColor.setFill()
                self.centerScanRect(guideRect).intersection(dirtyRect).fill()
                NSGraphicsContext.restoreGraphicsState()
            }
        }
    }
    
    
    override func scrollRangeToVisible(_ range: NSRange) {
        
        // scroll line by line if an arrow key is pressed
        // -> Perform only when the scroll target is nearby the visible area.
        //    Otherwise, the scroll doesn't reach the bottom with command-Down Arrow
        //    in the noncontiguous layout mode. (2018-12, macOS 10.14)
        guard NSEvent.modifierFlags.contains(.numericPad),
              range.upperBound < self.string.length,  // workaround for Command-Down Arrow
              let rect = self.boundingRect(for: range)
        else { return super.scrollRangeToVisible(range) }
        
        super.scrollToVisible(rect)  // move minimum distance
    }
    
    
    override func setLayoutOrientation(_ orientation: NSLayoutManager.TextLayoutOrientation) {
        
        let didChange = orientation != self.layoutOrientation
        
        // -> Need to send KVO notification manually on Swift. (2016-09, macOS 10.12)
        self.willChangeValue(for: \.layoutOrientation)
        super.setLayoutOrientation(orientation)
        self.didChangeValue(for: \.layoutOrientation)
        
        guard didChange else { return }
        
        self.invalidateNonContiguousLayout()
        
        // reset writing direction
        if orientation == .vertical {
            self.baseWritingDirection = .leftToRight
        }
        
        // reset text wrapping width
        if self.wrapsLines {
            let keyPath = (orientation == .vertical) ? \NSSize.height : \NSSize.width
            self.frame.size[keyPath: keyPath] = self.contentAreaSize[keyPath: keyPath]
        }
        
        // update keyboard shortcuts
        NSApp.mainMenu?.updateAll()
    }
    
    
    /// Reads the pasted/dropped item from NSPasteboard (invoked in `performDragOperation(_:)`).
    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        
        // on file drop
        if pboard.name == .drag,
           let urls = pboard.readObjects(forClasses: [NSURL.self]) as? [URL],
           (self.delegate as? any Delegate)?.editorTextView(self, readDroppedURLs: urls) == true
        {
            return true
        }
        
        // paste a single string to all insertion points
        if pboard.name == .general,
           pboard.types?.contains(.multipleTextSelection) == false,
           let string = pboard.string(forType: .string),
           let ranges = self.rangesForUserTextChange?.map(\.rangeValue),
           ranges.count > 1,
           string.rangeOfCharacter(from: .newlines) == nil
        {
            return self.insertText(string, replacementRanges: ranges)
        }
        
        // keep multiple cursors after pasting multiple text
        if pboard.name == .general,
           let groupCounts = pboard.propertyList(forType: .multipleTextSelection) as? [Int],
           let string = pboard.string(forType: .string),
           let ranges = self.rangesForUserTextChange?.map(\.rangeValue),
           ranges.count > 1
        {
            let lines = string.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            
            // ignore malformed multiple-selection metadata from the pasteboard
            guard groupCounts.allSatisfy({ 0 < $0 && $0 <= lines.count }) else {
                return super.readSelection(from: pboard, type: type)
            }
            
            let groupRanges: [Range<Int>] = groupCounts
                .reduce(into: [Range<Int>]()) { groupRanges, groupCount in
                    let location = groupRanges.last?.upperBound ?? 0
                    if groupRanges.count >= ranges.count, let last = groupRanges.last {
                        groupRanges[groupRanges.endIndex - 1] = last.lowerBound..<(last.upperBound + groupCount)
                    } else {
                        groupRanges.append(location..<(location + groupCount))
                    }
                }
            
            guard groupRanges.last?.upperBound == lines.endIndex else {
                return super.readSelection(from: pboard, type: type)
            }
            
            let multipleTexts: [String] = groupRanges
                .map { lines[$0].joined(separator: self.lineEnding.string) }
            let blanks = [String](repeating: "", count: ranges.count - multipleTexts.count)
            let strings = multipleTexts + blanks
            
            if self.replace(with: strings, ranges: ranges, selectedRanges: nil) { return true }
        }
        
        return super.readSelection(from: pboard, type: type)
    }
    
    
    override var baseWritingDirection: NSWritingDirection {
        
        willSet {
            self.willChangeValue(for: \.baseWritingDirection)
        }
        
        didSet {
            self.didChangeValue(for: \.baseWritingDirection)
            
            // update textContainer size (see comment in NSTextView.infiniteSize)
            if !self.wrapsLines {
                self.textContainer?.size = self.infiniteSize
            }
            
            self.needsUpdateInsertionIndicators = true
        }
    }
    
    
    // MARK: Protocol
    
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        
        switch item.action {
            case #selector(pasteAsIs):
                return self.isEditable && NSPasteboard.general.canReadObject(forClasses: [NSString.self], options: nil)
            
            case #selector(shiftRight),
                 #selector(shiftLeft),
                 #selector(shift),
                 #selector(convertIndentationToSpaces),
                 #selector(convertIndentationToTabs),
                 #selector(moveLineUp),
                 #selector(moveLineDown),
                 #selector(sortLinesAscending),
                 #selector(reverseLines),
                 #selector(shuffleLines),
                 #selector(deleteDuplicateLine),
                 #selector(duplicateLine),
                 #selector(deleteLine),
                 #selector(joinLines),
                 #selector(insertNumbers),
                 #selector(trimTrailingWhitespace(_:)),
                 #selector(patternSort),
                 #selector(insertSnippet),
                 #selector(surroundSelectionWithSingleQuotes),
                 #selector(surroundSelectionWithDoubleQuotes),
                 #selector(surroundSelectionWithParentheses),
                 #selector(surroundSelectionWithBraces),
                 #selector(surroundSelectionWithSquareBrackets),
                 #selector(surroundSelection),
                 #selector(encodeURL),
                 #selector(decodeURL),
                 #selector(exchangeFullwidth),
                 #selector(exchangeHalfwidth),
                 #selector(exchangeFullwidthRoman),
                 #selector(exchangeHalfwidthRoman),
                 #selector(normalizeUnicode(_:)),
                 #selector(inputBackSlash),
                 #selector(inputYenMark):
                return self.isEditable
            
            case #selector(selectColumnUp):
                if let menuItem = item as? NSMenuItem {
                    switch self.layoutOrientation {
                        case .horizontal:
                            if menuItem.keyEquivalent == NSEvent.SpecialKey.rightArrow.string {
                                menuItem.keyEquivalent = NSEvent.SpecialKey.upArrow.string
                            }
                            menuItem.title = String(localized: "Select Column Up", table: "MainMenu", comment: "verb; menu item")
                        case .vertical:
                            if menuItem.keyEquivalent == NSEvent.SpecialKey.upArrow.string {
                                menuItem.keyEquivalent = NSEvent.SpecialKey.rightArrow.string
                            }
                            menuItem.title = String(localized: "Select Column Right", table: "MainMenu",
                                                    comment: "verb; menu item; vertical orientation version of the Select Column Up command")
                        @unknown default:
                            assertionFailure()
                    }
                }
                return self.isEditable
                
            case #selector(selectColumnDown):
                if let menuItem = item as? NSMenuItem {
                    switch self.layoutOrientation {
                        case .horizontal:
                            if menuItem.keyEquivalent == NSEvent.SpecialKey.leftArrow.string {
                                menuItem.keyEquivalent = NSEvent.SpecialKey.downArrow.string
                            }
                            menuItem.title = String(localized: "Select Column Down", table: "MainMenu", comment: "verb; menu item")
                        case .vertical:
                            if menuItem.keyEquivalent == NSEvent.SpecialKey.downArrow.string {
                                menuItem.keyEquivalent = NSEvent.SpecialKey.leftArrow.string
                            }
                            menuItem.title = String(localized: "Select Column Left", table: "MainMenu",
                                                    comment: "verb; menu item; vertical orientation version of the Select Column Down command")
                        @unknown default:
                            assertionFailure()
                    }
                }
                return self.isEditable
                
            case #selector(performTextFinderAction):
                guard let action = TextFinder.Action(rawValue: item.tag) else { return false }
                return self.textFinder.validateAction(action)
                
            case #selector(copyWithStyle):
                return !self.selectedRange.isEmpty
                
            case #selector(straightenQuotesInSelection):
                // -> Although `straightenQuotesInSelection(:_)` actually works also when selections are empty,
                //    disable it to make the state same as `replaceQuotesInSelection(_:)`.
                return self.isEditable && !self.selectedRange.isEmpty
                
            case #selector(toggleComment):
                return self.isEditable && (!self.commentDelimiters.inlines.isEmpty || !self.commentDelimiters.blocks.isEmpty)
            
            case #selector(commentOut):
                return self.isEditable
                
            case #selector(inlineCommentOut):
                return self.isEditable && !self.commentDelimiters.inlines.isEmpty
                
            case #selector(blockCommentOut):
                return self.isEditable && !self.commentDelimiters.blocks.isEmpty
                
            case #selector(uncomment(_:)):
                return self.isEditable && self.canUncomment(partly: true)
                
            default: break
        }
        
        return super.validateUserInterfaceItem(item)
    }
    
    
    // MARK: Public Accessors
    
    /// Whether the document is large enough to avoid processing the entire text during editing.
    var isLargeDocument: Bool {
        
        self.string.length > self.minimumNonContiguousLayoutLength
    }
    
    
    /// Tab width in number of spaces.
    var tabWidth: Int = 4 {
        
        didSet {
            tabWidth = max(1, tabWidth)
            
            guard tabWidth != oldValue else { return }
            
            (self.layoutManager as? LayoutManager)?.tabWidth = tabWidth
            (self.textContainer as? TextContainer)?.tabWidth = tabWidth
            
            self.invalidateRestorableState()
            self.invalidateDefaultParagraphStyle()
        }
    }
    
    
    /// The line height multiple.
    var lineHeight: Double = 1.3 {
        
        didSet {
            lineHeight = (lineHeight > 0) ? lineHeight : 1
            
            guard lineHeight != oldValue else { return }
            
            self.invalidateDefaultParagraphStyle()
        }
    }
    
    
    /// The shown invisible characters.
    var shownInvisibles: Set<Invisible> {
        
        get { (self.layoutManager as? LayoutManager)?.shownInvisibles ?? [] }
        set { (self.layoutManager as? LayoutManager)?.shownInvisibles = newValue }
    }
    
    
    /// Whether draws indent guides.
    var showsIndentGuides: Bool {
        
        get { (self.layoutManager as? LayoutManager)?.showsIndentGuides ?? false }
        set { (self.layoutManager as? LayoutManager)?.showsIndentGuides = newValue }
    }
    
    
    /// Whether enables the hanging indent.
    var isHangingIndentEnabled: Bool {
        
        get {
            (self.textContainer as? TextContainer)?.isHangingIndentEnabled ?? false
        }
        
        set {
            guard newValue != isHangingIndentEnabled else { return }
            (self.textContainer as? TextContainer)?.isHangingIndentEnabled = newValue
            self.setNeedsDisplay(self.visibleRect, avoidAdditionalLayout: true)
        }
    }
    
    
    /// The number of characters for hanging indent.
    var hangingIndentWidth: Int {
        
        get {
            (self.textContainer as? TextContainer)?.hangingIndentWidth ?? 0
        }
        
        set {
            guard newValue != hangingIndentWidth else { return }
            (self.textContainer as? TextContainer)?.hangingIndentWidth = newValue
            self.setNeedsDisplay(self.visibleRect, avoidAdditionalLayout: true)
        }
    }
    
    
    /// Whether text is antialiased.
    var usesAntialias: Bool {
        
        get {
            (self.layoutManager as? LayoutManager)?.usesAntialias ?? true
        }
        
        set {
            guard newValue != usesAntialias else { return }
            (self.layoutManager as? LayoutManager)?.usesAntialias = newValue
            self.setNeedsDisplay(self.visibleRect, avoidAdditionalLayout: true)
        }
    }
    
    
    /// Whether invisible characters are shown.
    var showsInvisibles: Bool {
        
        get {
            (self.layoutManager as? LayoutManager)?.showsInvisibles ?? false
        }
        
        set {
            (self.layoutManager as? LayoutManager)?.showsInvisibles = newValue
            self.needsUpdateInsertionIndicators = true
        }
    }
    
    
    /// Sets the font (font, antialiasing, and ligature) to the given font type.
    ///
    /// - Parameters:
    ///   - type: The font type to change.
    ///   - defaults: The user defaults to refer to settings.
    func setFont(type: FontType, defaults: UserDefaults = .standard) {
        
        self.fontObservers = [
            defaults.observe(.fontKey(for: type), initial: true) { [unowned self] _ in
                self.font = defaults.font(for: type)
            },
            defaults.observe(.ligature(for: type), initial: true) { [unowned self] in
                self.ligature = $0 ? .standard : .none
            },
            defaults.observe(.antialias(for: type), initial: true) { [unowned self] in
                self.usesAntialias = $0
            },
        ]
    }
    
    
    /// Trims trailing whitespace immediately if the automatic trimming is scheduled.
    func performScheduledWhitespaceTrimming() {
        
        self.trimTrailingWhitespaceTask.fire()
    }
    
    
    // MARK: Action Messages
    
    /// Copies the selections with syntax highlight and font style.
    @IBAction func copyWithStyle(_ sender: Any?) {
        
        let selectedRanges = self.selectedRanges.map(\.rangeValue)
        
        guard !selectedRanges.allSatisfy(\.isEmpty) else { return NSSound.beep() }
        
        // substring all selected attributed strings
        let selections: [NSAttributedString] = selectedRanges
            .map { selectedRange in
                let plainText = (self.string as NSString).substring(with: selectedRange)
                let styledText = NSMutableAttributedString(string: plainText, attributes: self.typingAttributes)
                
                // apply syntax highlight that is set as temporary attributes in layout manager to attributed string
                self.layoutManager?.enumerateTemporaryAttribute(.foregroundColor, type: NSColor.self, in: selectedRange) { color, range, _ in
                    let localRange = range.shifted(by: -selectedRange.location)
                    
                    styledText.addAttribute(.foregroundColor, value: color, range: localRange)
                }
                
                return styledText
            }
        
        // prepare objects for rectangular selection
        let pasteboardString = selections.joined(separator: self.lineEnding.string)
        let propertyList = selections.map { $0.string.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count }
        
        // set to paste board
        let pboard = NSPasteboard.general
        pboard.clearContents()
        pboard.writeObjects([pasteboardString])
        if selections.count > 1 {
            pboard.setPropertyList(propertyList, forType: .multipleTextSelection)
        }
    }
    
    
    /// Pastes clipboard text without any modification.
    @IBAction func pasteAsIs(_ sender: Any?) {
        
        self.isApprovedTextChange = true
        
        super.pasteAsPlainText(sender)
        
        self.isApprovedTextChange = false
    }
    
    
    /// Selects the content of the enclosing paired symbols, such as brackets or quotation marks.
    @IBAction func selectEnclosingSymbols(_ sender: Any?) {
        
        guard
            let selectedRange = Range(self.selectedRange, in: self.string),
            let enclosingRange = self.string.rangeOfEnclosingSymbolPair(at: selectedRange, candidates: SymbolPair.braces + [.ltgt])
        else { return }
        
        self.selectedRange = NSRange(enclosingRange, in: self.string)
    }
    
    
    // MARK: Private Methods
    
    /// Updates single-character quote pairs from syntax delimiters.
    private func invalidateQuotePairs() {
        
        self.quotePairRules = self.quoteDelimiters
            .compactMap { delimiter in
                guard
                    delimiter.begin.count == 1,
                    delimiter.end.count == 1,
                    let begin = delimiter.begin.first,
                    let end = delimiter.end.first
                else { return nil }
                
                // sort prefixes by descending length for longest-match-first
                let prefixes = delimiter.prefixes?.sorted { $0.count > $1.count }
                
                return QuotePairRule(pair: .init(begin, end), escapeCharacter: delimiter.escapeCharacter, prefixes: prefixes ?? [])
            }
            .distinctForMatching
    }
    
    
    /// Updates colors and related appearance settings with the current theme.
    private func applyTheme() {
        
        assert(Thread.isMainThread)
        assert(self.layoutManager != nil)
        assert(self.enclosingScrollView != nil)
        
        guard let theme = self.theme else { return assertionFailure() }
        
        // -> Reduce the text color update as much as possible since it updates
        //    the color in the Color panel (2025-11, macOS 26.2)
        if self.textColor != theme.text.color {
            self.textColor = theme.text.color
        } else if self.typingAttributes[.foregroundColor] as? NSColor != theme.text.color {
            // for case when the textView was created for sub split editor
            self.typingAttributes[.foregroundColor] = theme.text.color
        }
        
        self.backgroundColor = theme.background.color
        self.lineHighlightColor = theme.lineHighlight.color
        self.insertionPointColor = theme.insertionPointColor
        for indicator in self.insertionIndicators {
            indicator.color = self.insertionPointColor
        }
        self.selectedTextAttributes[.backgroundColor] = theme.selectionColor
        (self.layoutManager as? LayoutManager)?.invisiblesColor = theme.invisibles.color
        (self.layoutManager as? LayoutManager)?.unemphasizedSelectedContentBackgroundColor = theme.unemphasizedSelectionColor
        self.textHighlightColor = theme.highlightColor
        
        // explicitly set the foreground color to nil,
        // otherwise the syntax highlighting disappears by selecting text
        // in the Dark mode (2025-04, macOS 15).
        self.selectedTextAttributes[.foregroundColor] = nil
        
        (self.window as? DocumentWindow)?.contentBackgroundColor = theme.background.color
        self.enclosingScrollView?.backgroundColor = theme.background.color
        self.enclosingScrollView?.scrollerKnobStyle = theme.isDarkTheme ? .light : .dark
        
        self.setNeedsDisplay(self.visibleRect, avoidAdditionalLayout: true)
    }
    
    
    /// Updates the style of the text in the edited range of the text storage to the current one.
    ///
    /// The standard undo operation restores texts with the attributes attached at the time they were removed,
    /// which can be outdated if the font, the theme, or the other text style has changed since then.
    ///
    /// - Note: Call this method only while the text storage is processing editing.
    private func normalizeTextStyle() {
        
        guard let textStorage else { return }
        
        let editedRange = textStorage.editedRange
        
        assert(!editedRange.isNotFound)
        
        // do nothing if the text already has the current style
        // -> Replacing the attributes makes the text storage look for the fallback fonts again.
        var isUpToDate = false
        textStorage.enumerateAttribute(.font, in: editedRange, options: .longestEffectiveRangeNotRequired) { font, _, stop in
            guard font as? NSFont == self.font else { return }
            
            // -> Check the entire range because the text removed by successive deletions can have different styles.
            isUpToDate = [.foregroundColor, .paragraphStyle, .kern, .ligature].allSatisfy { (key: NSAttributedString.Key) in
                var range = NSRange.notFound
                let value = textStorage.attribute(key, at: editedRange.location, longestEffectiveRange: &range, in: editedRange)
                
                return range == editedRange && value as? NSObject == self.typingAttributes[key] as? NSObject
            }
            stop.pointee = true
        }
        guard !isUpToDate else { return }
        
        // replace all the attributes but the marks of the auto-balanced brackets
        // -> Adding the font over lots of fallback fonts takes much more time than replacing the attributes.
        textStorage.enumerateAttribute(.autoBalancedClosingBracket, in: editedRange) { value, range, _ in
            var attributes = self.typingAttributes
            attributes[.autoBalancedClosingBracket] = value
            textStorage.setAttributes(attributes, range: range)
        }
    }
    
    
    /// Updates the app-wide automatic period substitution behavior based on the receiver's `mode`.
    ///
    /// Workaround for that the view-specific API to customize this behavior is currently unavailable (2024-11, macOS 15, FB13669125).
    ///
    /// - Parameters:
    ///   - isResigning: Whether the receiver is losing the focus.
    private func invalidateAutomaticPeriodSubstitution(isResigning: Bool = false) {
        
        // leave the behavior to the focused editor
        guard self.window?.firstResponder == self else { return }
        
        let key = "NSAutomaticPeriodSubstitutionEnabled"
        if isResigning {
            UserDefaults.standard.removeObject(forKey: key)
        } else if self.window?.isKeyWindow == true {
            UserDefaults.standard.set(self.isAutomaticPeriodSubstitutionEnabled, forKey: key)
        }
    }
    
    
    /// Updates `defaultParagraphStyle` based on the font, tab width, and line height.
    private func invalidateDefaultParagraphStyle() {
        
        assert(Thread.isMainThread)
        
        // wait for the initial font to apply the line height and tab width together
        guard let spaceWidth = (self.textContainer as? TextContainer)?.spaceWidth else { return }
        
        let paragraphStyle = (self.defaultParagraphStyle ?? .default).mutable
        
        // set line height
        // -> The actual line height will be calculated in LayoutManager based on this line height multiplier.
        //    Because the default implementation calculates the line height differently
        //    if the first character is drawn with another font (typically by a composite font).
        paragraphStyle.lineHeightMultiple = self.lineHeight
        
        // calculate tab interval
        paragraphStyle.tabStops = []
        paragraphStyle.defaultTabInterval = CGFloat(self.tabWidth) * spaceWidth
        
        // update the paragraph style only when it actually changed
        // -> This condition is certainly met on the first time because the initial values of defaultParagraphStyle are zero. (2024-02, macOS 14)
        if paragraphStyle.lineHeightMultiple != self.defaultParagraphStyle?.lineHeightMultiple ||
           paragraphStyle.defaultTabInterval != self.defaultParagraphStyle?.defaultTabInterval
        {
            (self.layoutManager as? LayoutManager)?.lineHeightMultiple = paragraphStyle.lineHeightMultiple
            self.defaultParagraphStyle = paragraphStyle
            self.typingAttributes[.paragraphStyle] = paragraphStyle
            self.textStorage?.addAttribute(.paragraphStyle, value: paragraphStyle, range: self.string.range)
        }
        
        // tell line height also to scroll view so that scroll view can scroll line by line
        if let lineHeight = (self.layoutManager as? LayoutManager)?.lineHeight {
            self.enclosingScrollView?.lineScroll = lineHeight
        }
        
        self.needsUpdateLineHighlight = true
        self.needsUpdateInsertionIndicators = true
    }
    
    
    /// Calculates the overscroll amount and applies it.
    private func invalidateOverscrollRate() {
        
        guard let layoutManager = self.layoutManager as? LayoutManager else { return }
        
        let visibleRect = self.visibleRect
        
        // exclude the area behind the bars
        let contentAreaRect = self.convert(NSRect(origin: .zero, size: self.contentAreaSize), from: self.enclosingScrollView?.contentView)
        let inset = self.overscrollRate * (contentAreaRect.height - layoutManager.lineHeight)
        
        // halve inset since the input value will be added to both top and bottom
        let height = max((inset / 2).rounded(.down), Self.textContainerInset.height)
        let diff = height - self.textContainerInset.height
        
        guard diff != 0 else { return }
        
        let heightPath = (self.layoutOrientation == .vertical) ? \NSSize.width : \NSSize.height
        self.textContainerInset.height = height
        self.frame.size[keyPath: heightPath] += 2 * diff
        
        // invoke `setToFit()` but only when needed to avoid heavy calculation by large document
        // -> `setToFit()` is required to remove the extra height of the frame that contains a blank margin already
        //    due to the smaller text content than the visible rect (macOS 10.15).
        guard let textContainer = self.textContainer else { return assertionFailure() }
        let maxVisibleYGlyphIndex = layoutManager.glyphIndex(for: NSPoint(x: 0, y: visibleRect.height), in: textContainer)
        let maxVisibleY = layoutManager.isValidGlyphIndex(maxVisibleYGlyphIndex)
            ? layoutManager.lineFragmentRect(forGlyphAt: maxVisibleYGlyphIndex, effectiveRange: nil, withoutAdditionalLayout: true).maxY
            : 0
        if maxVisibleY < visibleRect.height {
            self.sizeToFit()
        }
        
        self.scrollToVisible(visibleRect)
    }
    
    
    /// Validates whether turns the non-contiguous layout on.
    private func invalidateNonContiguousLayout() {
        
        // disable non-contiguous layout on vertical layout (2016-06, OS X 10.11 - macOS 26)
        // -> Otherwise by vertical layout, the view scrolls occasionally a bit on typing.
        self.layoutManager?.allowsNonContiguousLayout = (self.layoutOrientation != .vertical) && self.isLargeDocument
    }
    
    
    /// Updates the selection instance highlighting state.
    private func invalidateInstanceHighlights() {
        
        if !self.highlightsSelectionInstance {
            self.instanceHighlightTask?.cancel()
            self.instanceHighlightTask = nil
            self.layoutManager?.removeTemporaryAttribute(.roundedBackgroundColor, forCharacterRange: self.string.range)
        }
    }
    
    
    /// Highlights all instances of the selection.
    ///
    /// - Throws: `CancellationError`.
    private func highlightInstances() async throws(CancellationError) {
        
        guard
            self.highlightsSelectionInstance,
            !self.string.isEmpty,  // important to avoid crash after closing editor
            !self.selectedRange.isEmpty,
            !self.hasMarkedText(),
            self.insertionLocations.isEmpty,
            self.selectedRanges.count == 1
        else { return }
        
        let selectedRange = self.selectedRange
        let ranges: [NSRange] = try await { @concurrent [string = self.string.immutable] () async throws(CancellationError) in
            try string.instanceRangesOfWord(at: selectedRange)
                .filter { $0 != selectedRange }
        }()
        
        guard !Task.isCancelled else { throw CancellationError() }
        
        guard
            self.highlightsSelectionInstance,
            self.selectedRange == selectedRange,
            !self.hasMarkedText(),
            self.insertionLocations.isEmpty,
            self.selectedRanges.count == 1,
            let lower = ranges.first?.lowerBound,
            let upper = ranges.last?.upperBound,
            let layoutManager = self.layoutManager
        else { return }
        
        let color = self.textHighlightColor.withAlphaComponent(0.3)
        layoutManager.groupTemporaryAttributesUpdate(in: NSRange(lower..<upper)) {
            for range in ranges {
                layoutManager.addTemporaryAttribute(.roundedBackgroundColor, value: color, forCharacterRange: range)
            }
        }
    }
}


// MARK: - Text Find

extension EditorTextView: TextFinderClient {
    
    /// Delivers standard Cocoa text find action messages to the TextFinder instance.
    override func performTextFinderAction(_ sender: Any?) {
        
        self.performEditorTextFinderAction(sender)
    }
    
    
    /// Delivers EditorTextView-specific text find actions to the TextFinder instance.
    @IBAction func performEditorTextFinderAction(_ sender: Any?) {
        
        guard
            let tag = (sender as? any NSValidatedUserInterfaceItem)?.tag ?? (sender as? NSControl)?.tag,
            let action = TextFinder.Action(rawValue: tag)
        else { return }
        
        self.textFinder.performAction(action, representedItem: (sender as? NSMenuItem)?.representedObject)
    }
    
    
    /// Performs find next.
    @IBAction func matchNext(_ sender: Any?) {
        
        self.textFinder.performAction(.nextMatch)
    }
    
    
    /// Performs find previous.
    @IBAction func matchPrevious(_ sender: Any?) {
        
        self.textFinder.performAction(.previousMatch)
    }
    
    
    /// Performs incremental search.
    @IBAction func incrementalSearch(_ sender: Any?) {
        
        self.textFinder.incrementalSearch()
    }
}


// MARK: - Word Completion

extension EditorTextView {
    
    // MARK: Text View Methods
    
    override var rangeForUserCompletion: NSRange {
        
        let range = super.rangeForUserCompletion
        
        guard !self.string.isEmpty else { return range }
        
        let firstSyntaxLetters = self.syntaxCompletionWords.compactMap(\.text.unicodeScalars.first)
        let wordCompletionSet = CharacterSet(firstSyntaxLetters).union(.alphanumerics).union(.init(["_"]))
        
        // expand range until hitting a character that isn't in the word completion candidates
        let searchRange = NSRange(location: 0, length: range.upperBound)
        let invalidRange = (self.string as NSString).rangeOfCharacter(from: wordCompletionSet.inverted, options: .backwards, range: searchRange)
        
        guard !invalidRange.isNotFound else { return range }
        
        return NSRange(invalidRange.upperBound..<range.upperBound)
    }
    
    
    override func completions(forPartialWordRange charRange: NSRange, indexOfSelectedItem index: UnsafeMutablePointer<Int>) -> [String]? {
        
        guard
            !charRange.isEmpty,
            !self.completionWordTypes.isEmpty
        else { return nil }
        
        let string = self.string as NSString
        let partialWord = string.substring(with: charRange)
        
        var candidateWords: [String] = []
        
        // add words in document
        if self.completionWordTypes.contains(.document),
           // do nothing if the partial word is a symbol
           charRange.length > 1 || partialWord.first?.isLetter == true
        {
            let pattern = "\\b" + NSRegularExpression.escapedPattern(for: partialWord) + "\\w+\\b"
            
            candidateWords += try! NSRegularExpression(pattern: pattern)
                .matches(in: self.string, range: self.string.range)
                .map(\.range)
                .map(string.substring(with:))
        }
        
        // add words defined in syntax
        if self.completionWordTypes.contains(.syntax) {
            candidateWords += self.syntaxCompletionWords
                .map(\.text)
                .filter { $0.range(of: partialWord, options: [.caseInsensitive, .anchored]) != nil }
        }
        
        // add the standard words from default completion words
        if self.completionWordTypes.contains(.standard) {
            candidateWords += super.completions(forPartialWordRange: charRange, indexOfSelectedItem: index) ?? []
        }
        
        candidateWords.unique()
        
        // provide nothing if there is only a candidate which is same as input word
        if let word = candidateWords.first,
           candidateWords.count == 1,
           word.caseInsensitiveCompare(partialWord) == .orderedSame
        {
            return []
        }
        
        return candidateWords
    }
    
    
    override func insertCompletion(_ word: String, forPartialWordRange charRange: NSRange, movement: Int, isFinal flag: Bool) {
        
        self.completionDebouncer.cancel()
        
        self.isShowingCompletion = !flag
        
        // store original string
        if self.partialCompletionWord == nil {
            self.partialCompletionWord = (self.string as NSString).substring(with: charRange)
        }
        
        // fix that underscore is treated as the Right Arrow key
        let movement = if flag,
                          let event = self.window?.currentEvent,
                          event.type == .keyDown,
                          !event.modifierFlags.contains(.command),
                          event.charactersIgnoringModifiers == event.characters,  // exclude key-bindings
                          event.characters == "_", movement == NSRightTextMovement
        {
            NSIllegalTextMovement
        } else {
            movement
        }
        
        var word = word
        var didComplete = false
        if flag {
            switch movement {
                case NSIllegalTextMovement, NSRightTextMovement:  // treat as cancelled
                    // restore original input
                    // -> In case if the letter case is changed from the original.
                    if let originalWord = self.partialCompletionWord {
                        word = originalWord
                    }
                default:
                    didComplete = true
            }
            
            // discard stored original word
            self.partialCompletionWord = nil
        }
        
        super.insertCompletion(word, forPartialWordRange: charRange, movement: movement, isFinal: flag)
        
        guard didComplete else { return }
        
        // select inside of "()" if completion word has ()
        var rangeToSelect = (word as NSString).range(of: "(?<=\\().*(?=\\))", options: .regularExpression)
        if rangeToSelect.location != NSNotFound {
            rangeToSelect.location += charRange.location
            self.selectedRange = rangeToSelect
        }
    }
    
    
    // MARK: Private Methods
    
    /// Displays the word completion candidates list.
    private func performCompletion() {
        
        guard
            !self.hasMarkedText(),
            self.selectedRange.isEmpty,
            self.rangeForUserCompletion.length >= self.minimumAutomaticCompletionLength,
            self.string.character(before: self.selectedRange)
                .map(CharacterSet.whitespacesAndNewlines.contains) != true,  // last character is blank
            self.string.character(after: self.selectedRange)
                .map(CharacterSet.alphanumerics.contains) != true  // cursor is (probably) at the middle of a word
        else { return }
        
        self.complete(self)
    }
}
