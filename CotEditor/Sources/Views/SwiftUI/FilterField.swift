//
//  FilterField.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2022-02-03.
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

import SwiftUI
import AppKit

struct FilterField: NSViewRepresentable {
    
    typealias NSViewType = NSSearchField
    
    @Binding private var text: String
    
    private var autosaveName: String?
    
    
    init(text: Binding<String>) {
        
        self._text = text
    }
    
    
    func makeNSView(context: Context) -> NSSearchField {
        
        let searchField = FilterSearchField()
        searchField.target = context.coordinator
        searchField.action = #selector(Coordinator.didChangeSearchString)
        searchField.recentsAutosaveName = self.autosaveName
        
        return searchField
    }
    
    
    func updateNSView(_ nsView: NSSearchField, context: Context) {
        
        context.coordinator.text = $text
        
        if nsView.stringValue != self.text {
            nsView.stringValue = self.text
        }
    }
    
    
    func makeCoordinator() -> Coordinator {
        
        Coordinator(text: $text)
    }
    
    
    /// The name under which the search field automatically archives the list of recent search strings.
    ///
    /// - Parameter autosaveName: The unique name for saving recent search strings.
    func autosaveName(_ autosaveName: String?) -> Self {
        
        var view = self
        view.autosaveName = autosaveName
        return view
    }
    
    
    final class Coordinator: NSObject {
        
        var text: Binding<String>
        
        
        init(text: Binding<String>) {
            
            self.text = text
        }
        
        
        @MainActor @objc func didChangeSearchString(_ sender: NSSearchField) {
            
            self.text.wrappedValue = sender.stringValue
        }
    }
}


class FilterSearchField: NSSearchField {
    
    // MARK: Public Properties
    
    @Invalidating(.display) var trailingAccessoryWidth: CGFloat = 0
    
    
    // MARK: Lifecycle
    
    required init() {
        
        super.init(frame: .zero)
        
        self.sendsSearchStringImmediately = true
        
        if let searchButtonCell {
            searchButtonCell.image = NSImage(systemSymbolName: "line.3.horizontal.decrease.circle", accessibilityDescription: nil)
            searchButtonCell.alternateImage = NSImage(systemSymbolName: "line.3.horizontal.decrease.circle.fill", accessibilityDescription: nil)?
                .tinted(with: .controlAccentColor)
            searchButtonCell.setAccessibilityLabel(String(localized: "FilterField.recentMenu.label", defaultValue: "Recent Filters"))
        }
        
        self.placeholderString = String(localized: "FilterField.placeholder", defaultValue: "Filter")
    }
    
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        
        fatalError("init(coder:) has not been implemented")
    }
    
    
    // MARK: Text Field Methods
    
    override class var cellClass: AnyClass? {
        
        get { FilterSearchFieldCell.self }
        set { super.cellClass = newValue }
    }
    
    
    override var recentsAutosaveName: NSSearchField.RecentsAutosaveName? {
        
        didSet {
            self.invalidateSearchMenu()
        }
    }
    
    
    override var stringValue: String {
        
        didSet {
            self.invalidateHighlight()
        }
    }
    
    
    override func textDidChange(_ notification: Notification) {
        
        super.textDidChange(notification)
        
        self.invalidateHighlight()
    }
    
    
    // MARK: Private Methods
    
    /// Updates the visual highlight state of the search button.
    private func invalidateHighlight() {
        
        self.searchButtonCell?.isHighlighted = !self.stringValue.isEmpty
    }
    
    
    /// Sets up the search menu.
    private func invalidateSearchMenu() {
        
        let searchMenu = NSMenu(title: String(localized: "FilterField.recentMenu.label", defaultValue: "Recent Filters",
                                              comment: "noun; menu item header; refer to Apple’s translation of “Recent Searches”"))
        searchMenu.addItem(withTitle: String(localized: "FilterField.recentMenu.label", defaultValue: "Recent Filters"), action: nil, keyEquivalent: "")
            .tag = NSSearchField.recentsTitleMenuItemTag
        searchMenu.addItem(withTitle: "", action: nil, keyEquivalent: "")
            .tag = NSSearchField.recentsMenuItemTag
        searchMenu.addItem(.separator())
        searchMenu.addItem(withTitle: String(localized: "FilterField.recentMenu.clear.label", defaultValue: "Clear Recent Filters",
                                             comment: "verb; menu item; refer to Apple’s translation of “Clear Recent Searches”"),
                           action: nil, keyEquivalent: "")
            .tag = NSSearchField.clearRecentsMenuItemTag
        searchMenu.addItem(withTitle: String(localized: "FilterField.recentMenu.noItem.label", defaultValue: "No Recent Filters",
                                             comment: "noun; menu item; refer to Apple’s translation of “No Recent Searches”"),
                           action: nil, keyEquivalent: "")
            .tag = NSSearchField.noRecentsMenuItemTag
        
        self.searchMenuTemplate = searchMenu
    }
}


private final class FilterSearchFieldCell: NSSearchFieldCell {
    
    override func searchTextRect(forBounds rect: NSRect) -> NSRect {
        
        let textRect = super.searchTextRect(forBounds: rect)
        let width = self.trailingAccessoryWidth
        
        return (self.userInterfaceLayoutDirection == .rightToLeft)
            ? NSRect(x: textRect.minX + width, y: textRect.minY, width: textRect.width - width, height: textRect.height)
            : NSRect(x: textRect.minX, y: textRect.minY, width: textRect.width - width, height: textRect.height)
    }
    
    
    override func cancelButtonRect(forBounds rect: NSRect) -> NSRect {
        
        let width = self.trailingAccessoryWidth
        
        return super.cancelButtonRect(forBounds: rect)
            .offsetBy(dx: (self.userInterfaceLayoutDirection == .rightToLeft) ? width : -width, dy: 0)
    }
    
    
    /// The width to keep clear at the trailing edge for the view placed over the field.
    private var trailingAccessoryWidth: CGFloat {
        
        (self.controlView as? FilterSearchField)?.trailingAccessoryWidth ?? 0
    }
}


private extension NSSearchField {
    
    /// The button cell used to display the search button image.
    var searchButtonCell: NSButtonCell? {
        
        (self.cell as? NSSearchFieldCell)?.searchButtonCell
    }
}


// MARK: - Preview

#Preview {
    @Previewable @State var text = ""
    
    FilterField(text: $text)
        .autosaveName("FilterField Preview")
        .frame(width: 160)
        .scenePadding()
}
