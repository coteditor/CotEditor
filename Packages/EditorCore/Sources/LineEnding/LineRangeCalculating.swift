//
//  LineRangeCalculating.swift
//  LineEnding
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2024-07-13.
//
//  ---------------------------------------------------------------------------
//
//  © 2024-2026 1024jp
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
public import ValueRange
import StringUtils

public protocol LineRangeCalculating {
    
    /// The UTF16-based length of the content string.
    var length: Int { get }
    
    /// Line Endings sorted by location.
    var lineEndings: [ValueRange<LineEnding>] { get }
}


public extension LineRangeCalculating {
    
    /// The number of lines excluding the last blank line.
    var numberOfLines: Int {
        
        self.length > 0 ? self.lineNumber(at: self.length - 1) : 0
    }
    
    
    /// Returns the number of lines that contain characters in the given ranges.
    ///
    /// - Parameter ranges: The character ranges to count lines.
    /// - Returns: The number of lines.
    func numberOfLines(in ranges: [NSRange]) -> Int {
        
        ranges
            .filter { !$0.isEmpty }
            .reduce(into: IndexSet()) { lineIndexes, range in
                let lowerLine = self.lineNumber(at: range.lowerBound)
                let upperLine = self.lineNumber(at: range.upperBound - 1)
                lineIndexes.insert(integersIn: lowerLine...upperLine)
            }
            .count
    }
    
    
    /// Returns the 1-based line number at the given character index.
    ///
    /// - Note: If the LF-side index of a CRLF pair is passed, it is treated as part of the previous line.
    ///
    /// - Parameter characterIndex: The character index.
    /// - Returns: The 1-based line number.
    func lineNumber(at characterIndex: Int) -> Int {
        
        assert(characterIndex <= self.length)
        
        (self as? any LazyLineEndingCaching)?.ensureLine(at: characterIndex)
        
        return self.lineEndings.lineIndex(at: characterIndex) + 1
    }
    
    
    /// Returns the index of the first character of the line touches the given index.
    ///
    /// - Parameter characterIndex: The index of character for finding the line start.
    /// - Returns: The character index of the nearest line start.
    func lineStartIndex(at characterIndex: Int) -> Int {
        
        assert(characterIndex <= self.length)
        
        (self as? any LazyLineEndingCaching)?.ensureLine(at: characterIndex)
        
        return self.lineEndings.lineBounds(for: NSRange(location: characterIndex, length: 0)).start
    }
    
    
    /// Returns the range of the line touches the given index.
    ///
    /// - Parameter characterIndex: The index of character for finding the line range.
    /// - Returns: The character range of the line.
    func lineRange(at characterIndex: Int) -> NSRange {
        
        assert(characterIndex <= self.length)
        
        (self as? any LazyLineEndingCaching)?.ensureLine(at: characterIndex)
        
        let bounds = self.lineEndings.lineBounds(for: NSRange(location: characterIndex, length: 0))
        
        return NSRange(bounds.start..<(bounds.end?.upperBound ?? self.length))
    }
    
    
    /// Returns the range of the line with the given 1-based line number.
    ///
    /// - Note: The range includes the line ending. The last blank line is also a valid line.
    ///
    /// - Parameter lineNumber: The 1-based line number.
    /// - Returns: The UTF16-based character range of the line, or `nil` if the line does not exist.
    func lineRange(for lineNumber: Int) -> NSRange? {
        
        guard lineNumber > 0 else { return nil }
        
        if let cache = self as? any LazyLineEndingCaching {
            while cache.lineEndings.count < lineNumber, cache.firstUnparsedIndex < self.length {
                cache.ensureLine(at: cache.firstUnparsedIndex)
            }
        }
        
        let lineIndex = lineNumber - 1
        guard lineIndex <= self.lineEndings.count else { return nil }
        
        let start = (lineIndex > 0) ? self.lineEndings[lineIndex - 1].upperBound : 0
        let end = (lineIndex < self.lineEndings.count) ? self.lineEndings[lineIndex].upperBound : self.length
        
        return NSRange(start..<end)
    }
    
    
    /// Returns the line number and the offset from the line start at the given character index.
    ///
    /// - Parameters:
    ///   - characterIndex: The character index.
    /// - Returns: The 1-based line number and the UTF16-based offset.
    func lineLocation(at characterIndex: Int) -> (lineNumber: Int, offset: Int) {
        
        let lineNumber = self.lineNumber(at: characterIndex)
        let lineStart = self.lineRange(for: lineNumber)?.location ?? 0
        
        return (lineNumber, characterIndex - lineStart)
    }
    
    
    /// Returns the character index at the given line number and offset from the line start.
    ///
    /// - Parameters:
    ///   - location: The 1-based line number and the UTF16-based offset.
    /// - Returns: The character index clamped to the line, or the content length if the line does not exist.
    func characterIndex(at location: (lineNumber: Int, offset: Int)) -> Int {
        
        assert(location.offset >= 0)
        
        guard let lineRange = self.lineRange(for: location.lineNumber) else { return self.length }
        
        return min(lineRange.location + location.offset, lineRange.upperBound)
    }
    
    
    /// Returns the range of the content lines including the given range.
    ///
    /// - Parameter range: The range of character for finding the line range.
    /// - Returns: The character range of the content lines.
    func lineContentsRange(for range: NSRange) -> NSRange {
        
        assert(range.upperBound <= self.length)
        
        (self as? any LazyLineEndingCaching)?.ensureLine(at: range.upperBound)
        
        let bounds = self.lineEndings.lineBounds(for: range)
        
        return NSRange(bounds.start..<(bounds.end?.lowerBound ?? self.length))
    }
}


extension RandomAccessCollection where Element == ValueRange<LineEnding>, Index == Int {
    
    /// Returns the 0-based line number at the given character index.
    ///
    /// - Note: Elements must be sorted by location without range overwrap.
    ///
    /// - Parameter characterIndex: The character index.
    /// - Returns: The 0-based line number.
    func lineIndex(at characterIndex: Int) -> Int {
        
        if let last = self.last, last.upperBound <= characterIndex {
            self.endIndex
        } else {
            self.partitioningIndex { $0.upperBound > characterIndex }
        }
    }
    
    
    /// Returns the bounds of the lines including the given range.
    ///
    /// - Note: Elements must be sorted by location without range overwrap.
    ///
    /// - Parameter range: The character range to find.
    /// - Returns: The character index where starts the line and the range of the line ending.
    func lineBounds(for range: NSRange) -> (start: Int, end: ValueRange<LineEnding>?) {
        
        guard !self.isEmpty else { return (0, nil) }
        
        let startPassedIndex = if let lastBound = self.last?.upperBound, lastBound <= range.lowerBound {
            self.endIndex
        } else {
            self.partitioningIndex { range.lowerBound < $0.upperBound }
        }
        let start = (startPassedIndex > self.startIndex) ? self[self.index(before: startPassedIndex)].upperBound : 0
        
        let startPassed = self.indices.contains(startPassedIndex) ? self[startPassedIndex] : nil
        let end: ValueRange<LineEnding>?
        if let startPassed, range.upperBound <= startPassed.upperBound {
            end = startPassed
        } else if range.length > 0 {
            let index = self.partitioningIndex(in: startPassedIndex..<self.endIndex) { range.upperBound <= $0.upperBound }
            end = self.indices.contains(index) ? self[index] : nil
        } else {
            end = nil
        }
        
        return (start, end)
    }
}
