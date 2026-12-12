//
//  NSTextView+TextReplacement.swift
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
import StringUtils
import TextEditing

extension NSTextView {
    
    // MARK: Public Methods
    
    /// Replaces the content according to EditingContext.
    ///
    /// - Parameters:
    ///   - context: The editing context.
    ///   - actionName: The action name for the undo manager.
    /// - Returns: `true` if the edit was applied; otherwise, `false`.
    @discardableResult final func edit(with context: EditingContext, actionName: String? = nil) -> Bool {
        
        self.replace(with: context.strings, ranges: context.ranges, selectedRanges: context.selectedRanges, actionName: actionName)
    }
    
    
    /// Performs simple text replacement.
    ///
    /// - Parameters:
    ///   - string: The replacement string.
    ///   - range: The range to replace.
    ///   - selectedRange: The selected range after replacement.
    ///   - actionName: The action name for the undo manager.
    /// - Returns: `true` if the replacement was applied; otherwise, `false`.
    @discardableResult final func replace(with string: String, range: NSRange, selectedRange: NSRange?, actionName: String? = nil) -> Bool {
        
        let selectedRanges: [NSRange]? = selectedRange.map { [$0] }
        
        return self.replace(with: [string], ranges: [range], selectedRanges: selectedRanges, actionName: actionName)
    }
    
    
    /// Performs multiple text replacements.
    ///
    /// - Parameters:
    ///   - strings: The replacement strings.
    ///   - ranges: The ranges to replace.
    ///   - selectedRanges: The selected ranges after replacement.
    ///   - originalString: The original document string, if available for undoing a whole-document replacement.
    ///   - actionName: The action name for the undo manager.
    /// - Returns: `true` if the replacement was applied; otherwise, `false`.
    @discardableResult final func replace(with strings: [String], ranges: [NSRange], selectedRanges: [NSRange]?, originalString: String? = nil, actionName: String? = nil) -> Bool {
        
        assert(Thread.isMainThread)
        assert(strings.count == ranges.count, "unbalanced number of strings and ranges for multiple replacement")
        
        guard
            self.isEditable,
            !strings.isEmpty,
            let textStorage = self.textStorage
        else { return false }
        
        // register undo for the selection restoration
        // -> Prefer using `rangesForUserTextChange` to save also multi-insertion points.
        let undoRanges = (self.rangesForUserTextChange ?? self.selectedRanges).map(\.rangeValue)
        self.setSelectedRangesWithUndo(undoRanges)
        
        // -> AppKit fixes font attributes throughout the replaced range when copying it for undo (2026-12, macOS 27).
        if let originalString, (self as? EditorTextView)?.isLargeDocument == true,
           ranges == [textStorage.range], self.allowsUndo, let undoManager = self.undoManager
        {
            self.allowsUndo = false
            defer { self.allowsUndo = true }
            
            guard self.shouldChangeText(inRanges: ranges as [NSValue], replacementStrings: strings) else { return false }
            
            textStorage.registerUndoForReplacement(with: originalString, in: undoManager)
        } else {
            guard self.shouldChangeText(inRanges: ranges as [NSValue], replacementStrings: strings) else { return false }
        }
        
        // set action name
        if let actionName {
            self.undoManager?.setActionName(actionName)
        }
        
        // manually calculate the cursor locations after the replacement for multiple insertions
        let selectedRanges: [NSRange]? = {
            // use ones when explicitly specified
            if let selectedRanges { return selectedRanges }
            
            // let NSTextView calculate by single insertion editing
            guard
                let insertionRanges = self.rangesForUserTextChange?.map(\.rangeValue),
                insertionRanges.count > 1,
                insertionRanges == ranges
            else { return nil }
            
            var offset = 0
            return zip(ranges, strings).map { range, string in
                let length = string.length
                let location = range.lowerBound + offset + length
                offset += length - range.length
                
                return NSRange(location: location, length: 0)
            }
        }()
        
        textStorage.beginEditing()
        // use a backward enumeration to skip adjustment of applying location
        for (string, range) in zip(strings, ranges).reversed() {
            let attrString = NSAttributedString(string: string, attributes: self.typingAttributes)
            
            textStorage.replaceCharacters(in: range, with: attrString)
        }
        textStorage.endEditing()
        
        // post didEdit notification (It's not posted automatically, since here NSTextStorage is directly edited.)
        self.didChangeText()
        
        // apply new selection ranges
        self.setSelectedRangesWithUndo(selectedRanges ?? self.selectedRanges.map(\.rangeValue))
        
        return true
    }
    
    
    /// Performs undoable selection change.
    ///
    /// - Parameter ranges: The selected ranges.
    final func setSelectedRangesWithUndo(_ ranges: [NSRange]) {
        
        let undoRanges = (self.rangesForUserTextChange ?? self.selectedRanges).map(\.rangeValue)
        self.undoManager?.registerUndo(withTarget: self) { target in
            target.setSelectedRangesWithUndo(undoRanges)
        }
        
        if let self = self as? any MultiCursorEditing,
           let set = self.prepareForSelectionUpdate(ranges)
        {
            self.selectedRanges = set.selectedRanges
            self.insertionLocations = set.insertionLocations
        } else {
            self.selectedRanges = ranges as [NSValue]
        }
    }
    
    
    // MARK: Actions
    
    /// Inputs a backslash (\\) to the insertion points.
    @IBAction final func inputBackSlash(_ sender: Any?) {
        
        self.insertText("\\", replacementRange: .notFound)
    }
    
    
    /// Inputs an Yen sign (¥) to the insertion points.
    @IBAction final func inputYenMark(_ sender: Any?) {
        
        self.insertText("¥", replacementRange: .notFound)
    }
}


private extension NSTextStorage {
    
    /// Registers an undo action that restores the plain text even if the split editor that made the change has been closed.
    ///
    /// - Parameters:
    ///   - string: The entire string to restore.
    ///   - undoManager: The document's undo manager.
    @MainActor func registerUndoForReplacement(with string: String, in undoManager: UndoManager) {
        
        undoManager.registerUndo(withTarget: self) { [unowned undoManager] textStorage in
            textStorage.registerUndoForReplacement(with: textStorage.string.immutable, in: undoManager)
            
            let textView = textStorage.layoutManagers.lazy.compactMap(\.firstTextView).first
            let replacement = NSAttributedString(string: string, attributes: textView?.typingAttributes)
            textStorage.replaceCharacters(in: textStorage.range, with: replacement)
            textView?.didChangeText()
        }
    }
}


extension String {
    
    /// Creates a String from Any but `anyString` must be either String or NSAttributedString.
    ///
    /// - Parameter anyString: String or NSAttributedString.
    init?(anyString: Any) {
        
        guard let string = switch anyString {
            case let string as String: string
            case let attributedString as NSAttributedString: attributedString.string
            default: nil
        } else { return nil }
        
        self = string
    }
}
