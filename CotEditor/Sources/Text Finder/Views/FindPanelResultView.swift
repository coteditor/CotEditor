//
//  FindPanelResultView.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2015-01-04.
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

import SwiftUI
import AppKit
import Defaults
import StringUtils
import ValueRange

struct FindPanelResultView: View {
    
    typealias Match = FindAllMatch
    
    @MainActor @Observable final class Model {
        
        var matches: [Match] = []
        var findString: String = ""
        var sourceString: String?
        weak var target: NSTextView?
    }
    
    
    var model: Model
    
    @State private var documentName: String?
    @State private var selection: Set<Match.ID> = []
    @State private var sortOrder = [KeyPathComparator(\Match.range.location)]
    
    @AppStorage(.findResultViewFontSize) private var fontSize: Double
    
    
    // MARK: View
    
    var body: some View {
        
        VStack(alignment: .leading) {
            HStack {
                Button(.init("Close", table: "TextFind", comment: "verb; button"), systemImage: "chevron.up") {
                    NSApp.sendAction(#selector(FindPanelContentViewController.closeResultView), to: nil, from: nil)
                }
                .fontWeight(.medium)
                .imageScale(.small)
                .labelStyle(.iconOnly)
                .help(.init("Close the find results.", table: "TextFind", comment: "tooltip"))
                
                Text("Found \(self.model.matches.count) matches in “\(self.documentName ?? String(localized: .unknown)).”",
                     tableName: "TextFind", comment: "message in the Find All result view (“%2$@” is filename)")
                .fontWeight(.bold)
            }
            .scenePadding(.horizontal)
            
            Text("Find text: \(self.model.findString)", tableName: "TextFind")
                .scenePadding(.horizontal)
            
            Table(self.model.matches, selection: $selection, sortOrder: $sortOrder) {
                TableColumn(.init("Line", table: "TextFind", comment: "table column header"), value: \.range.location) {
                    Text($0.lineNumber, format: .number)
                        .monospacedDigit()
                        .padding(.vertical, -2)
                }
                .width(ideal: 30, max: 64)
                .alignment(.trailing)
                
                TableColumn(.init("Matched Text", table: "TextFind", comment: "table column header")) {
                    MatchedText(match: $0)
                        .padding(.vertical, -2)
                }
            }
            .environment(\.defaultMinListRowHeight, 20)
            .tableStyle(.bordered)
            .border(Color(nsColor: .gridColor))
            .padding(-1)
            .font(.system(size: self.fontSize))
            .copyable(self.model.matches
                .filter(with: self.selection)
                .map { $0.lineContents(in: self.model.sourceString) })
            .onChange(of: self.selection) { _, newValue in
                // remove selection of previous data
                if newValue.count > 1 {
                    let ids = Set(self.model.matches.map(\.id))
                    for id in newValue where !ids.contains(id) {
                        self.selection.remove(id)
                    }
                }
                guard newValue.count == 1 else { return }
                
                self.selectMatch(newValue.first)
            }
            .onChange(of: self.sortOrder) { _, newValue in
                self.model.matches.sort(using: newValue)
            }
            .onChange(of: self.model.target, initial: true) { _, newValue in
                self.documentName = newValue?.documentName
            }
            .contextMenu {
                Menu(.init("Text Size", table: "MainMenu", comment: "noun; menu item header")) {
                    Button(.init("Bigger", table: "MainMenu", comment: "menu item; for font size change"), systemImage: "textformat.size.larger", action: self.biggerFont)
                    Button(.init("Smaller", table: "MainMenu", comment: "menu item; for font size change"), systemImage: "textformat.size.smaller", action: self.smallerFont)
                    Button(.init("Reset to Default", table: "MainMenu", comment: "verb; menu item"), systemImage: "textformat.size", action: self.resetFont)
                }
            }
            .onCommand(#selector((any TextSizeChanging).biggerFont), perform: self.biggerFont)
            .onCommand(#selector((any TextSizeChanging).smallerFont), perform: self.smallerFont)
            .onCommand(#selector((any TextSizeChanging).resetFont), perform: self.resetFont)
        }
        .controlSize(.small)
        .padding(.top, 8)
        .frame(minHeight: 0)
        .accessibilityLabel(.init("Find Result", table: "TextFind", comment: "accessibility label for the view displaying find result"))
    }
    
    
    // MARK: Private Methods
    
    /// Selects the match in the target text view.
    ///
    /// - Parameter id: The identifier of the match to select.
    private func selectMatch(_ id: Match.ID?) {
        
        // abandon if text becomes shorter than range to select
        guard
            let range = self.model.matches[id: id]?.range,
            let textView = self.model.target,
            textView.string.length >= range.upperBound
        else { return }
        
        textView.select(range: range)
        textView.showFindIndicator(for: range)
    }
    
    
    /// Makes the table's font size bigger.
    private func biggerFont() {
        
        self.fontSize += 1
    }
    
    
    /// Makes the table's font size smaller.
    private func smallerFont() {
        
        self.fontSize = max(self.fontSize - 1, NSFont.smallSystemFontSize)
    }
    
    
    /// Resets the table's font size to the default.
    private func resetFont() {
        
        UserDefaults.standard.restore(key: .findResultViewFontSize)
    }
}


private struct MatchedText: View {
    
    var match: FindAllMatch
    var offset = 16
    
    
    var body: some View {
        
        Text(self.match.attributedLineString(offset: self.offset))
            .truncationMode(.tail)
    }
}


private extension NSTextView {
    
    var documentName: String? {
        
        (self.window?.windowController as? DocumentWindowController)?.fileDocument?.displayName
    }
}


private extension FindAllMatch {
    
    /// Returns the attributed string truncated from the head.
    ///
    /// - Parameter offset: The maximum number of composed characters to keep before the match.
    /// - Returns: An attributed string.
    func attributedLineString(offset: Int) -> AttributedString {
        
        var string = AttributedString(self.lineString)
        
        for highlight in self.highlights {
            guard let range = Range(highlight.range, in: string) else { continue }
            
            string[range].backgroundColor = Color(nsColor: highlight.value)
        }
        
        if let range = Range(NSRange(location: self.inlineLocation, length: 0), in: string) {
            string.truncateHead(until: range.lowerBound, offset: offset)
        }
        
        return string
    }
}


// MARK: - Preview

#Preview {
    let model = FindPanelResultView.Model()
    model.matches = [
        .init(range: NSRange(12..<16), lineNumber: 1, inlineLocation: 12, lineContentsRange: NSRange(0..<17),
              lineString: "Clarus says moof!"),
        .init(range: NSRange(64..<73), lineNumber: 3, inlineLocation: 64, lineContentsRange: NSRange(0..<123),
              lineString: "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magna aliqua."),
    ]
    model.findString = "Clarus"
    
    return FindPanelResultView(model: model)
}
