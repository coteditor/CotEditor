//
//  TreeSitterCSharpOutlineTests.swift
//  SyntaxParsersTests
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-03-23.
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
import SyntaxFormat
@testable import SyntaxParsers

struct TreeSitterCSharpOutlineTests {
    
    private let registry: LanguageRegistry = .shared
    
    
    @Test func outlineIncludesMethodSignatures() async throws {
        
        let source = #"""
            namespace Demo.Core;
            
            interface IRepository {
                T? Find<T>(string id, CancellationToken cancellationToken = default);
            }
            
            sealed class Service : IDisposable {
                public Service(string name) {
                }
                
                ~Service() {
                }
                
                public void Run<T>(ref int count, string name = "demo") {
                    static int Add<TValue>(TValue left, int right) => right;
                    _ = Add(count, 1);
                }
                
                void IDisposable.Dispose() {
                }
            }
        """#
        let nsSource = source as NSString
        
        let outline = try await self.parseOutline(in: source)
        
        #expect(outline.map(\.title) == [
            "Demo.Core",
            "IRepository",
            "Find<T>(string id, CancellationToken cancellationToken = default)",
            "Service",
            "Service(string name)",
            "~Service()",
            "Run<T>(ref int count, string name = \"demo\")",
            "Add<TValue>(TValue left, int right)",
            "IDisposable.Dispose()",
        ])
        #expect(outline.map(\.kind) == [
            .container,
            .container,
            .function,
            .container,
            .function,
            .function,
            .function,
            .function,
            .function,
        ])
        #expect(outline.map(\.indent.level) == [0, 0, 1, 0, 1, 1, 1, 2, 1])
        #expect(nsSource.substring(with: outline[2].range) == "Find<T>(string id, CancellationToken cancellationToken = default)")
        #expect(nsSource.substring(with: outline[4].range) == "Service(string name)")
        #expect(nsSource.substring(with: outline[5].range) == "~Service()")
        #expect(nsSource.substring(with: outline[6].range) == "Run<T>(ref int count, string name = \"demo\")")
        #expect(nsSource.substring(with: outline[7].range) == "Add<TValue>(TValue left, int right)")
        #expect(nsSource.substring(with: outline[8].range) == "IDisposable.Dispose()")
    }


    @Test func outlineIncludesProperties() async throws {
        
        let source = #"""
            interface IRepository {
                string Name { get; }
            }
            
            sealed class Service : IRepository {
                public string Value { get; set; }
                string IRepository.Name { get; } = "";
            }
        """#
        let nsSource = source as NSString
        
        let outline = try await self.parseOutline(in: source)
        
        #expect(outline.map(\.title) == [
            "IRepository",
            "Name",
            "Service",
            "Value",
            "IRepository.Name",
        ])
        #expect(outline.map(\.kind) == [
            .container,
            .value,
            .container,
            .value,
            .value,
        ])
        #expect(outline.map(\.indent.level) == [0, 1, 0, 1, 1])
        #expect(nsSource.substring(with: outline[1].range) == "Name")
        #expect(nsSource.substring(with: outline[3].range) == "Value")
        #expect(nsSource.substring(with: outline[4].range) == "IRepository.Name")
    }
    
    
    @Test func outlineIncludesRegionsAndOperators() async throws {
        
        let source = #"""
            class A
            {
                #region Helpers
                public static A operator +(A a, A b) => a;
                public static implicit operator int(A a) => 0;
                public int this[int i] => i;
                #endregion
            }
        """#
        
        let outline = try await self.parseOutline(in: source)
        
        #expect(outline.map(\.title) == ["A", "Helpers", "operator +(A a, A b)", "implicit operator int(A a)", "this[int i]"])
        #expect(outline.map(\.kind) == [.container, .mark, .function, .function, .function])
    }
    
    
    @Test func outlineSignaturesOmitPreprocessorDirectives() async throws {
        
        let source = #"""
            class A
            {
                void M(int a,
            #pragma warning disable CS1
            #if DEBUG
                    int b = 1
            #else
                    int b = 2
            #endif
                )
                {
                }
            }
        """#
        
        let outline = try await self.parseOutline(in: source)
        
        #expect(outline.map(\.title) == ["A", "M(int a, int b = 1)"])
    }
    
    
    // MARK: Private Methods
    
    private func parseOutline(in source: String) async throws -> [OutlineItem] {
        
        let config = try self.registry.configuration(for: .cSharp)
        let client = try TreeSitterClient(languageConfig: config, languageProvider: self.registry.languageProvider, syntax: .cSharp)
        
        return try await client.parseOutline(in: source)
    }
}
