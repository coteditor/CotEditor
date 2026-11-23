//
//  LineDifferenceTests.swift
//  LineDiffTests
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-11-23.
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

import Foundation
import Testing
@testable import LineDiff

struct LineDifferenceTests {
    
    @Test func splitLines() {
        
        #expect(HashedLines("").count == 1)
        #expect(HashedLines("a").count == 1)
        #expect(HashedLines("a\n").count == 2)
        #expect(HashedLines("a\r\nb\rc\u{85}d\u{2028}e\u{2029}f").count == 6)
        #expect(HashedLines("a\r\r\n\nb").count == 4)
        
        #expect(HashedLines("a\r\nb\rc") == HashedLines("a\nb\nc"))
        #expect(HashedLines("a\nb") != HashedLines("a\nc"))
        #expect(HashedLines("a\nb") != HashedLines("a\nb\n"))
    }
    
    
    @Test func noDifference() {
        
        #expect(HashedLines("").difference(from: HashedLines("")).isEmpty)
        #expect(HashedLines("a\nb\nc").difference(from: HashedLines("a\nb\nc")).isEmpty)
        #expect(HashedLines("a\r\nb\r\n").difference(from: HashedLines("a\nb\n")).isEmpty)
    }
    
    
    @Test func addLines() {
        
        let base = HashedLines("a\nb\nc")
        
        #expect(HashedLines("x\na\nb\nc").difference(from: base) == LineDifference(changedLines: [0]))
        #expect(HashedLines("a\nx\ny\nb\nc").difference(from: base) == LineDifference(changedLines: [1, 2]))
        #expect(HashedLines("a\nb\nc\nx").difference(from: base) == LineDifference(changedLines: [3]))
        #expect(HashedLines("a\nb\nc\n").difference(from: base) == LineDifference(changedLines: [3]))
        #expect(HashedLines("a\nb\nb\nc").difference(from: base) == LineDifference(changedLines: [2]))
    }
    
    
    @Test func removeLines() {
        
        let base = HashedLines("a\nb\nc\nd")
        
        #expect(HashedLines("b\nc\nd").difference(from: base) == LineDifference(removalBoundaries: [0]))
        #expect(HashedLines("a\nd").difference(from: base) == LineDifference(removalBoundaries: [1]))
        #expect(HashedLines("a\nb\nc").difference(from: base) == LineDifference(removalBoundaries: [3]))
        #expect(HashedLines("b\nd").difference(from: base) == LineDifference(removalBoundaries: [0, 1]))
    }
    
    
    @Test func modifyLines() {
        
        let base = HashedLines("a\nb\nc\nd")
        
        #expect(HashedLines("a\nx\nc\nd").difference(from: base) == LineDifference(changedLines: [1]))
        #expect(HashedLines("a\nx\nd").difference(from: base) == LineDifference(changedLines: [1]))
        #expect(HashedLines("a\nx\ny\nz\nd").difference(from: base) == LineDifference(changedLines: [1, 2, 3]))
        #expect(HashedLines("x\nb\nd\ny").difference(from: base) == LineDifference(changedLines: [0, 3], removalBoundaries: [2]))
        #expect(HashedLines("").difference(from: base) == LineDifference(changedLines: [0]))
    }
    
    
    @Test func moveLines() {
        
        let base = HashedLines("a\nb\nc\nd\ne")
        
        #expect(HashedLines("a\nc\nd\nb\ne").difference(from: base) == LineDifference(changedLines: [3], removalBoundaries: [1]))
    }
    
    
    @Test func repeatedLines() {
        
        let base = HashedLines("{\n\na\n}\n\n{\n\nb\n}\n")
        
        #expect(HashedLines("{\n\na\n}\n\n{\n\nc\n\n}\n").difference(from: base) == LineDifference(changedLines: [7, 8]))
        #expect(HashedLines("{\n\na\n}\n{\n\nb\n}\n").difference(from: base) == LineDifference(removalBoundaries: [4]))
    }
    
    
    @Test func scatteredChanges() {
        
        let lines = (0..<10_000).map { "line \($0)" }
        let changedIndexes = IndexSet(stride(from: 5, to: 10_000, by: 10))
        let changedLines = lines.enumerated().map { changedIndexes.contains($0.offset) ? "changed" : $0.element }
        
        let base = HashedLines(lines.joined(separator: "\n"))
        let difference = HashedLines(changedLines.joined(separator: "\n")).difference(from: base)
        
        #expect(difference == LineDifference(changedLines: changedIndexes))
    }
    
    
    @Test func largeBlockWithoutAnchors() {
        
        let base = HashedLines(String(repeating: "a\n", count: 2000) + "end")
        let lines = HashedLines(String(repeating: "b\n", count: 1000) + "end")
        
        #expect(lines.difference(from: base) == LineDifference(changedLines: IndexSet(0..<1000)))
    }
    
    
    @Test func carryDifference() {
        
        // a changed base line after the lines inserted
        let base = HashedLines("a\nB\nc")
        let (difference, carried) = HashedLines("x\na\nB\nc").difference(from: base, carrying: base.difference(from: HashedLines("a\nb\nc")))
        
        #expect(difference == LineDifference(changedLines: [0]))
        #expect(carried == LineDifference(changedLines: [2]))
        
        // the removal at the beginning of the base lines, and the same line added at the end
        let removedBase = HashedLines("b")
        let (removedDifference, removedCarried) = HashedLines("b\na").difference(from: removedBase, carrying: removedBase.difference(from: HashedLines("a\nb")))
        
        #expect(removedDifference == LineDifference(changedLines: [1]))
        #expect(removedCarried == LineDifference(removalBoundaries: [0]))
    }
}
