//
//  NumberingRuleTests.swift
//  TextEditingTests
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

import Foundation
import Testing
import StringUtils
@testable import TextEditing

struct NumberingRuleTests {
    
    @Test(arguments: [
        (NumberingRule.Location.lineStart, [NSRange(0..<0), NSRange(5..<5)], NSRange(5..<13)),
        (.lineEnd, [NSRange(3..<3), NSRange(6..<6)], NSRange(2..<13)),
    ])
    func selectedLines(location: NumberingRule.Location, insertions: [NSRange], selection: NSRange) throws {
        
        var rule = NumberingRule()
        rule.location = location
        
        let context = try #require(rule.number("😀a\r\nb\nc", in: [NSRange(2..<7)]))
        
        #expect(context.ranges == insertions)
        #expect(context.strings == ["1. ", "2. "])
        #expect(context.selectedRanges == [selection])
    }
    
    
    @Test func afterIndent() throws {
        
        var rule = NumberingRule()
        rule.location = .afterIndent
        
        let string = "a\n  b\n\t c\n"
        let context = try #require(rule.number(string, in: [string.nsRange]))
        
        #expect(context.ranges == [NSRange(0..<0), NSRange(4..<4), NSRange(8..<8)])
        #expect(context.strings == ["1. ", "2. ", "3. "])
    }
    
    
    @Test func disjointSelectionsOnTheSameLine() throws {
        
        let context = try #require(NumberingRule().number("ab\nskip\ncd", in: [NSRange(9..<9), NSRange(0..<1), NSRange(1..<1)]))
        
        #expect(context.ranges == [NSRange(0..<0), NSRange(8..<8)])
        #expect(context.strings == ["1. ", "2. "])
        #expect(context.selectedRanges == [NSRange(15..<15), NSRange(3..<4), NSRange(4..<4)])
    }
    
    
    @Test func insertionPoints() throws {
        
        var rule = NumberingRule()
        rule.location = .insertionPoints
        rule.start = 0
        rule.prefix = "🐕"
        rule.suffix = " "
        
        let context = try #require(rule.number("a😀bc\nend", in: [NSRange(7..<7), NSRange(1..<3), NSRange(5..<5), NSRange(0..<1)]))
        
        #expect(context.ranges == [NSRange(0..<1), NSRange(1..<3), NSRange(5..<5), NSRange(7..<7)])
        #expect(context.strings == ["🐕0 ", "🐕1 ", "🐕2 ", "🐕3 "])
        #expect(context.selectedRanges == [NSRange(20..<20), NSRange(8..<8), NSRange(14..<14), NSRange(4..<4)])
    }
    
    
    @Test func insertionPointsSkippingEmptyLines() throws {
        
        var rule = NumberingRule()
        rule.location = .insertionPoints
        rule.start = 9
        rule.skipsEmptyLines = true
        rule.suffix = ""
        
        let ranges = [NSRange(0..<4), NSRange(5..<5), NSRange(6..<9), NSRange(10..<12)]
        let context = try #require(rule.number("abcd\n\n\nxx yy", in: ranges))
        
        #expect(context.ranges == [NSRange(0..<4), NSRange(6..<9), NSRange(10..<12)])
        #expect(context.strings == ["9", "10", "11"])
        #expect(context.selectedRanges == [NSRange(1..<1), NSRange(2..<2), NSRange(5..<5), NSRange(8..<8)])
    }
    
    
    @Test(arguments: NumberingRule.Location.allCases)
    func skipsEmptyLines(location: NumberingRule.Location) throws {
        
        var rule = NumberingRule()
        rule.location = location
        rule.start = 7
        rule.padding = .leadingZeros
        rule.skipsEmptyLines = true
        
        let string = "a\r\n\r\n \nb\n"
        let ranges = location == .insertionPoints
            ? [NSRange(0..<0), NSRange(3..<3), NSRange(5..<5), NSRange(7..<7), NSRange(9..<9)]
            : [string.nsRange, NSRange(9..<9)]
        let expected = switch location {
            case .lineStart, .insertionPoints: [NSRange(0..<0), NSRange(5..<5), NSRange(7..<7)]
            case .afterIndent: [NSRange(0..<0), NSRange(6..<6), NSRange(7..<7)]
            case .lineEnd: [NSRange(1..<1), NSRange(6..<6), NSRange(8..<8)]
        }
        let context = try #require(rule.number(string, in: ranges))
        
        #expect(context.ranges == expected)
        #expect(context.strings == ["7. ", "8. ", "9. "])
    }
    
    
    @Test func emptyLines() throws {
        
        let rule = NumberingRule()
        let string = "a\n\nb\n"
        
        let selection = try #require(rule.number(string, in: [string.nsRange]))
        #expect(selection.ranges == [NSRange(0..<0), NSRange(2..<2), NSRange(3..<3)])
        #expect(selection.strings == ["1. ", "2. ", "3. "])
        
        let trailingCaret = try #require(rule.number(string, in: [string.nsRange, NSRange(5..<5)]))
        #expect(trailingCaret.ranges == [NSRange(0..<0), NSRange(2..<2), NSRange(3..<3), NSRange(5..<5)])
        #expect(trailingCaret.strings == ["1. ", "2. ", "3. ", "4. "])
        
        let emptyDocument = try #require(rule.number("", in: [NSRange(0..<0)]))
        #expect(emptyDocument == EditingContext(strings: ["1. "], ranges: [NSRange(0..<0)], selectedRanges: [NSRange(3..<3)]))
    }
    
    
    @Test(arguments: [
        (NumberingRule.Padding.none, nil as Int?, 8, ["[8]", "[9]", "[10]"]),
        (.leadingZeros, nil, 8, ["[08]", "[09]", "[10]"]),
        (.leadingSpaces, nil, 8, ["[ 8]", "[ 9]", "[10]"]),
        (.none, 2, 2, ["[2]", "[3]", "[4]"]),
        (.leadingZeros, 2, 0, ["[00]", "[01]", "[02]"]),
        (.leadingZeros, 2, 98, ["[98]", "[99]", "[100]"]),
        (.leadingSpaces, 3, 98, ["[ 98]", "[ 99]", "[100]"]),
    ])
    func padding(padding: NumberingRule.Padding, minimumDigits: Int?, start: Int, expected: [String]) throws {
        
        var rule = NumberingRule()
        rule.start = start
        rule.padding = padding
        rule.minimumDigits = minimumDigits
        rule.prefix = "["
        rule.suffix = "]"
        
        let context = try #require(rule.number("a\nb\nc", in: [NSRange(0..<5)]))
        
        #expect(context.strings == expected)
    }
    
    
    @Test(arguments: [(Int.min, 1), (Int.max, 100)])
    func minimumDigitsLimits(digits: Int, expected: Int) {
        
        var rule = NumberingRule()
        rule.minimumDigits = digits
        
        #expect(rule.minimumDigits == expected)
    }
    
    
    @Test func affixesRemoveNewlines() throws {
        
        var rule = NumberingRule()
        rule.prefix = "🐕\r\n[\n"
        rule.suffix = "]\u{2028}\t\r\u{2029}"
        
        #expect(rule.prefix == "🐕[")
        #expect(rule.suffix == "]\t")
        
        let context = try #require(rule.number("a", in: [NSRange(0..<0)]))
        
        #expect(context.strings == ["🐕[1]\t"])
    }
    
    
    @Test func noTargets() {
        
        var rule = NumberingRule()
        rule.skipsEmptyLines = true
        
        #expect(rule.number("a", in: []) == nil)
        #expect(rule.number("\n\n", in: [NSRange(0..<2)]) == nil)
    }
    
    
    @Test func integerLimit() throws {
        
        var rule = NumberingRule()
        rule.start = .max
        rule.suffix = ""
        
        let context = try #require(rule.number("a", in: [NSRange(0..<1)]))
        
        #expect(context.strings == [String(Int.max)])
        #expect(rule.number("a\nb", in: [NSRange(0..<3)]) == nil)
    }
}
