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
    
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
                            .padding(.top, 30)
                            .padding(.horizontal, 35)
                            .padding(.bottom, 60)
                            .scenePadding(.horizontal)
                            .containerRelativeFrame(.horizontal)
                            // avoid unhiding the decorative images on the current page
                            .accessibilityHidden(true, isEnabled: release.id != self.current)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $selection)
            .scrollIndicators(.never)
            .accessibilityScrollAction { edge in
                // scrolling to the next page passes `.leading`, the edge the content moves toward
                let offset = switch edge {
                    case .leading: 1
                    case .trailing: -1
                    default: 0
                }
                
                guard offset != 0, let release = self.release(offset: offset) else { return }
                
                self.selection = release.id
            }
            .overlay(alignment: .leading) {
                if let release = self.release(offset: -1) {
                    Button(.init("Previous", table: "WhatsNew", comment: "button"), systemImage: "chevron.compact.backward") {
                        self.selection = release.id
                    }
                    .buttonStyle(PageButtonStyle())
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    .padding(.horizontal, 14)
                }
            }
            .overlay(alignment: .trailing) {
                if let release = self.release(offset: 1) {
                    Button(.init("Next", table: "WhatsNew", comment: "button"), systemImage: "chevron.compact.forward") {
                        self.selection = release.id
                    }
                    .buttonStyle(PageButtonStyle())
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .padding(.horizontal, 14)
                }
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
        .animation(self.reduceMotion ? nil : .default, value: self.selection)
        .focusScope(self.namespace)
        .scenePadding(.vertical)
        .frame(width: 470)
        .background {
            Image(systemName: "gearshape.2")
                .font(.system(size: 750, weight: .ultraLight))
                .rotationEffect(.degrees(180))
                .opacity(0.025)
                .background()
                .accessibilityHidden(true)
        }
    }
    
    
    /// Returns the release at the given distance from the current page.
    ///
    /// - Parameters:
    ///   - offset: The number of pages from the current page. A negative value goes backward.
    /// - Returns: A release, or `nil` if no page exists there.
    private func release(offset: Int) -> FeatureRelease? {
        
        guard let index = self.releases.firstIndex(where: { $0.id == self.current }) else { return nil }
        
        return self.releases[safe: index + offset]
    }
}


private struct ReleaseView: View {
    
    var release: FeatureRelease
    
    
    var body: some View {
        
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline) {
                Text("What’s New in CotEditor \(self.release.version, format: .version(part: .minor))", tableName: "WhatsNew", comment: "%@ is version number")
                    .fontWeight(.bold)
                    .accessibilityAddTraits(.isHeader)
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
                            .accessibilityAddTraits(.isHeader)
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


private struct PageButtonStyle: ButtonStyle {
    
    func makeBody(configuration: Configuration) -> some View {
        
        configuration.label
            .font(.system(size: 22))
            .foregroundStyle(.secondary)
            .frame(width: 16, height: 60)
            .background(configuration.isPressed ? .quaternary : .quinary, in: .rect(cornerRadius: 6))
            .contentShape(.rect(cornerRadius: 6))
            .labelStyle(.iconOnly)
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
