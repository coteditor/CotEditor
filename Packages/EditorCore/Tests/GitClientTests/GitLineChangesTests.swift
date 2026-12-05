//
//  GitLineChangesTests.swift
//  GitClientTests
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-11-24.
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
import LineDiff
@testable import GitClient

struct GitLineChangesTests {
    
    @Test func decodeLines() throws {
        
        let revisions = GitFileRevisions(head: Data("a\nb\n".utf8), index: Data("a\nB\n".utf8))
        let lines = try #require(revisions.lines(encoding: .utf8))
        
        #expect(lines == GitFileRevisions.Lines(base: HashedLines("a\nB\n"), staged: LineDifference(changedLines: [1])))
        
        // the same contents in the index
        #expect(GitFileRevisions(head: Data("a\n".utf8), index: Data("a\n".utf8)).lines(encoding: .utf8) == GitFileRevisions.Lines(base: HashedLines("a\n"), staged: LineDifference()))
        
        // another text encoding
        let data = try #require("\u{3042}\n".data(using: .shiftJIS))
        #expect(GitFileRevisions(head: data, index: nil).lines(encoding: .shiftJIS)?.base == HashedLines("\u{3042}\n"))
        
        // contents that cannot be decoded
        #expect(GitFileRevisions(head: Data([0xFF]), index: nil).lines(encoding: .utf8) == nil)
        #expect(GitFileRevisions(head: Data("a\n".utf8), index: Data([0xFF])).lines(encoding: .utf8) == GitFileRevisions.Lines(base: HashedLines("a\n"), staged: LineDifference()))
    }
    
    
    @Test func findChanges() throws {
        
        // staged and unstaged
        let revisions = GitFileRevisions(head: Data("a\nb\nc\n".utf8), index: Data("a\nB\nc\n".utf8))
        let lines = try #require(revisions.lines(encoding: .utf8))
        
        #expect(lines.changes(in: "a\nB\nc\n") == GitLineChanges(unstaged: LineDifference(), staged: LineDifference(changedLines: [1])))
        #expect(lines.changes(in: "a\nB\nc\nd\n") == GitLineChanges(unstaged: LineDifference(changedLines: [3]), staged: LineDifference(changedLines: [1])))
        #expect(lines.changes(in: "a\nc\n") == GitLineChanges(unstaged: LineDifference(removalBoundaries: [1]), staged: LineDifference()))
        
        // nothing staged
        let unstagedRevisions = GitFileRevisions(head: Data("a\nb\nc\n".utf8), index: Data("a\nb\nc\n".utf8))
        let unstagedLines = try #require(unstagedRevisions.lines(encoding: .utf8))
        
        #expect(unstagedLines.changes(in: "a\nb\nc\n") == GitLineChanges(unstaged: LineDifference(), staged: LineDifference()))
        #expect(unstagedLines.changes(in: "a\nB\nc\n") == GitLineChanges(unstaged: LineDifference(changedLines: [1]), staged: LineDifference()))
    }
    
    
    @Test func findAdjacentChanges() {
        
        // blocks at 2..<5 with the removal after it, 7 (removal), 9, and 12 (removal)
        let changes = GitLineChanges(unstaged: LineDifference(changedLines: [2, 3, 9], removalBoundaries: [5, 7]),
                                     staged: LineDifference(changedLines: [3, 4], removalBoundaries: [12]))
        
        #expect(changes.nextChangedLine(after: nil) == 2)
        #expect(changes.nextChangedLine(after: 0) == 2)
        #expect(changes.nextChangedLine(after: 2) == 7)
        #expect(changes.nextChangedLine(after: 5) == 7)
        #expect(changes.nextChangedLine(after: 7) == 9)
        #expect(changes.nextChangedLine(after: 9) == 12)
        #expect(changes.nextChangedLine(after: 12) == nil)
        
        #expect(changes.previousChangedLine(before: 1) == nil)
        #expect(changes.previousChangedLine(before: 4) == nil)
        #expect(changes.previousChangedLine(before: 5) == 2)
        #expect(changes.previousChangedLine(before: 7) == 2)
        #expect(changes.previousChangedLine(before: 8) == 7)
        #expect(changes.previousChangedLine(before: 20) == 12)
        #expect(changes.previousChangedLine(before: nil) == 12)
        
        let noChanges = GitLineChanges(unstaged: LineDifference(), staged: LineDifference())
        
        #expect(noChanges.nextChangedLine(after: 0) == nil)
        #expect(noChanges.previousChangedLine(before: 9) == nil)
        
        let distantChanges = GitLineChanges(unstaged: LineDifference(changedLines: [100]), staged: LineDifference())
        
        #expect(distantChanges.nextChangedLine(after: nil) == 100)
        #expect(distantChanges.previousChangedLine(before: nil) == 100)
    }
}
