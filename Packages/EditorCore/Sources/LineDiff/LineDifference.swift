//
//  LineDifference.swift
//  LineDiff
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

public import Foundation
import StringUtils

public struct LineDifference: Equatable, Sendable {
    
    public var changedLines: IndexSet  // 0-based
    
    /// The boundaries where lines are removed, each represented by the index of the line that follows it, or the number of lines for the end.
    public var removalBoundaries: IndexSet  // 0-based
    
    
    public init(changedLines: IndexSet = [], removalBoundaries: IndexSet = []) {
        
        self.changedLines = changedLines
        self.removalBoundaries = removalBoundaries
    }
    
    
    /// Whether there is no difference.
    public var isEmpty: Bool {
        
        self.changedLines.isEmpty && self.removalBoundaries.isEmpty
    }
}


public extension HashedLines {
    
    /// Calculates the lines that differ from the given base lines.
    ///
    /// The lines that appear only once in both are matched first, and then the lines between them are compared.
    ///
    /// - Parameters:
    ///   - base: The lines to compare with.
    /// - Returns: The difference.
    func difference(from base: HashedLines) -> LineDifference {
        
        LineDifference(hunks: self.hunks(from: base))
    }
    
    
    /// Calculates the lines that differ from the given base lines, and moves the given difference of the base lines onto these lines.
    ///
    /// - Parameters:
    ///   - base: The lines to compare with.
    ///   - baseDifference: The difference of the base lines from the lines they derive from.
    /// - Returns: The difference from the base lines, and the given difference on the lines that are unchanged from the base lines.
    func difference(from base: HashedLines, carrying baseDifference: LineDifference) -> (difference: LineDifference, carried: LineDifference) {
        
        let hunks = self.hunks(from: base)
        let difference = LineDifference(hunks: hunks)
        
        let changedLines = baseDifference.changedLines.reduce(into: IndexSet()) { lines, line in
            let position = hunks.newPosition(of: line)
            if !position.isReplaced {
                lines.insert(position.index)
            }
        }
        let removalBoundaries = IndexSet(baseDifference.removalBoundaries.map { hunks.newPosition(of: $0).index })
        
        // -> A boundary where lines are also removed from the base lines is marked once as the difference from them.
        let carried = LineDifference(changedLines: changedLines, removalBoundaries: removalBoundaries.subtracting(difference.removalBoundaries))
        
        return (difference, carried)
    }
    
    
    // MARK: Private Methods
    
    /// Finds the blocks of the lines that differ from the given base lines.
    ///
    /// - Parameters:
    ///   - base: The lines to compare with.
    /// - Returns: The blocks in ascending order.
    private func hunks(from base: HashedLines) -> [Hunk] {
        
        // trim the common lines at the beginning and the end
        let limit = min(base.count, self.count)
        var prefix = 0
        while prefix < limit, base.hashes[prefix] == self.hashes[prefix] {
            prefix += 1
        }
        var suffix = 0
        while suffix < limit - prefix, base.hashes[base.count - suffix - 1] == self.hashes[self.count - suffix - 1] {
            suffix += 1
        }
        let old = base.hashes[prefix..<(base.count - suffix)]
        let new = self.hashes[prefix..<(self.count - suffix)]
        
        var hunks: [Hunk] = []
        var oldIndex = old.startIndex
        var newIndex = new.startIndex
        for anchor in Self.anchors(old: old, new: new) {
            hunks.append(old: old[oldIndex..<anchor.old], new: new[newIndex..<anchor.new])
            oldIndex = anchor.old + 1
            newIndex = anchor.new + 1
        }
        hunks.append(old: old[oldIndex...], new: new[newIndex...])
        
        return hunks
    }
    
    
    /// Finds the lines that appear only once in both of the given lines and keep the order.
    ///
    /// - Parameters:
    ///   - old: The hashes of the base lines.
    ///   - new: The hashes of the lines to compare.
    /// - Returns: The pairs of the indexes of the matched lines in ascending order.
    private static func anchors(old: ArraySlice<Int>, new: ArraySlice<Int>) -> [(old: Int, new: Int)] {
        
        guard !old.isEmpty, !new.isEmpty else { return [] }
        
        struct Occurrence {
            
            var oldIndex: Int
            var oldCount = 0
            var newCount = 0
        }
        
        var occurrences: [Int: Occurrence] = [:]
        occurrences.reserveCapacity(old.count)
        for (index, hash) in zip(old.indices, old) {
            occurrences[hash, default: Occurrence(oldIndex: index)].oldCount += 1
        }
        for hash in new {
            occurrences[hash]?.newCount += 1
        }
        
        let pairs: [(old: Int, new: Int)] = new.indices.compactMap { index in
            guard
                let occurrence = occurrences[new[index]],
                occurrence.oldCount == 1,
                occurrence.newCount == 1
            else { return nil }
            
            return (occurrence.oldIndex, index)
        }
        
        // find the longest subsequence whose old indexes increase
        var tails: [Int] = []
        var previous: [Int?] = []
        for (index, pair) in pairs.enumerated() {
            let length = if let last = tails.last, pairs[last].old < pair.old {
                tails.count
            } else {
                tails.partitioningIndex { pairs[$0].old > pair.old }
            }
            previous.append((length > 0) ? tails[length - 1] : nil)
            if length == tails.count {
                tails.append(index)
            } else {
                tails[length] = index
            }
        }
        
        var anchors: [(old: Int, new: Int)] = []
        var index = tails.last
        while let current = index {
            anchors.append(pairs[current])
            index = previous[current]
        }
        
        return anchors.reversed()
    }
}


private struct Hunk {
    
    var removedLines: Range<Int>
    var insertedLines: Range<Int>
}


private extension LineDifference {
    
    /// Creates a difference from the blocks of the lines that differ.
    ///
    /// - Parameters:
    ///   - hunks: The blocks in ascending order.
    init(hunks: [Hunk]) {
        
        self.init()
        
        for hunk in hunks {
            if !hunk.insertedLines.isEmpty {
                self.changedLines.insert(integersIn: hunk.insertedLines)
            } else {
                self.removalBoundaries.insert(hunk.insertedLines.lowerBound)
            }
        }
    }
}


private extension [Hunk] {
    
    /// Appends the blocks of the difference between the given lines that have no anchors.
    ///
    /// - Parameters:
    ///   - old: The hashes of the base lines.
    ///   - new: The hashes of the lines to compare.
    mutating func append(old: ArraySlice<Int>, new: ArraySlice<Int>) {
        
        guard
            !old.isEmpty,
            !new.isEmpty,
            let script = EditScript(old: [Int](old), new: [Int](new))
        else { return self.append(removedLines: old.indices, insertedLines: new.indices) }
        
        var oldOffset = 0
        var newOffset = 0
        while oldOffset < old.count || newOffset < new.count {
            let removedCount = script.isRemoved[oldOffset...].prefix(while: \.self).count
            let insertedCount = script.isInserted[newOffset...].prefix(while: \.self).count
            let oldLowerBound = old.startIndex + oldOffset
            let newLowerBound = new.startIndex + newOffset
            
            self.append(removedLines: oldLowerBound..<(oldLowerBound + removedCount),
                        insertedLines: newLowerBound..<(newLowerBound + insertedCount))
            
            // skip the unchanged line that follows
            oldOffset += removedCount + 1
            newOffset += insertedCount + 1
        }
    }
    
    
    /// Appends a block of the difference.
    ///
    /// - Parameters:
    ///   - removedLines: The indexes of the lines removed from the base lines.
    ///   - insertedLines: The indexes of the lines inserted in place of them.
    mutating func append(removedLines: Range<Int>, insertedLines: Range<Int>) {
        
        guard !removedLines.isEmpty || !insertedLines.isEmpty else { return }
        
        self.append(Hunk(removedLines: removedLines, insertedLines: insertedLines))
    }
    
    
    /// Finds the position in the compared lines that corresponds to the given position in the base lines.
    ///
    /// - Parameters:
    ///   - basePosition: The index of a base line, or the number of the base lines for the end.
    /// - Returns: The index of the line at the position, and whether the base line there is removed or replaced.
    func newPosition(of basePosition: Int) -> (index: Int, isReplaced: Bool) {
        
        let index = self.partitioningIndex { $0.removedLines.upperBound > basePosition }
        
        if index < self.endIndex, self[index].removedLines.lowerBound <= basePosition {
            return (self[index].insertedLines.lowerBound, true)
        }
        
        let offset = (index > self.startIndex) ? self[index - 1].insertedLines.upperBound - self[index - 1].removedLines.upperBound : 0
        
        return (basePosition + offset, false)
    }
}


private struct EditScript {
    
    var isRemoved: [Bool]
    var isInserted: [Bool]
    
    
    /// Finds the shortest edits to turn lines into others with the Myers algorithm.
    ///
    /// - Parameters:
    ///   - old: The hashes of the base lines.
    ///   - new: The hashes of the lines to compare.
    /// - Returns: `nil` if the lines differ too much to compare within a reasonable time.
    init?(old: [Int], new: [Int]) {
        
        let maxCount = min(old.count + new.count, max(20_000_000 / (old.count + new.count), 32), 512)
        
        // the furthest reached position in the old lines for each diagonal
        var ends = [Int](repeating: 0, count: 2 * maxCount + 3)
        var history: [[Int]] = []
        
        for count in 0...maxCount {
            let center = maxCount + 1
            history.append(Array(ends[(center - count)...(center + count)]))
            
            for diagonal in stride(from: -count, through: count, by: 2) {
                let index = center + diagonal
                let isInsertion = diagonal == -count || (diagonal != count && ends[index - 1] < ends[index + 1])
                var oldIndex = isInsertion ? ends[index + 1] : ends[index - 1] + 1
                var newIndex = oldIndex - diagonal
                while oldIndex < old.count, newIndex < new.count, old[oldIndex] == new[newIndex] {
                    oldIndex += 1
                    newIndex += 1
                }
                ends[index] = oldIndex
                
                guard oldIndex >= old.count, newIndex >= new.count else { continue }
                
                self.init(oldCount: old.count, newCount: new.count, history: history)
                return
            }
        }
        
        return nil
    }
    
    
    /// Traces the edits back from the end.
    ///
    /// - Parameters:
    ///   - oldCount: The number of the base lines.
    ///   - newCount: The number of the lines to compare.
    ///   - history: The furthest reached positions before each round, of which the diagonals range from `-round` to `round`.
    private init(oldCount: Int, newCount: Int, history: [[Int]]) {
        
        self.isRemoved = [Bool](repeating: false, count: oldCount)
        self.isInserted = [Bool](repeating: false, count: newCount)
        
        var oldIndex = oldCount
        var newIndex = newCount
        for (count, ends) in history.enumerated().dropFirst().reversed() {
            let diagonal = oldIndex - newIndex
            let index = count + diagonal
            let isInsertion = diagonal == -count || (diagonal != count && ends[index - 1] < ends[index + 1])
            
            oldIndex = isInsertion ? ends[index + 1] : ends[index - 1]
            newIndex = oldIndex - (isInsertion ? diagonal + 1 : diagonal - 1)
            
            if isInsertion {
                self.isInserted[newIndex] = true
            } else {
                self.isRemoved[oldIndex] = true
            }
        }
    }
}
