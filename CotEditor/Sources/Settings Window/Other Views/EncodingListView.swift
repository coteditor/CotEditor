//
//  EncodingListView.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2022-07-23.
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
import Defaults
import FileEncoding

private struct EncodingItem: Equatable, Identifiable {
    
    /// Returns every time a new instance with a different id.
    static var separator: Self  { Self(encoding: kCFStringEncodingInvalidId) }
    
    let id = UUID()
    var encoding: CFStringEncoding
    
    var isSeparator: Bool  { self.encoding == kCFStringEncodingInvalidId }
}


struct EncodingListView: View {
    
    @MainActor @Observable fileprivate final class Model {
        
        typealias Item = EncodingItem
        
        
        private(set) var items: [Item]
        
        var undoManager: UndoManager?
        
        private let defaults: UserDefaults
        private let defaultEncoding: CFStringEncoding
        
        
        init(defaultEncoding: CFStringEncoding, defaults: UserDefaults = .standard) {
            
            self.items = defaults[.encodingList].map(Item.init(encoding:))
            self.defaults = defaults
            self.defaultEncoding = defaultEncoding
        }
    }
    
    
    @State private var model: Model
    @State private var selection: Set<Model.Item.ID> = []
    
    @Environment(\.undoManager) private var undoManager
    @Environment(\.dismiss) private var dismiss
    
    
    init(defaultEncoding: FileEncoding, defaults: UserDefaults = .standard) {
        
        self.model = Model(defaultEncoding: defaultEncoding.encoding.cfEncoding, defaults: defaults)
    }
    
    
    var body: some View {
        
        VStack(alignment: .leading) {
            Text("Drag encodings to change the order:", tableName: "EncodingList")
            
            List(selection: $selection) {
                ForEach(self.model.items) { item in
                    VStack(alignment: .leading, spacing: 8) {
                        if item.isSeparator {
                            Divider()
                                .accessibilityRepresentation {
                                    Text("Separator", tableName: "EncodingList", comment: "noun; menu item")
                                }
                        } else if item.encoding == .utf8 {
                            EncodingView(encoding: item.encoding)
                            EncodingView(encoding: item.encoding, withUTF8BOM: true)
                        } else {
                            EncodingView(encoding: item.encoding)
                        }
                    }
                    .listRowSeparator(.hidden)
                    .accessibilityElement(children: .combine)
                }
                .onMove { indexes, index in
                    self.model.move(from: indexes, to: index)
                }
            }
            .contextMenu(forSelectionType: Model.Item.ID.self) { ids in
                if !ids.isEmpty {
                    MoveButtons(items: self.model.items, ids: ids) { down in
                        self.model.move(ids: ids, down: down)
                    }
                }
            }
            .onDeleteCommand {
                self.model.remove(ids: self.selection)
            }
            .animation(.default, value: self.model.items)
            .scrollContentBackground(.hidden)
            .background(.fill.quaternary, in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.separator))
            .environment(\.defaultMinListRowHeight, 14)
            .frame(minHeight: 100, idealHeight: 250)
            
            HStack(alignment: .firstTextBaseline) {
                ControlGroup {
                    Menu(.init("Action.add.label", defaultValue: "Add"), systemImage: "plus") {
                        let listedEncodings = self.model.items.compactMap(\.encoding)
                        let encodings = String.availableStringEncodings
                            .filter { !listedEncodings.contains($0.cfEncoding) }
                            .sorted(using: KeyPathComparator(\.localizedName, comparator: .localizedStandard))
                        
                        Button(.init("Separator", table: "EncodingList", comment: "noun; menu item")) {
                            let item = self.model.addSeparator(after: self.selection)
                            self.selection = [item.id]
                        }
                        
                        Section(.init("Text Encoding", table: "EncodingList", comment: "noun; menu item header")) {
                            ForEach(encodings, id: \.rawValue) { encoding in
                                Button(encoding.localizedName) {
                                    let item = self.model.addEncoding(encoding.cfEncoding, after: self.selection)
                                    self.selection = [item.id]
                                }
                            }
                        }
                    }
                    
                    let removalError = self.model.canRemove(ids: self.selection)
                    Button(.init("Action.delete.label", defaultValue: "Delete"), systemImage: "minus") {
                        self.model.remove(ids: self.selection)
                    }
                    .disabled(removalError != nil)
                    .help(removalError?.localizedDescription ?? "")
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .labelStyle(.iconOnly)
                
                Spacer()
            }
            
            Text("This order is used for the Encoding menu and for encoding detection. Only the encodings listed here are considered during detection, with higher items taking priority.", tableName: "EncodingList")
                .controlSize(.small)
                .fixedSize(horizontal: false, vertical: true)
            
            SubmitButtonGroup(helpAnchor: "howto_customize_encoding_order") {
                self.model.save()
                self.dismiss()
            } supplementalButton: {
                Button(.init("Action.restoreDefaults.label", defaultValue: "Restore Defaults"), action: self.model.restore)
                    .disabled(!self.model.canRestore)
            }
            .padding(.top)
        }
        .onChange(of: self.undoManager, initial: true) { _, newValue in
            self.model.undoManager = newValue
        }
        .onDisappear {
            self.model.undoManager?.removeAllActions(withTarget: self.model)
        }
        .frame(minWidth: 360, idealWidth: 440)
    }
}


private struct EncodingView: View {
    
    var encoding: CFStringEncoding
    var withUTF8BOM = false
    
    
    var body: some View {
        
        HStack(alignment: .firstTextBaseline) {
            Text(self.name)
            Text(self.ianaCharsetName)
                .foregroundStyle(.secondary)
        }
    }
    
    
    private var name: String {
        
        FileEncoding(encoding: String.Encoding(cfEncoding: self.encoding),
                     withUTF8BOM: self.withUTF8BOM).localizedName
    }
    
    
    private var ianaCharsetName: String {
        
        CFStringConvertEncodingToIANACharSetName(self.encoding) as String? ?? "–"
    }
}


private extension String.Encoding {
    
    var localizedName: String  { String.localizedName(of: self) }
}


// MARK: -

private extension EncodingListView.Model {
    
    enum RemovalError: Error {
        
        case noItem
        case encoding(String.Encoding)
        case defaultEncoding
    }
    
    
    /// Whether the current order differs from the default.
    var canRestore: Bool {
        
        self.items.map(\.encoding) != self.defaults[initial: .encodingList]
    }
    
    
    /// Moves items to the given destination.
    ///
    /// - Parameters:
    ///   - source: The indexes of items to move.
    ///   - destination: The destination index to move to.
    func move(from source: IndexSet, to destination: Int) {
        
        var items = self.items
        items.move(fromOffsets: source, toOffset: destination)
        
        guard items != self.items else { return }
        
        self.registerUndo()
        
        self.items = items
    }
    
    
    /// Moves the items with the given IDs by one position, keeping their order.
    ///
    /// - Parameters:
    ///   - ids: The identifiers of the items to move.
    ///   - down: Whether to move the items down instead of up.
    func move(ids: Set<Item.ID>, down: Bool) {
        
        var items = self.items
        items.move(ids: ids, down: down)
        
        guard items != self.items else { return }
        
        self.registerUndo()
        
        self.items = items
    }
    
    
    /// Returns whether the all items of given ids can be removed.
    ///
    /// - Parameter ids: The item ids to check.
    /// - Returns: `nil` if the items can be removed, otherwise `RemovalError`.
    func canRemove(ids: Set<Item.ID>) -> RemovalError? {
        
        guard !ids.isEmpty else { return .noItem }
        
        return self.items.filter(with: ids).lazy.compactMap(self.canRemove).first
    }
    
    
    /// Restores the list to the default and resets the undo history.
    func restore() {
        
        self.items = self.defaults[initial: .encodingList].map(EncodingItem.init)
        
        self.undoManager?.removeAllActions(withTarget: self)
    }
    
    
    /// Saves the current encodings to the user default.
    func save() {
        
        self.defaults[.encodingList] = self.items.map(\.encoding)
    }
    
    
    /// Adds a separator below the last of the given items.
    ///
    /// - Parameters:
    ///   - ids: The selection ids.
    /// - Returns: The added item.
    func addSeparator(after ids: Set<Item.ID>) -> Item {
        
        self.registerUndo()
        
        let index = self.items.lastIndex { ids.contains($0.id) }
        let item: Item = .separator
        self.items.insert(item, at: index?.advanced(by: 1) ?? 0)
        
        return item
    }
    
    
    /// Adds a text encoding below the last of the given items.
    ///
    /// - Parameters:
    ///   - encoding: The text encoding to add.
    ///   - ids: The selection ids.
    /// - Returns: The added item.
    func addEncoding(_ encoding: CFStringEncoding, after ids: Set<Item.ID>) -> Item {
        
        assert(self.items.allSatisfy({ $0.encoding != encoding }))
        
        self.registerUndo()
        
        let index = self.items.lastIndex { ids.contains($0.id) }
        let item = Item(encoding: encoding)
        self.items.insert(item, at: index?.advanced(by: 1) ?? 0)
        
        return item
    }
    
    
    /// Removes items with the given IDs.
    ///
    /// - Parameters:
    ///   - ids: The selection ids.
    func remove(ids: Set<Item.ID>) {
        
        var items = self.items
        items.removeAll { ids.contains($0.id) && (self.canRemove($0) == nil) }
        
        guard items != self.items else { return }
        
        self.registerUndo()
        
        self.items = items
    }
    
    
    // MARK: Private Methods
    
    /// Checks whether the given item can be removed.
    ///
    /// - Parameter item: The item to remove.
    /// - Returns: `nil` if it can be removed, otherwise `RemovalError`.
    private func canRemove(_ item: Item) -> RemovalError? {
        
        switch item.encoding {
            case .utf8:
                .encoding(.utf8)
            case let encoding where encoding == self.defaultEncoding:
                .defaultEncoding
            default:
                nil
        }
    }
    
    
    /// Registers the current state for both undo/redo.
    private func registerUndo() {
        
        self.undoManager?.registerUndo(withTarget: self) { [items = self.items] target in
            target.update(items: items)
        }
    }
    
    
    /// Updates the items and registers the current state to the undo manager.
    ///
    /// - Parameters:
    ///   - items: The new items.
    private func update(items: [Item]) {
        
        self.undoManager?.registerUndo(withTarget: self) { [items = self.items] target in
            target.update(items: items)
        }
        
        self.items = items
    }
}


private extension EncodingListView.Model.RemovalError {
    
    var localizedDescription: String? {
        
        switch self {
            case .noItem:
                nil
            case .encoding(let encoding):
                String(localized: "EncodingListView.Model.RemovalError.utf8.description",
                       defaultValue: "\(String.localizedName(of: encoding)) can’t be removed.",
                       table: "EncodingList",
                       comment: "%@ is a localized encoding name.")
            case .defaultEncoding:
                String(localized: "EncodingListView.Model.RemovalError.defaultEncoding.description",
                       defaultValue: "The default encoding can’t be removed.",
                       table: "EncodingList")
        }
    }
}


private extension CFStringEncoding {
    
    static let utf8 = CFStringEncoding(CFStringBuiltInEncodings.UTF8.rawValue)
}


// MARK: - Preview

#Preview(traits: .fixedLayout(width: 400, height: 400)) {
    EncodingListView(defaultEncoding: .utf8)
        .scenePadding()
}
