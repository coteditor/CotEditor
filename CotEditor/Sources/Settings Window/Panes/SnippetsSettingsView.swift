//
//  SnippetsSettingsView.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2024-02-18.
//
//  ---------------------------------------------------------------------------
//
//  © 2024-2026 1024jp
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
import Defaults
import Shortcut

struct SnippetsSettingsView: View {
    
    private var insets = EdgeInsets(top: 4, leading: 10, bottom: 10, trailing: 10)
    
    
    var body: some View {
        
        VStack {
            TabView {
                Tab {
                    CommandSnippetsView()
                        .padding(self.insets)
                } label: {
                    Text("Command", tableName: "SnippetsSettings", comment: "tab")
                }
                
                Tab {
                    FileDropView()
                        .padding(self.insets)
                } label: {
                    Text("File Drop", tableName: "SnippetsSettings", comment: "tab")
                }
            }
            .tabViewStyle(.tabBarOnly)
            .frame(height: 380)
            
            HStack {
                Spacer()
                HelpLink(anchor: "settings_snippets")
            }
        }
        .frame(width: SettingsPane.width)
    }
}


private struct CommandSnippetsView: View {
    
    private typealias Item = Snippet
    
    
    private var manager: SnippetManager = .shared
    
    @State private var items: [Item] = []
    @State private var selection: Set<Item.ID> = []
    @State private var syntaxes: [String] = []
    
    @State private var error: Shortcut.CustomizationError?
    @State private var format: String?
    
    
    var body: some View {
        
        VStack(alignment: .leading) {
            Text("Text to insert with a menu command or keyboard shortcut:", tableName: "SnippetsSettings")
            
            Table(of: Binding<Item>.self, selection: $selection) {
                TableColumn(.init("Syntax", table: "SnippetsSettings", comment: "table column header")) { $item in
                    SyntaxPicker(syntaxes: self.syntaxes, selection: $item.scope)
                        .buttonStyle(.borderless)
                }.width(160)
                
                TableColumn(.init("Name", table: "SnippetsSettings", comment: "table column header")) { $item in
                    TextField(text: $item.name, label: EmptyView.init)
                }
                
                TableColumn(.init("Key", table: "SnippetsSettings", comment: "table column header; keyboard shortcut")) { $item in
                    ShortcutField(value: $item.shortcut, error: $error) { shortcut throws(Shortcut.CustomizationError) in
                        try KeyBindingManager.shared.checkCustomizationAvailability(for: shortcut)
                    }
                }
                .width(80)
                
            } rows: {
                ForEach($items) { $item in
                    TableRow($item)
                        .draggable(item.id)
                }
                .dropDestination(for: UUID.self) { index, ids in
                    // `dropDestination(for:)` shows a plus badge which should be avoided
                    // on just moving items in the identical table,
                    // but `onMove()` is not provided yet for DynamicTableRowContent.
                    // (2025-06, macOS 26)
                    let indexes = ids.compactMap { uuid in self.items.firstIndex(where: { $0.id == uuid }) }
                    
                    withAnimation {
                        self.items.move(fromOffsets: IndexSet(indexes), toOffset: index)
                    }
                }
            }
            .contextMenu(forSelectionType: Item.ID.self) { ids in
                if !ids.isEmpty {
                    MoveButtons(items: self.items, ids: ids) { down in
                        self.items.move(ids: ids, down: down)
                    }
                }
            }
            .onChange(of: self.selection, initial: true) { _, newValue in
                self.format = if newValue.count == 1, let id = newValue.first {
                    self.items[id: id]?.format
                } else {
                    nil
                }
            }
            .onChange(of: self.format) { _, newValue in
                guard
                    let format = newValue,
                    let id = self.selection.first
                else { return }
                
                self.items[id: id]?.format = format
            }
            .tableStyle(.bordered)
            .border(Color(nsColor: .gridColor))
            
            HStack(alignment: .firstTextBaseline) {
                AddRemoveButton($items, selection: $selection, newItem: self.manager.createUntitledSetting())
                Spacer()
                if let error {
                    Text(error.localizedDescription)
                        .foregroundStyle(.red)
                        .controlSize(.small)
                        .accessibilityLabel(Text(error.accessibilityDescription))
                }
            }
            .padding(.bottom)
            
            InsertionFormatView(for: Snippet.Variable.self, text: $format, count: self.selection.count) {
                InsertionMenuContent(items: Snippet.Variable.allCases)
            }
        }
        .onAppear {
            self.items = self.manager.snippets
            if let item = self.items.first {
                self.selection = [item.id]
            }
            self.syntaxes = SyntaxManager.shared.settingNames
        }
        .onChange(of: self.items) { _, newValue in
            self.manager.save(newValue)
        }
    }
}


private struct FileDropView: View {
    
    private typealias Item = FileDropItem
    
    @State private var items: [Item] = []
    @State private var selection: Set<Item.ID> = []
    @State private var syntaxes: [String] = []
    
    @State private var format: String?
    @State private var canRestore: Bool = false
    
    
    var body: some View {
        
        VStack(alignment: .leading) {
            Text("Text to insert when files are dropped onto the editor:", tableName: "SnippetsSettings")
            
            Table(of: Binding<Item>.self, selection: $selection) {
                TableColumn(.init("Syntax", table: "SnippetsSettings", comment: "table column header")) { $item in
                    SyntaxPicker(syntaxes: self.syntaxes, selection: $item.scope)
                        .buttonStyle(.borderless)
                        .help(.init("Syntax in which this file drop setting is used.", table: "SnippetsSettings", comment: "tooltip"))
                }.width(160)
                
                TableColumn(.init("Extensions", table: "SnippetsSettings", comment: "table column header")) { $item in
                    TextField(value: $item.extensions, format: .csv(omittingEmptyItems: true), prompt: Text("All", tableName: "SnippetsSettings"), label: EmptyView.init)
                        .help(.init("File extensions of dropped files (comma-separated).", table: "SnippetsSettings", comment: "tooltip"))
                }
                
                TableColumn(.init("Description", table: "SnippetsSettings", comment: "table column header")) { $item in
                    TextField(text: $item.description ?? "", label: EmptyView.init)
                }
            } rows: {
                ForEach($items) { $item in
                    TableRow($item)
                        .draggable(item.id)
                }
                .dropDestination(for: UUID.self) { index, ids in
                    let indexes = ids.compactMap { uuid in self.items.firstIndex(where: { $0.id == uuid }) }
                    
                    withAnimation {
                        self.items.move(fromOffsets: IndexSet(indexes), toOffset: index)
                    }
                }
            }
            .contextMenu(forSelectionType: Item.ID.self) { ids in
                if !ids.isEmpty {
                    MoveButtons(items: self.items, ids: ids) { down in
                        self.items.move(ids: ids, down: down)
                    }
                }
            }
            .onChange(of: self.selection, initial: true) { _, newValue in
                self.format = if newValue.count == 1, let id = newValue.first {
                    self.items[id: id]?.format
                } else {
                    nil
                }
            }
            .onChange(of: self.format) { _, newValue in
                guard
                    let format = newValue,
                    let id = self.selection.first
                else { return }
                
                self.items[id: id]?.format = format
            }
            .tableStyle(.bordered)
            .border(Color(nsColor: .gridColor))
            
            HStack(alignment: .firstTextBaseline) {
                AddRemoveButton($items, selection: $selection, newItem: Item())
                Spacer()
                Button(.init("Action.restoreDefaults.label", defaultValue: "Restore Defaults"), action: self.restore)
                    .disabled(!self.canRestore)
            }
            .padding(.bottom)
            
            InsertionFormatView(for: FileDropItem.Variable.self, text: $format, count: self.selection.count) {
                InsertionMenuContent(items: FileDropItem.Variable.pathTokens)
                
                Section(.init("Text File", table: "SnippetsSettings", comment: "menu item header")) {
                    InsertionMenuContent(items: FileDropItem.Variable.textTokens)
                }
                Section(.init("Image File", table: "SnippetsSettings", comment: "menu item header")) {
                    InsertionMenuContent(items: FileDropItem.Variable.imageTokens)
                }
            }
        }
        .onAppear {
            self.load()
            self.syntaxes = SyntaxManager.shared.settingNames
        }
        .onChange(of: self.items) { _, newValue in
            self.save(items: newValue)
        }
    }
    
    
    /// Loads settings from UserDefaults.
    private func load() {
        
        let array = UserDefaults.standard[.fileDropArray]
        
        self.items = array.compactMap(FileDropItem.init(dictionary:))
        self.canRestore = array != UserDefaults.standard[initial: .fileDropArray]
        if let item = self.items.first {
            self.selection = [item.id]
        }
    }
    
    
    /// Restores the settings to the default.
    private func restore() {
        
        UserDefaults.standard.restore(key: .fileDropArray)
        
        self.load()
    }
    
    
    /// Writes back the settings to UserDefaults.
    ///
    /// - Parameter items: The items to save.
    private func save(items: [Item]) {
        
        // sanitize
        let sanitized = items
            .filter { !$0.format.isEmpty }
            .map(\.dictionary)
        
        // check if the new setting is different from the default
        self.canRestore = sanitized != UserDefaults.standard[initial: .fileDropArray]
        if self.canRestore {
            UserDefaults.standard[.fileDropArray] = sanitized
        } else {
            UserDefaults.standard.restore(key: .fileDropArray)
        }
    }
}


private struct SyntaxPicker: View {
    
    var syntaxes: [String]
    
    @Binding var selection: String?
    
    
    var body: some View {
        
        Picker(selection: $selection) {
            Text("All", tableName: "SnippetsSettings")
                .foregroundStyle(.tertiary)
                .tag(String?.none)
            Divider()
            ForEach(self.syntaxes, id: \.self) {
                Text($0)
                    .tag($0, includeOptional: true)
            }
        } label: {
            EmptyView()
        }
    }
}


private struct InsertionFormatView<Variable: TokenRepresentable, MenuContent: View>: View {
    
    var `for`: Variable.Type
    @Binding var text: String?
    var count: Int
    @ContentBuilder var menuContent: MenuContent
    
    @Namespace private var accessibility
    
    
    var body: some View {
        
        VStack {
            HStack(alignment: .bottom) {
                Text("Insertion format:", tableName: "SnippetsSettings")
                    .accessibilityLabeledPair(role: .label, id: "insertionFormat", in: self.accessibility)
                Spacer()
                
                Menu(.init("Insert Variable", table: "SnippetsSettings", comment: "verb; button")) {
                    self.menuContent
                }
            }
            
            TokenTextEditor<Variable>(.init("Insertion format:", table: "SnippetsSettings"), text: $text)
                .accessibilityLabeledPair(role: .content, id: "insertionFormat", in: self.accessibility)
                .clipShape(.rect(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.separator))
                .frame(height: 100)
                .overlay {
                    if let prompt {
                        Text(prompt).foregroundStyle(.placeholder)
                    }
                }
        }
        .disabled(self.count != 1)
    }
    
    
    private var prompt: LocalizedStringResource? {
        
        switch self.count {
            case 0: .init("ItemSelection.zero.message", defaultValue: "No item selected")
            case 1: nil
            default: .init("ItemSelection.multiple.message", defaultValue: "Multiple items selected")
        }
    }
}


private struct InsertionMenuContent<Item: TokenRepresentable>: View {
    
    var items: [Item]
    
    
    var body: some View {
        
        ForEach(self.items, id: \.self) { item in
            Button {
                let menuItem = NSMenuItem()
                menuItem.representedObject = item.token
                NSApp.sendAction(#selector(NSTextView.insertVariable), to: nil, from: menuItem)
            } label: {
                Text(item.rawValue)
                Text(item.descriptionResource)
            }
        }
    }
}


// MARK: - Preview

#Preview {
    SnippetsSettingsView()
        .scenePadding()
}
