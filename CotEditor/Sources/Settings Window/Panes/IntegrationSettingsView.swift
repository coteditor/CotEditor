//
//  IntegrationSettingsView.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-10-03.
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

import SwiftUI
import UniformTypeIdentifiers
import Defaults
import GitClient
import RMate
import URLUtils

struct IntegrationSettingsView: View {
    
    @Namespace private var accessibility
    
    @AppStorage(.prefersEditorConfig) private var prefersEditorConfig: Bool
    @AppStorage(.enablesRemoteEditing) private var enablesRemoteEditing: Bool
    @AppStorage(.remoteEditingPort) private var remoteEditingPort: Int
    
    @State private var commandLineToolStatus: CommandLineToolManager.Status = .none
    @State private var commandLineToolURL: URL?
    

    var body: some View {
        
        Grid(alignment: .leadingFirstTextBaseline, verticalSpacing: 18) {
            GridRow {
                Text("Command-line tool:", tableName: "IntegrationSettings")
                    .gridColumnAlignment(.trailing)
                
                VStack(alignment: .leading) {
                    HStack(alignment: .firstTextBaseline) {
                        Button(.init("Learn More…", table: "IntegrationSettings",
                                     comment: "verb; button; refer to Apple’s translation")) {
                            NSHelpManager.shared.openHelpAnchor("about_cot", inBook: nil)
                        }
                        if self.commandLineToolStatus.installed,
                           let url = self.commandLineToolURL
                        {
                            Label {
                                Text("installed at \(url, format: .url.scheme(.never))", tableName: "IntegrationSettings")
                            } icon: {
                                StatusImage(status: self.commandLineToolStatus.imageStatus)
                                    .imageScale(.small)
                                    .help(self.commandLineToolStatus.message ?? "")
                                    .accessibilityHint(self.commandLineToolStatus.message ?? "")
                            }
                            .foregroundStyle(.secondary)
                            .labelIconToTitleSpacing(6)
                        }
                    }
                    Text("With the `cot` command-line tool, you can launch CotEditor and let it open files from the command line.", tableName: "IntegrationSettings")
                        .foregroundStyle(.secondary)
                        .controlSize(.small)
                        .lineLimit(10)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            
            GridRow {
                Text("EditorConfig:", tableName: "IntegrationSettings", comment: "label; EditorConfig is a file format name")
                    .gridColumnAlignment(.trailing)
                
                Toggle(isOn: $prefersEditorConfig) {
                    Text("Prefer settings from .editorconfig files", tableName: "IntegrationSettings", comment: "verb; checkbox")
                    Text("Use editor settings defined for each project when available.", tableName: "IntegrationSettings")
                }
            }
            
            GridRow {
                Text("Git:", tableName: "IntegrationSettings")
                    .accessibilityLabeledPair(role: .label, id: "git", in: self.accessibility)
                    .gridColumnAlignment(.trailing)
                
                GitSettingsView(accessibility: self.accessibility)
            }
            
            GridRow {
                Text("Global Git ignore file:", tableName: "IntegrationSettings", comment: "label; “ignore file” is a Git term, as in .gitignore")
                    .accessibilityLabeledPair(role: .label, id: "gitIgnoreFile", in: self.accessibility)
                    .gridColumnAlignment(.trailing)
                
                GitIgnoreFileSettingsView(accessibility: self.accessibility)
            }
            .padding(.top, -10)
            
            GridRow(alignment: .top) {
                Text("Folder access:", tableName: "IntegrationSettings")
                    .accessibilityLabeledPair(role: .label, id: "folderAccess", in: self.accessibility)
                    .gridColumnAlignment(.trailing)
                
                FolderAccessSettingsView(accessibility: self.accessibility)
            }
            
            GridRow {
                Text("Remote editing:", tableName: "IntegrationSettings")
                    .gridColumnAlignment(.trailing)
                
                VStack(alignment: .leading) {
                    Toggle(isOn: $enablesRemoteEditing) {
                        Text("Accept rmate connections", tableName: "IntegrationSettings", comment: "verb; checkbox; rmate is a remote connection protocol")
                        Text(AttributedString(localized: "Allow remote files to be opened in CotEditor using the `rmate` protocol.", table: "IntegrationSettings")
                            .replacingAttributes(AttributeContainer.inlinePresentationIntent(.code),
                                                 with: AttributeContainer
                                .inlinePresentationIntent(.code)
                                .link(URL(string: "help:anchor=howto_edit_remote%20bookID=com.coteditor.CotEditor.help")!)))
                        .tint(.accentColor)
                    }
                    
                    HStack {
                        Text("Port:", tableName: "IntegrationSettings")
                            .foregroundStyle(self.enablesRemoteEditing ? .primary : .tertiary)
                            .accessibilityLabeledPair(role: .label, id: "port", in: self.accessibility)
                        TextField(value: $remoteEditingPort, format: .number.grouping(.never),
                                  prompt: Text(RMateServer.defaultPort, format: .number.grouping(.never)),
                                  label: EmptyView.init)
                        .disabled(!self.enablesRemoteEditing)
                        .labelsVisibility(.hidden)
                        .accessibilityLabeledPair(role: .content, id: "port", in: self.accessibility)
                        .frame(width: 80)
                        
                        if let message = RemoteEditingController.shared.errorMessage {
                            Label(message, systemImage: "exclamationmark.triangle")
                                .symbolVariant(.fill)
                                .symbolRenderingMode(.multicolor)
                                .controlSize(.small)
                        }
                    }
                    .frame(minHeight: 28)
                    .padding(.leading, 20)
                }
            }
            
            HStack {
                Spacer()
                HelpLink(anchor: "settings_integration")
            }
        }
        .onAppear {
            let manager = CommandLineToolManager()
            self.commandLineToolStatus = manager.validateSymlink()
            self.commandLineToolURL = manager.linkURL
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: SettingsPane.width)
    }
}


private struct GitSettingsView: View {
    
    var accessibility: Namespace.ID
    
    @State private var manager: GitManager = .shared
    
    
    var body: some View {
        
        @Bindable var manager = self.manager
        
        Group {
            if manager.executables.isEmpty {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Git was not found.", tableName: "IntegrationSettings")
                        Text("Install Xcode or Command Line Tools to use this feature.", tableName: "IntegrationSettings")
                            .foregroundStyle(.secondary)
                            .controlSize(.small)
                    }
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
                .symbolVariant(.fill)
                .labelIconToTitleSpacing(6)
                .symbolRenderingMode(.multicolor)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                Picker(selection: $manager.executable) {
                    ForEach(manager.executables, id: \.self) { executable in
                        Text(AttributedString(executable.toolName) +
                             AttributedString(" (\(executable.version))", attributes: .init().foregroundColor(.secondary)))
                        .tag(executable, includeOptional: true)
                    }
                } label: {
                    EmptyView()
                }
                .accessibilityLabeledPair(role: .content, id: "git", in: self.accessibility)
            }
        }
        .task {
            await self.manager.findExecutables()
        }
    }
}


private struct GitIgnoreFileSettingsView: View {
    
    private enum IgnoreFileSelection: Equatable, Hashable {
        
        case none
        case userSettings
        case file(SecurityScopedLocation)
        case select
    }
    
    
    var accessibility: Namespace.ID
    
    @State private var manager: GitManager = .shared
    @State private var isIgnoreFileImporterPresented = false
    @State private var error: (any Error)?
    
    
    var body: some View {
        
        Picker(selection: self.ignoreFileSelection) {
            if self.manager.readsUserSettings {
                Text("Use Settings in Git Config", tableName: "IntegrationSettings", comment: "menu item; “Git Config” is a Git term, as in .gitconfig")
                    .tag(IgnoreFileSelection.userSettings)
            } else {
                if let file = self.manager.globalIgnoreFile {
                    Label {
                        Text(URL(filePath: file.lastKnownPath).pathAbbreviatingWithTilde)
                    } icon: {
                        if file.securityScopedURL == nil {
                            Image(.questionmarkDocument)
                                .foregroundStyle(.red)
                        } else {
                            Image(systemName: "document")
                        }
                    }
                    .help((file.securityScopedURL == nil)
                          ? String(localized: "The file cannot be found.", table: "IntegrationSettings", comment: "tooltip")
                          : file.lastKnownPath)
                    .tag(IgnoreFileSelection.file(file))
                    
                    Divider()
                }
                
                Text("None Selected", tableName: "IntegrationSettings", comment: "menu item; refer to Apple’s translation in Safari.framework")
                    .tag(IgnoreFileSelection.none)
                
                Divider()
                
                Text(.init("Action.select.ellipsis.label", defaultValue: "Select…"))
                    .tag(IgnoreFileSelection.select)
            }
        } label: {
            EmptyView()
        }
        .accessibilityLabeledPair(role: .content, id: "gitIgnoreFile", in: self.accessibility)
        .disabled(self.manager.readsUserSettings)
        .fileImporter(isPresented: $isIgnoreFileImporterPresented, allowedContentTypes: [.item]) { result in
            do {
                try self.manager.setGlobalIgnoreFile(at: try result.get())
            } catch {
                self.error = error
            }
        }
        .fileDialogBrowserOptions(.includeHiddenFiles)
        .fileDialogDefaultDirectory(.userHomeDirectory)
        .fileDialogMessage(.init("Choose the file that lists the files for Git to ignore in all repositories.", table: "IntegrationSettings"))
        .fileDialogConfirmationLabel(.init("Action.select.label", defaultValue: "Select"))
        .task {
            self.manager.resolveMissingIgnoreFile()
        }
        .alert(error: $error)
    }
    
    
    /// The selection in the menu for the global ignore file, which reflects the file in the manager.
    private var ignoreFileSelection: Binding<IgnoreFileSelection> {
        
        Binding {
            if self.manager.readsUserSettings {
                .userSettings
            } else if let file = self.manager.globalIgnoreFile {
                .file(file)
            } else {
                .none
            }
        } set: { newValue in
            switch newValue {
                case .none:
                    try? self.manager.setGlobalIgnoreFile(at: nil)
                case .userSettings, .file:
                    break
                case .select:
                    self.isIgnoreFileImporterPresented = true
            }
        }
    }
}


private struct FolderAccessSettingsView: View {
    
    var accessibility: Namespace.ID
    
    @State private var manager: FolderAccessManager = .shared
    @State private var selection: Set<SecurityScopedLocation.ID> = []
    @State private var isImporterPresented = false
    @State private var error: (any Error)?
    
    
    var body: some View {
        
        VStack(alignment: .leading) {
            List(self.manager.allowedFolders, selection: $selection) { folder in
                Label(URL(filePath: folder.lastKnownPath).pathAbbreviatingWithTilde,
                      systemImage: (folder.securityScopedURL == nil) ? "questionmark.folder" : "folder")
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle((folder.securityScopedURL == nil) ? .secondary : .primary)
                .listRowSeparator(.hidden)
                .help((folder.securityScopedURL == nil)
                      ? String(localized: "The folder cannot be found.", table: "IntegrationSettings", comment: "tooltip")
                      : folder.lastKnownPath)
            }
            .safeAreaBar(edge: .bottom) {
                if #available(macOS 27, *) {
                    self.bottomAccessoryView
                        .padding(.vertical, 4)
                        .padding(.horizontal, 6)
                } else {
                    VStack(spacing: 0) {
                        Divider()
                        self.bottomAccessoryView
                            .padding(.vertical, 4)
                            .padding(.horizontal, 6)
                    }
                }
            }
            .scrollEdgeEffectStyle(.hard, for: .bottom)
            .listStyle(.plain)
            .clipShape(.rect(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.separator))
            .contextMenu(forSelectionType: SecurityScopedLocation.ID.self) { ids in
                let urls = self.manager.allowedFolders
                    .filter { ids.contains($0.id) }
                    .compactMap(\.securityScopedURL)
                
                if !ids.isEmpty {
                    Button(.init("Action.revealInFinder.label", defaultValue: "Reveal in Finder"), systemImage: "finder") {
                        NSWorkspace.shared.activateFileViewerSelecting(urls)
                    }
                    .disabled(urls.isEmpty)
                }
            }
            .frame(height: 100)
            .frame(maxWidth: 360)
            .accessibilityLabeledPair(role: .content, id: "folderAccess", in: self.accessibility)
            
            Text("CotEditor reads Git repositories and EditorConfig files only in these folders and the folders opened in the file browser. Add a folder that contains your projects, such as the Developer folder.", tableName: "IntegrationSettings")
                .foregroundStyle(.secondary)
                .controlSize(.small)
                .fixedSize(horizontal: false, vertical: true)
        }
        .task {
            self.manager.resolveMissingFolders()
        }
        .alert(error: $error)
    }
    
    
    // MARK: Private Methods
    
    /// Removes the folders selected in the list.
    private func removeSelectedFolders() {
        
        self.manager.removeFolders(ids: self.selection)
        self.selection.removeAll()
    }
    
    
    /// The action buttons to place at the bottom of the list.
    @ContentBuilder private var bottomAccessoryView: some View {
        
        HStack {
            Button {
                self.isImporterPresented = true
            } label: {
                Label(.init("Action.add.label", defaultValue: "Add"), systemImage: "plus")
                    .frame(width: 16, height: 16)
            }
            
            Button {
                self.removeSelectedFolders()
            } label: {
                Label(.init("Action.delete.label", defaultValue: "Delete"), systemImage: "minus")
                    .frame(width: 16, height: 16)
            }
            .disabled(self.selection.isEmpty)
            
            Spacer()
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .fileImporter(isPresented: $isImporterPresented, allowedContentTypes: [.folder], allowsMultipleSelection: true) { result in
            do {
                for url in try result.get() {
                    try self.manager.addFolder(at: url)
                }
            } catch {
                self.error = error
            }
        }
        .fileDialogDefaultDirectory(URL.userHomeDirectory.appending(component: "Developer"))
        .fileDialogMessage(.init("Choose a folder for CotEditor to read.", table: "IntegrationSettings"))
        .fileDialogConfirmationLabel(.init("Action.add.label", defaultValue: "Add"))
    }
}


private extension CommandLineToolManager.Status {
    
    var imageStatus: StatusImage.Status {
        
        switch self {
            case .none: .none
            case .validTarget: .available
            case .differentTarget: .partiallyAvailable
            case .invalidTarget: .unavailable
        }
    }
    
    
    var message: String? {
        
        switch self {
            case .none, .validTarget:
                nil
            case .differentTarget:
                String(localized: "CommandLineToolManager.Status.differentTarget.message",
                       defaultValue: "The current `cot` symbolic link doesn’t target the running CotEditor.",
                       table: "IntegrationSettings")
            case .invalidTarget:
                String(localized: "CommandLineToolManager.Status.invalidTarget.message",
                       defaultValue: "The current `cot` symbolic link may target an invalid path.", table: "IntegrationSettings")
        }
    }
}


// MARK: - Preview

#Preview {
    IntegrationSettingsView()
        .scenePadding()
}
