//
//  SyntaxMappingConflictView.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2022-06-13.
//
//  ---------------------------------------------------------------------------
//
//  © 2014-2026 1024jp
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
import SyntaxFormat

private struct FileMappingConflict: Identifiable {
    
    let id = UUID()
    
    var name: String
    var primarySyntax: String
    var duplicatedSyntaxes: [String]
    
    
    init(name: String, syntaxes: [String]) {
        
        self.name = name
        self.primarySyntax = syntaxes[0]
        self.duplicatedSyntaxes = Array(syntaxes[1...])
    }
}


struct SyntaxMappingConflictView: View {
    
    @Environment(\.dismiss) private var dismiss
    
    private var extensionConflicts: [FileMappingConflict]
    private var filenameConflicts: [FileMappingConflict]
    private var interpreterConflicts: [FileMappingConflict]
    
    
    init(table: SyntaxMappingTable) {
        
        self.extensionConflicts = table.extensions.map { .init(name: $0.key, syntaxes: $0.value) }
        self.filenameConflicts = table.filenames.map { .init(name: $0.key, syntaxes: $0.value) }
        self.interpreterConflicts = table.interpreters.map { .init(name: $0.key, syntaxes: $0.value) }
    }
    
    
    var body: some View {
        
        VStack(alignment: .leading, spacing: 10) {
            Text("Syntax Mapping Conflicts", tableName: "SyntaxMappingConflict", comment: "heading")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHeading(.h1)
            Text("The following file mapping rules are registered in multiple syntaxes. CotEditor uses the first syntax automatically. To resolve conflicts, edit each syntax definition.", tableName: "SyntaxMappingConflict")
            
            if !self.extensionConflicts.isEmpty {
                ConflictTable(.init("Extension", table: "SyntaxMappingConflict", comment: "heading"), items: self.extensionConflicts)
            }
            if !self.filenameConflicts.isEmpty {
                ConflictTable(.init("Filename", table: "SyntaxMappingConflict", comment: "heading"), items: self.filenameConflicts)
            }
            if !self.interpreterConflicts.isEmpty {
                ConflictTable(.init("Interpreter", table: "SyntaxMappingConflict", comment: "heading"), items: self.interpreterConflicts)
            }
            
            HStack {
                HelpLink(anchor: "syntax_file_mapping")
                Spacer()
                Button(role: .close) {
                    self.dismiss()
                }.keyboardShortcut(.defaultAction)
            }
        }
        .onExitCommand {
            self.dismiss()
        }
        .frame(minWidth: 360, idealWidth: 360)
    }
}


private struct ConflictTable: View {
    
    typealias Item = FileMappingConflict
    
    var nameResource: LocalizedStringResource
    @State var items: [Item]
    
    @State private var selection: Item.ID?
    @State private var sortOrder = [KeyPathComparator(\Item.name)]
    
    
    init(_ nameResource: LocalizedStringResource, items: [Item]) {
        
        self.nameResource = nameResource
        self.items = items
    }
    
    
    var body: some View {
        
        Section {
            Table(self.items, selection: $selection, sortOrder: $sortOrder) {
                TableColumn(self.nameResource, value: \.name)
                TableColumn(.init("Syntax in use", table: "SyntaxMappingConflict", comment: "table column header"), value: \.primarySyntax) {
                    Text($0.primarySyntax).fontWeight(.semibold)
                }
                TableColumn(.init("Duplicate syntaxes", table: "SyntaxMappingConflict", comment: "table column header"), sortUsing: KeyPathComparator(\.duplicatedSyntaxes.first)) {
                    Text($0.duplicatedSyntaxes, format: .list(type: .and, width: .narrow))
                }
            }
            .onChange(of: self.sortOrder) { _, newValue in
                self.items.sort(using: newValue)
            }
            .tableStyle(.bordered)
            .frame(minHeight: 80, idealHeight: 120)
            
        } header: {
            Text(self.nameResource).fontWeight(.medium)
        }
    }
}


// MARK: - Preview

#Preview {
    SyntaxMappingConflictView(table: .init(
        extensions: ["svg": ["SVG", "XML"]],
        filenames: ["foo": ["SVG", "XML", "Foo"]]
    ))
    .scenePadding()
}
