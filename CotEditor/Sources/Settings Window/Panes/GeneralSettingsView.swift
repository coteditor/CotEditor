//
//  GeneralSettingsView.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2023-01-25.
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
import Defaults
import SemanticVersioning

#if SPARKLE
import Sparkle

extension SPUUpdater: GeneralSettingsView.Updater { }
#endif

struct GeneralSettingsView: View {
    
    @MainActor @objc protocol Updater: NSObjectProtocol {
        
        /// Whether to check for updates automatically.
        var automaticallyChecksForUpdates: Bool { get set }
        
        /// Reschedules automatic update checks after a short delay.
        func resetUpdateCycleAfterShortDelay()
    }
    
    
#if SPARKLE
    var updater: (any NSObject & Updater)? = UpdaterManager.shared.updater
#else
    var updater: (any NSObject & Updater)?
#endif
    
    @Environment(\.locale) private var locale
    
    @Namespace private var accessibility
    
    @AppStorage(.quitAlwaysKeepsWindows) private var quitAlwaysKeepsWindows: Bool
    @AppStorage(.noDocumentOnLaunchOption) private var noDocumentOnLaunchOption: NoDocumentOnLaunchOption
    @AppStorage(.enablesAutosaveInPlace) private var enablesAutosaveInPlace: Bool
    @AppStorage(.syncsSettings) private var syncsSettings: Bool
    @AppStorage(.documentConflictOption) private var documentConflictOption: DocumentConflictOption
    
    @State private var initialEnablesAutosaveInPlace: Bool = false
    
    @State private var isAutosaveChangeConfirmationPresented = false
    @State private var suppressesQuitAlwaysKeepsWindowsChangeConfirmation = false
    @State private var isQuitAlwaysKeepsWindowsChangeConfirmationPresented = false
    @State private var isSettingsExporterPresented = false
    @State private var isWarningsSettingPresented = false
    
    
    // MARK: View
    
    var body: some View {
        
        Grid(alignment: .leadingFirstTextBaseline, verticalSpacing: 18) {
            GridRow {
                Text("On startup:", tableName: "GeneralSettings")
                    .gridColumnAlignment(.trailing)
                
                VStack(alignment: .leading) {
                    Toggle(.init("Reopen windows from last session", table: "GeneralSettings", comment: "verb; checkbox"), isOn: $quitAlwaysKeepsWindows)
                        .onChange(of: self.quitAlwaysKeepsWindows) {
                            guard !self.suppressesQuitAlwaysKeepsWindowsChangeConfirmation else { return }
                            
                            self.isQuitAlwaysKeepsWindowsChangeConfirmationPresented = true
                            self.suppressesQuitAlwaysKeepsWindowsChangeConfirmation = true
                        }
                        .confirmationDialog(.init("NextSessionApplicationConfirmation.title", defaultValue: "The change will take effect the next time you open CotEditor.", table: "GeneralSettings"), isPresented: $isQuitAlwaysKeepsWindowsChangeConfirmationPresented) {
                        } message: {
                            Text(.init("NextSessionApplicationConfirmation.nextAfterNext.message", defaultValue: "Windows will reopen based on the new setting starting with the launch after that.", table: "GeneralSettings"))
                        }
                    
                    Text("When nothing else is open:", tableName: "GeneralSettings")
                        .accessibilityLabeledPair(role: .label, id: "noDocumentOnLaunchOption", in: self.accessibility)
                    Picker(selection: $noDocumentOnLaunchOption) {
                        ForEach(NoDocumentOnLaunchOption.allCases, id: \.self) {
                            Text($0.label)
                        }
                    } label: {
                        EmptyView()
                    }
                    .pickerStyle(.menu)
                    .labelsVisibility(.hidden)
                    .accessibilityLabeledPair(role: .content, id: "noDocumentOnLaunchOption", in: self.accessibility)
                    .padding(.leading, 20)
                }
            }
            
            GridRow {
                Text("Document saving:", tableName: "GeneralSettings")
                    .gridColumnAlignment(.trailing)
                
                Toggle(isOn: $enablesAutosaveInPlace) {
                    Text("Enable Auto Save with Versions", tableName: "GeneralSettings", comment: "verb; checkbox")
                    Text("A system feature that automatically saves your documents as you edit. Even when it’s turned off, CotEditor creates a backup in the background in case it quits unexpectedly.", tableName: "GeneralSettings")
                }
                .onChange(of: self.enablesAutosaveInPlace) { _, newValue in
                    if newValue != self.initialEnablesAutosaveInPlace {
                        self.isAutosaveChangeConfirmationPresented = true
                    }
                }
                .onAppear {
                    self.initialEnablesAutosaveInPlace = self.enablesAutosaveInPlace
                }
                .confirmationDialog(.init("NextSessionApplicationConfirmation.title", defaultValue: "The change will take effect the next time you open CotEditor.", table: "GeneralSettings"), isPresented: $isAutosaveChangeConfirmationPresented) {
                    Button(.init("Restart Now", table: "GeneralSettings", comment: "verb; button")) {
                        (NSApp.delegate as? AppDelegate)?.needsRelaunch = true
                        NSApp.terminate(self)
                        
                        // cancel relaunching, as `terminate(_:)` returns only when quitting was canceled
                        (NSApp.delegate as? AppDelegate)?.needsRelaunch = false
                    }
                    Button(.init("Action.later.label", defaultValue: "Later")) {
                        // do nothing
                    }
                    Button(role: .cancel) {
                        self.enablesAutosaveInPlace.toggle()
                    }
                } message: {
                    Text(.init("NextSessionApplicationConfirmation.message", defaultValue: "Do you want to restart CotEditor now?", table: "GeneralSettings"))
                }
            }
            
            
            GridRow {
                Text("When a document is changed by another app:", tableName: "GeneralSettings")
                    .accessibilityLabeledPair(role: .label, id: "documentConflictOption", in: self.accessibility)
                    .gridCellColumns(2)
            }.padding(.bottom, -10)
            
            GridRow {
                Color.clear
                    .frame(width: 1, height: 1)
                    .gridCellUnsizedAxes([.horizontal, .vertical])
                    .accessibilityHidden(true)
                
                Picker(selection: $documentConflictOption) {
                    ForEach(DocumentConflictOption.allCases, id: \.self) {
                        Text($0.label)
                    }
                } label: {
                    EmptyView()
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                .accessibilityLabeledPair(role: .content, id: "documentConflictOption", in: self.accessibility)
            }
            
            if self.hasLongImportAndExportLabel {
                GridRow {
                    Text("Settings import & export:", tableName: "GeneralSettings")
                        .accessibilityLabeledPair(role: .label, id: "settingsPorting", in: self.accessibility)
                        .gridCellColumns(2)
                }.padding(.bottom, -10)
            }
            
            GridRow {
                if self.hasLongImportAndExportLabel {
                    Color.clear
                        .frame(width: 1, height: 1)
                        .gridCellUnsizedAxes([.horizontal, .vertical])
                        .accessibilityHidden(true)
                } else {
                    Text("Settings import & export:", tableName: "GeneralSettings")
                        .gridColumnAlignment(.trailing)
                        .accessibilityLabeledPair(role: .label, id: "settingsPorting", in: self.accessibility)
                }
                
                VStack(alignment: .leading) {
                    Toggle(isOn: $syncsSettings) {
                        Text("Keep a copy in iCloud", tableName: "GeneralSettings",
                             comment: "verb; checkbox; refer to Apple’s translation of “Keep a copy”")
                        Text("Store a copy of these settings for other devices to import.", tableName: "GeneralSettings")
                    }
                    if let error = CloudSettingsManager.shared.error {
                        Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
                            .symbolVariant(.fill)
                            .symbolRenderingMode(.multicolor)
                            .foregroundStyle(.secondary)
                            .controlSize(.small)
                            .padding(.leading, 20)
                    }
                    
                    HStack {
                        Button(.init("Action.export.ellipsis.label", defaultValue: "Export…")) {
                            self.isSettingsExporterPresented.toggle()
                        }
                        SettingsImportMenu()
                    }
                }
                .accessibilityLabeledPair(role: .content, id: "settingsPorting", in: self.accessibility)
                .sheet(isPresented: $isSettingsExporterPresented) {
                    ExportSettingsView(includedTypes: PortableSettingsDocument.exportableSettings)
                        .scenePadding()
                        .frame(width: 420)
                        .presentationSizing(.fitted)
                }
            }
            
            GridRow {
                Text("Dialog warnings:", tableName: "GeneralSettings")
                    .gridColumnAlignment(.trailing)
                    .accessibilityLabeledPair(role: .label, id: "dialogWarnings", in: self.accessibility)
                
                Button(.init("Manage Warnings…", table: "GeneralSettings", comment: "verb; button")) {
                    self.isWarningsSettingPresented.toggle()
                }
                .accessibilityLabeledPair(role: .content, id: "dialogWarnings", in: self.accessibility)
                .sheet(isPresented: $isWarningsSettingPresented) {
                    WarningsSettingView()
                        .scenePadding()
                }
            }
            
            if let updater {
                Divider()
                UpdaterView(updater: updater)
            }
            
            HStack {
                Spacer()
                HelpLink(anchor: "settings_general")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: SettingsPane.width)
    }
    
    
    /// Whether the localized import and export label needs its own row.
    private var hasLongImportAndExportLabel: Bool {
        
        self.locale.language.languageCode.map([.german, .french, .hungarian, .spanish].contains) == true
    }
}


private struct SettingsImportMenu: View {
    
    @State private var importingSettings: PortableSettingsDocument?
    @State private var importingCloudArchiveURL: URL?
    @State private var cloudArchives: [CloudSettingsManager.Archive]?
    @State private var cloudArchivesError: any Error?
    @State private var error: any Error?
    
    @State private var isImporterPresented = false
    @State private var isCopiesManagerPresented = false
    
    
    var body: some View {
        
        HStack {
            Menu(.init("Action.import.ellipsis.label", defaultValue: "Import…")) {
                self.menuItems
            } primaryAction: {
                self.isImporterPresented = true
            }
            .menuStyle(.button)
            .menuOrder(.fixed)
            .accessibilityRepresentation {
                HStack {
                    Button(.init("Action.import.ellipsis.label", defaultValue: "Import…")) {
                        self.isImporterPresented = true
                    }
                    Menu(.init("Import From", table: "GeneralSettings", comment: "verb; accessibility menu title")) {
                        self.menuItems
                    }
                    .menuStyle(.button)
                    .menuOrder(.fixed)
                }
            }
            .disabled(self.importingCloudArchiveURL != nil)
            .task(id: CloudSettingsManager.shared.ubiquityIdentityToken as? NSObject) {
                await self.observeCloudArchives()
            }
            .task(id: self.importingCloudArchiveURL) {
                await self.loadCloudArchive()
            }
            
            if self.importingCloudArchiveURL != nil {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .fileImporter(isPresented: $isImporterPresented, allowedContentTypes: [.cotSettings]) { result in
            switch result {
                case .success(let url):
                    let accessing = url.startAccessingSecurityScopedResource()
                    defer {
                        if accessing { url.stopAccessingSecurityScopedResource() }
                    }
                    
                    do {
                        self.importingSettings = try PortableSettingsDocument(contentsOf: url)
                    } catch {
                        self.error = error
                    }
                case .failure(let error):
                    self.error = error
            }
        }
        .fileDialogMessage(.init("Choose a CotEditor settings archive to import.", table: "SettingsPorting"))
        .fileDialogConfirmationLabel(.init("Action.import.label", defaultValue: "Import"))
        .sheet(item: $importingSettings) { document in
            ImportSettingsView(document: document)
                .scenePadding()
                .frame(width: 420)
                .presentationSizing(.fitted)
        }
        .sheet(isPresented: $isCopiesManagerPresented) {
            CloudSettingsCopiesView(archives: $cloudArchives, loadingError: self.cloudArchivesError)
                .id(CloudSettingsManager.shared.ubiquityIdentityToken as? NSObject)
                .scenePadding()
                .frame(width: 420)
                .presentationSizing(.fitted)
        }
        .alert(error: $error)
    }
    
    
    /// The menu items shared by the split button and its accessibility representation.
    @ViewBuilder private var menuItems: some View {
        
        if let cloudArchivesError {
            Text(cloudArchivesError.localizedDescription)
        } else if let cloudArchives {
            if cloudArchives.isEmpty {
                Text("No Settings Copies in iCloud", tableName: "GeneralSettings", comment: "message; menu item")
            }
            ForEach(cloudArchives.sortedBySource) { archive in
                Button {
                    self.importingCloudArchiveURL = archive.url
                } label: {
                    let secondaryLabel = if let info = archive.info {
                        "\(info.date.formatted(date: .abbreviated, time: .omitted)) (iCloud)"
                    } else {
                        "(iCloud)"
                    }
                    Text(AttributedString(archive.displayName + " ") +
                         AttributedString(secondaryLabel, attributes: .init().foregroundColor(.secondary)))
                }
            }
        } else {
            Text("Loading Settings Copies from iCloud…", tableName: "GeneralSettings", comment: "message; menu item")
        }
        
        Divider()
        
        if self.cloudArchives?.isEmpty == false {
            Button(.init("Manage Copies in iCloud…", table: "GeneralSettings", comment: "verb; menu item")) {
                self.isCopiesManagerPresented = true
            }
        }
        Button(.init("Choose Settings Archive…", table: "GeneralSettings", comment: "verb; menu item")) {
            self.isImporterPresented = true
        }
    }
    
    
    /// Updates the cloud archive menu while the view is visible.
    private func observeCloudArchives() async {
        
        guard !Task.isCancelled else { return }
        
        self.cloudArchives = nil
        self.cloudArchivesError = nil
        self.importingCloudArchiveURL = nil
        
        do {
            for try await archives in CloudSettingsManager.shared.archives() {
                guard !Task.isCancelled else { return }
                self.cloudArchives = archives
            }
        } catch {
            guard !Task.isCancelled else { return }
            self.cloudArchivesError = error
        }
    }
    
    
    /// Loads the selected cloud archive and presents the existing settings selection sheet.
    private func loadCloudArchive() async {
        
        guard let url = self.importingCloudArchiveURL else { return }
        
        // -> The account can change before SwiftUI cancels this task.
        let identity = CloudSettingsManager.shared.ubiquityIdentityToken as? NSObject
        
        let result = await Result { try await CloudSettingsManager.shared.load(from: url) }
        
        guard
            !Task.isCancelled,
            identity == CloudSettingsManager.shared.ubiquityIdentityToken as? NSObject,
            self.importingCloudArchiveURL == url
        else { return }
        
        self.importingCloudArchiveURL = nil
        switch result {
            case .success(let document):
                self.importingSettings = document
            case .failure(CloudSettingsError.archiveNotFound):
                self.cloudArchives?.removeAll { $0.url == url }
                self.error = CloudSettingsError.archiveNotFound
            case .failure(let error):
                self.error = error
        }
    }
}


private struct UpdaterView<Updater: NSObject & GeneralSettingsView.Updater>: View {
    
    var updater: Updater
    
    @AppStorage(.checksUpdatesForBeta) private var checksUpdatesForBeta: Bool
    
    @State private var enableAutomaticUpdateChecks: Bool = true
    
    
    var body: some View {
        
        GridRow {
            Text("Software update:", tableName: "GeneralSettings")
                .gridColumnAlignment(.trailing)
            
            VStack(alignment: .leading) {
                Toggle(.init("Check for updates automatically", table: "GeneralSettings", comment: "verb; checkbox"),
                       isOn: Binding(get: { self.enableAutomaticUpdateChecks },
                                     set: { self.updater.automaticallyChecksForUpdates = $0 }))
                
                VStack(alignment: .leading, spacing: 2) {
                    Toggle(.init("Update to prereleases when available", table: "GeneralSettings", comment: "verb; checkbox"),
                           isOn: $checksUpdatesForBeta)
                    
                    if Bundle.main.version!.isPrerelease {
                        Text("Regardless of this setting, new prereleases are always included while you’re using a prerelease.", tableName: "GeneralSettings")
                            .foregroundStyle(.secondary)
                            .controlSize(.small)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 20)
                    }
                }
            }
        }
        .onReceive(self.updater.publisher(for: \.automaticallyChecksForUpdates)) {
            self.enableAutomaticUpdateChecks = $0
        }
        .onChange(of: self.checksUpdatesForBeta) {
            self.updater.resetUpdateCycleAfterShortDelay()
        }
    }
}


private struct WarningsSettingView: View {
    
    @Environment(\.dismiss) private var dismiss
    
    @AppStorage(.suppressesInconsistentLineEndingAlert) private var suppressesInconsistentLineEndingAlert: Bool
    
    
    var body: some View {
        
        VStack {
            Form {
                Text("Suppress the following warnings:", tableName: "GeneralSettings")
                Toggle(.init("Inconsistent line endings", table: "GeneralSettings", comment: "checkbox"), isOn: $suppressesInconsistentLineEndingAlert)
            }
            
            HStack {
                HelpLink(anchor: "howto_manage_warnings")
                Spacer()
                Button(.done) {
                    self.dismiss()
                }.keyboardShortcut(.defaultAction)
            }.padding(.top)
        }
        .fixedSize()
    }
}


private extension NoDocumentOnLaunchOption {
    
    var label: LocalizedStringResource {
        
        switch self {
            case .untitledDocument:
                .init("NoDocumentOnLaunchOption.untitledDocument.label",
                      defaultValue: "Create New Document",
                      table: "GeneralSettings",
                      comment: "verb; menu item")
            case .openPanel:
                .init("NoDocumentOnLaunchOption.openPanel.label",
                      defaultValue: "Show Open Dialog",
                      table: "GeneralSettings",
                      comment: "verb; menu item")
            case .none:
                .init("NoDocumentOnLaunchOption.none.label",
                      defaultValue: "Do Nothing",
                      table: "GeneralSettings",
                      comment: "verb; menu item")
        }
    }
}


private extension DocumentConflictOption {
    
    var label: LocalizedStringResource {
        
        switch self {
            case .ignore:
                .init("DocumentConflictOption.ignore.label",
                      defaultValue: "Keep CotEditor’s version",
                      table: "GeneralSettings",
                      comment: "verb; button; version refers to the document’s contents")
            case .notify:
                .init("DocumentConflictOption.notify.label",
                      defaultValue: "Ask how to resolve",
                      table: "GeneralSettings",
                      comment: "verb; button")
            case .revert:
                .init("DocumentConflictOption.revert.label",
                      defaultValue: "Update to modified version",
                      table: "GeneralSettings",
                      comment: "verb; button; version refers to the document’s contents")
        }
    }
}


// MARK: - Preview

@MainActor private final class MockUpdater: NSObject, GeneralSettingsView.Updater {
    
    @objc dynamic var automaticallyChecksForUpdates = true
    
    func resetUpdateCycleAfterShortDelay() { }
}


#Preview {
    GeneralSettingsView(updater: nil)
        .scenePadding()
}

#Preview("with Sparkle") {
    GeneralSettingsView(updater: MockUpdater())
        .scenePadding()
}

#Preview("Warnings Setting") {
    WarningsSettingView()
        .scenePadding()
}
