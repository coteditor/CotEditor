//
//  StringCountingTests.swift
//  StringUtilsTests
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2015-11-09.
//
//  ---------------------------------------------------------------------------
//
//  © 2015-2026 1024jp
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
@testable import StringUtils

struct StringCountingTests {
    
    @Test func countComposedCharacters() {
        
        // make sure that `String.count` counts characters as I want
        #expect("foo".count == 3)
        #expect("\r\n".count == 1)
        #expect("😀🇯🇵a".count == 3)
        #expect("😀🏻".count == 1)
        #expect("👍🏻".count == 1)
        
        // single regional indicator
        #expect("🇦 ".count == 2)
    }
    
    
    @Test func countWords() {
        
        #expect("Clarus says moof!".numberOfWords == 3)
        #expect("plain-text".numberOfWords == 2)
        #expect("!".numberOfWords == 0)
        #expect("".numberOfWords == 0)
    }
    
    
    @Test func lineNumberAtLocation() {
        
        let string = "a\nb c\n\n" as NSString
        
        #expect(string.lineNumber(at: 0) == 1)
        #expect(string.lineNumber(at: 1) == 1)
        #expect(string.lineNumber(at: 2) == 2)
        #expect(string.lineNumber(at: 5) == 2)
        #expect(string.lineNumber(at: 6) == 3)
        #expect(string.lineNumber(at: 7) == 4)
        
        let crlfString = "a\r\nb" as NSString
        
        #expect(crlfString.lineNumber(at: 0) == 1)
        #expect(crlfString.lineNumber(at: 1) == 1)
        #expect(crlfString.lineNumber(at: 2) == 1)  // LF-side index of CRLF
        #expect(crlfString.lineNumber(at: 3) == 2)
        #expect(crlfString.lineNumber(at: 4) == 2)
    }
    
    
    @Test func lineNumberAfterFormFeed() {
        
        // FF breaks lines only visually and is not a line ending
        let string = "a\u{0C}b" as NSString
        
        #expect(string.lineNumber(at: 2) == 1)
    }
    
    
    @Test func columnNumberAtIndex() {
        
        let string = "aaa \r\n🐱 "
        
        #expect(string.columnNumber(at: string.index(string.startIndex, offsetBy: 3)) == 3)
        #expect(string.columnNumber(at: string.index(string.startIndex, offsetBy: 4)) == 4)
        #expect(string.columnNumber(at: string.index(string.startIndex, offsetBy: 5)) == 0)
        #expect(string.columnNumber(at: string.index(string.startIndex, offsetBy: 6)) == 1)
        #expect(string.columnNumber(at: string.index(string.startIndex, offsetBy: 7)) == 2)
    }
}
