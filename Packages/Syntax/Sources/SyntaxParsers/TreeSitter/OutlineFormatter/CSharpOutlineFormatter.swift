//
//  CSharpOutlineFormatter.swift
//  Syntax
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
import SyntaxFormat
import StringUtils
import SwiftTreeSitter

enum CSharpOutlineFormatter: TreeSitterOutlineFormatting {
    
    static func title(for match: QueryMatch, capture: OutlineCapture, source: NSString) -> (title: String, range: NSRange)? {
        
        switch capture.kind {
            case .container where match.outlineNode?.parent?.nodeType == "extension_declaration":
                let range = Self.extensionHeaderRange(for: match, keywordRange: capture.range)
                let title = Self.normalizedSignature(Self.signatureText(in: range, for: match, source: source))
                return (title, range)
            case .value:
                let range = capture.range.union(with: [Self.explicitInterfaceRange(for: match)])
                let title = Self.normalizedSignature(Self.signatureText(in: range, for: match, source: source))
                return (title, range)
            case .function:
                let range = Self.signatureRange(for: match, source: source, nameRange: capture.range)
                let title = Self.normalizedSignature(Self.signatureText(in: range, for: match, source: source))
                return (title, range)
            case .mark:
                let title = source.substring(with: capture.range).trimmingCharacters(in: .whitespacesAndNewlines)
                return (title, capture.range)
            default:
                return Self.defaultTitle(capture: capture, source: source)
        }
    }
}


private extension CSharpOutlineFormatter {
    
    /// Returns the signature range spanning the C# method name through its parameter list.
    ///
    /// - Parameters:
    ///   - match: The resolved query match.
    ///   - source: The source text as `NSString`.
    ///   - nameRange: The captured function name range.
    /// - Returns: The signature range.
    static func signatureRange(for match: QueryMatch, source: NSString, nameRange: NSRange) -> NSRange {
        
        let adjustedNameRange = Self.adjustedNameRange(for: match, source: source, nameRange: nameRange)
        
        return adjustedNameRange.union(with: [
            Self.explicitInterfaceRange(for: match),
            Self.typeParametersRange(for: match),
            Self.parametersRange(for: match),
        ])
    }
    
    
    /// Returns the range of a C# extension declaration header from the `extension` keyword through its receiver parameter.
    ///
    /// - Parameters:
    ///   - match: The resolved query match.
    ///   - keywordRange: The captured `extension` keyword range.
    /// - Returns: The header range.
    static func extensionHeaderRange(for match: QueryMatch, keywordRange: NSRange) -> NSRange {
        
        guard let declaration = match.outlineNode?.parent else { return keywordRange }
        
        let closingParenthesisRange = (0..<declaration.childCount)
            .compactMap(declaration.child(at:))
            .first { $0.nodeType == ")" }?
            .range
        
        return keywordRange.union(with: [closingParenthesisRange])
    }
    
    
    /// Returns the name range adjusted for C# destructor syntax.
    ///
    /// - Parameters:
    ///   - match: The resolved query match.
    ///   - source: The source text as `NSString`.
    ///   - nameRange: The captured function name range.
    /// - Returns: The adjusted name range.
    private static func adjustedNameRange(for match: QueryMatch, source: NSString, nameRange: NSRange) -> NSRange {
        
        guard
            match.outlineNode?.parent?.nodeType == "destructor_declaration",
            nameRange.location > 0,
            source.substring(with: NSRange(location: nameRange.location - 1, length: 1)) == "~"
        else {
            return nameRange
        }
        
        return NSRange(location: nameRange.location - 1, length: nameRange.length + 1)
    }
    
    
    /// Returns the explicit interface specifier range for a C# member declaration.
    ///
    /// - Parameter match: The resolved query match.
    /// - Returns: The explicit interface specifier range, or `nil` if none exists.
    private static func explicitInterfaceRange(for match: QueryMatch) -> NSRange? {
        
        guard let declaration = match.outlineNode?.parent else { return nil }
        
        return (0..<declaration.namedChildCount)
            .compactMap(declaration.namedChild(at:))
            .first { $0.nodeType == "explicit_interface_specifier" }?
            .range
    }
    
    
    /// Returns the type parameter list range for a C# function-like declaration.
    ///
    /// - Parameter match: The resolved query match.
    /// - Returns: The type parameter list range, or `nil` if none exists.
    private static func typeParametersRange(for match: QueryMatch) -> NSRange? {
        
        match.outlineNode?.parent?.child(byFieldName: "type_parameters")?.range
    }
    
    
    /// Returns the C# signature text in the range without comments and preprocessor directives.
    ///
    /// - Parameters:
    ///   - range: The signature range.
    ///   - match: The resolved query match.
    ///   - source: The source text as `NSString`.
    /// - Returns: The signature text.
    private static func signatureText(in range: NSRange, for match: QueryMatch, source: NSString) -> String {
        
        match.outlineNode?.parent
            .map { Self.text(of: $0, in: range, source: source, isExtra: Self.isExtra) }
            ?? source.substring(with: range)
    }
    
    
    /// Returns whether the node is an extra or a part of a preprocessor directive line.
    ///
    /// - Parameters:
    ///   - node: The node to check.
    /// - Returns: `true` if the node is to be omitted from the signature text.
    private static func isExtra(_ node: Node) -> Bool {
        
        // -> Directive lines are not extras in the grammar, unlike comments and the skipped branches (`preproc_else`).
        node.isExtra || node.nodeType == "#" || node.nodeType?.hasPrefix("preproc_") == true
    }
    
    
    /// Returns a whitespace-normalized C# signature text.
    ///
    /// - Parameter signature: The raw signature text.
    /// - Returns: The signature with normalized spacing.
    private static func normalizedSignature(_ signature: String) -> String {
        
        signature
            .normalizingClauseSpacing(openings: ["(", "<", "."], closings: [")", "(", "<", ">"])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
