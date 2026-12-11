//
//  NumberingRule.swift
//  TextEditing
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-12-11.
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

public struct NumberingRule: Sendable {
    
    public enum Location: CaseIterable, Sendable {
        
        case lineStart
        case afterIndent
        case lineEnd
        case insertionPoints
    }
    
    
    public enum Padding: CaseIterable, Sendable {
        
        case none
        case leadingSpaces
        case leadingZeros
    }
    
    
    public var location: Location = .lineStart
    public var skipsEmptyLines: Bool = false
    public var start: Int = 1  { didSet { self.start = max(self.start, 0) } }
    
    public var padding: Padding = .none
    public var minimumDigits: Int? {
        
        didSet { self.minimumDigits = self.minimumDigits.map { min(max($0, 1), 100) } }
    }
    
    public var prefix: String = ""  { didSet { self.prefix.removeAll(where: \.isNewline) } }
    public var suffix: String = ". "  { didSet { self.suffix.removeAll(where: \.isNewline) } }
    
    
    public init() { }
    
    
    /// Applies sequential numbering in document order.
    ///
    /// - Parameters:
    ///   - string: The text to number.
    ///   - ranges: The nonoverlapping selected ranges and insertion points in the editor.
    /// - Returns: An `EditingContext`, or `nil` if there are no ranges to edit or the last number would overflow.
    public func number(_ string: String, in ranges: [NSRange]) -> EditingContext? {
        
        let editingRanges = self.editingRanges(in: string as NSString, for: ranges)
        
        guard !editingRanges.isEmpty else { return nil }
        
        let (last, overflow) = self.start.addingReportingOverflow(editingRanges.count - 1)
        
        guard !overflow else { return nil }
        
        let width = self.minimumDigits ?? String(last).count
        let strings = (self.start...last)
            .map { self.prefix + self.padding.formatted($0, width: width) + self.suffix }
        let selectedRanges = self.adjustedSelections(ranges, replacing: editingRanges, with: strings)
        
        return EditingContext(strings: strings, ranges: editingRanges, selectedRanges: selectedRanges)
    }
    
    
    // MARK: Private Methods
    
    /// Finds the ranges to edit in document order.
    ///
    /// - Parameters:
    ///   - string: The text to number.
    ///   - ranges: The selected ranges and insertion points in the text.
    /// - Returns: The ranges to replace or insert numbers at.
    private func editingRanges(in string: NSString, for ranges: [NSRange]) -> [NSRange] {
        
        if self.location == .insertionPoints {
            return ranges.uniqued
                .filter { !$0.isEmpty || !self.skipsEmptyLines || !string.lineContentsRange(at: $0.lowerBound).isEmpty }
                .sorted(using: KeyPathComparator(\.lowerBound))
        }
        
        var lineRanges = string.lineRanges(for: ranges)
        
        let endRange = NSRange(location: string.length, length: 0)
        if ranges.contains(endRange), string.lineRange(for: endRange).isEmpty {
            // -> line enumeration omits the trailing empty line
            lineRanges.append(endRange)
        }
        
        let nonIndentCharacters = CharacterSet(charactersIn: " \t").inverted
        
        return lineRanges
            .map { string.lineContentsRange(at: $0.lowerBound) }
            .filter { !self.skipsEmptyLines || !$0.isEmpty }
            .map { range in
                switch self.location {
                    case .lineStart:
                        return range.lowerBound
                    case .afterIndent:
                        let textRange = string.rangeOfCharacter(from: nonIndentCharacters, range: range)
                        return textRange.isNotFound ? range.upperBound : textRange.lowerBound
                    case .lineEnd, .insertionPoints:
                        return range.upperBound
                }
            }
            .map { NSRange(location: $0, length: 0) }
    }
    
    
    /// Adjusts the selections after applying the replacements.
    ///
    /// - Parameters:
    ///   - selections: The original selected ranges and insertion points.
    ///   - ranges: The edited ranges in document order.
    ///   - strings: The replacement strings.
    /// - Returns: The selection ranges after the edits.
    private func adjustedSelections(_ selections: [NSRange], replacing ranges: [NSRange], with strings: [String]) -> [NSRange] {
        
        let offsets = zip(ranges, strings).reduce(into: [0]) { offsets, replacement in
            offsets.append((offsets.last ?? 0) + replacement.1.length - replacement.0.length)
        }
        
        return selections.map { selection in
            let lowerIndex = ranges.partitioningIndex { $0.lowerBound > selection.lowerBound }
            let offset = offsets[lowerIndex]
            
            if self.location == .insertionPoints {
                return NSRange(location: selection.upperBound + offset, length: 0)
            }
            
            let lowerBound = selection.lowerBound + offset
            
            guard !selection.isEmpty else { return NSRange(location: lowerBound, length: 0) }
            
            let upperIndex = ranges.partitioningIndex { $0.lowerBound >= selection.upperBound }
            let upperBound = selection.upperBound + offsets[upperIndex]
            
            return NSRange(lowerBound..<upperBound)
        }
    }
}


extension NumberingRule.Padding {
    
    /// Formats a number with the rule's padding.
    ///
    /// - Parameters:
    ///   - number: The nonnegative number to format.
    ///   - width: The minimum width.
    /// - Returns: The padded number as a string.
    func formatted(_ number: Int, width: Int) -> String {
        
        assert(number >= 0)
        
        let string = String(number)
        let padding = width - string.count
        
        guard padding > 0 else { return string }
        
        return switch self {
            case .none:
                string
            case .leadingSpaces:
                String(repeating: " ", count: padding) + string
            case .leadingZeros:
                String(repeating: "0", count: padding) + string
        }
    }
}
