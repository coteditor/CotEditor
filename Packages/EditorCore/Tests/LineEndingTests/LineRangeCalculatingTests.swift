//
//  LineRangeCalculatingTests.swift
//  LineEndingTests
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

import Foundation
import Testing
import StringUtils
import ValueRange
@testable import LineEnding

struct LineRangeCalculatingTests {
    
    @Suite struct LineNumberTests {
        
        @Test func empty() {
            
            let calculator = Calculator(string: "")
            
            #expect(calculator.lineNumber(at: 0) == 1)
        }
        
        
        @Test func singleLineEnding() {
            
            let calculator = Calculator(string: "\r\n")
            
            #expect(calculator.lineNumber(at: 0) == 1)
            #expect(calculator.lineNumber(at: 1) == 1)
            #expect(calculator.lineNumber(at: 2) == 2)
        }
        
        
        @Test func multiLines() {
            
            let calculator = Calculator(string: "dog \n\n cat \n cow \n")
            
            #expect(calculator.lineNumber(at: 0) == 1)
            #expect(calculator.lineNumber(at: 1) == 1)
            #expect(calculator.lineNumber(at: 4) == 1)
            #expect(calculator.lineNumber(at: 5) == 2)
            #expect(calculator.lineNumber(at: 6) == 3)
            #expect(calculator.lineNumber(at: 11) == 3)
            #expect(calculator.lineNumber(at: 12) == 4)
            #expect(calculator.lineNumber(at: 17) == 4)
            #expect(calculator.lineNumber(at: 18) == 5)
        }
        
        
        @Test(arguments: 0..<10)
        func random(_: Int) {
            
            let string = String(" 🐶 \n 🐱 \n 🐮 \n".shuffled())
            let calculator = Calculator(string: string)
            
            for index in (0..<string.utf16.count).shuffled() {
                #expect(calculator.lineNumber(at: index) == (string as NSString).lineNumber(at: index))
            }
        }
    }
    
    
    @Suite struct NumberOfLinesTests {
        
        @Test(arguments: ["": 0, "a": 1, "\n": 1, "\n\n": 2, "a\nb": 2, "a\nb\n": 2, "a\r\nb\r\n": 2])
        func count(string: String, expected: Int) {
            
            let calculator = Calculator(string: string)
            
            #expect(calculator.numberOfLines == expected)
        }
        
        
        @Test func countInRanges() {
            
            let calculator = Calculator(string: "a\nb\n\nc\n")
            
            #expect(calculator.numberOfLines(in: []) == 0)
            #expect(calculator.numberOfLines(in: [NSRange(0..<0)]) == 0)
            #expect(calculator.numberOfLines(in: [NSRange(0..<2)]) == 1)  // "a\n"
            #expect(calculator.numberOfLines(in: [NSRange(0..<3)]) == 2)  // "a\nb"
            #expect(calculator.numberOfLines(in: [NSRange(4..<5)]) == 1)  // "\n"
            #expect(calculator.numberOfLines(in: [NSRange(0..<2), NSRange(2..<4)]) == 2)  // "a\n" and "b\n"
            #expect(calculator.numberOfLines(in: [NSRange(0..<3), NSRange(2..<4)]) == 2)  // overlapping lines
            #expect(calculator.numberOfLines(in: [NSRange(0..<2), NSRange(5..<6)]) == 2)  // distant lines
            #expect(calculator.numberOfLines(in: [NSRange(1..<1), NSRange(0..<2)]) == 1)  // with empty range
        }
        
        
        @Test func countInRangesCRLF() {
            
            let calculator = Calculator(string: "a\r\nb\r\nc")
            
            #expect(calculator.numberOfLines(in: [NSRange(0..<2)]) == 1)  // "a\r"
            #expect(calculator.numberOfLines(in: [NSRange(0..<3)]) == 1)  // "a\r\n"
            #expect(calculator.numberOfLines(in: [NSRange(2..<3)]) == 1)  // LF-side of CRLF
            #expect(calculator.numberOfLines(in: [NSRange(0..<4)]) == 2)  // "a\r\nb"
        }
        
        
        @Test(arguments: 0..<10)
        func randomInRanges(_: Int) {
            
            let string = String(" 🐶 \n 🐱 \n 🐮 \n".shuffled())
            let calculator = Calculator(string: string)
            
            let ranges = (0..<5)
                .map { _ -> NSRange in
                    let lowerBound = (0..<string.length).randomElement()!
                    let upperBound = ((lowerBound + 1)...string.length).randomElement()!
                    return NSRange(lowerBound..<upperBound)
                }
                .compactMap { Range($0, in: string) }
                
            guard !ranges.isEmpty else { return }
            
            let nsRanges = ranges.map { NSRange($0, in: string) }
            
            #expect(calculator.numberOfLines(in: nsRanges) == string.numberOfLines(in: ranges))
        }
    }
    
    
    @Suite struct LineRangeTests {
        
        @Test func empty() {
            
            let calculator = Calculator(string: "")
            
            #expect(calculator.lineStartIndex(at: 0) == 0)
            #expect(calculator.lineRange(at: 0) == NSRange(0..<0))
        }
        
        
        @Test func singleLineEnding() {
            
            let calculator = Calculator(string: "\r\n")
            
            #expect(calculator.lineRange(at: 0) == NSRange(0..<2))
            #expect(calculator.lineRange(at: 1) == NSRange(0..<2))
            #expect(calculator.lineRange(at: 2) == NSRange(2..<2))
        }
        
        
        @Test func multiLines() {
            
            let calculator = Calculator(string: "dog \n\n cat \n cow \n")
            
            #expect(calculator.lineRange(at: 0) == NSRange(0..<5))
            #expect(calculator.lineRange(at: 1) == NSRange(0..<5))
            #expect(calculator.lineRange(at: 4) == NSRange(0..<5))
            #expect(calculator.lineRange(at: 5) == NSRange(5..<6))
            #expect(calculator.lineRange(at: 6) == NSRange(6..<12))
            #expect(calculator.lineRange(at: 11) == NSRange(6..<12))
            #expect(calculator.lineRange(at: 12) == NSRange(12..<18))
            #expect(calculator.lineRange(at: 17) == NSRange(12..<18))
            #expect(calculator.lineRange(at: 18) == NSRange(18..<18))
        }
        
        
        @Test func multiLinesWithoutTrailingLineEnding() {
            
            let calculator2 = Calculator(string: "dog \n\n cat \n cow ")
            
            #expect(calculator2.lineRange(at: 17) == NSRange(12..<17))
        }
        
        
        @Test(arguments: 0..<10)
        func random(_: Int) {
            
            let string = String(" 🐶 \n 🐱 \n 🐮 \n".shuffled())
            let calculator = Calculator(string: string)
            
            for index in (0...string.length).shuffled() {
                let result = (string as NSString).lineRange(at: index)
                
                #expect(calculator.lineStartIndex(at: index) == result.lowerBound)
                #expect(calculator.lineRange(at: index) == result)
            }
        }
    }
    
    
    @Suite struct LineNumberToRangeTests {
        
        @Test(arguments: [
            ("", [NSRange(0..<0)]),
            ("dog", [NSRange(0..<3)]),
            ("\r\n", [NSRange(0..<2), NSRange(2..<2)]),
            ("dog \n\n cat \n cow \n", [NSRange(0..<5), NSRange(5..<6), NSRange(6..<12), NSRange(12..<18), NSRange(18..<18)]),
            ("dog \n\n cat \n cow ", [NSRange(0..<5), NSRange(5..<6), NSRange(6..<12), NSRange(12..<17)]),
            ("🐶\r\n🐱\n", [NSRange(0..<4), NSRange(4..<7), NSRange(7..<7)]),
            ("a\r\nb\nc\rd\u{2028}e\u{2029}f\u{0085}g", [NSRange(0..<3), NSRange(3..<5), NSRange(5..<7), NSRange(7..<9), NSRange(9..<11), NSRange(11..<13), NSRange(13..<14)]),
        ])
        func ranges(string: String, ranges: [NSRange]) {
            
            let calculator = Calculator(string: string)
            
            for (index, range) in ranges.enumerated() {
                #expect(calculator.lineRange(for: index + 1) == range)
            }
            
            for lineNumber in [-1, 0, ranges.count + 1, Int.max] {
                #expect(calculator.lineRange(for: lineNumber) == nil)
            }
        }
    }
    
    
    @Suite struct LineLocationTests {
        
        @Test func location() {
            
            let calculator = Calculator(string: "a\r\nb\n\nc")
            
            #expect(calculator.lineLocation(at: 0) == (1, 0))
            #expect(calculator.lineLocation(at: 1) == (1, 1))
            #expect(calculator.lineLocation(at: 2) == (1, 2))  // LF-side of CRLF
            #expect(calculator.lineLocation(at: 3) == (2, 0))
            #expect(calculator.lineLocation(at: 4) == (2, 1))
            #expect(calculator.lineLocation(at: 5) == (3, 0))
            #expect(calculator.lineLocation(at: 6) == (4, 0))
            #expect(calculator.lineLocation(at: 7) == (4, 1))
        }
        
        
        @Test func characterIndex() {
            
            let calculator = Calculator(string: "a\r\nb\n\nc")
            
            #expect(calculator.characterIndex(at: (1, 0)) == 0)
            #expect(calculator.characterIndex(at: (2, 1)) == 4)
            #expect(calculator.characterIndex(at: (4, 1)) == 7)
            #expect(calculator.characterIndex(at: (1, 5)) == 3)  // clamped to the line
            #expect(calculator.characterIndex(at: (4, 5)) == 7)  // clamped to the line
            #expect(calculator.characterIndex(at: (5, 0)) == 7)  // nonexistent line
        }
        
        
        @Test func convertLineEndings() {
            
            let lf = Calculator(string: "a\nb\nc\nd")
            let crlf = Calculator(string: "a\r\nb\r\nc\r\nd")
            
            #expect(crlf.characterIndex(at: lf.lineLocation(at: 6)) == 9)  // d
            #expect(lf.characterIndex(at: crlf.lineLocation(at: 9)) == 6)  // d
            #expect(lf.characterIndex(at: crlf.lineLocation(at: 2)) == 2)  // LF-side of CRLF
        }
        
        
        @Test(arguments: 0..<10)
        func random(_: Int) {
            
            let string = String(" 🐶 \r\n 🐱 \n 🐮 \r\n".shuffled())
            let calculator = Calculator(string: string)
            
            for index in (0...string.length).shuffled() {
                #expect(calculator.characterIndex(at: calculator.lineLocation(at: index)) == index)
            }
        }
    }
    
    
    @Suite struct LineContentsRangeTests {
        
        @Test func empty() {
            
            let calculator = Calculator(string: "")
            
            #expect(calculator.lineContentsRange(for: NSRange(0..<0)) == NSRange(0..<0))
        }
        
        
        @Test func singleLineEnding() {
            
            let calculator = Calculator(string: "\r\n")
            
            #expect(calculator.lineContentsRange(for: NSRange(0..<0)) == NSRange(0..<0))
            #expect(calculator.lineContentsRange(for: NSRange(0..<1)) == NSRange(0..<0))
            #expect(calculator.lineContentsRange(for: NSRange(0..<2)) == NSRange(0..<0))
            #expect(calculator.lineContentsRange(for: NSRange(1..<1)) == NSRange(0..<0))
            #expect(calculator.lineContentsRange(for: NSRange(1..<2)) == NSRange(0..<0))
            #expect(calculator.lineContentsRange(for: NSRange(2..<2)) == NSRange(2..<2))
        }
        
        
        @Test func multiLines() {
            
            let calculator = Calculator(string: "dog \n\n cat \n cow")
            
            #expect(calculator.lineContentsRange(for: NSRange(0..<0)) == NSRange(0..<4))
            #expect(calculator.lineContentsRange(for: NSRange(0..<3)) == NSRange(0..<4))
            #expect(calculator.lineContentsRange(for: NSRange(4..<6)) == NSRange(0..<5))
            #expect(calculator.lineContentsRange(for: NSRange(5..<6)) == NSRange(5..<5))
            #expect(calculator.lineContentsRange(for: NSRange(5..<7)) == NSRange(5..<11))
            #expect(calculator.lineContentsRange(for: NSRange(6..<6)) == NSRange(6..<11))
            #expect(calculator.lineContentsRange(for: NSRange(7..<13)) == NSRange(6..<16))
            #expect(calculator.lineContentsRange(for: NSRange(16..<16)) == NSRange(12..<16))
        }
        
        
        @Test(arguments: 0..<10)
        func random(_: Int) {
            
            let string = String(" 🐶 \n 🐱 \n 🐮 \n".shuffled())
            let calculator = Calculator(string: string)
            
            for lowerBound in (0...string.length).shuffled() {
                for upperBound in lowerBound..<string.length {
                    let range = NSRange(lowerBound..<upperBound)
                    let result = string.lineContentsRange(for: range)
                    
                    #expect(calculator.lineContentsRange(for: range) == result)
                }
            }
        }
    }
}


private struct Calculator: LineRangeCalculating {
    
    var length: Int
    var lineEndings: [ValueRange<LineEnding>]
    
    
    init(string: String) {
        
        self.length = (string as NSString).length
        self.lineEndings = string.lineEndingRanges()
    }
}


private extension StringProtocol {
    
    /// Counts the number of lines in the given ranges without counting a line shared by multiple ranges twice.
    ///
    /// - Parameters:
    ///   - ranges: The character ranges to count lines.
    /// - Returns: The number of lines.
    func numberOfLines(in ranges: [Range<Index>]) -> Int {
        
        var lineRanges: Set<Range<Index>> = []
        for range in ranges where !range.isEmpty {
            self.enumerateSubstrings(in: self.lineRange(for: range), options: [.byLines, .substringNotRequired]) { _, substringRange, _, _ in
                lineRanges.insert(substringRange)
            }
        }
        
        return lineRanges.count
    }
}
