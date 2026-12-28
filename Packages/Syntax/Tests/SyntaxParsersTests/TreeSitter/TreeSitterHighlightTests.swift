//
//  TreeSitterHighlightTests.swift
//  SyntaxParsersTests
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-02-23.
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
import ValueRange
import SyntaxFormat
@testable import SyntaxParsers

struct TreeSitterHighlightTests {
    
    private let registry: LanguageRegistry = .shared
    
    
    @Test func incrementalParseUpdatesRange() async throws {
        
        let source = #"""
            /// Tests highlighting.
            @concurrent private func doSomething(in string: String, range: NSRange) async throws -> [SomeItem] {
                
                guard #available(macOS 26, *) else { return }
                
                let item = Registry.items.first { $0.name == "with \(string)" }
                
                return try self.storage.replace(item, in: range)
            }
        """#
        
        let config = try self.registry.configuration(for: .swift)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .swift)
        _ = try #require(await client.parseHighlights(in: source, range: source.nsRange))
        
        let locationRange = (source as NSString).range(of: "doSomething")
        let insertLocation = locationRange.location
        let insertedText = "/*x*/"
        let editedRange = NSRange(location: insertLocation, length: insertedText.length)
        let editedSource = (source as NSString).replacingCharacters(in: NSRange(location: insertLocation, length: 0), with: insertedText)
        
        try await client.noteEdit(editedRange: editedRange, delta: insertedText.length, insertedText: insertedText)
        let requestedRange = NSRange(location: 0, length: 0)
        let result = try #require(await client.parseHighlights(in: editedSource, range: requestedRange))
        let updateRange = result.updateRange
        
        #expect(updateRange.lowerBound <= editedRange.lowerBound)
        #expect(updateRange.upperBound >= editedRange.upperBound)
        #expect(updateRange.upperBound > requestedRange.upperBound)
        #expect(!result.highlights.isEmpty)
    }
    
    
    @Test func incrementalParseClipsHighlightsToUpdateRange() async throws {
        
        let source = "s = \"\"\"a\\nb\nc\n\"\"\"\n"
        
        let config = try self.registry.configuration(for: .python)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .python)
        _ = try #require(await client.parseHighlights(in: source, range: source.nsRange))
        
        let insertLocation = (source as NSString).range(of: "c").location
        let insertedText = "z"
        let editedSource = (source as NSString).replacingCharacters(in: NSRange(location: insertLocation, length: 0), with: insertedText)
        try await client.noteEdit(editedRange: NSRange(location: insertLocation, length: insertedText.length), delta: insertedText.length, insertedText: insertedText)
        
        let requestedRange = (editedSource as NSString).lineRange(for: NSRange(location: insertLocation, length: 0))
        let result = try #require(await client.parseHighlights(in: editedSource, range: requestedRange))
        let updateRange = result.updateRange
        
        #expect(!result.highlights.isEmpty)
        #expect(result.highlights.allSatisfy { $0.lowerBound >= updateRange.lowerBound && $0.upperBound <= updateRange.upperBound })
    }
    
    
    @Test func invalidatedParserReadsNoInput() async throws {
        
        let source = "let value = 1\n"
        
        let config = try self.registry.configuration(for: .swift)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .swift)
        client.invalidate()
        
        let result = try #require(await client.parseHighlights(in: source, range: source.nsRange))
        
        #expect(result.highlights.isEmpty)
    }
    
    
    @Test func highlightSwift() async throws {
        
        let source = #"""
            /// Tests highlighting.
            @concurrent private func doSomething(in string: String, range: NSRange) async throws -> [SomeItem] {
                
                guard #available(macOS 26, *) else { return }
                
                let item = Registry.items.first { $0.name == "with \(string)" }
                
                return try self.storage.replace(item, in: range)
            }
        """#
        
        let config = try self.registry.configuration(for: .swift)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .swift)
        let captures = try #require(await client.parseHighlights(in: source, range: source.nsRange))
            .highlights
            .map { Capture(type: $0.value, text: (source as NSString).substring(with: $0.range)) }
        
        #expect(captures.count == 31)
        #expect(captures[0] == Capture(type: .comments, text: "/// Tests highlighting."))
        #expect(captures[1] == Capture(type: .attributes, text: "@"))
        #expect(captures[2] == Capture(type: .attributes, text: "concurrent"))
        #expect(captures[3] == Capture(type: .keywords, text: "private"))
        #expect(captures[4] == Capture(type: .keywords, text: "func"))
        #expect(captures[5] == Capture(type: .commands, text: "doSomething"))
        #expect(captures[6] == Capture(type: .variables, text: "in"))
        #expect(captures[7] == Capture(type: .variables, text: "string"))
        #expect(captures[8] == Capture(type: .types, text: "String"))
        #expect(captures[9] == Capture(type: .variables, text: "range"))
        #expect(captures[10] == Capture(type: .types, text: "NSRange"))
        #expect(captures[11] == Capture(type: .keywords, text: "async"))
        #expect(captures[12] == Capture(type: .keywords, text: "throws"))
        #expect(captures[13] == Capture(type: .types, text: "SomeItem"))
        #expect(captures[14] == Capture(type: .keywords, text: "guard"))
        #expect(captures[15] == Capture(type: .attributes, text: "#available(macOS 26, *)"))
        #expect(captures[16] == Capture(type: .numbers, text: "26"))
        #expect(captures[17] == Capture(type: .keywords, text: "else"))
        #expect(captures[18] == Capture(type: .keywords, text: "return"))
        #expect(captures[19] == Capture(type: .keywords, text: "let"))
        #expect(captures[20] == Capture(type: .types, text: "Registry"))
        #expect(captures[21] == Capture(type: .variables, text: "$0"))
        #expect(captures[22] == Capture(type: .strings, text: "\""))
        #expect(captures[23] == Capture(type: .strings, text: "with "))
        #expect(captures[24] == Capture(type: .characters, text: #"\("#))
        #expect(captures[25] == Capture(type: .characters, text: ")"))
        #expect(captures[26] == Capture(type: .strings, text: #"""#))
        #expect(captures[27] == Capture(type: .keywords, text: "return"))
        #expect(captures[28] == Capture(type: .keywords, text: "try"))
        #expect(captures[29] == Capture(type: .keywords, text: "self"))
        #expect(captures[30] == Capture(type: .commands, text: "replace"))
    }
    
    
    /// Tests highlighting of ownership, memory safety, and inline array syntax.
    @Test func highlightSwiftModernSyntax() async throws {
        
        let source = #"""
            struct Store<let count: Int> {
                var buffer: [count of Item]
                
                func load(value: borrowing Item, isolation: isolated (any Actor)? = #isolation) -> sending Item {
                    let duplicated = copy value
                    let transferred = consume duplicated
                    return unsafe fetch()
                }
            }
            let absent: Item? = nil
            let context = #isolation
            for unsafe element in elements { }
            """#
        
        let config = try self.registry.configuration(for: .swift)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .swift)
        let captures = try #require(await client.parseHighlights(in: source, range: source.nsRange))
            .highlights
            .map { Capture(type: $0.value, text: (source as NSString).substring(with: $0.range)) }
        
        for keyword in ["borrowing", "isolated", "sending", "copy", "consume", "of"] {
            #expect(captures.contains(Capture(type: .keywords, text: keyword)))
        }
        #expect(captures.count { $0 == Capture(type: .keywords, text: "unsafe") } == 2)
        #expect(captures.count { $0 == Capture(type: .variables, text: "count") } == 2)
        #expect(captures.contains(Capture(type: .values, text: "nil")))
        #expect(captures.contains(Capture(type: .commands, text: "fetch")))
        #expect(captures.count { $0 == Capture(type: .commands, text: "#") } == 2)
        #expect(captures.count { $0 == Capture(type: .commands, text: "isolation") } == 2)
    }
    
    
    /// Tests that contextual keywords remain function names and ordinary identifiers.
    @Test func highlightSwiftContextualIdentifiers() async throws {
        
        let source = #"""
            func unsafe() { }
            func copy() { }
            func consume() { }
            unsafe()
            copy()
            consume()
            let of = 1
            let value = of
            weak var owner: Owner?
            indirect enum Tree { indirect case node(Tree) }
            let required = weak
            actor Store { }
            let actor = Store()
            """#
        
        let config = try self.registry.configuration(for: .swift)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .swift)
        let captures = try #require(await client.parseHighlights(in: source, range: source.nsRange))
            .highlights
            .map { Capture(type: $0.value, text: (source as NSString).substring(with: $0.range)) }
        
        for identifier in ["unsafe", "copy", "consume"] {
            #expect(captures.count { $0 == Capture(type: .commands, text: identifier) } == 2)
            #expect(!captures.contains(Capture(type: .keywords, text: identifier)))
        }
        #expect(!captures.contains(Capture(type: .keywords, text: "of")))
        #expect(captures.count { $0 == Capture(type: .keywords, text: "weak") } == 1)
        #expect(captures.count { $0 == Capture(type: .keywords, text: "indirect") } == 2)
        #expect(!captures.contains(Capture(type: .keywords, text: "required")))
        #expect(captures.count { $0 == Capture(type: .keywords, text: "actor") } == 1)
    }
    
    
    @Test func highlightSwiftDeclarationAndPatternKeywords() async throws {
        
        let source = #"""
            infix operator •: AdditionPrecedence
            lazy var items = [1]
            let view = items.lazy
            if case let item as Int = items.first { }
            let isInt = view is Int
            switch items.count {
                case 0:
                    fallthrough
                default:
                    break
            }
            """#
        
        let config = try self.registry.configuration(for: .swift)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .swift)
        let captures = try #require(await client.parseHighlights(in: source, range: source.nsRange))
            .highlights
            .map { Capture(type: $0.value, text: (source as NSString).substring(with: $0.range)) }
        
        for keyword in ["infix", "operator", "case", "as", "is", "fallthrough"] {
            #expect(captures.contains(Capture(type: .keywords, text: keyword)))
        }
        #expect(captures.count { $0 == Capture(type: .keywords, text: "lazy") } == 1)
    }
    
    
    @Test func highlightPythonAllCapsConstantsAndConstructorCalls() async throws {
        
        let source = #"""
            from typing import IO
            from pathlib import Path
            
            MAX_SIZE = 10
            TOKEN_RE = Path("demo.txt")
            custom = UUID()
            namespaced = pkg.UUID()
            
            def load(stream: IO, path: Path) -> IO:
                return TOKEN_RE
            """#
        
        let config = try self.registry.configuration(for: .python)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .python)
        let captures = try #require(await client.parseHighlights(in: source, range: source.nsRange))
            .highlights
            .map { Capture(type: $0.value, text: (source as NSString).substring(with: $0.range)) }
        
        #expect(captures.contains { $0.type == .values && $0.text == "MAX_SIZE" })
        #expect(captures.contains { $0.type == .values && $0.text == "TOKEN_RE" })
        #expect(!captures.contains { $0.type == .types && $0.text == "MAX_SIZE" })
        #expect(!captures.contains { $0.type == .types && $0.text == "TOKEN_RE" })
        #expect(captures.count { $0.type == .types && $0.text == "UUID" } == 2)
        #expect(captures.count { $0.type == .types && $0.text == "IO" } == 2)
        #expect(captures.contains { $0.type == .types && $0.text == "Path" })
    }
    
    
    @Test func highlightLuaAllCapsNames() async throws {
        
        let source = #"""
            local MAX = 10
            local M = {}
            function M.FOO()
              return MAX
            end
            """#
        
        let config = try self.registry.configuration(for: .lua)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .lua)
        let captures = try #require(await client.parseHighlights(in: source, range: source.nsRange))
            .highlights
            .map { Capture(type: $0.value, text: (source as NSString).substring(with: $0.range)) }
        
        #expect(captures.count { $0 == Capture(type: .values, text: "MAX") } == 2)
        #expect(captures.count { $0 == Capture(type: .variables, text: "M") } == 2)
        #expect(captures.contains(Capture(type: .commands, text: "FOO")))
    }
    
    
    @Test func highlightJavaScriptShadowedRequireOnlyAtCallSite() async throws {
        
        let source = #"""
            const load = () => {}
            const require = load
            
            function demo() {
              return require
            }
            
            require("./demo.js")
            """#
        
        let config = try self.registry.configuration(for: .javaScript)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .javaScript)
        let captures = try #require(await client.parseHighlights(in: source, range: source.nsRange))
            .highlights
            .map { Capture(type: $0.value, text: (source as NSString).substring(with: $0.range)) }
        
        #expect(captures.count { $0.type == .commands && $0.text == "require" } == 1)
    }
    
    
    @Test func highlightTypeScriptShadowedRequireOnlyAtCallSite() async throws {
        
        let source = #"""
            const load = (path: string): string => path
            const require = load
            
            function demo(require: string): string {
              return require
            }
            
            require("./demo.ts")
            """#
        
        let config = try self.registry.configuration(for: .typeScript)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .typeScript)
        let captures = try #require(await client.parseHighlights(in: source, range: source.nsRange))
            .highlights
            .map { Capture(type: $0.value, text: (source as NSString).substring(with: $0.range)) }
        
        #expect(captures.count { $0.type == .commands && $0.text == "require" } == 1)
    }
    
    
    @Test func highlightTypeScriptOrdinaryVariables() async throws {
        
        let source = #"""
            type User = { name: string }
            
            function greet(user: User, LIMIT: number) {
              let message = user.name
              const items = [message]
              return items.slice(0, LIMIT)
            }
            """#
        
        let config = try self.registry.configuration(for: .typeScript)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .typeScript)
        let captures = try #require(await client.parseHighlights(in: source, range: source.nsRange))
            .highlights
            .map { Capture(type: $0.value, text: (source as NSString).substring(with: $0.range)) }
        
        #expect(captures.contains { $0.type == .variables && $0.text == "message" })
        #expect(captures.contains { $0.type == .variables && $0.text == "items" })
        #expect(captures.contains { $0.type == .variables && $0.text == "user" })
        #expect(captures.contains { $0.type == .types && $0.text == "User" })
        #expect(captures.count { $0 == Capture(type: .values, text: "LIMIT") } == 2)
    }
    
    
    @Test func highlightLaTeXArgumentBraces() async throws {
        
        let source = #"""
            \cite{key}
            \parencite{key}
            \cite{}
            \usepackage{amsmath,amssymb}
            \newcommand{\foo}[2]{bar}
            """#
        
        let config = try self.registry.configuration(for: .latex)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .latex)
        let captures = try #require(await client.parseHighlights(in: source, range: source.nsRange))
            .highlights
            .map { Capture(type: $0.value, text: (source as NSString).substring(with: $0.range)) }
        
        // -> Group delimiters must be captured alone so that both sides keep the same color:
        //    capturing a whole curly group overrides the opening brace but not the closing one.
        #expect(!captures.contains { $0.text.hasPrefix("{") && $0.text.count > 1 })
        #expect(captures.count { $0.type == .commands && $0.text == "{" } == 6)
        #expect(captures.count { $0.type == .commands && $0.text == "}" } == 6)
        #expect(captures.count { $0.type == .strings && $0.text == "key" } == 2)
        #expect(captures.contains { $0.type == .commands && $0.text == #"\cite"# })
        #expect(captures.contains { $0.type == .strings && $0.text == "amsmath" })
        #expect(captures.contains { $0.type == .strings && $0.text == "amssymb" })
        #expect(captures.contains { $0.type == .variables && $0.text == "2" })
    }
    
    
    @Test func highlightRubyBareMethodCalls() async throws {
        
        let source = #"""
            module Demo
              module_function
            
              def helper
              end
            
              helper
            end
            """#
        
        let config = try self.registry.configuration(for: .ruby)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .ruby)
        let captures = try #require(await client.parseHighlights(in: source, range: source.nsRange))
            .highlights
            .map { Capture(type: $0.value, text: (source as NSString).substring(with: $0.range)) }
        
        #expect(captures.contains { $0.type == .commands && $0.text == "module_function" })
        #expect(captures.count { $0.type == .commands && $0.text == "helper" } == 2)
    }
    
    
    @Test func highlightScalaStringInterpolator() async throws {
        
        let source = #"""
            val greeting = s"Hello, ${user.name}!"
            """#
        
        let config = try self.registry.configuration(for: .scala)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .scala)
        let captures = try #require(await client.parseHighlights(in: source, range: source.nsRange))
            .highlights
            .map { Capture(type: $0.value, text: (source as NSString).substring(with: $0.range)) }
        
        // -> Highlights are applied in array order, so the interpolator capture
        //    must come after the whole-string capture starting at the same position.
        let interpolatorIndex = try #require(captures.firstIndex(of: Capture(type: .commands, text: "s")))
        let stringIndex = try #require(captures.firstIndex { $0.type == .strings && $0.text.hasPrefix("s\"") })
        #expect(stringIndex < interpolatorIndex)
    }
    
    
    @Test func highlightCSharpAllCapsNamesInPositions() async throws {
        
        let source = #"""
            [DTO]
            class Box<T>
            {
                const int MAX = 1;
                List<T> Items() => null;
                int Count() => MAX;
            }
            """#
        
        let config = try self.registry.configuration(for: .cSharp)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .cSharp)
        let captures = try #require(await client.parseHighlights(in: source, range: source.nsRange))
            .highlights
            .map { Capture(type: $0.value, text: (source as NSString).substring(with: $0.range)) }
        
        #expect(captures.contains(Capture(type: .attributes, text: "DTO")))
        #expect(captures.contains(Capture(type: .attributes, text: "T")))
        #expect(captures.contains(Capture(type: .types, text: "T")))
        #expect(!captures.contains(Capture(type: .values, text: "T")))
        #expect(captures.count { $0 == Capture(type: .values, text: "MAX") } == 2)
    }
    
    
    @Test func highlightCSharpPatternTypes() async throws {
        
        let source = #"""
            class A
            {
                bool M(object x) => x is Foo;
                bool N(object x) => x is Bar y;
            }
            """#
        
        let config = try self.registry.configuration(for: .cSharp)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .cSharp)
        let captures = try #require(await client.parseHighlights(in: source, range: source.nsRange))
            .highlights
            .map { Capture(type: $0.value, text: (source as NSString).substring(with: $0.range)) }
        
        #expect(captures.contains(Capture(type: .types, text: "Foo")))
        #expect(captures.contains(Capture(type: .types, text: "Bar")))
    }
    
    
    @Test func highlightCSharpTypePositions() async throws {
        
        let source = #"""
            class A
            {
                Foo f = new Foo();
                Bar M(Baz b) => (Bar)b;
            }
            """#
        
        let config = try self.registry.configuration(for: .cSharp)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .cSharp)
        let captures = try #require(await client.parseHighlights(in: source, range: source.nsRange))
            .highlights
            .map { Capture(type: $0.value, text: (source as NSString).substring(with: $0.range)) }
        
        #expect(captures.count { $0 == Capture(type: .types, text: "Foo") } == 2)
        #expect(captures.count { $0 == Capture(type: .types, text: "Bar") } == 2)
        #expect(captures.contains(Capture(type: .types, text: "Baz")))
    }
    
    
    @Test func highlightCSharpContextualKeywordsOnlyAsKeywords() async throws {
        
        let source = #"""
            class A
            {
                int M(int from) => from * 2;
                IEnumerable<int> N(int[] a) => from x in a select x;
                R O(R with) => with with { };
            }
            """#
        
        let config = try self.registry.configuration(for: .cSharp)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .cSharp)
        let captures = try #require(await client.parseHighlights(in: source, range: source.nsRange))
            .highlights
            .map { Capture(type: $0.value, text: (source as NSString).substring(with: $0.range)) }
        
        #expect(captures.count { $0 == Capture(type: .keywords, text: "from") } == 1)
        #expect(captures.contains(Capture(type: .keywords, text: "select")))
        #expect(captures.count { $0 == Capture(type: .keywords, text: "with") } == 1)
    }
    
    
    @Test func highlightCSharpPreprocessorDirectivesAndDocumentationComments() async throws {
        
        let source = #"""
            /// <summary>Doc</summary>
            class A
            {
            #if DEBUG
                void M() { }
            #else
                void N() { }
            #endif
            }
            """#
        
        let config = try self.registry.configuration(for: .cSharp)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .cSharp)
        let captures = try #require(await client.parseHighlights(in: source, range: source.nsRange))
            .highlights
            .map { Capture(type: $0.value, text: (source as NSString).substring(with: $0.range)) }
        
        #expect(captures.contains { $0.type == .comments && $0.text.hasPrefix("/// <summary>") })
        #expect(captures.count { $0 == Capture(type: .keywords, text: "#") } == 2)
        #expect(captures.contains(Capture(type: .keywords, text: "if")))
        #expect(captures.contains(Capture(type: .keywords, text: "endif")))
        #expect(captures.contains { $0.type == .comments && $0.text.hasPrefix("#else") })
    }
    
    
    @Test func highlightBashANSICStrings() async throws {
        
        let source = #"""
            IFS=$'\n'
            echo $'a\tb'
            """#
        
        let config = try self.registry.configuration(for: .bash)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .bash)
        let captures = try #require(await client.parseHighlights(in: source, range: source.nsRange))
            .highlights
            .map { Capture(type: $0.value, text: (source as NSString).substring(with: $0.range)) }
        
        #expect(captures.contains(Capture(type: .strings, text: #"$'\n'"#)))
        #expect(captures.contains(Capture(type: .strings, text: #"$'a\tb'"#)))
    }
}


private struct Capture: Equatable {
    
    var type: SyntaxType
    var text: String
}
