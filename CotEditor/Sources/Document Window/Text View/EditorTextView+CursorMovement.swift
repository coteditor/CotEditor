//
//  EditorTextView+CursorMovement.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2019-01-06.
//
//  ---------------------------------------------------------------------------
//
//  © 2019-2026 1024jp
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
import LineEnding
import StringUtils
import TextEditing
import ValueRange

extension EditorTextView {
    
    // MARK: Text View Methods - Arrow
    
    /// Moves the cursor backward (←).
    ///
    /// - Note:
    ///   Although the method name contains "Left", behavior is adjusted intelligently in vertical or RTL layout.
    ///   This rule appears to be valid for all `move*{Left|Right}(_:)` actions.
    override func moveLeft(_ sender: Any?) {
        
        guard self.hasMultipleInsertions else {
            return super.moveLeft(sender)
        }
        
        self.moveCursors(forward: false, affinity: .downstream) { range in
            if range.isEmpty {
                self.layoutManager!.leftCharacterIndex(of: range.location, baseWritingDirection: self.baseWritingDirection)
            } else {
                self.layoutManager!.isRightToLeft(at: range.upperBound) ? range.upperBound : range.lowerBound
            }
        }
    }
    
    
    /// Moves the cursor backward and modifies the selection (⇧←).
    override func moveLeftAndModifySelection(_ sender: Any?) {
        
        // -> The default implementation cannot handle CRLF line endings correctly (2022-02, macOS 12).
        guard self.hasMultipleInsertions || self.containsCRLF else {
            return super.moveLeftAndModifySelection(sender)
        }
        
        self.moveCursorsAndModifySelection(forward: false, affinity: .downstream) { cursor, _ in
            self.layoutManager!.leftCharacterIndex(of: cursor, baseWritingDirection: self.baseWritingDirection)
        }
    }
    
    
    /// Moves the cursor forward (→).
    override func moveRight(_ sender: Any?) {
        
        guard self.hasMultipleInsertions else {
            return super.moveRight(sender)
        }
        
        self.moveCursors(forward: true, affinity: .downstream) { range in
            if range.isEmpty {
                self.layoutManager!.rightCharacterIndex(of: range.location, baseWritingDirection: self.baseWritingDirection)
            } else {
                self.layoutManager!.isRightToLeft(at: range.lowerBound) ? range.lowerBound : range.upperBound
            }
        }
    }
    
    
    /// Moves the cursor forward and modifies the selection (⇧→).
    override func moveRightAndModifySelection(_ sender: Any?) {
        
        // -> The default implementation cannot handle CRLF line endings correctly (2022-02, macOS 12).
        guard self.hasMultipleInsertions || self.containsCRLF else {
            return super.moveRightAndModifySelection(sender)
        }
        
        self.moveCursorsAndModifySelection(forward: true, affinity: .upstream) { cursor, _ in
            self.layoutManager!.rightCharacterIndex(of: cursor, baseWritingDirection: self.baseWritingDirection)
        }
    }
    
    
    /// Moves the cursor up to the upper visual line (↑ / ^P).
    override func moveUp(_ sender: Any?) {
        
        guard self.hasMultipleInsertions else {
            return super.moveUp(sender)
        }
        
        self.moveCursors(forward: false, affinity: .downstream) { range in
            self.upperInsertionLocation(of: range.lowerBound)
        }
    }
    
    
    /// Moves the cursor up and modifies the selection (⇧↑ / ^⇧P).
    override func moveUpAndModifySelection(_ sender: Any?) {
        
        guard self.hasMultipleInsertions || self.containsCRLF else {
            return super.moveUpAndModifySelection(sender)
        }
        
        self.moveCursorsAndModifySelection(forward: false, affinity: .downstream) { cursor, origin in
            self.upperInsertionLocation(of: cursor, origin: origin)
        }
    }
    
    
    /// Moves the cursor down to the lower visual line (↓ / ^N).
    override func moveDown(_ sender: Any?) {
        
        guard self.hasMultipleInsertions else {
            return super.moveDown(sender)
        }
        
        self.moveCursors(forward: true, affinity: .downstream) { range in
            self.lowerInsertionLocation(of: range.upperBound)
        }
    }
    
    
    /// Moves the cursor down and modifies the selection (⇧↓ / ^⇧N).
    override func moveDownAndModifySelection(_ sender: Any?) {
        
        guard self.hasMultipleInsertions || self.containsCRLF else {
            return super.moveDownAndModifySelection(sender)
        }
        
        self.moveCursorsAndModifySelection(forward: true, affinity: .downstream) { cursor, origin in
            self.lowerInsertionLocation(of: cursor, origin: origin)
        }
    }
    
    
    // MARK: Text View Methods - Option-Arrow
    
    /// Moves the cursor to the beginning of the word repeatedly (⌥←).
    override func moveWordLeft(_ sender: Any?) {
        
        // find word boundaries manually
        // -> The default implementation uses `textStorage.nextWord(from: $0.lowerBound, forward: isRTL)`
        //    and does not stop at punctuation such as `.` and `:` (2019-06).
        
        self.moveCursors(forward: false, affinity: .downstream) { range in
            self.nextWord(from: range.lowerBound, forward: self.layoutManager!.isRightToLeft(at: range.upperBound))
        }
    }
    
    
    /// Moves the cursor to the beginning of the word and modifies the selection repeatedly (⇧⌥←).
    override func moveWordLeftAndModifySelection(_ sender: Any?) {
        
        guard self.hasMultipleInsertions || self.containsCRLF else {
            return self.moveWordAndModifySelection(sender, forward: false) { sender in
                super.moveWordLeftAndModifySelection(sender)
            }
        }
        
        self.moveCursorsAndModifySelection(forward: false, affinity: .downstream) { cursor, _ in
            self.nextWord(from: cursor, forward: self.layoutManager!.isRightToLeft(at: cursor))
        }
    }
    
    
    /// Moves the cursor to the end of the word repeatedly (⌥→).
    override func moveWordRight(_ sender: Any?) {
        
        // find word boundaries manually (see `moveWordLeft(_:)`)
        
        self.moveCursors(forward: true, affinity: .downstream) { range in
            self.nextWord(from: range.upperBound, forward: !self.layoutManager!.isRightToLeft(at: range.upperBound))
        }
    }
    
    
    /// Moves the cursor to the end of the word and modifies the selection repeatedly (⇧⌥→).
    override func moveWordRightAndModifySelection(_ sender: Any?) {
        
        guard self.hasMultipleInsertions || self.containsCRLF else {
            return self.moveWordAndModifySelection(sender, forward: true) { sender in
                super.moveWordRightAndModifySelection(sender)
            }
        }
        
        self.moveCursorsAndModifySelection(forward: true, affinity: .upstream) { cursor, _ in
            self.nextWord(from: cursor, forward: !self.layoutManager!.isRightToLeft(at: cursor))
        }
    }
    
    
    /// Moves the cursor to the beginning of the logical line and modifies the selection repeatedly (⇧⌥↑).
    override func moveParagraphBackwardAndModifySelection(_ sender: Any?) {
        
        guard self.hasMultipleInsertions || self.containsCRLF else {
            return super.moveParagraphBackwardAndModifySelection(sender)
        }
        
        self.moveCursorsAndModifySelection(forward: false, affinity: .downstream) { cursor, _ in
            (self.string as NSString).lineStartIndex(at: self.string.index(before: cursor))
        }
    }
    
    
    /// Moves the cursor to the end of the logical line and modifies the selection repeatedly (⇧⌥↓).
    override func moveParagraphForwardAndModifySelection(_ sender: Any?) {
        
        // -> The default implementation moves the cursor beyond the line ending.
        guard self.hasMultipleInsertions || self.containsCRLF else {
            return self.moveParagraphForwardAndModifySingleSelection(sender)
        }
        
        self.moveCursorsAndModifySelection(forward: true, affinity: .upstream) { cursor, _ in
            (self.string as NSString).lineContentsEndIndex(at: self.string.index(after: cursor))
        }
    }
    
    
    /// Expands or reduces a single selection to the end of the logical line contents.
    ///
    /// - Note:
    ///   This method modifies the selection using only super's selection-modification methods so that
    ///   the text view retains the correct cursor origin for subsequent single-selection changes.
    ///
    /// - Parameter sender: The sender of the action.
    private func moveParagraphForwardAndModifySingleSelection(_ sender: Any?) {
        
        assert(!self.hasMultipleInsertions)
        
        // let the super change the selection to figure out the direction to expand (or reduce)
        let currentRange = self.selectedRange
        super.moveParagraphForwardAndModifySelection(sender)
        let superRange = self.selectedRange
        
        // do nothing if the cursor has already reached the end
        guard currentRange != superRange else { return }
        
        // give up if both bounds are moved
        guard
            currentRange.lowerBound == superRange.lowerBound ||
            currentRange.upperBound == superRange.upperBound
        else { return }
        
        // find selection direction
        let isLowerOrigin = (currentRange.lowerBound == superRange.lowerBound)
        let cursor = isLowerOrigin ? currentRange.upperBound : currentRange.lowerBound
        let origin = isLowerOrigin ? superRange.lowerBound : superRange.upperBound
        
        // calculate the selected range in the same way as multiple selections
        let newCursor = (self.string as NSString).lineContentsEndIndex(at: self.string.index(after: cursor))
        let newRange: NSRange = if cursor < origin, origin < newCursor {
            NSRange(origin..<origin)
        } else if origin < newCursor {
            NSRange(origin..<newCursor)
        } else {
            NSRange(newCursor..<origin)
        }
        
        // jump to the end of the next paragraph or step back character by character
        var visitedRanges: Set<NSRange> = [self.selectedRange]
        while self.selectedRange != newRange {
            if (self.selectedRange.upperBound > newRange.upperBound) ||
               (self.selectedRange.lowerBound > newRange.lowerBound)
            {
                super.moveBackwardAndModifySelection(self)
            } else {
                super.moveParagraphForwardAndModifySelection(self)
            }
            
            // abort if the same selection appears again to avoid an infinite loop
            // in case the goal boundary is unreachable by the cursor movement
            guard visitedRanges.insert(self.selectedRange).inserted else { return assertionFailure() }
        }
    }
    
    
    /// Expands or reduces a single selection to the next word boundary, considering additional word separators.
    ///
    /// - Note:
    ///   This method modifies the selection using only super's selection-modification methods so that
    ///   the text view retains the correct cursor origin for subsequent single-selection changes.
    ///
    /// - Parameters:
    ///   - sender: The sender of the action.
    ///   - isForward: Whether to move the selection forward.
    ///   - defaultAction: The default selection modification action to use before adjusting additional word separators.
    private func moveWordAndModifySelection(_ sender: Any?, forward isForward: Bool, using defaultAction: (_ sender: Any?) -> Void) {
        
        assert(!self.hasMultipleInsertions)
        
        // let the super change the selection to figure out the direction to expand (or reduce)
        let currentRange = self.selectedRange
        defaultAction(sender)
        let superRange = self.selectedRange
        
        // do nothing if the cursor has already reached the beginning/end
        guard currentRange != superRange else { return }
        
        // give up if both bounds are moved
        guard
            currentRange.lowerBound == superRange.lowerBound ||
            currentRange.upperBound == superRange.upperBound
        else { return }
        
        // find selection direction
        let isLowerOrigin = (currentRange.lowerBound == superRange.lowerBound)
        let cursor = isLowerOrigin ? currentRange.upperBound : currentRange.lowerBound
        let origin = isLowerOrigin ? superRange.lowerBound : superRange.upperBound
        
        // calculate original selected range by taking additional word separators into consideration
        let newCursor = self.nextWord(from: cursor, forward: isForward)
        let newRange: NSRange = if (newCursor < origin && origin < cursor) || (cursor < origin && origin < newCursor) {
            NSRange(origin..<origin)
        } else if origin < newCursor {
            NSRange(origin..<newCursor)
        } else {
            NSRange(newCursor..<origin)
        }
        
        // manipulate only when the difference stemmed from the additional word boundaries
        let superCursor = isLowerOrigin ? superRange.upperBound : superRange.lowerBound
        let diffRange = (superCursor < newCursor) ? NSRange(superCursor..<newCursor) : NSRange(newCursor..<superCursor)
        guard !(self.string as NSString).rangeOfCharacter(from: Self.additionalWordSeparators, range: diffRange).isNotFound else { return }
        
        // skip modifying the selection in bidirectional text
        // -> Additional word boundaries may be not so necessary in RTL text.
        guard self.canModifySelectionCharacterwise(from: superCursor, to: newRange.isEmpty ? origin : newCursor, anchor: origin) else { return }
        
        // adjust selection range character by character
        var visitedRanges: Set<NSRange> = [self.selectedRange]
        while self.selectedRange != newRange {
            if (self.selectedRange.upperBound > newRange.upperBound) ||
               (self.selectedRange.lowerBound > newRange.lowerBound)
            {
                super.moveBackwardAndModifySelection(self)
            } else {
                super.moveForwardAndModifySelection(self)
            }
            
            // abort if the same selection appears again to avoid an infinite loop
            // in case the goal boundary is unreachable by the cursor movement
            guard visitedRanges.insert(self.selectedRange).inserted else { return assertionFailure() }
        }
    }
    
    
    // MARK: Text View Methods - Command-Arrow
    
    /// Moves the cursor to the beginning of the current visual line (⌘←).
    override func moveToBeginningOfLine(_ sender: Any?) {
        
        // handle manually for the Smart Home behavior that walks through
        // visual line start, indentation, and logical line start
        self.moveCursors(forward: false, affinity: .downstream) { range in
            self.locationOfBeginningOfLine(for: range.location)
        }
    }
    
    
    /// Moves the cursor to the beginning of the current visual line and modifies the selection (⇧⌘←).
    override func moveToBeginningOfLineAndModifySelection(_ sender: Any?) {
        
        guard self.hasMultipleInsertions || self.containsCRLF else {
            let selectedRange = self.selectedRange
            
            // determine the end of the selection to move based on the recorded anchor
            var movesUpperBound = !selectedRange.isEmpty && self.selectionOrigins.first == selectedRange.location
            let cursor = movesUpperBound ? selectedRange.upperBound : selectedRange.location
            let location = self.locationOfBeginningOfLine(for: cursor)
            
            // leave bidirectional text to the default implementation
            let anchor = (movesUpperBound && location >= selectedRange.location) ? selectedRange.location : selectedRange.upperBound
            guard self.canModifySelectionCharacterwise(from: cursor, to: location, anchor: anchor) else {
                return super.moveToBeginningOfLineAndModifySelection(sender)
            }
            
            // keep the whole selection and extend the lower side by re-anchoring
            // at the upper bound when the goal is behind the selection
            if movesUpperBound, location < selectedRange.location {
                self.setSelectedRange(NSRange(location: selectedRange.upperBound, length: 0))
                movesUpperBound = false
            }
            
            // repeat `moveBackwardAndModifySelection(_:)` until reaching the goal location
            // instead of setting `selectedRange` directly.
            // -> This avoids an issue where using ⇧→ immediately after this command
            //    expands the selection in the wrong direction. (2018-11, macOS 10.14, #863)
            var visitedRanges: Set<NSRange> = [self.selectedRange]
            while (movesUpperBound ? self.selectedRange.upperBound : self.selectedRange.location) > location {
                self.moveBackwardAndModifySelection(self)
                if movesUpperBound, self.selectedRange.isEmpty {
                    movesUpperBound = false
                }
                
                // abort if the same selection appears again to avoid an infinite loop
                // in case the goal boundary is unreachable by the cursor movement
                guard visitedRanges.insert(self.selectedRange).inserted else { return assertionFailure() }
            }
            return
        }
        
        self.moveCursorsAndModifySelection(forward: false, affinity: .downstream) { cursor, _ in
            self.locationOfBeginningOfLine(for: cursor)
        }
    }
    
    
    /// Moves the cursor to the end of the current visual line (⌘→).
    override func moveToEndOfLine(_ sender: Any?) {
        
        guard self.hasMultipleInsertions else {
            return super.moveToEndOfLine(sender)
        }
        
        self.moveCursors(forward: true, affinity: .upstream) { range in
            self.locationOfEndOfLine(for: range.upperBound)
        }
    }
    
    
    /// Moves the cursor to the end of the current visual line and modifies the selection (⇧⌘→).
    override func moveToEndOfLineAndModifySelection(_ sender: Any?) {
        
        guard self.hasMultipleInsertions || self.containsCRLF else {
            return super.moveToEndOfLineAndModifySelection(sender)
        }
        
        self.moveCursorsAndModifySelection(forward: true, affinity: .upstream) { cursor, _ in
            self.locationOfEndOfLine(for: cursor)
        }
    }
    
    
    // MARK: Text View Methods - Emacs
    
    /// Moves the cursor backward (^B).
    ///
    /// - Note: `opt↑` invokes first this method and then `moveToBeginningOfParagraph(_:)`.
    override func moveBackward(_ sender: Any?) {
        
        guard self.hasMultipleInsertions else {
            return super.moveBackward(sender)
        }
        
        // move in the logical order unlike `moveLeft(_:)` that moves in the visual order
        self.moveCursors(forward: false, affinity: .downstream) { range in
            range.isEmpty ? (self.string as NSString).index(before: range.location) : range.lowerBound
        }
    }
    
    
    /// Moves the cursor backward and modifies the selection (^⇧B).
    ///
    /// - Note: `opt⇧↓` invokes first this method and then `moveToEndOfParagraphAndModifySelection(_:)`.
    override func moveBackwardAndModifySelection(_ sender: Any?) {
        
        // -> The default implementation cannot handle CRLF line endings correctly (2022-02, macOS 12).
        guard self.hasMultipleInsertions || self.containsCRLF else {
            return super.moveBackwardAndModifySelection(sender)
        }
        
        self.moveCursorsAndModifySelection(forward: false, affinity: .downstream) { cursor, _ in
            (self.string as NSString).index(before: cursor)
        }
    }
    
    
    /// Moves the cursor forward (^F).
    ///
    /// - Note: `opt↓` invokes first this method and then `moveToEndOfParagraph(_:)`.
    override func moveForward(_ sender: Any?) {
        
        guard self.hasMultipleInsertions else {
            return super.moveForward(sender)
        }
        
        // move in the logical order unlike `moveRight(_:)` that moves in the visual order
        self.moveCursors(forward: true, affinity: .downstream) { range in
            range.isEmpty ? (self.string as NSString).index(after: range.location) : range.upperBound
        }
    }
    
    
    /// Moves the cursor forward and modifies the selection (^⇧F).
    ///
    /// - Note: `opt⇧↓` invokes first this method and then `moveToEndOfParagraphAndModifySelection(_:)`.
    override func moveForwardAndModifySelection(_ sender: Any?) {
        
        // -> The default implementation cannot handle CRLF line endings correctly (2022-02, macOS 12).
        guard self.hasMultipleInsertions || self.containsCRLF else {
            return super.moveForwardAndModifySelection(sender)
        }
        
        self.moveCursorsAndModifySelection(forward: true, affinity: .upstream) { cursor, _ in
            (self.string as NSString).index(after: cursor)
        }
    }
    
    
    /// Moves the cursor to the beginning of the logical line (^A).
    ///
    /// - Note: `opt↑` invokes first `moveBackward(_:)` and then this method.
    override func moveToBeginningOfParagraph(_ sender: Any?) {
        
        guard self.hasMultipleInsertions else {
            return super.moveToBeginningOfParagraph(sender)
        }
        
        self.moveCursors(forward: false, affinity: .downstream) { range in
            (self.string as NSString).lineStartIndex(at: range.lowerBound)
        }
    }
    
    
    /// Moves the cursor to the beginning of the logical line and modifies the selection (^⇧A).
    override func moveToBeginningOfParagraphAndModifySelection(_ sender: Any?) {
        
        guard self.hasMultipleInsertions || self.containsCRLF else {
            return super.moveToBeginningOfParagraphAndModifySelection(sender)
        }
        
        self.moveCursorsAndModifySelection(forward: false, affinity: .downstream) { cursor, _ in
            (self.string as NSString).lineStartIndex(at: cursor)
        }
    }
    
    
    /// Moves the cursor to the end of the logical line (^E).
    ///
    /// - Note: `opt↓` invokes first `moveForward(_:)` and then this method.
    override func moveToEndOfParagraph(_ sender: Any?) {
        
        guard self.hasMultipleInsertions else {
            return super.moveToEndOfParagraph(sender)
        }
        
        self.moveCursors(forward: true, affinity: .upstream) { range in
            (self.string as NSString).lineContentsEndIndex(at: range.upperBound)
        }
    }
    
    
    /// Moves the cursor to the end of the logical line and modifies the selection (^⇧E).
    override func moveToEndOfParagraphAndModifySelection(_ sender: Any?) {
        
        guard self.hasMultipleInsertions || self.containsCRLF else {
            return super.moveToEndOfParagraphAndModifySelection(sender)
        }
        
        self.moveCursorsAndModifySelection(forward: true, affinity: .upstream) { cursor, _ in
            (self.string as NSString).lineContentsEndIndex(at: cursor)
        }
    }
    
    
    /// Moves the cursor to the beginning of the word (^⌥B).
    override func moveWordBackward(_ sender: Any?) {
        
        // find word boundaries manually (see `moveWordLeft(_:)`)
        self.moveCursors(forward: false, affinity: .downstream) { range in
            self.nextWord(from: range.lowerBound, forward: false)
        }
    }
    
    
    /// Moves the cursor to the beginning of the word and modifies the selection (^⌥⇧B).
    override func moveWordBackwardAndModifySelection(_ sender: Any?) {
        
        guard self.hasMultipleInsertions || self.containsCRLF else {
            return self.moveWordAndModifySelection(sender, forward: false) { sender in
                super.moveWordBackwardAndModifySelection(sender)
            }
        }
        
        // -> Do not invoke super with multiple selections or CRLF line endings
        //    to take `additionalWordSeparators` and CRLF into account.
        //    (2025-12, macOS 26)
        
        self.moveCursorsAndModifySelection(forward: false, affinity: .downstream) { cursor, _ in
            self.nextWord(from: cursor, forward: false)
        }
    }
    
    
    /// Moves the cursor to the end of the word (^⌥F).
    override func moveWordForward(_ sender: Any?) {
        
        // find word boundaries manually (see `moveWordLeft(_:)`)
        self.moveCursors(forward: true, affinity: .downstream) { range in
            self.nextWord(from: range.upperBound, forward: true)
        }
    }
    
    
    /// Moves the cursor to the end of the word and modifies the selection (^⌥⇧F).
    override func moveWordForwardAndModifySelection(_ sender: Any?) {
        
        guard self.hasMultipleInsertions || self.containsCRLF else {
            return self.moveWordAndModifySelection(sender, forward: true) { sender in
                super.moveWordForwardAndModifySelection(sender)
            }
        }
        
        // -> Do not invoke super with multiple selections or CRLF line endings
        //    to take `additionalWordSeparators` and CRLF into account.
        //    (2025-12, macOS 26)
        
        self.moveCursorsAndModifySelection(forward: true, affinity: .upstream) { cursor, _ in
            self.nextWord(from: cursor, forward: true)
        }
    }
    
    // The following actions are also part of NSStandardKeyBindingResponding but are not implemented
    // because they appear just to bridge to the `moveTo{Beginning|End}OfLine*` series. (2019-01, macOS 10.14)
    
    // moveToLeftEndOfLine(_ sender: Any?)
    // moveToLeftEndOfLineAndModifySelection(_ sender: Any?)
    // moveToRightEndOfLine(_ sender: Any?)
    // moveToRightEndOfLineAndModifySelection(_ sender: Any?)
    
    
    // MARK: Text View Methods - Select
    
    /// Selects the logical line.
    override func selectParagraph(_ sender: Any?) {
        
        guard self.hasMultipleInsertions else {
            return super.selectParagraph(sender)
        }
        
        let ranges = self.insertionRanges
            .map { self.selectionRange(forProposedRange: $0, granularity: .selectByParagraph) }
        
        self.selectedRanges = ranges as [NSValue]
        
        self.scrollRangeToVisible(NSRange(ranges.first!.lowerBound..<ranges.last!.upperBound))
    }
    
    
    /// Selects a word or the next instance of the current selection.
    override func selectWord(_ sender: Any?) {
        
        if self.selectedRange.isEmpty {
            // select words where the cursors are located
            self.selectedRanges = self.insertionRanges.map { self.wordRange(at: $0.location) } as [NSValue]
            
        } else {
            let selectedRanges = self.selectedRanges.map(\.rangeValue)
            
            // select the next instance
            guard let lastRange = selectedRanges.last else { return assertionFailure() }
            
            let string = self.string as NSString
            let selectedWord = string.substring(with: lastRange)
            var nextRange = string.range(of: selectedWord, range: NSRange(lastRange.upperBound..<string.length))
            
            // resume from the top of the document
            if nextRange.isNotFound {
                var location = 0
                repeat {
                    nextRange = string.range(of: selectedWord, range: NSRange(location..<lastRange.lowerBound))
                    location = nextRange.upperBound
                    
                    guard !nextRange.isNotFound else { return }
                    
                } while selectedRanges.contains(where: { $0.intersects(nextRange) })
            }
            
            self.selectedRanges.append(NSValue(range: nextRange))
            self.scrollRangeToVisible(nextRange)
        }
    }
    
    
    // MARK: Actions
    
    /// Adds an insertion point just above the first selected range (^⇧↑).
    @IBAction func selectColumnUp(_ sender: Any?) {
        
        self.addSelectedColumn(affinity: .downstream)
    }
    
    
    /// Adds an insertion point just below the last selected range (^⇧↓).
    @IBAction func selectColumnDown(_ sender: Any?) {
        
        self.addSelectedColumn(affinity: .upstream)
    }
    
    
    /// Splits selections by lines.
    @IBAction func splitSelectionByLines(_ sender: Any?) {
        
        guard let ranges = self.rangesForUserTextChange?.map(\.rangeValue) else { return }
        
        self.selectedRanges = ranges
            .flatMap(self.string.lineContentsRanges(for:)) as [NSValue]
    }
    
    
    // MARK: Private Methods
    
    /// Checks whether the free end of the selection can be moved to the goal by repeating super's character-wise selection modification.
    ///
    /// - Note:
    ///   In bidirectional text, super's `move{Backward|Forward}AndModifySelection(_:)` selects the span between
    ///   the visual positions of the anchor and the cursor; thereby, the selection jumps or splits into multiple ranges.
    ///
    /// - Parameters:
    ///   - cursor: The current location of the free end of the selection.
    ///   - goal: The location where the free end of the selection should move to.
    ///   - anchor: The location of the fixed end of the selection.
    /// - Returns: `true` if the characters around the movement and the anchor are laid out without bidirectional reordering.
    private func canModifySelectionCharacterwise(from cursor: Int, to goal: Int, anchor: Int) -> Bool {
        
        guard let layoutManager = self.layoutManager else { return false }
        
        let length = (self.string as NSString).length
        let movementRange = NSRange(max(min(cursor, goal) - 1, 0)..<min(max(cursor, goal) + 1, length))
        let anchorRange = NSRange(max(anchor - 1, 0)..<min(anchor + 1, length))
        
        return layoutManager.isLeftToRight(in: movementRange) && layoutManager.isLeftToRight(in: anchorRange)
    }
    
    
    /// Whether the content can contain CRLF line endings that require handling the cursor movement manually.
    ///
    /// The text storage holds the file content as is, so that CRLF line endings can exist also in documents whose document line ending is not CRLF.
    private var containsCRLF: Bool {
        
        self.lineEnding == .crlf || (self.layoutManager as? LayoutManager)?.lineEndingScanner.inconsistentLineEndings
            .contains { $0.value == .crlf } ?? false
    }
    
    
    /// Checks whether the logical line at the given location ends with CRLF.
    ///
    /// - Parameter location: The character location in the line.
    /// - Returns: `true` if the line ending is CRLF; otherwise, `false`.
    private func isCRLFLine(at location: Int) -> Bool {
        
        let string = self.string as NSString
        
        // -> CRLF is the only line ending consisting of two characters.
        return string.lineRange(at: location).upperBound - string.lineContentsEndIndex(at: location) == 2
    }
    
    
    /// Returns the location of the end of the visual line where the insertion point at the given location is drawn.
    ///
    /// - Parameter location: The character location for which to return the line end.
    /// - Returns: The character location of the line end.
    private func locationOfEndOfLine(for location: Int) -> Int {
        
        guard let layoutManager = self.layoutManager else { return self.string.length }
        
        // stay at the soft-wrapped line end where the insertion point with the upstream affinity is drawn
        if self.selectionAffinity == .upstream, location > 0,
           layoutManager.lineFragmentRange(at: location - 1).upperBound == location
        {
            return location
        }
        
        return layoutManager.lineFragmentRange(at: location).upperBound
    }
}


// MARK: -

extension EditorTextView {
    
    // MARK: Deletion
    
    /// Deletes forward (fn-Delete / ^D).
    override func deleteForward(_ sender: Any?) {
        
        guard self.hasMultipleInsertions else {
            return super.deleteForward(sender)
        }
        
        guard self.multipleDelete(forward: true) else { return super.deleteForward(sender) }
    }
    
    
    /// Deletes to the end of the logical line (^K).
    override func deleteToEndOfParagraph(_ sender: Any?) {
        
        // -> The default implementation does not delete CRLF at the end of the line (2026-10, macOS 27, FB25382354).
        //    Use `deleteToEndOfLine(_:)` there instead, which deletes CRLF as expected,
        //    to put the deleted text in the kill buffer for `yank(_:)`.
        if self.isEditable, !self.hasMultipleInsertions, self.selectedRange.isEmpty,
           (self.string as NSString).lineContentsEndIndex(at: self.selectedRange.location) == self.selectedRange.location,
           self.isCRLFLine(at: self.selectedRange.location)
        {
            return super.deleteToEndOfLine(sender)
        }
        
        guard self.isEditable, self.hasMultipleInsertions else {
            return super.deleteToEndOfParagraph(sender)
        }
        
        self.deleteToEnd(sender) { endLocation in
            (self.string as NSString).lineContentsEndIndex(at: endLocation)
        }
    }
    
    
    /// Deletes to the end of the visual line.
    override func deleteToEndOfLine(_ sender: Any?) {
        
        // -> The default implementation also deletes CRLF when the visual line ends with it (2026-11, macOS 27).
        //    Use `deleteToEndOfParagraph(_:)` there instead, which deletes the same range as expected,
        //    to put the deleted text in the kill buffer for `yank(_:)`.
        if self.isEditable, !self.hasMultipleInsertions, self.selectedRange.isEmpty {
            let location = self.selectedRange.location
            let contentsEnd = (self.string as NSString).lineContentsEndIndex(at: location)
            
            if location < contentsEnd, self.isCRLFLine(at: location), self.locationOfEndOfLine(for: location) == contentsEnd {
                return super.deleteToEndOfParagraph(sender)
            }
        }
        
        guard self.isEditable, self.hasMultipleInsertions else {
            return super.deleteToEndOfLine(sender)
        }
        
        self.deleteToEnd(sender, upTo: self.locationOfEndOfLine(for:))
    }
    
    
    /// Deletes from each insertion point to the given end, or the line ending at the end of the logical line, or the selected text if any.
    ///
    /// - Parameters:
    ///   - sender: The sender of the action.
    ///   - endLocation: The closure returning the location to delete to from the insertion point at the given location.
    ///   - location: The location of an insertion point.
    private func deleteToEnd(_ sender: Any?, upTo endLocation: (_ location: Int) -> Int) {
        
        if self.rangesForUserTextChange?.contains(where: { !$0.rangeValue.isEmpty }) == true {
            return self.deleteForward(sender)
        }
        
        // calculate each deletion before merging ranges so that a cursor at the logical line end
        // deletes the line ending even when another deletion reaches the same position
        let string = self.string as NSString
        let ranges = self.insertionRanges
            .map { range in
                let upperBound = (range.location == string.lineContentsEndIndex(at: range.location))
                    ? string.lineRange(at: range.location).upperBound  // delete the line ending
                    : max(endLocation(range.location), range.location)  // for a cursor between CR and LF
                return NSRange(range.location..<upperBound)
            }
            .merged
        
        guard ranges.contains(where: { !$0.isEmpty }) else { return }
        
        // keep empty ranges to preserve cursors at soft-wrapped line ends and the document end
        self.insertText("", replacementRanges: ranges)
    }
    
    
    /// Deletes to the beginning of the logical line.
    override func deleteToBeginningOfParagraph(_ sender: Any?) {
        
        guard self.isEditable else {
            return super.deleteToBeginningOfParagraph(sender)
        }
        
        // -> Do not invoke super, even with a single selection,
        //    to delete the line ending at the beginning of the line as `deleteToBeginningOfLine(_:)` does.
        
        if self.rangesForUserTextChange?.contains(where: { !$0.rangeValue.isEmpty }) == true {
            return self.deleteBackward(sender)
        }
        
        self.moveToBeginningOfParagraphAndModifySelection(sender)
        self.deleteBackward(sender)
    }
    
    
    /// Deletes to the beginning of the visual line (⌘-Delete).
    override func deleteToBeginningOfLine(_ sender: Any?) {
        
        guard self.isEditable else {
            return super.deleteToBeginningOfLine(sender)
        }
        
        // -> Do not invoke super, even with a single selection, because the behavior of
        //    `moveToBeginningOfLineAndModifySelection` differs from the default implementation.
        
        if self.rangesForUserTextChange?.contains(where: { !$0.rangeValue.isEmpty }) == true {
            return self.deleteBackward(sender)
        }
        
        self.moveToBeginningOfLineAndModifySelection(sender)
        self.deleteBackward(sender)
    }
    
    
    /// Deletes to the beginning of the word (⌥-Delete).
    override func deleteWordBackward(_ sender: Any?) {
        
        guard self.isEditable else {
            return super.deleteWordBackward(sender)
        }
        
        // -> Do not invoke super, even with a single selection,
        //    to take `additionalWordSeparators` into account.
        //    (2025-12, macOS 26)
        
        if self.rangesForUserTextChange?.contains(where: { !$0.rangeValue.isEmpty }) == true {
            return self.deleteBackward(sender)
        }
        
        self.moveWordBackwardAndModifySelection(sender)
        self.deleteBackward(sender)
    }
    
    
    /// Deletes to the end of the word (⌥⌦).
    override func deleteWordForward(_ sender: Any?) {
        
        guard self.isEditable else {
            return super.deleteWordForward(sender)
        }
        
        // -> Do not invoke super, even with a single selection,
        //    to take `additionalWordSeparators` into account.
        //    (2025-12, macOS 26)
        
        if self.rangesForUserTextChange?.contains(where: { !$0.rangeValue.isEmpty }) == true {
            return self.deleteForward(sender)
        }
        
        self.moveWordForwardAndModifySelection(sender)
        self.deleteForward(sender)
    }
    
    
    // MARK: Editing
    
    /// Transposes the characters around each insertion point (^T).
    override func transpose(_ sender: Any?) {
        
        // -> Do not invoke super, even with a single insertion point,
        //    to behave the same as with multiple insertion points
        //    and to workaround the framework issue with CRLF (2026-07, macOS 27).
        
        guard let context = self.string.transpose(at: self.insertionRanges) else { return }
        
        self.edit(with: context)
    }
}


extension EditorTextView {
    
    private static let additionalWordSeparators = CharacterSet(charactersIn: ".,:")
    
    
    /// Returns whether the character at the given location is an additional word separator, such as `.` and `:`.
    ///
    /// - Parameter location: The UTF-16 based character index.
    /// - Returns: `true` if the character is an additional word separator; otherwise, `false`.
    func isAdditionalWordSeparator(at location: Int) -> Bool {
        
        let string = self.string as NSString
        
        guard
            (0..<string.length).contains(location),
            let character = Unicode.Scalar(string.character(at: location))
        else { return false }
        
        return Self.additionalWordSeparators.contains(character)
    }
    
    
    /// Returns the word range that includes the given location.
    ///
    /// - Parameter location: The character index to find the word range.
    /// - Returns: The range of the word.
    func wordRange(at location: Int) -> NSRange {
        
        let proposedWordRange = super.selectionRange(forProposedRange: NSRange(location: location, length: 0), granularity: .selectByWord)
        let delimiterSearchLocation: Int
        
        if proposedWordRange.contains(location) {
            delimiterSearchLocation = location
        } else if location == proposedWordRange.upperBound, !proposedWordRange.isEmpty {
            delimiterSearchLocation = (self.string as NSString).index(before: location)
        } else {
            return proposedWordRange
        }
        
        let string = self.string as NSString
        
        // select the delimiter itself
        if let character = Unicode.Scalar(string.character(at: delimiterSearchLocation)),
           Self.additionalWordSeparators.contains(character)
        {
            return string.rangeOfComposedCharacterSequence(at: delimiterSearchLocation)
        }
        
        // treat some additional punctuation, such as `.` and `:`, as word delimiters
        return string.rangeOfCharacter(until: Self.additionalWordSeparators, at: delimiterSearchLocation, range: proposedWordRange)
    }
    
    
    /// Returns the index of the first character of the word after or before the given index by taking custom additional word delimiters into consideration.
    ///
    /// - Parameters:
    ///   - location: The index in the attribute string.
    ///   - isForward: `true` to search forward; otherwise, `false`.
    /// - Returns: The index of the first character of the word after the given index if `isForward` is `true`; otherwise, after the given index.
    private func nextWord(from location: Int, forward isForward: Bool) -> Int {
        
        self.textStorage!.nextWord(from: location, forward: isForward, delimiters: Self.additionalWordSeparators)
    }
}


private extension NSAttributedString {
    
    /// Returns the index of the first character of the word after or before the given index by taking custom additional word delimiters into consideration.
    ///
    /// - Parameters:
    ///   - location: The index in the attributed string.
    ///   - isForward: `true` to search forward; otherwise, `false`.
    ///   - delimiters: Additional characters to treat as word delimiters.
    /// - Returns: The index of the first character of the word after the given index if `isForward` is `true`; otherwise, after the given index.
    final func nextWord(from location: Int, forward isForward: Bool, delimiters: CharacterSet) -> Int {
        
        assert(location >= 0)
        assert(location <= self.length)
        
        guard (isForward && location < self.length) || (!isForward && location > 0) else { return location }
        
        let rawNextIndex = self.nextWord(from: location, forward: isForward)
        
        guard !delimiters.isEmpty else { return rawNextIndex }
        
        let string = self.string as NSString
        let lastCharacterIndex = isForward ? max(rawNextIndex - 1, 0) : rawNextIndex
        let characterRange = string.rangeOfComposedCharacterSequence(at: lastCharacterIndex)
        let nextIndex = isForward ? characterRange.upperBound : characterRange.lowerBound
        
        // exclude the delimiter cluster adjacent to the given location from the search range
        // -> Otherwise, a delimiter forming a single character cluster with combining marks
        //    just behind the location is found again and the cursor cannot move over it.
        let searchBound = isForward
            ? location + 1
            : string.rangeOfComposedCharacterSequence(at: location - 1).lowerBound
        
        let options: NSString.CompareOptions = isForward ? [.literal] : [.literal, .backwards]
        let range = isForward ? searchBound..<nextIndex : nextIndex..<searchBound
        let trimmedRange = string.rangeOfCharacter(from: delimiters, options: options, range: NSRange(range))
        
        guard !trimmedRange.isNotFound else { return nextIndex }
        
        return isForward
            ? string.rangeOfComposedCharacterSequence(at: trimmedRange.lowerBound).lowerBound
            : string.rangeOfComposedCharacterSequence(at: trimmedRange.upperBound - 1).upperBound
    }
}
