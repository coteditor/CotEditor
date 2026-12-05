//
//  GitLineChanges.swift
//  GitClient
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

public import Foundation
import FileEncoding
public import LineDiff

public struct GitLineChanges: Equatable, Sendable {
    
    public var unstaged: LineDifference
    public var staged: LineDifference
}


public extension GitFileRevisions {
    
    struct Lines: Equatable, Sendable {
        
        var base: HashedLines  // in the index, or at the last commit unless the index differs
        var staged: LineDifference  // the base lines changed from the ones at the last commit
    }
    
    
    /// Decodes the contents and splits them into lines.
    ///
    /// - Parameters:
    ///   - encoding: The text encoding of the file.
    /// - Returns: The lines, or `nil` if the contents at the last commit cannot be decoded.
    func lines(encoding: String.Encoding) -> Lines? {
        
        guard let head = try? String.string(data: self.head, decodingStrategy: .specific(encoding)).0 else { return nil }
        
        let headLines = HashedLines(head)
        
        guard
            let index = self.index
                .flatMap({ ($0 == self.head) ? nil : $0 })
                .flatMap({ try? String.string(data: $0, decodingStrategy: .specific(encoding)).0 })
        else { return Lines(base: headLines, staged: LineDifference()) }
        
        let indexLines = HashedLines(index)
        
        return Lines(base: indexLines, staged: indexLines.difference(from: headLines))
    }
}


public extension GitFileRevisions.Lines {
    
    /// Finds the lines in the given string changed from the ones in the Git repository.
    ///
    /// - Parameters:
    ///   - string: The current content of the file.
    /// - Returns: The changed lines.
    func changes(in string: String) -> GitLineChanges {
        
        // -> The staged changes are the ones in the index carried over to the current lines, as `git diff --cached` shows.
        let (unstaged, staged) = HashedLines(string).difference(from: self.base, carrying: self.staged)
        
        return GitLineChanges(unstaged: unstaged, staged: staged)
    }
}


public extension GitLineChanges {
    
    var isEmpty: Bool  { self.unstaged.isEmpty && self.staged.isEmpty }
    var changedLines: IndexSet  { self.unstaged.changedLines.union(self.staged.changedLines) }
    
    
    /// Finds the block of the changed lines after the one the given line is in.
    ///
    /// - Parameters:
    ///   - line: The 0-based index of the line to search from, or `nil` to find the first block.
    /// - Returns: The 0-based index of the first line of the block, or `nil` if no changes follow.
    func nextChangedLine(after line: Int?) -> Int? {
        
        guard let line else { return self.blockStarts.first }
        
        return self.blockStarts.integerGreaterThan(line)
    }
    
    
    /// Finds the block of the changed lines before the one the given line is in.
    ///
    /// - Parameters:
    ///   - line: The 0-based index of the line to search from, or `nil` to find the last block.
    /// - Returns: The 0-based index of the first line of the block, or `nil` if no changes precede.
    func previousChangedLine(before line: Int?) -> Int? {
        
        let starts = self.blockStarts
        
        guard let line else { return starts.last }
        guard let start = starts.integerLessThanOrEqualTo(line) else { return nil }
        
        // -> The block the line is in is not the previous one.
        let isInBlock = (start == line) || self.changedLines.contains(integersIn: start...line)
        
        return isInBlock ? starts.integerLessThan(start) : start
    }
}


private extension GitLineChanges {
    
    /// The first lines of the blocks of the changed lines, where removed lines also make a block at the line that follows them.
    var blockStarts: IndexSet {
        
        let changedLines = self.changedLines
        // -> The lines removed next to the changed ones belong to the same block.
        let removalBoundaries = self.unstaged.removalBoundaries.union(self.staged.removalBoundaries)
            .filter { !changedLines.contains($0) && !changedLines.contains($0 - 1) }
        
        return IndexSet(changedLines.rangeView.map(\.lowerBound) + removalBoundaries)
    }
}
