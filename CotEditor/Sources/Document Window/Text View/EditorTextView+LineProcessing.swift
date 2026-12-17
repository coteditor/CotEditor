//
//  EditorTextView+LineProcessing.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2016-01-10.
//
//  ---------------------------------------------------------------------------
//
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
import SwiftUI
import LineEnding
import LineSort
import StringUtils
import TextEditing

extension EditorTextView {
    
    // MARK: Action Messages
    
    /// Moves selected line up.
    @IBAction func moveLineUp(_ sender: Any?) {
        
        guard
            let ranges = self.rangesForUserTextChange?.map(\.rangeValue),
            let context = self.string.moveLineUp(in: ranges)
        else { return NSSound.beep() }
        
        self.edit(with: context, actionName: String(localized: "Move Line", table: "MainMenu", comment: "verb; undo action name"))
        self.scrollRangeToVisible(self.selectedRange)
    }
    
    
    /// Moves selected line down.
    @IBAction func moveLineDown(_ sender: Any?) {
        
        guard
            let ranges = self.rangesForUserTextChange?.map(\.rangeValue),
            let context = self.string.moveLineDown(in: ranges)
        else { return NSSound.beep() }
        
        self.edit(with: context, actionName: String(localized: "Move Line", table: "MainMenu", comment: "verb; undo action name"))
        self.scrollRangeToVisible(self.selectedRange)
    }
    
    
    /// Sorts selected lines (only in the first selection) ascending.
    @IBAction func sortLinesAscending(_ sender: Any?) {
        
        // process whole document if no text selected
        let range = self.selectedRange.isEmpty ? self.string.range : self.selectedRange
        
        guard let context = self.string.sortLinesAscending(in: range, baseLineEnding: self.lineEnding.string) else { return }
        
        self.isApprovedTextChange = true
        defer { self.isApprovedTextChange = false }
        
        self.edit(with: context, actionName: String(localized: "Sort Lines", table: "MainMenu", comment: "verb; undo action name"))
    }
    
    
    /// Reverses selected lines (only in the first selection).
    @IBAction func reverseLines(_ sender: Any?) {
        
        // process whole document if no text selected
        let range = self.selectedRange.isEmpty ? self.string.range : self.selectedRange
        
        guard let context = self.string.reverseLines(in: range, baseLineEnding: self.lineEnding.string) else { return }
        
        self.isApprovedTextChange = true
        defer { self.isApprovedTextChange = false }
        
        self.edit(with: context, actionName: String(localized: "Reverse Lines", table: "MainMenu", comment: "verb; undo action name"))
    }
    
    
    /// Shuffles selected lines (only in the first selection).
    @IBAction func shuffleLines(_ sender: Any?) {
        
        // process whole document if no text selected
        let range = self.selectedRange.isEmpty ? self.string.range : self.selectedRange
        
        guard let context = self.string.shuffleLines(in: range, baseLineEnding: self.lineEnding.string) else { return }
        
        self.isApprovedTextChange = true
        defer { self.isApprovedTextChange = false }
        
        self.edit(with: context, actionName: String(localized: "Shuffle Lines", table: "MainMenu", comment: "verb; undo action name"))
    }
    
    
    /// Deletes duplicate lines in selection.
    @IBAction func deleteDuplicateLine(_ sender: Any?) {
        
        guard let selectedRanges = self.rangesForUserTextChange?.map(\.rangeValue) else { return }
        
        // process whole document if no text selected
        let ranges = self.selectedRange.isEmpty ? [self.string.range] : selectedRanges
        
        guard let context = self.string.deleteDuplicateLine(in: ranges) else { return }
        
        self.edit(with: context, actionName: String(localized: "Delete Duplicate Lines", table: "MainMenu", comment: "verb; undo action name"))
    }
    
    
    /// Duplicates selected lines below.
    @IBAction func duplicateLine(_ sender: Any?) {
        
        guard let selectedRanges = self.rangesForUserTextChange?.map(\.rangeValue) else { return }
        
        guard let context = self.string.duplicateLine(in: selectedRanges, lineEnding: self.lineEnding.rawValue) else { return }
        
        self.edit(with: context, actionName: String(localized: "Duplicate Line", table: "MainMenu", comment: "verb; undo action name"))
    }
    
    
    /// Removes selected lines.
    @IBAction func deleteLine(_ sender: Any?) {
        
        guard let selectedRanges = self.rangesForUserTextChange?.map(\.rangeValue) else { return }
        
        guard let context = self.string.deleteLine(in: selectedRanges) else { return }
        
        self.edit(with: context, actionName: String(localized: "Delete Line", table: "MainMenu", comment: "verb; undo action name"))
    }
    
    
    /// Joins the lines in the selections when the selections contain more than one line break; otherwise join the line where the cursor exists to the subsequent line.
    @IBAction func joinLines(_ sender: Any?) {
        
        guard let selectedRanges = self.rangesForUserTextChange?.map(\.rangeValue) else { return }
        
        let context = if selectedRanges.contains(where: { !$0.isEmpty }) {
            self.string.joinLines(in: selectedRanges)
        } else {
            self.string.joinLines(after: selectedRanges)
        }
        
        self.edit(with: context, actionName: String(localized: "Join Lines", table: "MainMenu", comment: "verb; undo action name"))
    }
    
    
    /// Trims all trailing whitespace.
    @IBAction func trimTrailingWhitespace(_ sender: Any?) {
        
        self.trimTrailingWhitespace()
    }
    
    
    /// Shows the pattern sort sheet.
    @IBAction func patternSort(_ sender: Any?) {
        
        guard self.isEditable else { return NSSound.beep() }
        
        // sample the first line
        let selection = self.selectedRange.isEmpty ? NSRange() : self.selectedRange
        let string = self.string as NSString
        let lineRange = string.lineContentsRange(at: selection.location)
        let sampleLine = string.substring(with: lineRange)
        
        self.window?.beginSheet {
            PatternSortView(sampleLine: sampleLine, sampleFontName: self.font?.fontName) { [weak self] pattern, options in
                self?.sortLines(pattern: pattern, options: options)
            }
            .scenePadding()
        }
    }
    
    
    /// Shows the line numbering sheet.
    @IBAction func insertNumbers(_ sender: Any?) {
        
        guard self.isEditable else { return NSSound.beep() }
        
        // sample the first line
        let selection = self.rangesForUserTextChange?.first?.rangeValue ?? self.selectedRange
        let string = self.string as NSString
        let lineRange = string.lineRange(at: selection.location)
        let sampleLine = string.substring(with: lineRange)
        let sampleRange = selection.intersection(lineRange)?.shifted(by: -lineRange.location) ?? NSRange(location: lineRange.length, length: 0)
        
        self.window?.beginSheet {
            LineNumberingView(rule: self.numberingRule, sampleLine: sampleLine, sampleRange: sampleRange, sampleFontName: self.font?.fontName) { [weak self] rule in
                guard let self else { return }
                
                self.numberingRule = rule
                
                guard
                    let editingRanges = self.rangesForUserTextChange?.map(\.rangeValue),
                    let context = rule.number(self.string, in: editingRanges)
                else { return }
                
                self.edit(with: context)
            }
            .scenePadding()
        }
    }
    
    
    // MARK: Private Methods
    
    /// Sorts lines in the text.
    ///
    /// - Parameters:
    ///   - pattern: The sort pattern.
    ///   - options: The sort options.
    private func sortLines(pattern: some SortPattern, options: SortOptions) {
        
        // process whole document if no text selected
        let range = self.selectedRange.isEmpty ? self.string.range : self.selectedRange
        
        let string = self.string as NSString
        let lineRange = string.lineRange(for: range)
        
        guard !lineRange.isEmpty else { return }
        
        let lineString = string.substring(with: lineRange)
        let includesTrailingLineEnding = lineString.last?.isNewline == true
        let newString = pattern.sort(lineString, options: options, baseLineEnding: self.lineEnding.string)
        // -> select the whole string without the trailing line ending, as the last line can be an empty line moved from another position
        let length = includesTrailingLineEnding
            ? (newString as NSString).lineContentsRange(for: newString.range).length
            : newString.length
        let selectedRange = NSRange(location: lineRange.location, length: length)
        
        self.isApprovedTextChange = true
        defer { self.isApprovedTextChange = false }
        
        self.replace(with: newString, range: lineRange, selectedRange: selectedRange,
                     actionName: String(localized: "Sort Lines", table: "MainMenu", comment: "verb; undo action name"))
    }
}


extension EditorTextView {
    
    /// Trims trailing whitespace in the text.
    ///
    /// - Parameter keepingEditingPoint: Whether keeping whitespace in the lines where insertion points are present.
    final func trimTrailingWhitespace(keepingEditingPoint: Bool = false) {
        
        let ignoringEmptyLines = !self.trimsWhitespaceOnlyLines
        let editingRanges = (self.rangesForUserTextChange ?? self.selectedRanges).map(\.rangeValue)
        
        guard let context = self.string.trimTrailingWhitespace(ignoringEmptyLines: ignoringEmptyLines, keepingEditingPoint: keepingEditingPoint, in: editingRanges) else { return }
        
        self.edit(with: context, actionName: String(localized: "Trim Trailing Whitespace", table: "MainMenu", comment: "verb; undo action name"))
    }
    
    
    /// Adds a line ending to the end of the text unless the text is empty or already ends with one.
    final func insertFinalLineEnding() {
        
        guard let lastCharacter = self.string.last, !lastCharacter.isNewline else { return }
        
        // -> Keep the insertion points at the end of the text on the last line.
        let selectedRanges = (self.rangesForUserTextChange ?? self.selectedRanges).map(\.rangeValue)
        
        self.replace(with: [self.lineEnding.string], ranges: [NSRange(location: self.string.length, length: 0)], selectedRanges: selectedRanges)
    }
}
