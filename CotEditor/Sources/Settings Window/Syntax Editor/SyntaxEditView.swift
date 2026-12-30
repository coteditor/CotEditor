//
//  SyntaxEditView.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2023-01-18.
//
//  ---------------------------------------------------------------------------
//
//  © 2023-2026 1024jp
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

struct SyntaxEditView: View {
    
    typealias SaveAction = (_ syntax: Syntax, _ name: String) throws -> Void
    typealias NameValidationAction = (_ name: String) throws(InvalidNameError) -> Void
    
    
    enum Pane {
        
        case fileMapping
        case delimiters
        case outline
        case completion
        
        case keywords
        case commands
        case types
        case attributes
        case variables
        case values
        case numbers
        case strings
        case characters
        case comments
        
        case syntaxInfo
        case validation
        
        case builtIn
        
        
        static let features: [Self] = [.fileMapping, .delimiters, .outline, .completion]
        static let highlights: [Self] = [.keywords, .commands, .types, .attributes, .variables, .values, .numbers, .strings, .characters, .comments]
        static let syntaxData: [Self] = [.syntaxInfo, .validation]
    }
    
    
    private enum Focus {
        
        case nameField
        case sidebar
    }
    
    
    @Environment(\.dismiss) private var dismiss
    
    private var isBundled: Bool = false
    private var customizableFeatures: ParserFeatures = .all
    private var saveAction: SaveAction
    private var nameValidationAction: NameValidationAction
    
    @State private var syntax: SyntaxObject
    @State private var name: String
    @State private var nameError: any Error?
    
    @State private var pane: Pane = .fileMapping
    @State private var errors: [Syntax.Error] = []
    @State private var validationTask: Task<Void, any Error>?
    @State private var error: any Error?
    
    @FocusState private var focus: Focus?
    
    
    init(syntax: Syntax? = nil, name: String? = nil, isBundled: Bool = false, customizableFeatures: ParserFeatures = .all, saveAction: @escaping SaveAction, validationAction: @escaping NameValidationAction = { _ in }) {
        
        self.syntax = SyntaxObject(value: syntax)
        self.name = name ?? ""
        
        self.isBundled = isBundled
        self.customizableFeatures = customizableFeatures
        self.saveAction = saveAction
        self.nameValidationAction = validationAction
    }
    
    
    var body: some View {
        
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(selection: $pane) {
                Section(.init("Features", table: "SyntaxEditor", comment: "section header in sidebar")) {
                    ForEach(Pane.features, id: \.self) { pane in
                        switch pane {
                            case .outline where !self.customizableFeatures.contains(.outline):
                                Self.lockedPaneLabel(pane)
                            default:
                                Text(pane.label)
                        }
                    }
                }
                Section(.init("Highlighting", table: "SyntaxEditor", comment: "section header in sidebar")) {
                    if self.customizableFeatures.contains(.highlight) {
                        ForEach(Pane.highlights, id: \.self) { pane in
                            Text(pane.label)
                        }
                    } else {
                        Self.lockedPaneLabel(.builtIn)
                    }
                }
                Section(.init("Definition File", table: "SyntaxEditor", comment: "section header in sidebar")) {
                    ForEach(Pane.syntaxData, id: \.self) { pane in
                        switch pane {
                            case .validation:
                                Text(pane.label)
                                    .badge(self.errors.count)
                                    .badgeProminence(.increased)
                            default:
                                Text(pane.label)
                        }
                    }
                }
            }
            .focused($focus, equals: .sidebar)
            .simultaneousGesture(TapGesture().onEnded { self.focus = .sidebar })  // workaround (2026-08, macOS 27)
            .environment(\.sidebarRowSize, .medium)
            .navigationSplitViewColumnWidth(min: 80, ideal: 180)
            
        } detail: {
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    if self.isBundled {
                        Text(self.name)
                            .fontWeight(.semibold)
                            .help(.init("Built-in syntaxes can’t be renamed.", table: "SyntaxEditor",
                                        comment: "tooltip for name field for bundled syntax"))
                    } else {
                        TextField(.init("Syntax name", table: "SyntaxEditor"), text: $name)
                            .focused($focus, equals: .nameField)
                            .fontWeight(.medium)
                            .frame(minWidth: 80, maxWidth: 160)
                            .accessibilityLabel(.init("Syntax name", table: "SyntaxEditor"))
                            .onChange(of: self.name) { _, newValue in
                                self.validate(name: newValue)
                            }
                    }
                    
                    if let nameError {
                        Label(nameError.localizedDescription, systemImage: "arrow.backward")
                            .symbolVariant(.circle.fill)
                            .foregroundStyle(.secondary)
                            .controlSize(.small)
                    }
                    
                    Spacer()
                    Picker(.init("Kind:", table: "SyntaxEditor"), selection: $syntax.kind) {
                        ForEach(Syntax.Kind.allCases, id: \.self) {
                            Text($0.label)
                        }
                    }
                }
                .padding(.bottom)
                .scenePadding(.horizontal)
                
                Divider()
                
                self.detailView
                    .padding(self.pane == .delimiters ? [] : .vertical)
                    .scenePadding(self.pane == .delimiters ? [] : .horizontal)
                
                Divider()
                
                SubmitButtonGroup(action: self.submit, cancelAction: self.dismiss)
                    .padding(.top)
                    .scenePadding(.horizontal)
            }
            .scenePadding(.vertical)
        }
        .task {
            // observe edits in a task instead of `.onChange(of:)`
            // to avoid rebuilding the whole syntax value on every body evaluation
            var isInitial = true
            for await value in Observations({ self.syntax.value }) {
                self.validationTask?.cancel()
                self.validationTask = Task { [isInitial] in
                    if !isInitial {
                        try await Task.sleep(for: .seconds(0.3), tolerance: .seconds(0.1))  // debounce
                        try Task.checkCancellation()
                    }
                    self.errors = value.validate()
                }
                isInitial = false
            }
        }
        .alert(error: $error)
        .frame(minWidth: 400, idealWidth: 740, minHeight: 560, idealHeight: 580)
    }
    
    
    @ContentBuilder private static func lockedPaneLabel(_ pane: Pane) -> some View {
        
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(pane.label)
            Image(systemName: "pencil.slash")
                .foregroundStyle(.secondary)
        }
        .tag(pane)
    }
    
    
    @ContentBuilder private var detailView: some View {
        
        switch self.pane {
            case .fileMapping:
                SyntaxFileMappingEditView(extensions: $syntax.extensions, filenames: $syntax.filenames, interpreters: $syntax.interpreters)
            case .delimiters:
                ScrollView(.vertical) {
                    SyntaxDelimitersEditView(
                        inlineComments: $syntax.inlineComments,
                        blockComments: $syntax.blockComments,
                        stringDelimiters: $syntax.stringDelimiters,
                        characterDelimiters: $syntax.characterDelimiters,
                        indentations: $syntax.indentations,
                        canCustomizeHighlight: self.customizableFeatures.contains(.highlight)
                    )
                    .padding(.vertical)
                    .scenePadding(.horizontal)
                }
            case .outline:
                if self.customizableFeatures.contains(.outline) {
                    SyntaxOutlineEditView(items: $syntax.outlines)
                } else {
                    SyntaxBuiltInView()
                }
            case .completion:
                SyntaxCompletionEditView(items: $syntax.completions,
                                         canCustomizeHighlight: self.customizableFeatures.contains(.highlight))
                
            case .keywords:
                SyntaxHighlightEditView(items: $syntax.highlights.keywords)
            case .commands:
                SyntaxHighlightEditView(items: $syntax.highlights.commands)
            case .types:
                SyntaxHighlightEditView(items: $syntax.highlights.types)
            case .attributes:
                SyntaxHighlightEditView(items: $syntax.highlights.attributes)
            case .variables:
                SyntaxHighlightEditView(items: $syntax.highlights.variables)
            case .values:
                SyntaxHighlightEditView(items: $syntax.highlights.values)
            case .numbers:
                SyntaxHighlightEditView(items: $syntax.highlights.numbers)
            case .strings:
                SyntaxHighlightEditView(items: $syntax.highlights.strings)
            case .characters:
                SyntaxHighlightEditView(items: $syntax.highlights.characters)
            case .comments:
                SyntaxHighlightEditView(items: $syntax.highlights.comments)
                
            case .syntaxInfo:
                SyntaxMetadataEditView(metadata: $syntax.metadata)
            case .validation:
                SyntaxValidationView(errors: self.errors)
                
            case .builtIn:
                SyntaxBuiltInView()
        }
    }
    
    
    // MARK: Private Methods
    
    /// Submits the syntax if it is valid.
    private func submit() {
        
        // end editing
        if self.focus == .nameField {
            self.focus = nil
        }
        
        // syntax name validation
        self.name = self.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard self.validate(name: self.name) else {
            self.focus = .nameField
            NSSound.beep()
            if let nameError {
                Task {  // wait for the focus change
                    AccessibilityNotification.Announcement(nameError.localizedDescription).post()
                }
            }
            return
        }
        
        let syntax = self.syntax.value
        
        // syntax validation
        self.errors = syntax.validate()
        if !self.errors.isEmpty {
            self.pane = .validation
            NSSound.beep()
            AccessibilityNotification.Announcement(String(localized: "\(self.errors.count) errors found.", table: "SyntaxEditor")).post()
            return
        }
        
        do {
            try self.saveAction(syntax.sanitized, self.name)
        } catch {
            self.error = error
            return
        }
        
        self.dismiss()
    }
    
    
    /// Validates the passed-in syntax name.
    ///
    /// - Parameter name: The syntax name to test.
    /// - Returns: `true` if the syntax name is valid.
    @discardableResult private func validate(name: String) -> Bool {
        
        if self.isBundled { return true }  // cannot edit syntax name
        
        do {
            try self.nameValidationAction(name)
        } catch {
            self.nameError = error
            return false
        }
        
        self.nameError = nil
        return true
    }
}


extension SyntaxEditView.Pane {
    
    /// The localized label.
    var label: LocalizedStringResource {
        
        switch self {
            case .keywords:
                SyntaxType.keywords.label
            case .commands:
                SyntaxType.commands.label
            case .types:
                SyntaxType.types.label
            case .attributes:
                SyntaxType.attributes.label
            case .variables:
                SyntaxType.variables.label
            case .values:
                SyntaxType.values.label
            case .numbers:
                SyntaxType.numbers.label
            case .strings:
                SyntaxType.strings.label
            case .characters:
                SyntaxType.characters.label
            case .comments:
                SyntaxType.comments.label
                
            case .fileMapping:
                .init("File Mapping",
                      table: "SyntaxEditor",
                      comment: "menu item in sidebar")
            case .delimiters:
                .init("Delimiters",
                      table: "SyntaxEditor",
                      comment: "syntax definition type")
            case .outline:
                .init("Syntax.key.outlines.label",
                      defaultValue: "Outline",
                      table: "SyntaxEditor",
                      comment: "syntax definition type")
            case .completion:
                .init("Syntax.key.completions.label",
                      defaultValue: "Completion",
                      table: "SyntaxEditor",
                      comment: "syntax definition type; noun, word completion")
                
            case .syntaxInfo:
                .init("Information",
                      table: "SyntaxEditor",
                      comment: "menu item in sidebar")
            case .validation:
                .init("Validation",
                      table: "SyntaxEditor",
                      comment: "menu item in sidebar")
                
            case .builtIn:
                .init("Built-in",
                      table: "SyntaxEditor",
                      comment: "menu item in sidebar")
        }
    }
}


// MARK: - Preview

#Preview {
    SyntaxEditView { _, _ in }
}
