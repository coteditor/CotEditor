//
//  SyntaxController.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2018-04-28.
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

import Foundation
import AppKit.NSTextStorage
import OSLog
import StringUtils
import SyntaxFormat
import SyntaxParsers

extension NSAttributedString.Key {
    
    static let syntaxType = NSAttributedString.Key("CotEditor.SyntaxType")
}


@MainActor @Observable final class SyntaxController {
    
    // MARK: Public Properties
    
    private(set) var syntax: Syntax
    private(set) var syntaxName: String
    
    var theme: Theme?
    
    private(set) var outlineItems: [OutlineItem]?
    
    
    // MARK: Private Properties
    
    private let textStorage: NSTextStorage
    private var highlightParser: any HighlightParsing?
    private var outlineParser: any OutlineParsing?
    
    private var setupTask: Task<Void, Never>?
    private var highlightParseTask: Task<Void, any Error>?
    private var outlineParseTask: Task<Void, any Error>?
    private var invalidRanges: EditedRangeSet = .init()
    private var isReady = false
    
    
    // MARK: Lifecycle
    
    /// Creates a controller to manage syntax parsing for the given text storage and syntax.
    ///
    /// - Parameters:
    ///   - textStorage: The text storage to modify with highlight attributes.
    ///   - syntax: The syntax definition that provides parsers.
    ///   - name: The name of the syntax.
    init(textStorage: NSTextStorage, syntax: Syntax, name: String) {
        
        self.textStorage = textStorage
        self.syntax = syntax
        self.syntaxName = name
    }
    
    
    isolated deinit {
        self.cancel()
    }
    
    
    // MARK: Public Methods
    
    /// Sets up parsers and starts the initial parse.
    func setupParser() {
        
        self.cancel()
        
        if let syntax = TreeSitterSyntax(name: self.syntaxName), !syntax.features.isEmpty,
           let parser = try? LanguageRegistry.shared.parser(syntax: syntax)
        {
            self.highlightParser = syntax.features.contains(.highlight) ? parser : self.syntax.highlightParser
            self.outlineParser = syntax.features.contains(.outline) ? parser : self.syntax.outlineParser
        } else {
            self.highlightParser = self.syntax.highlightParser
            self.outlineParser = self.syntax.outlineParser
        }
        
        self.isReady = true
        self.invalidRanges.update(editedRange: self.textStorage.range)
        
        self.setupTask = Task { [weak self] in
            if let self, let parser = self.incrementalParser {
                let content = self.textStorage.string.immutable
                await parser.update(content: content)
            }
            guard !Task.isCancelled else { return }
            self?.performInitialHighlight()
            self?.updateOutline(withDelay: false)
        }
    }
    
    
    /// Cancels all remaining parsing tasks and stops the parse in progress.
    ///
    /// - Note: Call `setupParser()` before parsing again, because the current parser is no longer usable.
    func cancel() {
        
        self.incrementalParser?.invalidate()
        self.setupTask?.cancel()
        self.setupTask = nil
        self.highlightParseTask?.cancel()
        self.highlightParseTask = nil
        self.outlineParseTask?.cancel()
        self.outlineParseTask = nil
    }
    
    
    /// Updates the syntax definition and resets parsing state.
    ///
    /// - Parameters:
    ///   - syntax: The new syntax.
    ///   - name: The name of the syntax.
    func update(syntax: Syntax, name: String) {
        
        self.cancel()
        
        self.syntax = syntax
        self.syntaxName = name
        
        guard self.isReady else { return }
        
        // clear current highlight
        if self.highlightParser != nil {
            self.textStorage.apply(highlights: [], theme: nil, in: self.textStorage.range)
        }
        
        self.setupParser()
    }
    
    
    /// Marks a range as needing re-highlighting, coalescing with prior edits.
    ///
    /// - Parameters:
    ///   - editedRange: The edited range.
    ///   - delta: The change in length.
    func invalidate(in editedRange: NSRange, changeInLength delta: Int) {
        
        assert(self.isReady)
        
        self.highlightParseTask?.cancel()
        
        self.invalidRanges.append(editedRange: editedRange, changeInLength: delta)
        
        guard let parser = self.incrementalParser else { return }
        
        let insertedText = (self.textStorage.string as NSString).substring(with: editedRange)
        Task { [weak self] in
            do {
                try await parser.noteEdit(editedRange: editedRange, delta: delta, insertedText: insertedText)
            } catch {
                Logger.app.debug("failed noting edit: \(error.localizedDescription) in \(#function)")
                if let self {
                    await parser.update(content: self.textStorage.string.immutable)
                }
            }
        }
    }
    
    
    /// Triggers parsing for the minimal invalidated scope.
    ///
    /// Applies a short debounce before parsing to allow the text system to settle.
    func parseIfNeeded() {
        
        assert(self.isReady)
        
        self.highlightIfNeeded(withDelay: true)
        self.updateOutline(withDelay: true)
    }
    
    
    /// Re-parses the entire document immediately.
    func parseAll() {
        
        assert(self.isReady)
        
        self.invalidRanges.update(editedRange: self.textStorage.range)
        
        self.highlightIfNeeded(withDelay: false)
        self.updateOutline(withDelay: false)
    }
    
    
    // MARK: Private Methods
    
    /// Returns the parser instance that supports incremental edit updates.
    private var incrementalParser: any IncrementalParsing? {
        
        let highlightParser = self.highlightParser as? any IncrementalParsing
        let outlineParser = self.outlineParser as? any IncrementalParsing
        
        if let highlightParser, let outlineParser {
            assert((highlightParser as AnyObject) === (outlineParser as AnyObject),
                   "Multiple incremental parsers are not supported.")
        }
        
        return highlightParser ?? outlineParser
    }
    
    
    /// Updates highlights around the invalid ranges if needed.
    ///
    /// - Parameters:
    ///   - withDelay: If `true`, applies a short debounce before parsing.
    private func highlightIfNeeded(withDelay: Bool = false) {
        
        let canceledTask = self.highlightParseTask
        canceledTask?.cancel()
        
        guard !self.invalidRanges.isEmpty else { return }
        
        self.highlightParseTask = Task { [weak self] in
            // wait for the canceled parse to restore the changes it consumed
            _ = await canceledTask?.result
            
            if withDelay {
                // -> Perform not in the same run loop at least to give layoutManagers time to update their values.
                try await Task.sleep(for: .seconds(0.05), tolerance: .seconds(0.02))  // debounce
            }
            
            guard let invalidRange = self?.invalidRanges.range else { return }
            
            try await self?.performHighlight(in: invalidRange)
            
            // avoid clearing newer invalid ranges if this task was canceled mid-parse.
            guard !Task.isCancelled else { return }
            
            self?.invalidRanges.clear()
        }
    }
    
    
    /// Performs initial highlight in two phases for large documents.
    private func performInitialHighlight() {
        
        self.highlightParseTask?.cancel()
        
        guard
            self.highlightParser != nil,
            !self.textStorage.range.isEmpty
        else { return }
        
        self.highlightParseTask = Task { [weak self] in
            let initialLength = 2_000
            if let self, self.textStorage.length > initialLength {
                try await self.performHighlight(in: NSRange(0..<initialLength))
            }
            
            guard let self else { return }
            
            try await self.performHighlight(in: self.textStorage.range)
            
            guard !Task.isCancelled else { return }
            
            self.invalidRanges.clear()
        }
    }
    
    
    /// Performs highlight parsing and applies results for the given range.
    ///
    /// - Parameters:
    ///   - invalidRange: The range to highlight.
    private func performHighlight(in invalidRange: NSRange) async throws {
        
        guard
            !self.textStorage.range.isEmpty,
            let parser = self.highlightParser
        else { return }
        
        // in case that wholeRange length becomes shorter than invalidRange
        guard invalidRange.upperBound <= self.textStorage.length else {
            Logger.app.debug("Invalid range \(invalidRange.description) for \(self.textStorage.length) length textStorage is passed to \(#function)")
            return
        }
        
        let highlightRange = self.textStorage.expandHighlightRange(for: invalidRange, bufferLength: parser.highlightBuffer)
        
        // parse in background
        let string = self.textStorage.string.immutable
        let result = try await parser.parseHighlights(in: string, range: highlightRange)
        
        guard !Task.isCancelled else {
            // -> An incremental parser doesn't report the changes it parsed again.
            if let result, parser is any IncrementalParsing {
                self.invalidRanges.formUnion(preEditRange: result.updateRange, changeInLength: self.textStorage.length - string.length)
            }
            throw CancellationError()
        }
        
        guard let result else { return }
        
        guard result.updateRange.upperBound <= self.textStorage.length else {
            Logger.app.debug("Invalid range \(result.updateRange.description) for \(self.textStorage.length) length textStorage is passed to \(#function)")
            return
        }
        
        self.textStorage.apply(highlights: result.highlights, theme: self.theme, in: result.updateRange)
    }
    
    
    /// Parses the document outline and publishes the result.
    ///
    /// - Parameters:
    ///   - withDelay: If `true`, applies a short debounce before parsing.
    private func updateOutline(withDelay: Bool = false) {
        
        self.outlineParseTask?.cancel()
        
        guard
            !self.textStorage.range.isEmpty,
            let parser = self.outlineParser
        else {
            self.outlineItems = []
            return
        }
        
        self.outlineParseTask = Task { [weak self] in
            if withDelay {
                try await Task.sleep(for: .seconds(0.6), tolerance: .seconds(0.2))  // debounce
            }
            // Highlight parsing is expected to run first to provide accurate invalidation ranges.
            try? await self?.highlightParseTask?.value
            try Task.checkCancellation()
            
            guard let self else { return }
            
            self.outlineItems = nil
            let string = self.textStorage.string.immutable
            let outlineItems = try await parser.parseOutline(in: string)
            try Task.checkCancellation()
            
            self.outlineItems = outlineItems
        }
    }
}


// MARK: -

private extension NSTextStorage {
    
    /// Expands a dirty range to a safe highlighting range.
    ///
    /// - Parameters:
    ///   - invalidRange: The range that was edited or invalidated.
    ///   - bufferLength: The number of characters to extend on both sides.
    /// - Returns: A range expanded to include entire lines and adjacent tokens of the same syntax type.
    @MainActor func expandHighlightRange(for invalidRange: NSRange, bufferLength: Int) -> NSRange {
        
        let lowerBound = max(invalidRange.lowerBound - bufferLength, 0)
        let upperBound = min(invalidRange.upperBound + bufferLength, self.length)
        var range = (self.string as NSString).lineRange(for: NSRange(lowerBound..<upperBound))
        
        guard
            bufferLength > 0,
            range.length != self.length,
            let layoutManager = self.layoutManagers.first
        else { return range }
        
        // expand the range if the characters just before/after it is the same syntax type
        if range.lowerBound > 0,
           let effectiveRange = layoutManager.effectiveRange(of: .syntaxType, at: range.lowerBound)
        {
            range = NSRange(effectiveRange.lowerBound..<range.upperBound)
        }
        if range.upperBound < self.length,
           let effectiveRange = layoutManager.effectiveRange(of: .syntaxType, at: range.upperBound)
        {
            range = NSRange(range.lowerBound..<min(effectiveRange.upperBound, self.length))
        }
        
        return range
    }
}
