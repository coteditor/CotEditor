//
//  NSRegularExpression+Additions.swift
//  StringUtils
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2018-12-06.
//
//  ---------------------------------------------------------------------------
//
//  © 2018-2026 1024jp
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

public extension NSRegularExpression {
    
    /// Returns an array of all the matches of the regular expression in the string.
    ///
    /// - Parameters:
    ///   - string: The string to search.
    ///   - options: The matching options to use.
    ///   - range: The range of the string to search.
    /// - Throws: `CancellationError`.
    /// - Returns: An array of all the matches.
    final func cancellableMatches(in string: String, options: MatchingOptions = [], range: NSRange) throws(CancellationError) -> [NSTextCheckingResult] {
        
        var matches: [NSTextCheckingResult] = []
        try self.enumerateCancellableMatches(in: string, options: options, range: range) { matches.append($0) }
        
        return matches
    }
    
    
    /// Returns an array of all the ranges matched by the regular expression in the string.
    ///
    /// - Parameters:
    ///   - string: The string to search.
    ///   - options: The matching options to use.
    ///   - range: The range of the string to search.
    /// - Throws: `CancellationError`.
    /// - Returns: An array of all the matched ranges.
    final func cancellableMatchRanges(in string: String, options: MatchingOptions = [], range: NSRange) throws(CancellationError) -> [NSRange] {
        
        var ranges: [NSRange] = []
        try self.enumerateCancellableMatches(in: string, options: options, range: range) { ranges.append($0.range) }
        
        return ranges
    }
    
    
    // MARK: Private Methods
    
    /// Enumerates the matches of the regular expression in the string until the current task is cancelled.
    ///
    /// - Parameters:
    ///   - string: The string to search.
    ///   - options: The matching options to use.
    ///   - range: The range of the string to search.
    ///   - block: The block to receive each match.
    ///   - match: The match found.
    /// - Throws: `CancellationError`.
    private final func enumerateCancellableMatches(in string: String, options: MatchingOptions, range: NSRange, using block: (_ match: NSTextCheckingResult) -> Void) throws(CancellationError) {
        
        var progressCount = 0
        unsafe self.enumerateMatches(in: string, options: options.union(.reportProgress), range: range) { match, _, stopPointer in
            if match == nil {
                // -> Progress callbacks arrive at every scan position, so check cancellation only occasionally to keep the overhead low.
                progressCount &+= 1
                guard progressCount.isMultiple(of: 16) else { return }
            }
            
            guard !Task.isCancelled else {
                unsafe stopPointer.pointee = true
                return
            }
            
            if let match {
                block(match)
            }
        }
        
        guard !Task.isCancelled else { throw CancellationError() }
    }
}
