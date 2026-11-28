//
//  EditorConfigTests.swift
//  EditorConfigTests
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-11-28.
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
@testable import EditorConfig

struct EditorConfigTests {
    
    @Test func parseFile() {
        
        let file = EditorConfigFile(string: """
            # comment
            root = TRUE
            
            [*.md]
            ; comment
            Indent_Style = space
            charset = utf-8 ; not a comment
            
            [Makefile]
            indent_style=tab
            invalid line
            """)
        
        #expect(file.isRoot)
        #expect(file.sections == [
            .init(name: "*.md", pairs: [
                "indent_style": "space",
                "charset": "utf-8 ; not a comment",
            ]),
            .init(name: "Makefile", pairs: [
                "indent_style": "tab",
            ]),
        ])
        
        #expect(!EditorConfigFile(string: "[*]\nroot = true").isRoot)
        #expect(EditorConfigFile(string: "\u{FEFF}root = true\r\n[*]\r\n").isRoot)
    }
    
    
    @Test func matchGlob() throws {
        
        func matches(_ name: String, _ path: String) -> Bool {
            EditorConfigFile.Section(name: name).matches(path)
        }
        
        #expect(matches("*", "a.txt"))
        #expect(matches("*", "dir/a.txt"))
        #expect(matches("*.c", "dir/sub/a.c"))
        #expect(!matches("*.c", "a.h"))
        
        // with slash
        #expect(matches("dir/*.c", "dir/a.c"))
        #expect(!matches("dir/*.c", "dir/sub/a.c"))
        #expect(!matches("dir/*.c", "other/dir/a.c"))
        #expect(matches("/*.c", "a.c"))
        #expect(!matches("/*.c", "dir/a.c"))
        #expect(matches("dir/**/*.c", "dir/a.c"))
        #expect(matches("dir/**/*.c", "dir/sub/sub/a.c"))
        #expect(matches("**.c", "dir/a.c"))
        #expect(!matches("dir/", "dir"))
        
        // single character
        #expect(matches("a?c", "abc"))
        #expect(!matches("a?c", "ac"))
        #expect(!matches("dir?a", "dir/a"))
        
        // bracket
        #expect(matches("[ab].c", "b.c"))
        #expect(!matches("[ab].c", "c.c"))
        #expect(matches("[!ab].c", "c.c"))
        #expect(!matches("[!ab].c", "a.c"))
        #expect(matches("[a-c].txt", "b.txt"))
        #expect(matches("[*{].txt", "{.txt"))
        #expect(matches("[]a].txt", "].txt"))
        #expect(matches("[!]].txt", "a.txt"))
        #expect(matches("a[b/c]d", "a[b/c]d"))
        #expect(matches("a[b", "a[b"))
        #expect(matches("[→・].txt", "・.txt"))
        
        // brace
        #expect(matches("*.{c,h}", "a.h"))
        #expect(!matches("*.{c,h}", "a.m"))
        #expect(matches("{a,{b,c}}.txt", "c.txt"))
        #expect(matches("a{,b}.txt", "a.txt"))
        #expect(matches("{single}.txt", "{single}.txt"))
        #expect(!matches("{single}.txt", "single.txt"))
        #expect(matches("a{b.txt", "a{b.txt"))
        #expect(matches("{a,[,]}.txt", ",.txt"))
        #expect(!matches("a{**/,x}b", "ab"))
        
        // numeric range
        #expect(matches("file{1..3}.txt", "file2.txt"))
        #expect(!matches("file{1..3}.txt", "file4.txt"))
        #expect(matches("file{-3..-1}.txt", "file-2.txt"))
        #expect(!matches("{3..120}", "060"))
        #expect(matches("{0..9}1", "01"))
        #expect(matches("{a,{1..3}}.txt", "a.txt"))
        #expect(matches("*{10..20}.txt", "a15.txt"))
        
        // escape
        #expect(matches("\\*.txt", "*.txt"))
        #expect(!matches("\\*.txt", "a.txt"))
        #expect(matches("a\\{b,c}.txt", "a{b,c}.txt"))
        
        // regular expression meta characters
        #expect(matches("a+b (1).txt", "a+b (1).txt"))
        #expect(!matches("a.txt", "abtxt"))
        
        // Unicode
        #expect(matches("caf\u{E9}.txt", "cafe\u{301}.txt"))
        #expect(matches("dir/*.txt", "dir/\u{301}a.txt"))
        #expect(matches("*.txt", "a\nb/c.txt"))
        
        // many wildcards
        #expect(!matches(String(repeating: "*?", count: 20) + "*.z", String(repeating: "a", count: 60)))
    }
    
    
    @Test func resolve() {
        
        let files = [
            "/Users/me/.editorconfig": """
                [*]
                indent_style = tab
                """,
            "/Users/me/project/.editorconfig": """
                root = true
                
                [*]
                indent_style = space
                indent_size = 4
                end_of_line = LF
                charset = utf-8
                
                [*.md]
                trim_trailing_whitespace = false
                indent_size = unset
                
                [Makefile]
                indent_style = tab
                tab_width = 8
                """,
            "/Users/me/project/docs/.editorconfig": """
                [*.md]
                insert_final_newline = true
                max_line_length = 80
                """,
        ]
        let read = { (url: URL) in files[url.path(percentEncoded: false)] }
        
        #expect(EditorConfig(for: URL(filePath: "/Users/me/project/docs/a.md"), read: read) == EditorConfig(
            indentStyle: .space,
            endOfLine: .lf,
            charset: .utf8,
            trimTrailingWhitespace: false,
            insertFinalNewline: true,
            maxLineLength: 80
        ))
        #expect(EditorConfig(for: URL(filePath: "/Users/me/project/Makefile"), read: read).indentWidth == 8)
        #expect(EditorConfig(for: URL(filePath: "/Users/me/project/src/a.c"), read: read).indentWidth == 4)
        #expect(EditorConfig(for: URL(filePath: "/Users/me/a.txt"), read: read) == EditorConfig(indentStyle: .tab))
        #expect(EditorConfig(for: URL(filePath: "/tmp/a.txt"), read: read) == EditorConfig())
    }
    
    
    @Test func indentWidth() {
        
        #expect(EditorConfig(pairs: ["indent_size": "2", "tab_width": "8"]).indentWidth == 2)
        #expect(EditorConfig(pairs: ["indent_style": "tab", "indent_size": "2", "tab_width": "8"]).indentWidth == 8)
        #expect(EditorConfig(pairs: ["indent_style": "tab", "indent_size": "2"]).indentWidth == 2)
        #expect(EditorConfig(pairs: ["indent_size": "tab", "tab_width": "3"]).indentWidth == 3)
        #expect(EditorConfig(pairs: ["indent_size": "tab"]).indentWidth == nil)
        #expect(EditorConfig(pairs: ["indent_size": "0"]).indentWidth == nil)
        #expect(EditorConfig(pairs: ["indent_size": "100"]).indentWidth == nil)
        #expect(EditorConfig(pairs: ["indent_size": "four"]).indentWidth == nil)
    }
}
