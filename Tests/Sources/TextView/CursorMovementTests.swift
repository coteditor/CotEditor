//
//  CursorMovementTests.swift
//  Tests
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-10-31.
//
//  ---------------------------------------------------------------------------
//
//  © 2026 1024jp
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
import Testing
import LineEnding
@testable import CotEditor

@MainActor struct CursorMovementTests {
    
    /// Tests that moving forward word by word with a single cursor stops at additional word separators.
    @Test func moveWordForwardWithSingleCursor() {
        
        let textView = makeEditorTextView(string: "abc.def ghi:jkl")
        
        textView.moveWordForward(nil)
        #expect(textView.selectedRange == NSRange(3..<3))
        
        textView.moveWordForward(nil)
        #expect(textView.selectedRange == NSRange(7..<7))
        
        textView.moveWordForward(nil)
        #expect(textView.selectedRange == NSRange(11..<11))
        
        textView.moveWordForward(nil)
        #expect(textView.selectedRange == NSRange(15..<15))
    }
    
    
    /// Tests that selecting a word at an additional word separator selects the separator itself.
    @Test func selectWordAtSeparator() {
        
        let textView = makeEditorTextView(string: "abc.def")
        
        #expect(textView.selectionRange(forProposedRange: NSRange(3..<3), granularity: .selectByWord) == NSRange(3..<4))
    }
    
    
    /// Tests that moving backward word by word with a single cursor stops at additional word separators.
    @Test func moveWordBackwardWithSingleCursor() {
        
        let textView = makeEditorTextView(string: "abc.def ghi:jkl", selectedRange: NSRange(15..<15))
        
        textView.moveWordBackward(nil)
        #expect(textView.selectedRange == NSRange(12..<12))
        
        textView.moveWordBackward(nil)
        #expect(textView.selectedRange == NSRange(8..<8))
        
        textView.moveWordBackward(nil)
        #expect(textView.selectedRange == NSRange(4..<4))
        
        textView.moveWordBackward(nil)
        #expect(textView.selectedRange == NSRange(0..<0))
    }
    
    
    /// Tests that the word boundaries of the forward/backward movements match the ones of the right/left movements in left-to-right text.
    @Test func moveWordForwardAndBackwardMatchLeftAndRight() {
        
        let string = "abc.def ghi:jkl, mno\n  foo(bar) 1.5"
        
        for location in 0...(string as NSString).length {
            for range in [NSRange(location: location, length: 0), NSRange(location: max(location - 2, 0), length: min(location, 2))] {
                let forward = makeEditorTextView(string: string, selectedRange: range)
                let right = makeEditorTextView(string: string, selectedRange: range)
                forward.moveWordForward(nil)
                right.moveWordRight(nil)
                #expect(forward.selectedRange == right.selectedRange, "range: \(range)")
                
                let backward = makeEditorTextView(string: string, selectedRange: range)
                let left = makeEditorTextView(string: string, selectedRange: range)
                backward.moveWordBackward(nil)
                left.moveWordLeft(nil)
                #expect(backward.selectedRange == left.selectedRange, "range: \(range)")
            }
        }
    }
    
    
    /// Tests that moving word by word with a single cursor stops at additional word separators also in right-to-left text.
    @Test func moveWordForwardAndBackwardInRTL() {
        
        do {
            let textView = makeEditorTextView(string: "שלום עולם.טוב מאוד", selectedRange: NSRange(4..<4))
            
            textView.moveWordForward(nil)
            #expect(textView.selectedRange == NSRange(9..<9))
        }
        
        do {
            let textView = makeEditorTextView(string: "שלום עולם.טוב מאוד", selectedRange: NSRange(13..<13))
            
            textView.moveWordBackward(nil)
            #expect(textView.selectedRange == NSRange(10..<10))
        }
    }
    
    
    /// Tests that the backward/forward movements follow the logical order in right-to-left text regardless of the number of cursors.
    @Test func moveBackwardAndForwardInLogicalOrder() {
        
        do {
            let textView = makeEditorTextView(string: "שלום\nעולם", selectedRange: NSRange(2..<2))
            
            textView.moveBackward(nil)
            #expect(textView.insertionRanges == [NSRange(1..<1)])
            
            textView.moveForward(nil)
            textView.moveForward(nil)
            #expect(textView.insertionRanges == [NSRange(3..<3)])
        }
        
        do {
            let textView = makeEditorTextView(string: "שלום\nעולם", selectedRange: NSRange(2..<2), insertionLocations: [7])
            
            textView.moveBackward(nil)
            #expect(textView.insertionRanges == [NSRange(1..<1), NSRange(6..<6)])
            
            textView.moveForward(nil)
            textView.moveForward(nil)
            #expect(textView.insertionRanges == [NSRange(3..<3), NSRange(8..<8)])
        }
    }
    
    
    /// Tests that the backward/forward movements collapse selections to the logical bounds regardless of the number of selections.
    @Test func moveBackwardAndForwardCollapseSelectionsInLogicalOrder() {
        
        do {
            let textView = makeEditorTextView(string: "שלום עולם", selectedRange: NSRange(1..<3))
            
            textView.moveBackward(nil)
            #expect(textView.insertionRanges == [NSRange(1..<1)])
        }
        
        do {
            let textView = makeEditorTextView(string: "שלום עולם", selectedRange: NSRange(1..<3))
            
            textView.moveForward(nil)
            #expect(textView.insertionRanges == [NSRange(3..<3)])
        }
        
        do {
            let textView = makeEditorTextView(string: "שלום עולם")
            textView.selectedRanges = [NSRange(1..<3), NSRange(5..<7)] as [NSValue]
            
            textView.moveBackward(nil)
            #expect(textView.insertionRanges == [NSRange(1..<1), NSRange(5..<5)])
        }
        
        do {
            let textView = makeEditorTextView(string: "שלום עולם")
            textView.selectedRanges = [NSRange(1..<3), NSRange(5..<7)] as [NSValue]
            
            textView.moveForward(nil)
            #expect(textView.insertionRanges == [NSRange(3..<3), NSRange(7..<7)])
        }
    }
    
    
    /// Tests that the backward/forward selection modifications follow the logical order in right-to-left text regardless of the number of cursors.
    @Test func moveBackwardAndForwardModifySelectionInLogicalOrder() {
        
        do {
            let textView = makeEditorTextView(string: "שלום\nעולם", selectedRange: NSRange(2..<2))
            
            textView.moveBackwardAndModifySelection(nil)
            #expect(textView.insertionRanges == [NSRange(1..<2)])
        }
        
        do {
            let textView = makeEditorTextView(string: "שלום\nעולם", selectedRange: NSRange(2..<2))
            
            textView.moveForwardAndModifySelection(nil)
            #expect(textView.insertionRanges == [NSRange(2..<3)])
        }
        
        do {
            let textView = makeEditorTextView(string: "שלום\nעולם", selectedRange: NSRange(2..<2), insertionLocations: [7])
            
            textView.moveBackwardAndModifySelection(nil)
            #expect(textView.insertionRanges == [NSRange(1..<2), NSRange(6..<7)])
        }
        
        do {
            let textView = makeEditorTextView(string: "שלום\nעולם", selectedRange: NSRange(2..<2), insertionLocations: [7])
            
            textView.moveForwardAndModifySelection(nil)
            #expect(textView.insertionRanges == [NSRange(2..<3), NSRange(7..<8)])
        }
    }
    
    
    /// Tests that Option-↑ moves to the beginning of the previous paragraph in right-to-left text regardless of the number of cursors.
    @Test func moveToBeginningOfPreviousParagraphInRTL() {
        
        // emulate Option-↑ that invokes `moveBackward(_:)` and then `moveToBeginningOfParagraph(_:)`
        
        do {
            let textView = makeEditorTextView(string: "שלום\nעולם\nטוב", selectedRange: NSRange(10..<10))
            
            textView.moveBackward(nil)
            textView.moveToBeginningOfParagraph(nil)
            #expect(textView.insertionRanges == [NSRange(5..<5)])
        }
        
        do {
            let textView = makeEditorTextView(string: "שלום\nעולם\nטוב", selectedRange: NSRange(5..<5), insertionLocations: [10])
            
            textView.moveBackward(nil)
            textView.moveToBeginningOfParagraph(nil)
            #expect(textView.insertionRanges == [NSRange(0..<0), NSRange(5..<5)])
        }
    }
    
    
    /// Tests that the backward/forward movements step over composed character sequences and CRLF.
    @Test func moveBackwardAndForwardOverCompositeCharacters() {
        
        do {
            let textView = makeEditorTextView(string: "e\u{301}x\r\ny", lineEnding: .crlf, selectedRange: NSRange(2..<2), insertionLocations: [5])
            
            textView.moveBackward(nil)
            #expect(textView.insertionRanges == [NSRange(0..<0), NSRange(3..<3)])
            
            textView.moveForward(nil)
            #expect(textView.insertionRanges == [NSRange(2..<2), NSRange(5..<5)])
        }
        
        do {
            let textView = makeEditorTextView(string: "a\r\nb", lineEnding: .crlf, selectedRange: NSRange(3..<3))
            
            textView.moveBackwardAndModifySelection(nil)
            #expect(textView.insertionRanges == [NSRange(1..<3)])
        }
    }
    
    
    /// Tests that expanding the selection paragraph by paragraph with a single cursor stops at the end of each line contents.
    @Test func moveParagraphForwardAndModifySelectionWithSingleCursor() {
        
        let textView = makeEditorTextView(string: "abc def\nghi jkl\n\nmno", selectedRange: NSRange(2..<2))
        
        textView.moveParagraphForwardAndModifySelection(nil)
        #expect(textView.selectedRange == NSRange(2..<7))
        
        textView.moveParagraphForwardAndModifySelection(nil)
        #expect(textView.selectedRange == NSRange(2..<15))
        
        textView.moveParagraphForwardAndModifySelection(nil)
        #expect(textView.selectedRange == NSRange(2..<16))
        
        textView.moveParagraphForwardAndModifySelection(nil)
        #expect(textView.selectedRange == NSRange(2..<20))
        
        textView.moveParagraphForwardAndModifySelection(nil)
        #expect(textView.selectedRange == NSRange(2..<20))
    }
    
    
    /// Tests that expanding the selection paragraph by paragraph with a single cursor keeps the selection origin.
    @Test func moveParagraphForwardAndModifySelectionKeepsOrigin() {
        
        do {
            let textView = makeEditorTextView(string: "abc def\nghi jkl", selectedRange: NSRange(2..<2))
            
            textView.moveParagraphForwardAndModifySelection(nil)
            textView.moveLeftAndModifySelection(nil)
            #expect(textView.selectedRange == NSRange(2..<6))
        }
        
        do {
            let textView = makeEditorTextView(string: "abc def\nghi jkl", selectedRange: NSRange(10..<10))
            for _ in 0..<5 {
                textView.moveLeftAndModifySelection(nil)
            }
            
            textView.moveParagraphForwardAndModifySelection(nil)
            #expect(textView.selectedRange == NSRange(7..<10))
            
            textView.moveLeftAndModifySelection(nil)
            #expect(textView.selectedRange == NSRange(6..<10))
        }
        
        do {
            let textView = makeEditorTextView(string: "abc def\nghi jkl", selectedRange: NSRange(10..<10))
            
            textView.moveParagraphBackwardAndModifySelection(nil)
            textView.moveParagraphForwardAndModifySelection(nil)
            #expect(textView.selectedRange == NSRange(10..<10))
        }
    }
    
    
    /// Tests that the paragraph-wise selection modifications with a single cursor match the ones with multiple cursors.
    @Test func moveParagraphAndModifySelectionMatchesMultipleCursors() {
        
        let text = "abc def\nghi jkl\n\nmno"
        let length = (text as NSString).length
        let string = text + "\n\n" + text
        let offset = length + 2
        let forward = #selector(NSResponder.moveParagraphForwardAndModifySelection(_:))
        let backward = #selector(NSResponder.moveParagraphBackwardAndModifySelection(_:))
        
        for sequence in [[forward], [forward, forward], [backward, forward], [forward, backward]] {
            for location in 0...length {
                let single = makeEditorTextView(string: string, selectedRange: NSRange(location..<location))
                let multiple = makeEditorTextView(string: string, selectedRange: NSRange(location..<location), insertionLocations: [location + offset])
                
                for selector in sequence {
                    single.perform(selector, with: nil)
                    multiple.perform(selector, with: nil)
                }
                
                #expect(single.insertionRanges.first == multiple.insertionRanges.first, "location: \(location), sequence: \(sequence)")
            }
        }
    }
    
    
    /// Tests that extending the selections to the line start with multiple cursors merges the cursor already at the line start into the selection.
    @Test func moveToBeginningOfLineAndModifySelectionMergesCursors() {
        
        let textView = makeEditorTextView(string: "ab\ncd", selectedRange: NSRange(3..<3), insertionLocations: [5])
        
        textView.moveToBeginningOfLineAndModifySelection(nil)
        
        #expect(textView.insertionRanges == [NSRange(3..<5)])
    }
    
    
    /// Tests that moving to the end of the line repeatedly stays at the end of the soft-wrapped visual line.
    ///
    /// - Parameter isMultiple: Whether to add another insertion point in the second line.
    /// - Throws: If the first line is not soft-wrapped.
    @Test(arguments: [false, true])
    func moveToEndOfSoftWrappedLine(isMultiple: Bool) throws {
        
        let line = String(repeating: "abcd.efg ", count: 14) + "end"
        let offset = (line as NSString).length + 1
        let textView = makeEditorTextView(string: line + "\n" + line, selectedRange: NSRange(3..<3), insertionLocations: isMultiple ? [offset + 3] : [])
        let lineEnd = textView.layoutManager!.lineFragmentRange(at: 3).upperBound
        
        try #require(lineEnd < offset - 1)
        
        textView.moveToEndOfLine(nil)
        #expect(textView.insertionRanges.first == NSRange(location: lineEnd, length: 0))
        
        textView.moveToEndOfLine(nil)
        #expect(textView.insertionRanges.first == NSRange(location: lineEnd, length: 0))
    }
    
    
    /// Tests that expanding the selection to the end of the line repeatedly stays at the end of the soft-wrapped visual line.
    ///
    /// - Parameter isMultiple: Whether to add another insertion point in the second line.
    /// - Throws: If the first line is not soft-wrapped.
    @Test(arguments: [false, true])
    func moveToEndOfSoftWrappedLineAndModifySelection(isMultiple: Bool) throws {
        
        let line = String(repeating: "abcd.efg ", count: 14) + "end"
        let offset = (line as NSString).length + 1
        let textView = makeEditorTextView(string: line + "\n" + line, selectedRange: NSRange(3..<3), insertionLocations: isMultiple ? [offset + 3] : [])
        let lineEnd = textView.layoutManager!.lineFragmentRange(at: 3).upperBound
        
        try #require(lineEnd < offset - 1)
        
        textView.moveToEndOfLineAndModifySelection(nil)
        #expect(textView.insertionRanges.first == NSRange(3..<lineEnd))
        
        textView.moveToEndOfLineAndModifySelection(nil)
        #expect(textView.insertionRanges.first == NSRange(3..<lineEnd))
    }
    
    
    /// Tests that deleting to the end of the line removes the rest of the soft-wrapped visual line.
    ///
    /// - Parameter isMultiple: Whether to add another insertion point in the second line.
    /// - Throws: If the first line is not soft-wrapped.
    @Test(arguments: [false, true])
    func deleteToEndOfSoftWrappedLine(isMultiple: Bool) throws {
        
        let line = String(repeating: "abcd.efg ", count: 14) + "end"
        let offset = (line as NSString).length + 1
        let textView = makeEditorTextView(string: line + "\n" + line, selectedRange: NSRange(3..<3), insertionLocations: isMultiple ? [offset + 3] : [])
        let lineEnd = textView.layoutManager!.lineFragmentRange(at: 3).upperBound
        
        try #require(lineEnd < offset - 1)
        
        let deletedLine = (line as NSString).replacingCharacters(in: NSRange(3..<lineEnd), with: "")
        
        textView.deleteToEndOfLine(nil)
        #expect(textView.string == deletedLine + "\n" + (isMultiple ? deletedLine : line))
        #expect(textView.insertionRanges.first == NSRange(3..<3))
    }
    
    
    /// Tests that deleting to the end of the line at a soft-wrapped line end leaves the text and cursors unchanged.
    ///
    /// - Parameter isMultiple: Whether to add another insertion point in the second line.
    /// - Throws: If the first line is not soft-wrapped.
    @Test(arguments: [false, true])
    func deleteToEndOfSoftWrappedLineEnd(isMultiple: Bool) throws {
        
        let line = String(repeating: "abcd.efg ", count: 14) + "end"
        let offset = (line as NSString).length + 1
        let string = line + "\n" + line
        let textView = makeEditorTextView(string: string, selectedRange: NSRange(3..<3), insertionLocations: isMultiple ? [offset + 3] : [])
        let lineEnd = textView.layoutManager!.lineFragmentRange(at: 3).upperBound
        
        try #require(lineEnd < offset - 1)
        
        textView.moveToEndOfLine(nil)
        let insertionRanges = textView.insertionRanges
        
        textView.deleteToEndOfLine(nil)
        #expect(textView.string == string)
        #expect(textView.insertionRanges == insertionRanges)
    }
    
    
    /// Tests that deleting to the end of the line preserves cursors at a soft-wrapped line end and the document end.
    ///
    /// - Throws: If the first line is not soft-wrapped.
    @Test func deleteToEndOfLinePreservesBoundaryCursors() throws {
        
        let line = String(repeating: "abcd.efg ", count: 14) + "end"
        let offset = (line as NSString).length + 1
        let string = line + "\nshort\n"
        let textView = makeEditorTextView(string: string, selectedRange: NSRange(3..<3))
        let lineEnd = textView.layoutManager!.lineFragmentRange(at: 3).upperBound
        
        try #require(lineEnd < offset - 1)
        
        textView.moveToEndOfLine(nil)
        textView.insertionLocations = [offset + 2, (string as NSString).length]
        
        textView.deleteToEndOfLine(nil)
        #expect(textView.string == line + "\nsh\n")
        #expect(textView.insertionRanges == [NSRange(lineEnd..<lineEnd), NSRange((offset + 2)..<(offset + 2)), NSRange((offset + 3)..<(offset + 3))])
    }
    
    
    /// Tests that overlapping line-end deletions include the line ending requested by the cursor at the logical line end.
    ///
    /// - Parameter lineEnding: The line ending to delete.
    @Test(arguments: [LineEnding.lf, .crlf])
    func deleteToEndOfLineMergesDeletionRanges(lineEnding: LineEnding) {
        
        let textView = makeEditorTextView(string: "abcdef" + lineEnding.string + "last", lineEnding: lineEnding, selectedRange: NSRange(2..<2), insertionLocations: [6])
        
        textView.deleteToEndOfLine(nil)
        #expect(textView.string == "ablast")
        #expect(textView.insertionRanges == [NSRange(2..<2)])
    }
    
    
    /// Tests that deleting to the end of the paragraph or line at the line end with a single cursor joins the next line, including CRLF.
    ///
    /// - Parameter selector: The deletion command to perform.
    @Test(arguments: [#selector(NSTextView.deleteToEndOfParagraph),
                      #selector(NSTextView.deleteToEndOfLine)])
    func deleteToEndJoinsLinesWithSingleCursor(selector: Selector) {
        
        let textView = makeEditorTextView(string: "abc\r\ndef\r\nghi", lineEnding: .crlf, selectedRange: NSRange(3..<3))
        
        textView.doCommand(by: selector)
        
        #expect(textView.string == "abcdef\r\nghi")
        #expect(textView.insertionRanges == [NSRange(3..<3)])
    }
    
    
    /// Tests that deleting to the end of the paragraph or line at the line end with multiple cursors joins the next lines, including CRLF.
    ///
    /// - Parameter selector: The deletion command to perform.
    @Test(arguments: [#selector(NSTextView.deleteToEndOfParagraph),
                      #selector(NSTextView.deleteToEndOfLine)])
    func deleteToEndJoinsLinesWithMultipleCursors(selector: Selector) {
        
        let textView = makeEditorTextView(string: "abc\r\ndef\r\nghi", lineEnding: .crlf, selectedRange: NSRange(3..<3), insertionLocations: [8])
        
        textView.doCommand(by: selector)
        
        #expect(textView.string == "abcdefghi")
        #expect(textView.insertionRanges == [NSRange(3..<3), NSRange(6..<6)])
    }
    
    
    /// Tests that the text deleted to the end of the paragraph in a CRLF line, including the line ending, can be yanked back.
    @Test func deleteToEndOfParagraphKeepsKillBufferWithCRLF() {
        
        let textView = makeEditorTextView(string: "abc def\r\nghi", lineEnding: .crlf, selectedRange: NSRange(3..<3))
        
        textView.deleteToEndOfParagraph(nil)
        #expect(textView.string == "abc\r\nghi")
        
        textView.deleteToEndOfParagraph(nil)
        #expect(textView.string == "abcghi")
        
        textView.yank(nil)
        #expect(textView.string == "abc def\r\nghi")
    }
    
    
    /// Tests that deleting to the end of the line before CRLF keeps the line ending and the deleted text for yanking.
    ///
    /// - Parameter isWrapped: Whether the cursor is in the last visual line of a soft-wrapped line.
    /// - Throws: If the line is not soft-wrapped as expected.
    @Test(arguments: [false, true])
    func deleteToEndOfLineKeepsCRLF(isWrapped: Bool) throws {
        
        let line = isWrapped ? String(repeating: "abcd.efg ", count: 14) + "end" : "abc def"
        let string = line + "\r\nghi"
        let location = (line as NSString).length - 2
        let textView = makeEditorTextView(string: string, lineEnding: .crlf, selectedRange: NSRange(location..<location))
        
        try #require((textView.layoutManager!.lineFragmentRange(at: location).location > 0) == isWrapped)
        
        textView.deleteToEndOfLine(nil)
        #expect(textView.string == (line as NSString).substring(to: location) + "\r\nghi")
        
        textView.yank(nil)
        #expect(textView.string == string)
    }
    
    
    /// Tests that deleting to the end of the line deletes nothing for a cursor between CR and LF.
    @Test func deleteToEndOfLineBetweenCRAndLF() {
        
        let textView = makeEditorTextView(string: "ab\r\ncd", lineEnding: .crlf, selectedRange: NSRange(1..<1), insertionLocations: [3])
        
        textView.deleteToEndOfLine(nil)
        #expect(textView.string == "a\r\ncd")
    }
    
    
    /// Tests that moving forward to a soft-wrapped line end draws additional insertion points at the beginning of the next visual line, as with a single cursor.
    ///
    /// - Throws: If the line is not soft-wrapped.
    @Test func insertionIndicatorsAfterMovingForwardToSoftWrappedLineEnd() throws {
        
        let line = String(repeating: "abcd.efg ", count: 14) + "end"
        let offset = (line as NSString).length + 1
        let textView = makeEditorTextView(string: line + "\n" + line)
        let layoutManager = try #require(textView.layoutManager)
        let lineEnd = layoutManager.lineFragmentRange(at: 3).upperBound
        
        try #require(lineEnd < offset - 1)
        
        textView.setSelectedRange(NSRange(location: lineEnd - 1, length: 0))
        textView.insertionLocations = [offset + lineEnd - 1]
        
        textView.moveRight(nil)
        textView.updateInsertionIndicators()
        
        let lineFragment = layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: offset + lineEnd), effectiveRange: nil)
        let glyphRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: layoutManager.glyphIndexForCharacter(at: offset + lineEnd), length: 1), in: try #require(textView.textContainer))
        #expect(textView.insertionRanges == [NSRange(lineEnd..<lineEnd), NSRange((offset + lineEnd)..<(offset + lineEnd))])
        #expect(textView.selectionAffinity == .downstream)
        #expect(textView.insertionIndicators.map(\.frame.origin) == [NSPoint(x: glyphRect.minX + textView.textContainerOrigin.x, y: lineFragment.minY + textView.textContainerOrigin.y)])
    }
    
    
    /// Tests that additional insertion points at a soft-wrapped line end are drawn at the end of the visual line.
    ///
    /// - Throws: If the line is not soft-wrapped.
    @Test func insertionIndicatorsAtSoftWrappedLineEnd() throws {
        
        let line = String(repeating: "abcd.efg ", count: 14) + "end"
        let offset = (line as NSString).length + 1
        let textView = makeEditorTextView(string: line + "\n" + line, selectedRange: NSRange(3..<3), insertionLocations: [offset + 3])
        let layoutManager = try #require(textView.layoutManager)
        let lineEnd = layoutManager.lineFragmentRange(at: 3).upperBound
        
        try #require(lineEnd < offset - 1)
        
        textView.moveToEndOfLine(nil)
        textView.updateInsertionIndicators()
        
        let lineFragment = layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: offset + 3), effectiveRange: nil)
        let glyphRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: layoutManager.glyphIndexForCharacter(at: offset + lineEnd - 1), length: 1), in: try #require(textView.textContainer))
        #expect(textView.insertionIndicators.map(\.frame.origin) == [NSPoint(x: glyphRect.maxX + textView.textContainerOrigin.x, y: lineFragment.minY + textView.textContainerOrigin.y)])
    }
    
    
    /// Tests that deleting to the end of the line or paragraph with a selection deletes only the selected text.
    ///
    /// - Parameter selector: The deletion command to perform.
    @Test(arguments: [#selector(NSTextView.deleteToEndOfLine),
                      #selector(NSTextView.deleteToEndOfParagraph)])
    func deleteToEndWithSingleSelection(selector: Selector) {
        
        let textView = makeEditorTextView(string: "alpha beta\ngamma delta\nepsilon", selectedRange: NSRange(0..<3))
        
        textView.doCommand(by: selector)
        
        #expect(textView.string == "ha beta\ngamma delta\nepsilon")
    }
    
    
    /// Tests that deleting to the end of the line or paragraph with multiple selections deletes only the selected text.
    ///
    /// - Parameter selector: The deletion command to perform.
    @Test(arguments: [#selector(NSTextView.deleteToEndOfLine),
                      #selector(NSTextView.deleteToEndOfParagraph)])
    func deleteToEndWithMultipleSelections(selector: Selector) {
        
        let textView = makeEditorTextView(string: "alpha beta\ngamma delta\nepsilon")
        textView.selectedRanges = [NSRange(0..<3), NSRange(11..<14)] as [NSValue]
        
        textView.doCommand(by: selector)
        
        #expect(textView.string == "ha beta\nma delta\nepsilon")
    }
    
    
    /// Tests that deleting to the end of the paragraph preserves a cursor at the document end.
    @Test func deleteToEndOfParagraphPreservesCursorAtDocumentEnd() {
        
        let textView = makeEditorTextView(string: "abc\ndef", selectedRange: NSRange(1..<1), insertionLocations: [7])
        
        textView.deleteToEndOfParagraph(nil)
        
        #expect(textView.string == "a\ndef")
        #expect(textView.insertionRanges == [NSRange(1..<1), NSRange(5..<5)])
    }
    
    
    /// Tests that deleting to the beginning of the paragraph with a single cursor removes the text before the cursor in the logical line.
    @Test func deleteToBeginningOfParagraphWithSingleCursor() {
        
        let textView = makeEditorTextView(string: "alpha beta\ngamma delta\nepsilon zeta", selectedRange: NSRange(17..<17))
        
        textView.deleteToBeginningOfParagraph(nil)
        
        #expect(textView.string == "alpha beta\ndelta\nepsilon zeta")
        #expect(textView.insertionRanges == [NSRange(11..<11)])
    }
    
    
    /// Tests that deleting to the beginning of the paragraph with multiple cursors removes the text before each cursor in the logical line.
    @Test func deleteToBeginningOfParagraphWithMultipleCursors() {
        
        let textView = makeEditorTextView(string: "alpha beta\ngamma delta\nepsilon zeta", selectedRange: NSRange(17..<17), insertionLocations: [31])
        
        textView.deleteToBeginningOfParagraph(nil)
        
        #expect(textView.string == "alpha beta\ndelta\nzeta")
        #expect(textView.insertionRanges == [NSRange(11..<11), NSRange(17..<17)])
    }
    
    
    /// Tests that deleting to the beginning of the paragraph or line at the line start with a single cursor joins the previous line, including CRLF.
    ///
    /// - Parameter selector: The deletion command to perform.
    @Test(arguments: [#selector(NSTextView.deleteToBeginningOfParagraph),
                      #selector(NSTextView.deleteToBeginningOfLine)])
    func deleteToBeginningJoinsLinesWithSingleCursor(selector: Selector) {
        
        let textView = makeEditorTextView(string: "abc\r\ndef\r\nghi", lineEnding: .crlf, selectedRange: NSRange(5..<5))
        
        textView.doCommand(by: selector)
        
        #expect(textView.string == "abcdef\r\nghi")
        #expect(textView.insertionRanges == [NSRange(3..<3)])
    }
    
    
    /// Tests that deleting to the beginning of the paragraph or line at the line start with multiple cursors joins the previous lines, including CRLF.
    ///
    /// - Parameter selector: The deletion command to perform.
    @Test(arguments: [#selector(NSTextView.deleteToBeginningOfParagraph),
                      #selector(NSTextView.deleteToBeginningOfLine)])
    func deleteToBeginningJoinsLinesWithMultipleCursors(selector: Selector) {
        
        let textView = makeEditorTextView(string: "abc\r\ndef\r\nghi", lineEnding: .crlf, selectedRange: NSRange(5..<5), insertionLocations: [10])
        
        textView.doCommand(by: selector)
        
        #expect(textView.string == "abcdefghi")
        #expect(textView.insertionRanges == [NSRange(3..<3), NSRange(6..<6)])
    }
    
    
    /// Tests that deleting to the end of the line keeps the next line after a line ending other than CRLF in a CRLF document.
    ///
    /// - Parameter lineEnding: The line ending of the first line.
    @Test(arguments: ["\u{2028}", "\u{85}"])
    func deleteToEndOfLineBeforeNonCRLFLineEnding(lineEnding: String) {
        
        let textView = makeEditorTextView(string: "abc def" + lineEnding + "ghi\r\nxyz", lineEnding: .crlf, selectedRange: NSRange(5..<5))
        
        textView.deleteToEndOfLine(nil)
        #expect(textView.string == "abc d" + lineEnding + "ghi\r\nxyz")
    }
    
    
    /// Tests that deleting to the end of the paragraph at a line ending other than CRLF behaves as in documents without CRLF.
    ///
    /// - Parameter lineEnding: The line ending of the first line.
    @Test(arguments: ["\u{2028}", "\u{85}"])
    func deleteToEndOfParagraphAtNonCRLFLineEnding(lineEnding: String) {
        
        let textView = makeEditorTextView(string: "abc def" + lineEnding + "ghi\r\nxyz", lineEnding: .crlf, selectedRange: NSRange(7..<7))
        
        textView.deleteToEndOfParagraph(nil)
        #expect(textView.string == "abc def\r\nxyz")
    }
    
    
    /// Tests that transposing with a single insertion point at the end of the document swaps the preceding characters as with multiple insertion points.
    @Test func transposeAtDocumentEnd() {
        
        let textView = makeEditorTextView(string: "a😀", selectedRange: NSRange(3..<3))
        
        textView.transpose(nil)
        #expect(textView.string == "😀a")
    }
    
    
    /// Tests that smart insert doesn't add a space next to an additional word separator when replacing a part of a word.
    ///
    /// - Parameters:
    ///   - string: The text view content.
    ///   - range: The range to replace.
    @Test(arguments: [
        (".111", NSRange(1..<4)),
        ("1,000", NSRange(2..<5)),
        ("12:30", NSRange(3..<5)),
        ("foo.bar", NSRange(0..<3)),
    ])
    func smartInsertNextToSeparator(string: String, range: NSRange) {
        
        let textView = makeEditorTextView(string: string)
        textView.smartInsertDeleteEnabled = true
        
        var before: NSString?
        var after: NSString?
        textView.smartInsert(for: "222", replacing: range, before: &before, after: &after)
        
        #expect(before == nil)
        #expect(after == nil)
    }
    
    
    /// Tests that smart insert keeps adding a space after a separator when inserting at an insertion point.
    @Test func smartInsertAtInsertionPointAfterSeparator() {
        
        let textView = makeEditorTextView(string: "Hello.")
        textView.smartInsertDeleteEnabled = true
        
        var before: NSString?
        var after: NSString?
        textView.smartInsert(for: "world", replacing: NSRange(6..<6), before: &before, after: &after)
        
        #expect(before == " ")
    }
    
    
    /// Tests that smart pasting a word to replace a word next to an additional word separator doesn't add a space.
    @Test func smartPasteNextToSeparator() {
        
        let textView = makeEditorTextView(string: ".111", selectedRange: NSRange(1..<4))
        textView.smartInsertDeleteEnabled = true
        textView.selectionGranularity = .selectByWord
        
        let smartPasteType = NSPasteboard.PasteboardType("NeXT smart paste pasteboard type")
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.declareTypes([.string, smartPasteType], owner: nil)
        pasteboard.setString("222", forType: .string)
        pasteboard.setData(Data(), forType: smartPasteType)
        
        #expect(textView.readSelection(from: pasteboard, type: .string))
        #expect(textView.string == ".222")
    }
}


/// Creates an editor text view configured with the given cursors.
///
/// - Parameters:
///   - string: The text view content.
///   - lineEnding: The line ending of the document.
///   - selectedRange: The primary selection range.
///   - insertionLocations: Additional insertion point locations.
/// - Returns: An editor text view.
@MainActor private func makeEditorTextView(string: String, lineEnding: LineEnding = .lf, selectedRange: NSRange = NSRange(0..<0), insertionLocations: [Int] = []) -> EditorTextView {
    
    let textStorage = NSTextStorage(string: string)
    let lineEndingScanner = LineEndingScanner(textStorage: textStorage, lineEnding: lineEnding)
    let textView = EditorTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200), textStorage: textStorage, lineEndingScanner: lineEndingScanner)
    textView.lineEnding = lineEnding
    textView.isEditable = true
    textView.isSelectable = true
    textView.layoutManager!.ensureLayout(for: textView.textContainer!)
    textView.selectedRange = selectedRange
    textView.insertionLocations = insertionLocations
    
    return textView
}
