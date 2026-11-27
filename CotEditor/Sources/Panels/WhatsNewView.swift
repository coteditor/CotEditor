//
//  WhatsNewView.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2024-05-10.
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
import SemanticVersioning

struct WhatsNewView: View {
    
    var releases: [FeatureRelease]
    
    @Environment(\.dismiss) private var dismiss
    
    @Namespace private var namespace
    
    @State private var selection: FeatureRelease.ID?
    
    private var current: FeatureRelease.ID?  { self.selection ?? self.releases.first?.id }
    
    
    var body: some View {
        
        VStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(self.releases) { release in
                        ReleaseView(release: release)
                            .padding(30)
                            .scenePadding(.horizontal)
                            .containerRelativeFrame(.horizontal)
                            .accessibilityHidden(release.id != self.current)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $selection)
            .scrollIndicators(.never)
            .accessibilityScrollAction { edge in
                guard let index = self.releases.firstIndex(where: { $0.id == self.current }) else { return }
                
                // scrolling to the next page passes `.leading`, the edge the content moves toward
                let newIndex = switch edge {
                    case .leading: index + 1
                    case .trailing: index - 1
                    default: index
                }
                
                guard newIndex != index, self.releases.indices.contains(newIndex) else { return }
                
                self.selection = self.releases[newIndex].id
            }
            
            if self.releases.count > 1 {
                PageIndicator(releases: self.releases,
                              selection: Binding(get: { self.current }, set: { self.selection = $0 }))
                .padding(.bottom, 16)
            }
            
            HStack {
                Button {
                    NSHelpManager.shared.openHelpAnchor("releasenotes", inBook: Bundle.main.helpBookName)
                } label: {
                    Text("Release Notes", tableName: "WhatsNew", comment: "noun; button")
                        .frame(minWidth: 110)
                }
                .glassEffect()
                
                Spacer()
                Button {
                    self.dismiss()
                } label: {
                    Text("Continue", tableName: "WhatsNew", comment: "verb; button")
                        .frame(minWidth: 110)
                }
                .prefersDefaultFocus(in: self.namespace)
                .keyboardShortcut(.defaultAction)
                .glassEffect()
            }
            .controlSize(.extraLarge)
            .scenePadding(.horizontal)
        }
        .animation(.default, value: self.selection)
        .focusScope(self.namespace)
        .scenePadding(.vertical)
        .frame(width: 460)
        .background {
            Image(systemName: "gearshape.2")
                .font(.system(size: 750, weight: .ultraLight))
                .rotationEffect(.degrees(180))
                .opacity(0.025)
                .background()
                .accessibilityHidden(true)
        }
    }
}


private struct ReleaseView: View {
    
    var release: FeatureRelease
    
    
    var body: some View {
        
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline) {
                Text("What’s New in CotEditor \(self.release.version, format: .version(part: .minor))", tableName: "WhatsNew", comment: "%@ is version number")
                    .fontWeight(.bold)
                    .accessibilityHeading(.h1)
                
                if let version = Bundle.main.version, version < self.release.version, let prerelease = version.prerelease {
                    Text(prerelease.label)
                        .font(.system(size: 16, weight: .medium, design: .rounded))
                        .kerning(0.5)
                        .padding(.vertical, 1)
                        .padding(.horizontal, 5)
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke())
                        .foregroundStyle(.tint)
                }
            }
            .font(.system(size: 18))
            .padding(.vertical, 8)
            
            ForEach(self.release.features, id: \.self) { feature in
                HStack(alignment: .top, spacing: 20) {
                    feature.image
                        .symbolRenderingMode(.hierarchical)
                        .font(.system(size: 28))
                        .foregroundStyle(.tint)
                        .symbolColorRenderingMode(.gradient)
                        .frame(width: 32, alignment: .center)
                        .accessibilityHidden(true)
                        .padding(.top, 8)
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text(feature.label)
                            .font(.system(size: 13, weight: .semibold))
                            .accessibilityHeading(.h2)
                        
                        HStack(alignment: .bottom) {
                            Text(feature.description)
                                .font(.body)
                                .lineSpacing(1.1)
                                .foregroundStyle(.secondary)
                            
                            if let anchor = feature.helpAnchor {
                                Spacer(minLength: 0)
                                HelpLink(anchor: anchor)
                                    .controlSize(.small)
                            }
                        }
                        
                        feature.supplementalView
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}


private struct PageIndicator: View {
    
    var releases: [FeatureRelease]
    
    @Binding var selection: FeatureRelease.ID?
    
    
    var body: some View {
        
        HStack(spacing: 8) {
            ForEach(self.releases) { release in
                Button {
                    self.selection = release.id
                } label: {
                    Circle()
                        .fill(release.id == self.selection ? .primary : .tertiary)
                        .frame(width: 7, height: 7)
                        .padding(2)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(.init(release.version, format: .version(part: .minor)))
            }
        }
        .accessibilityRepresentation {
            Picker(.init("Version", table: "WhatsNew", comment: "noun; label"), selection: $selection) {
                ForEach(self.releases) { release in
                    Text(release.version, format: .version(part: .minor))
                        .tag(release.id, includeOptional: true)
                }
            }
            .pickerStyle(.radioGroup)
            .horizontalRadioGroupLayout()
            .labelsHidden()
        }
    }
}


private extension NewFeature {
    
    @MainActor @ContentBuilder var supplementalView: some View {
        
        switch self {
            default:
                EmptyView()
        }
    }
}


private extension Version.Prerelease {
    
    var label: String {
        
        switch self {
            case .alpha:
                String(localized: "Version.Prerelease.alpha.label", defaultValue: "Alpha", table: "WhatsNew")
            case .beta:
                String(localized: "Version.Prerelease.beta.label", defaultValue: "Beta", table: "WhatsNew")
            case .rc:
                String(localized: "Version.Prerelease.rc.label", defaultValue: "RC", table: "WhatsNew")
            case .other(let string):
                string
        }
    }
}


// MARK: - Preview

#Preview {
    WhatsNewView(releases: FeatureRelease.all)
}
