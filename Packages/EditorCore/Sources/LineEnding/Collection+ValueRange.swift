//
//  Collection+ValueRange.swift
//  LineEnding
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2024-07-13.
//
//  ---------------------------------------------------------------------------
//
//  © 2022-2026 1024jp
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
public import ValueRange
import StringUtils

public extension [ValueRange<LineEnding>] {
    
    /// Replace the elements in the specified range with the given items.
    ///
    /// This API assumes the elements are sorted by range location.
    ///
    /// - Parameters:
    ///   - items: The items to replace with.
    ///   - editedRange: The edited range.
    ///   - delta: The change in length.
    mutating func replace(items: [Element], in editedRange: NSRange, changeInLength delta: Int) {
        
        let lowerEditedIndex = self.partitioningIndex { $0.lowerBound >= editedRange.lowerBound }
        let upperEditedIndex = self.partitioningIndex(in: lowerEditedIndex..<self.endIndex) { $0.lowerBound >= editedRange.upperBound - delta }
        
        for index in upperEditedIndex..<self.endIndex {
            self[index].shift(by: delta)
        }
        self.replaceSubrange(lowerEditedIndex..<upperEditedIndex, with: items)
    }
    
    
    /// Returns whether the collection contains an element whose range starts at `location`.
    ///
    /// This API assumes the elements are sorted by range location.
    ///
    /// - Parameter location: The start location to look up.
    /// - Returns: `true` if an element starts at `location`; otherwise `false`.
    func contains(rangeStartingAt location: Int) -> Bool {
        
        let index = self.partitioningIndex { $0.lowerBound >= location }
        
        guard index < self.endIndex else { return false }
        
        return self[index].lowerBound == location
    }
    
    
    /// Returns the line ending mostly occurred in the collection.
    ///
    /// This API assumes the elements are sorted by range location.
    ///
    /// - Returns: The most frequent line ending, the first one if several occur equally, or `nil` if the collection is empty.
    func majorValue() -> LineEnding? {
        
        let counts = self.reduce(into: [LineEnding: Int]()) { $0[$1.value, default: 0] += 1 }
        let maxCount = counts.values.max()
        
        return self.first { counts[$0.value] == maxCount }?.value
    }
}
