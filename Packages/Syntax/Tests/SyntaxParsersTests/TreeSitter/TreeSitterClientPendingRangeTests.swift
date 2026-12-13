//
//  TreeSitterClientPendingRangeTests.swift
//  SyntaxParsersTests
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-03-28.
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

struct TreeSitterClientPendingRangeTests {
    
    private let registry: LanguageRegistry = .shared
    
    
    @Test func outlineOnlyParserConsumesPendingRanges() async throws {
        
        let initialSource = "# Top\n"
        let editedSource = "# Top\n## Section\n"
        let config = try self.registry.configuration(for: .markdown)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .markdown)
        
        await client.update(content: initialSource)
        #expect(try self.hasPendingAffectedRanges(client))
        
        _ = try await client.parseOutline(in: initialSource)
        #expect(try !self.hasPendingAffectedRanges(client))
        
        await client.update(content: editedSource)
        #expect(try self.hasPendingAffectedRanges(client))
        
        _ = try await client.parseOutline(in: editedSource)
        #expect(try !self.hasPendingAffectedRanges(client))
    }
    
    
    @Test func highlightCapableParserPreservesPendingRangesUntilHighlightParse() async throws {
        
        let initialSource = "struct Foo {}\n"
        let editedSource = "struct Bar {}\n"
        let config = try self.registry.configuration(for: .swift)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .swift)
        
        await client.update(content: initialSource)
        _ = try #require(await client.parseHighlights(in: initialSource, range: initialSource.nsRange))
        #expect(try !self.hasPendingAffectedRanges(client))
        
        await client.update(content: editedSource)
        #expect(try self.hasPendingAffectedRanges(client))
        
        _ = try await client.parseOutline(in: editedSource)
        #expect(try self.hasPendingAffectedRanges(client))
        
        _ = try #require(await client.parseHighlights(in: editedSource, range: editedSource.nsRange))
        #expect(try !self.hasPendingAffectedRanges(client))
    }
    
    
    @Test func outlineParseKeepsParsedChangesForHighlightParse() async throws {
        
        let initialSource = "\"\"\"\nx = 1\n\"\"\"\n"
        let editedSource = "\nx = 1\n\"\"\"\n"
        let config = try self.registry.configuration(for: .python)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .python)
        
        await client.update(content: initialSource)
        _ = try #require(await client.parseHighlights(in: initialSource, range: initialSource.nsRange))
        
        // the code is no longer in a string
        try await client.noteEdit(editedRange: NSRange(location: 0, length: 0), delta: -3, insertedText: "")
        _ = try await client.parseOutline(in: editedSource)
        
        let result = try #require(await client.parseHighlights(in: editedSource, range: NSRange(location: 0, length: 1)))
        let codeRange = NSRange(location: 1, length: 5)
        #expect(result.updateRange.intersection(codeRange) == codeRange)
    }
    
    
    /// Checks that an edit in an embedded language updates highlighting beyond the inserted characters.
    ///
    /// - Throws: An error if parser setup, editing, or highlighting fails.
    @Test func highlightIncludesSublayerChanges() async throws {
        
        let source = "<script>\nconst value = 1;\n</script>"
        let editedSource = "<script>\n//const value = 1;\n</script>"
        let config = try self.registry.configuration(for: .html)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .html)
        _ = try await client.parseHighlights(in: source, range: source.nsRange)
        
        let editedRange = (editedSource as NSString).range(of: "//")
        try await client.noteEdit(editedRange: editedRange, delta: 2, insertedText: "//")
        
        let result = try #require(await client.parseHighlights(in: editedSource, range: editedRange))
        let commentRange = (editedSource as NSString).range(of: "//const value = 1;")
        #expect(result.highlights.contains { $0.value == .comments && $0.range == commentRange })
    }
    
    
    /// Checks that a cached syntax tree does not trigger another injection query after invalidation.
    ///
    /// - Throws: An error if the HTML parser cannot be created or parsing fails.
    @Test func invalidatedParserSkipsSublayers() async throws {
        
        let source = "<script>const value = 1;</script>\n"
        let config = try self.registry.configuration(for: .html)
        
        try await confirmation("Request JavaScript only before invalidation") { request in
            let client = try TreeSitterClient(languageConfig: config, languageProvider: { _ in
                request()
                return nil
            }, syntax: .html)
            
            _ = try await client.parseOutline(in: source)
            client.invalidate()
            _ = try await client.parseHighlights(in: source, range: source.nsRange)
        }
    }
    
    
    // MARK: Private Methods
    
    private func hasPendingAffectedRanges(_ client: TreeSitterClient) throws -> Bool {
        
        let pendingRanges = try #require(Mirror(reflecting: client).descendant("pendingAffectedRanges") as? EditedRangeSet)
        
        return !pendingRanges.isEmpty
    }
}
