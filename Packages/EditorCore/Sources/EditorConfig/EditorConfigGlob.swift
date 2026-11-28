//
//  EditorConfigGlob.swift
//  EditorConfig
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

struct EditorConfigGlob {
    
    private let elements: [Element]
    
    
    /// Compiles a glob pattern in an EditorConfig section name.
    ///
    /// - Parameters:
    ///   - pattern: The glob pattern to match a whole path.
    init(_ pattern: String) {
        
        // -> Read by Unicode scalars in NFC, so that a combining mark joins neither a slash nor a special character.
        self.elements = Self.parse(Array(pattern.precomposedStringWithCanonicalMapping.unicodeScalars)[...])
    }
    
    
    /// Returns whether the pattern matches the given path.
    ///
    /// - Parameters:
    ///   - path: The path to test.
    /// - Returns: `true` if the pattern matches the whole path.
    func matches(_ path: String) -> Bool {
        
        let scalars = Array(path.precomposedStringWithCanonicalMapping.unicodeScalars)
        
        return Self.ends(of: self.elements, in: scalars, from: [0]).contains(scalars.count)
    }
}


private extension EditorConfigGlob {
    
    enum Element {
        
        case scalar(Unicode.Scalar)
        case any
        case set(Bracket)
        case star
        case doubleStar
        case folders
        case alternatives([[Element]])
        case number(ClosedRange<Int>)
    }
    
    
    struct Bracket {
        
        var scalars: Set<Unicode.Scalar> = []
        var ranges: [ClosedRange<Unicode.Scalar>] = []
        var isNegated = false
    }
    
    
    /// Parses the given glob pattern.
    ///
    /// - Parameters:
    ///   - pattern: The glob pattern.
    /// - Returns: The elements of the pattern.
    static func parse(_ pattern: ArraySlice<Unicode.Scalar>) -> [Element] {
        
        var elements: [Element] = []
        var index = pattern.startIndex
        
        while index < pattern.endIndex {
            let scalar = pattern[index]
            
            switch scalar {
                case "\\":
                    // -> A backslash at the end matches literally.
                    let next = index + 1
                    elements.append(.scalar((next < pattern.endIndex) ? pattern[next] : scalar))
                    index = min(next + 1, pattern.endIndex)
                    continue
                
                case "*":
                    let next = index + 1
                    guard next < pattern.endIndex, pattern[next] == "*" else {
                        elements.append(.star)
                        break
                    }
                    // -> `**/` matches zero or more folders.
                    if next + 1 < pattern.endIndex, pattern[next + 1] == "/" {
                        elements.append(.folders)
                        index = next + 2
                    } else {
                        elements.append(.doubleStar)
                        index = next + 1
                    }
                    continue
                
                case "?":
                    elements.append(.any)
                
                case "[":
                    guard let end = Self.bracketEnd(in: pattern, at: index) else {
                        elements.append(.scalar(scalar))
                        break
                    }
                    elements.append(.set(Bracket(pattern[index + 1..<end])))
                    index = end + 1
                    continue
                
                case "{":
                    guard let end = Self.braceEnd(in: pattern, from: index + 1) else {
                        elements.append(.scalar(scalar))
                        break
                    }
                    let content = pattern[index + 1..<end]
                    let alternatives = Self.split(content)
                    
                    if let range = Self.numericRange(String(String.UnicodeScalarView(content))) {
                        elements.append(.number(range))
                    } else if alternatives.count > 1 {
                        elements.append(.alternatives(alternatives.map(Self.parse)))
                    } else {
                        // -> A brace with a single string matches literally.
                        elements += pattern[index...end].map(Element.scalar)
                    }
                    index = end + 1
                    continue
                
                default:
                    elements.append(.scalar(scalar))
            }
            index += 1
        }
        
        return elements
    }
    
    
    /// Returns the positions in the path where the given elements can end.
    ///
    /// - Parameters:
    ///   - elements: The elements to match.
    ///   - scalars: The path to match.
    ///   - starts: The positions where the elements start.
    /// - Returns: The positions after the elements.
    static func ends(of elements: [Element], in scalars: [Unicode.Scalar], from starts: Set<Int>) -> Set<Int> {
        
        // -> Track the reachable positions instead of backtracking to avoid the exponential time.
        elements.reduce(starts) { positions, element in
            switch element {
                case .star, .doubleStar:
                    // -> Skip the positions that an earlier position already covers.
                    positions.sorted().reduce(into: Set()) { ends, position in
                        if !ends.contains(position) {
                            ends.formUnion(element.ends(in: scalars, from: position))
                        }
                    }
                default:
                    Set(positions.flatMap { element.ends(in: scalars, from: $0) })
            }
        }
    }
    
    
    /// Finds the closing bracket of the bracket expression at the given index.
    ///
    /// - Parameters:
    ///   - pattern: The pattern to search in.
    ///   - index: The index of the opening bracket.
    /// - Returns: The index of the closing bracket, or `nil` if the opening bracket is a literal.
    static func bracketEnd(in pattern: ArraySlice<Unicode.Scalar>, at index: Int) -> Int? {
        
        // -> A closing bracket at the beginning of the set is a literal.
        let contentStart = index + 1
        let setStart = (contentStart < pattern.endIndex && "!^".unicodeScalars.contains(pattern[contentStart])) ? contentStart + 1 : contentStart
        var position = (setStart < pattern.endIndex && pattern[setStart] == "]") ? setStart + 1 : setStart
        
        while position < pattern.endIndex {
            switch pattern[position] {
                case "\\":
                    position += 1
                case "]":
                    // -> A bracket with a slash is a literal.
                    return pattern[contentStart..<position].contains("/") ? nil : position
                default:
                    break
            }
            position += 1
        }
        
        return nil
    }
    
    
    /// Finds the index of the brace closing the one before the given index, considering the nested braces and the bracket expressions.
    ///
    /// - Parameters:
    ///   - pattern: The pattern to search in.
    ///   - start: The index after the opening brace.
    /// - Returns: The index of the closing brace, or `nil` if not found.
    static func braceEnd(in pattern: ArraySlice<Unicode.Scalar>, from start: Int) -> Int? {
        
        var depth = 0
        var index = start
        while index < pattern.endIndex {
            switch pattern[index] {
                case "\\":
                    index += 1
                case "[":
                    // -> The characters in a bracket expression are literals.
                    index = Self.bracketEnd(in: pattern, at: index) ?? index
                case "{":
                    depth += 1
                case "}" where depth == 0:
                    return index
                case "}":
                    depth -= 1
                default:
                    break
            }
            index += 1
        }
        
        return nil
    }
    
    
    /// Splits the contents of a brace at the commas not in the nested braces or the bracket expressions.
    ///
    /// - Parameters:
    ///   - content: The characters between the braces.
    /// - Returns: The alternatives.
    static func split(_ content: ArraySlice<Unicode.Scalar>) -> [ArraySlice<Unicode.Scalar>] {
        
        var alternatives: [ArraySlice<Unicode.Scalar>] = []
        var depth = 0
        var start = content.startIndex
        var index = content.startIndex
        while index < content.endIndex {
            switch content[index] {
                case "\\":
                    index += 1
                case "[":
                    index = Self.bracketEnd(in: content, at: index) ?? index
                case "{":
                    depth += 1
                case "}":
                    depth -= 1
                case "," where depth == 0:
                    alternatives.append(content[start..<index])
                    start = index + 1
                default:
                    break
            }
            index += 1
        }
        alternatives.append(content[start..<content.endIndex])
        
        return alternatives
    }
    
    
    /// Parses the contents of a brace as a numeric range, such as `1..3`.
    ///
    /// - Parameters:
    ///   - content: The characters between the braces.
    /// - Returns: The range, or `nil` if the contents are not a numeric range.
    static func numericRange(_ content: String) -> ClosedRange<Int>? {
        
        guard
            let match = content.wholeMatch(of: /([+-]?[0-9]+)\.\.([+-]?[0-9]+)/),
            let lower = Int(match.1),
            let upper = Int(match.2)
        else { return nil }
        
        return min(lower, upper)...max(lower, upper)
    }
}


private extension EditorConfigGlob.Element {
    
    /// Returns the positions in the path where the element can end.
    ///
    /// - Parameters:
    ///   - scalars: The path to match.
    ///   - position: The position where the element starts.
    /// - Returns: The positions after the element.
    func ends(in scalars: [Unicode.Scalar], from position: Int) -> [Int] {
        
        let scalar = (position < scalars.endIndex) ? scalars[position] : nil
        
        switch self {
            case .scalar(let expected):
                return (scalar == expected) ? [position + 1] : []
            case .any:
                return (scalar != nil && scalar != "/") ? [position + 1] : []
            case .set(let bracket):
                return (scalar.map(bracket.contains) == true) ? [position + 1] : []
            case .star:
                return Array(position...(scalars[position...].firstIndex(of: "/") ?? scalars.endIndex))
            case .doubleStar:
                return Array(position...scalars.endIndex)
            case .folders:
                // -> No folders at the beginning or after a slash, or any string ending with a slash.
                let noFolders = (position == 0 || scalars[position - 1] == "/") ? [position] : []
                return noFolders + (position..<scalars.endIndex).filter { scalars[$0] == "/" }.map { $0 + 1 }
            case .alternatives(let alternatives):
                return alternatives.flatMap { EditorConfigGlob.ends(of: $0, in: scalars, from: [position]) }
            case .number(let range):
                let digitStart = (scalar == "+" || scalar == "-") ? position + 1 : position
                // -> A leading zero can only match zero itself.
                if scalars[digitStart...].first == "0" {
                    return range.contains(0) ? [digitStart + 1] : []
                }
                // try every length of the digits, as the following elements may take the rest
                let digitEnd = scalars[digitStart...].firstIndex { !("0"..."9").contains($0) } ?? scalars.endIndex
                return (digitStart..<digitEnd).map { $0 + 1 }.filter {
                    Int(String(String.UnicodeScalarView(scalars[position..<$0]))).map(range.contains) == true
                }
        }
    }
}


private extension EditorConfigGlob.Bracket {
    
    /// Reads the contents of a bracket expression.
    ///
    /// - Parameters:
    ///   - content: The characters between the brackets.
    init(_ content: ArraySlice<Unicode.Scalar>) {
        
        var content = content
        self.isNegated = (content.first == "!" || content.first == "^")
        if self.isNegated {
            content.removeFirst()
        }
        
        var lower: Unicode.Scalar?
        var isRange = false
        var index = content.startIndex
        while index < content.endIndex {
            let scalar = content[index]
            let previous = (index > content.startIndex) ? content[index - 1] : nil
            let next = index + 1
            
            // -> A hyphen between two characters specifies a range.
            if scalar == "-", previous != nil, previous != "-", next < content.endIndex, content[next] != "-" {
                isRange = true
                index = next
                continue
            }
            
            let member = (scalar == "\\" && next < content.endIndex) ? content[next] : scalar
            index = (scalar == "\\" && next < content.endIndex) ? next + 1 : next
            
            if isRange, let bound = lower {
                self.scalars.remove(bound)
                if bound <= member {
                    self.ranges.append(bound...member)
                }
                // -> The end of a range does not start another range.
                isRange = false
                lower = nil
                continue
            } else if isRange {
                self.scalars.insert("-")
                isRange = false
            }
            self.scalars.insert(member)
            lower = member
        }
    }
    
    
    /// Returns whether the bracket expression matches the given character.
    ///
    /// - Parameters:
    ///   - scalar: The character to test.
    /// - Returns: `true` if the scalar is in the set, or not in the set for a negated expression.
    func contains(_ scalar: Unicode.Scalar) -> Bool {
        
        (self.scalars.contains(scalar) || self.ranges.contains { $0.contains(scalar) }) != self.isNegated
    }
}
