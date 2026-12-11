//
//  NewFeature.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-11-27.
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
import SemanticVersioning

struct FeatureRelease: Identifiable {
    
    // the latest first
    static let all: [Self] = [
        Self(version: Version(7, 3, 0), buildNumber: 870,
             features: [.git, .editorConfig, .sequentialNumbers]),
        Self(version: Version(7, 2, 0), buildNumber: 860,
             features: [.remoteEditing, .copySettingsIniCloud, .textKeyBinding]),
    ]
    
    var version: Version
    var buildNumber: Int
    var features: [NewFeature]
    
    var id: Int  { self.buildNumber }
}


enum NewFeature {
    
    // 7.3.0
    case git
    case editorConfig
    case sequentialNumbers
    
    // 7.2.0
    case remoteEditing
    case copySettingsIniCloud
    case textKeyBinding
}


extension NewFeature {
    
    var image: Image {
        
        switch self {
            case .git:
                Image(systemName: "plusminus.circle")
            case .editorConfig:
                Image(systemName: "doc.badge.gearshape")
            case .sequentialNumbers:
                Image(systemName: "numbers")
                
            case .remoteEditing:
                Image(systemName: "server.rack")
            case .copySettingsIniCloud:
                Image(systemName: "icloud.and.arrow.up")
            case .textKeyBinding:
                Image(systemName: "keyboard")
        }
    }
    
    
    var label: LocalizedStringResource {
        
        switch self {
            case .git:
                .init("NewFeature.git.label",
                      defaultValue: "Git changes at a glance",
                      table: "NewFeature")
            case .editorConfig:
                .init("NewFeature.editorConfig.label",
                      defaultValue: "Each project, its own style",
                      table: "NewFeature")
            case .sequentialNumbers:
                .init("NewFeature.sequentialNumbers.label",
                      defaultValue: "Numbering in a snap",
                      table: "NewFeature")
                
            case .remoteEditing:
                .init("NewFeature.remoteEditing.label",
                      defaultValue: "Edit remote files right on your Mac",
                      table: "NewFeature")
            case .copySettingsIniCloud:
                .init("NewFeature.copySettingsIniCloud.label",
                      defaultValue: "Your settings, one import away",
                      table: "NewFeature")
            case .textKeyBinding:
                .init("NewFeature.textKeyBinding.label",
                      defaultValue: "Your keys, your rules",
                      table: "NewFeature")
        }
    }
    
    
    var description: LocalizedStringResource {
        
        switch self {
            case .git:
                .init("NewFeature.git.description",
                      defaultValue: "See the lines and files you changed since the last commit right in the editor and the file browser.",
                      table: "NewFeature")
            case .editorConfig:
                .init("NewFeature.editorConfig.description",
                      defaultValue: "Indentation, line endings, and more follow the .editorconfig files in your projects.",
                      table: "NewFeature")
            case .sequentialNumbers:
                .init("NewFeature.sequentialNumbers.description",
                      defaultValue: "Add sequential numbers to the selected lines or at each insertion point, formatted just the way you like.",
                      table: "NewFeature")
                
            case .remoteEditing:
                .init("NewFeature.remoteEditing.description",
                      defaultValue: "Open files on a remote computer using `rmate` over SSH, and save your changes straight back.",
                      table: "NewFeature")
            case .copySettingsIniCloud:
                .init("NewFeature.copySettingsIniCloud.description",
                      defaultValue: "Keep an up-to-date copy of your settings in iCloud to import on your other Macs anytime.",
                      table: "NewFeature")
            case .textKeyBinding:
                .init("NewFeature.textKeyBinding.description",
                      defaultValue: "Customize shortcuts for moving the insertion point, selecting, and deleting text, so your fingers feel right at home.",
                      table: "NewFeature")
        }
    }
    
    
    var helpAnchor: String? {
        
        switch self {
            case .git:
                "about_git"
            case .editorConfig:
                "about_editorconfig"
                
            case .remoteEditing:
                "howto_edit_remote"
            case .copySettingsIniCloud:
                "howto_store_settings_in_icloud"
                
            default:
                nil
        }
    }
}
