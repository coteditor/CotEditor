//
//  MultipleReplaceSplitView.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2017-03-17.
//
//  ---------------------------------------------------------------------------
//
//  © 2017-2026 1024jp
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
import OSLog
import Defaults
import TextFind

struct MultipleReplaceSplitView: View {
    
    private let manager: ReplacementManager = .shared
    
    @AppStorage(.selectedMultipleReplaceSettingName) private var selection: String?
    @State private var proxy = MultipleReplaceTableProxy()
    @State private var settingName: String?
    @State private var setting: MultipleReplace = .init()
    @State private var error: SettingFileError?
    
    @State private var settingUpdateObserver: NotificationCenter.ObservationToken?
    
    
    var body: some View {
        
        NavigationSplitView(columnVisibility: .constant(.all)) {
            MultipleReplaceListView(selection: $selection, manager: self.manager, proxy: self.proxy, didReload: self.reloadSelection)
                .environment(\.sidebarRowSize, .medium)
                .navigationSplitViewColumnWidth(min: 80, ideal: 200)
        } detail: {
            if let settingName {
                MultipleReplaceView(settingName: settingName, setting: self.setting, proxy: self.proxy) { name, setting in
                    if name == self.settingName {
                        self.setting = setting
                    }
                    self.save(setting: setting, name: name)
                }
            } else {
                ContentUnavailableView {
                    Label {
                        Text("No definition selected", tableName: "MultipleReplace")
                    } icon: {
                        Image(systemName: "list.bullet.rectangle")
                            .resizable()
                            .scaledToFit()
                            .frame(height: 48)
                    }
                }
            }
        }
        .onChange(of: self.selection, initial: true) { self.reloadSelection() }
        .onAppear {
            self.settingUpdateObserver = NotificationCenter.default.addObserver(of: self.manager, for: DidManagerUpdateSettingMessage.self) { message in
                guard let name = message.change.new, name == self.selection else { return }
                self.reloadSelection()
            }
        }
        .onDisappear {
            self.settingUpdateObserver = nil
        }
        .alert(error: $error)
    }
    
    
    // MARK: Private Methods
    
    /// Saves the given setting as the passed-in name.
    ///
    /// - Parameters:
    ///   - setting: The setting to save.
    ///   - name: The name under which to save the setting.
    private func save(setting: MultipleReplace, name: String) {
        
        do {
            try self.manager.save(setting: setting, name: name)
        } catch {
            Logger.app.error("\(error.localizedDescription)")
        }
    }
    
    
    /// Reloads the selected definition, keeping pending edits if the file is unchanged.
    private func reloadSelection() {
        
        guard let selection else {
            self.settingName = nil
            self.setting = .init()
            return
        }
        
        let isReload = selection == self.settingName
        do {
            let setting = try self.manager.setting(name: selection)
            guard !isReload || setting != self.setting else { return }
            
            self.settingName = selection
            self.setting = setting
            self.error = nil
        } catch {
            self.settingName = nil
            self.setting = .init()
            if self.manager.settingNames.contains(selection) {
                self.error = error
            } else {
                self.selection = nil
            }
        }
        
        if isReload {
            self.proxy.controller?.discardEditing()
        }
    }
}
