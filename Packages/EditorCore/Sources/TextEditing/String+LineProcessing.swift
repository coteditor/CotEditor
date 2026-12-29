//
//  String+LineProcessing.swift
//  TextEditing
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2024-06-16.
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

public import Foundation
import StringUtils

// -> For long whitespace, the lookbehind avoids quadratic time, and `[\s]` instead of `\s` avoids the stack limit of ICU.
private let lineBreakPattern = #"(?:\G|(?<!\s))[\s]*\R[\s]*"#


public extension String {
    
    /// Moves the lines intersecting the given ranges up.
    ///
    /// - Parameter ranges: The selection ranges whose intersecting lines should be moved.
    /// - Returns: An `EditingContext`, or `nil` if no move is possible.
    func moveLineUp(in ranges: [NSRange]) -> EditingContext? {
        
        // get line ranges to process
        let lineRanges = (self as NSString).lineRanges(for: ranges, includingLastEmptyLine: true)
        
        // cannot perform Move Line Up if one of the selections is already in the first line
        guard !lineRanges.isEmpty, lineRanges.first!.lowerBound != 0 else { return nil }
        
        let string = NSMutableString(string: self)
        var replacementRange: NSRange?
        var movedSelectedRanges = [NSRange?](repeating: nil, count: ranges.count)
        let keepsEndInsertionPoint = self.last?.isNewline == true && lineRanges.last?.isEmpty != true
        
        // swap lines
        for lineRange in lineRanges {
            let upperLineRange = string.lineRange(at: lineRange.location - 1)
            var lineString = string.substring(with: lineRange)
            var upperLineString = string.substring(with: upperLineRange)
            
            // last line
            if lineString.last?.isNewline != true, let lineEnding = upperLineString.popLast() {
                lineString.append(lineEnding)
            }
            
            // swap
            let editRange = lineRange.union(upperLineRange)
            string.replaceCharacters(in: editRange, with: lineString + upperLineString)
            replacementRange = replacementRange?.union(editRange) ?? editRange
            
            // move selected ranges in the line to move
            for (index, selectedRange) in ranges.enumerated() {
                if keepsEndInsertionPoint, selectedRange == NSRange(location: self.length, length: 0) {
                    movedSelectedRanges[index] = selectedRange
                    continue
                }
                
                let shiftedRange: NSRange? = if let intersectionRange = selectedRange.intersection(editRange) {
                    intersectionRange.shifted(by: -upperLineRange.length)
                } else if editRange.touches(selectedRange.location) {
                    selectedRange.shifted(by: -upperLineRange.length)
                } else {
                    nil
                }
                
                if let shiftedRange {
                    movedSelectedRanges[index] = movedSelectedRanges[index]?.union(shiftedRange) ?? shiftedRange
                }
            }
        }
        
        guard let replacementRange else { return nil }
        
        let selectedRanges = movedSelectedRanges.compactMap(\.self).uniqued.sorted(using: KeyPathComparator(\.location))
        let replacementString = string.substring(with: replacementRange)
        
        return EditingContext(strings: [replacementString], ranges: [replacementRange], selectedRanges: selectedRanges)
    }
    
    
    /// Moves the lines intersecting the given ranges down.
    ///
    /// - Parameter ranges: The selection ranges whose intersecting lines should be moved.
    /// - Returns: An `EditingContext`, or `nil` if no move is possible.
    func moveLineDown(in ranges: [NSRange]) -> EditingContext? {
        
        // get line ranges to process
        let lineRanges = (self as NSString).lineRanges(for: ranges)
        
        // cannot perform Move Line Down if one of the selections is already in the last line
        // -> VT and FF at the document end do not make an empty last line.
        guard
            !lineRanges.isEmpty,
            lineRanges.last!.upperBound != self.length || self.utf16.last?.isLineEnding == true
        else { return nil }
        
        let string = NSMutableString(string: self)
        var replacementRange: NSRange?
        var movedSelectedRanges = [NSRange?](repeating: nil, count: ranges.count)
        var emptyLastLineLocation: Int? = (self.last?.isNewline == true) ? self.length : nil
        
        // swap lines
        for lineRange in lineRanges.reversed() {
            let lowerLineRange = string.lineRange(at: lineRange.upperBound)
            var lineString = string.substring(with: lineRange)
            var lowerLineString = string.substring(with: lowerLineRange)
            
            // last line
            if lowerLineString.last?.isNewline != true, let lineEnding = lineString.popLast() {
                lowerLineString.append(lineEnding)
            }
            
            // swap
            let editRange = lineRange.union(lowerLineRange)
            string.replaceCharacters(in: editRange, with: lowerLineString + lineString)
            replacementRange = replacementRange?.union(editRange) ?? editRange
            
            // the trailing empty line moves up when the line passes it
            if lowerLineRange.location == emptyLastLineLocation {
                emptyLastLineLocation = lineRange.location
            }
            
            let offset = (lineString.last?.isNewline == true)
                ? lowerLineRange.length
                : lowerLineRange.length + lowerLineString.last!.utf16.count
            let lineEnd = lineRange.location + offset + lineString.length
            
            // move selected ranges in the line to move
            for (index, selectedRange) in ranges.enumerated() {
                // -> find in the original line range, as the lines below have already been swapped in `string`
                let rangeInLine: NSRange? = if selectedRange.isEmpty {
                    lineRange.contains(selectedRange.location) ? selectedRange : nil
                } else {
                    selectedRange.intersection(lineRange)
                }
                
                guard let rangeInLine else { continue }
                
                // the line loses its line ending when it becomes the last line
                let shiftedRange = NSRange(min(rangeInLine.lowerBound + offset, lineEnd)..<min(rangeInLine.upperBound + offset, lineEnd))
                movedSelectedRanges[index] = movedSelectedRanges[index]?.union(shiftedRange) ?? shiftedRange
            }
        }
        
        guard let replacementRange else { return nil }
        
        // move the caret on the trailing empty line together with the line
        if let emptyLastLineLocation {
            for (index, selectedRange) in ranges.enumerated() where selectedRange == NSRange(location: self.length, length: 0) {
                movedSelectedRanges[index] = NSRange(location: emptyLastLineLocation, length: 0)
            }
        }
        
        let selectedRanges = movedSelectedRanges.compactMap(\.self).uniqued.sorted(using: KeyPathComparator(\.location))
        
        let replacementString = string.substring(with: replacementRange)
        
        return EditingContext(strings: [replacementString], ranges: [replacementRange], selectedRanges: selectedRanges)
    }
    
    
    /// Deletes duplicate lines within the selections, keeping the first occurrence.
    ///
    /// - Parameter ranges: The selection ranges in which to detect and remove duplicate lines.
    /// - Returns: An `EditingContext`, or `nil` if there were no duplicates.
    func deleteDuplicateLine(in ranges: [NSRange]) -> EditingContext? {
        
        let string = self as NSString
        let lineContentsRanges = ranges
            .map { string.lineRange(for: $0) }
            .flatMap { self.lineContentsRanges(for: $0) }
            .uniqued
            .sorted(using: KeyPathComparator(\.location))
        
        var replacementRanges: [NSRange] = []
        var uniqueLines = Set<String>()
        for lineContentsRange in lineContentsRanges {
            let line = string.substring(with: lineContentsRange)
            
            if !uniqueLines.insert(line).inserted {
                replacementRanges.append(string.lineRange(for: lineContentsRange))
            }
        }
        
        // -> `lineContentsRanges(for:)` can divide a line into multiple contents at VT or FF
        replacementRanges = replacementRanges.uniqued
        
        guard !replacementRanges.isEmpty else { return nil }
        
        let replacementStrings = [String](repeating: "", count: replacementRanges.count)
        
        return EditingContext(strings: replacementStrings, ranges: replacementRanges)
    }
    
    
    /// Duplicates the selected lines immediately below.
    ///
    /// - Parameters:
    ///   - ranges: The selection ranges whose intersecting lines should be duplicated.
    ///   - lineEnding: The line ending character to use when appending a missing newline.
    /// - Returns: An `EditingContext`, or `nil` if `ranges` is empty.
    func duplicateLine(in ranges: [NSRange], lineEnding: Character) -> EditingContext? {
        
        let string = self as NSString
        var replacementStrings: [String] = []
        var replacementRanges: [NSRange] = []
        var selectedRanges: [NSRange] = []
        
        // group the ranges sharing the same lines
        let rangeGroups: [[NSRange]] = ranges.sorted(using: KeyPathComparator(\.location))
            .reduce(into: []) { groups, range in
                if let last = groups.last?.last,
                   string.lineRange(for: last).intersects(string.lineRange(for: range))
                {
                    groups[groups.endIndex - 1].append(range)
                } else {
                    groups.append([range])
                }
            }
        
        var offset = 0
        for group in rangeGroups {
            let unionRange = group.reduce(into: group[0]) { $0.formUnion($1) }
            let lineRange = string.lineRange(for: unionRange)
            let replacementRange = NSRange(location: lineRange.location, length: 0)
            var lineString = string.substring(with: lineRange)
            
            // add line break if it's the last line
            if lineString.last?.isNewline != true {
                lineString.append(lineEnding)
            }
            
            replacementStrings.append(lineString)
            replacementRanges.append(replacementRange)
            
            offset += lineString.length
            selectedRanges += group.map { $0.shifted(by: offset) }
        }
        
        return EditingContext(strings: replacementStrings, ranges: replacementRanges, selectedRanges: selectedRanges)
    }
    
    
    /// Removes the lines that intersect the given ranges.
    ///
    /// - Parameter ranges: The selection ranges whose intersecting lines should be removed.
    /// - Returns: An `EditingContext`, or `nil` if no ranges were provided.
    func deleteLine(in ranges: [NSRange]) -> EditingContext? {
        
        guard !ranges.isEmpty else { return nil }
        
        let lineRanges = (self as NSString).lineRanges(for: ranges)
        let replacementStrings = [String](repeating: "", count: lineRanges.count)
        
        var selectedRanges: [NSRange] = []
        var offset = 0
        for range in lineRanges {
            selectedRanges.append(NSRange(location: range.location + offset, length: 0))
            offset -= range.length
        }
        selectedRanges = selectedRanges.uniqued.sorted(using: KeyPathComparator(\.location))
        
        return EditingContext(strings: replacementStrings, ranges: lineRanges, selectedRanges: selectedRanges)
    }
    
    
    /// Joins lines within the given ranges by collapsing intervening whitespace to a single space.
    ///
    /// - Parameter ranges: The ranges of text whose internal line breaks should be collapsed.
    /// - Returns: An `EditingContext`.
    func joinLines(in ranges: [NSRange]) -> EditingContext {
        
        let replacementStrings = ranges
            .map { (self as NSString).substring(with: $0) }
            .map { $0.replacingOccurrences(of: lineBreakPattern, with: " ", options: .regularExpression) }
        var selectedRanges: [NSRange] = []
        var offset = 0
        for (range, replacementString) in zip(ranges, replacementStrings) {
            selectedRanges.append(NSRange(location: range.location + offset, length: replacementString.length))
            offset += replacementString.length - range.length
        }
        
        return EditingContext(strings: replacementStrings, ranges: ranges, selectedRanges: selectedRanges)
    }
    
    
    /// Joins each selected line with its subsequent line by collapsing the line break and surrounding whitespace to a single space.
    ///
    /// - Parameter ranges: The selection ranges whose lines should be joined with the following line.
    /// - Returns: An `EditingContext`.
    func joinLines(after ranges: [NSRange]) -> EditingContext {
        
        let lineRanges = (self as NSString).lineRanges(for: ranges)
        let replacementRanges = lineRanges
            .map { (self as NSString).range(of: lineBreakPattern, options: .regularExpression, range: NSRange($0.lowerBound..<self.length)) }
            .filter { !$0.isNotFound }  // when in the last line
            .merged
        let replacementStrings = Array(repeating: " ", count: replacementRanges.count)
        
        return EditingContext(strings: replacementStrings, ranges: replacementRanges)
    }
}


public extension String {
    
    /// Sorts the lines in the given range in ascending order.
    ///
    /// - Parameters:
    ///   - range: The range in which to sort lines.
    ///   - baseLineEnding: The line ending to add when a line without one moves before a line-ending slot.
    /// - Returns: An `EditingContext`, or `nil` if only a single line is present.
    func sortLinesAscending(in range: NSRange, baseLineEnding: String? = nil) -> EditingContext? {
        
        self.sortLines(in: range, baseLineEnding: baseLineEnding) {
            $0.sorted(using: KeyPathComparator(\.contents, comparator: .localized))
        }
    }
    
    
    /// Reverses the order of lines in the given range.
    ///
    /// - Parameters:
    ///   - range: The range containing the lines to reverse.
    ///   - baseLineEnding: The line ending to add when a line without one moves before a line-ending slot.
    /// - Returns: An `EditingContext`, or `nil` if only a single line is present.
    func reverseLines(in range: NSRange, baseLineEnding: String? = nil) -> EditingContext? {
        
        self.sortLines(in: range, baseLineEnding: baseLineEnding) { $0.reversed() }
    }
    
    
    /// Randomizes the order of lines in the given range.
    ///
    /// - Parameters:
    ///   - range: The range containing the lines to shuffle.
    ///   - baseLineEnding: The line ending to add when a line without one moves before a line-ending slot.
    /// - Returns: An `EditingContext`, or `nil` if only a single line is present.
    func shuffleLines(in range: NSRange, baseLineEnding: String? = nil) -> EditingContext? {
        
        self.sortLines(in: range, baseLineEnding: baseLineEnding) { $0.shuffled() }
    }
    
    
    // MARK: Private Methods
    
    /// Sorts lines in the range using the given predicate.
    ///
    /// - Parameters:
    ///   - range: The range in which to sort lines.
    ///   - baseLineEnding: The line ending to add when a line without one moves before a line-ending slot.
    ///   - predicate: The predicate used to sort lines.
    /// - Returns: An `EditingContext`, or `nil` if no modification is required.
    private func sortLines(in range: NSRange, baseLineEnding: String?, predicate: ([LogicalLine]) -> [LogicalLine]) -> EditingContext? {
        
        let lineRange = (self as NSString).lineRange(for: range)
        let lines = self.logicalLines(in: lineRange)
        let includesTrailingLineEnding = (lines.last?.lineEnding != nil)
        
        // do nothing with single line
        guard
            lines.count > 1,
            let baseLineEnding = baseLineEnding ?? lines.compactMap(\.lineEnding).first
        else { return nil }
        
        let newString = predicate(lines)
            .joined(baseLineEnding: baseLineEnding, includingTrailingLineEnding: includesTrailingLineEnding)
        // -> select the whole string without the trailing line ending, as the last line can be an empty line moved from another position
        let length = includesTrailingLineEnding
            ? (newString as NSString).lineContentsRange(for: newString.range).length
            : newString.length
        let selectedRange = NSRange(location: lineRange.location, length: length)
        
        return EditingContext(strings: [newString], ranges: [lineRange], selectedRanges: [selectedRange])
    }
}


public extension String {
    
    /// Trims all trailing whitespace at line ends, optionally ignoring empty lines.
    ///
    /// - Parameters:
    ///   - ignoringEmptyLines: `true` to ignore lines that consist solely of whitespace.
    ///   - keepingEditingPoint: `true` to avoid trimming at positions that would move the caret.
    ///   - editingRanges: The current selection/caret ranges to consider when preserving editing points.
    /// - Returns: An `EditingContext`, or `nil` if nothing needed trimming.
    func trimTrailingWhitespace(ignoringEmptyLines: Bool, keepingEditingPoint: Bool = false, in editingRanges: [NSRange]) -> EditingContext? {
        
        let whitespaceRanges = self.rangesOfTrailingWhitespace(ignoringEmptyLines: ignoringEmptyLines)
        
        guard !whitespaceRanges.isEmpty else { return nil }
        
        let trimmingRanges: [NSRange] = keepingEditingPoint
            ? whitespaceRanges.filter { range in
                let lineContentsRange = (self as NSString).lineContentsRange(for: range)
                return editingRanges.allSatisfy { !$0.touches(lineContentsRange) }
            }
            : whitespaceRanges
        
        guard !trimmingRanges.isEmpty else { return nil }
        
        let replacementStrings = [String](repeating: "", count: trimmingRanges.count)
        let selectedRanges = editingRanges.map { $0.removed(ranges: trimmingRanges) }
        
        return EditingContext(strings: replacementStrings, ranges: trimmingRanges, selectedRanges: selectedRanges)
    }
}


extension String {
    
    /// Returns the ranges of trailing whitespace at the ends of lines.
    ///
    /// - Parameter ignoringEmptyLines: Pass `true` to ignore lines that are only whitespace.
    /// - Returns: An array of ranges representing trailing whitespace segments.
    func rangesOfTrailingWhitespace(ignoringEmptyLines: Bool) -> [NSRange] {
        
        let pattern = ignoringEmptyLines ? "(?<!^|[ \t])[ \t]++$" : "(?<![ \t])[ \t]++$"
        let regex = try! NSRegularExpression(pattern: pattern, options: .anchorsMatchLines)
        
        return regex.matches(in: self, range: self.nsRange).map(\.range)
    }
}
