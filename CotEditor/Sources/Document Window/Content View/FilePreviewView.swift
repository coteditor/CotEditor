//
//  FilePreviewView.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2024-09-02.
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
import QuickLookUI
import DocumentFile

struct FilePreviewView: View {
    
    var item: PreviewDocument
    
    
    var body: some View {
        
        ScrollView {
            self.contentView
                .scenePadding()
                .frame(maxWidth: .infinity)
                .containerRelativeFrame(.vertical)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(.thickMaterial)
    }
    
    
    /// The content view.
    @ContentBuilder private var contentView: some View {
        
        VStack {
            QuickLookView(item: self.item)
                .id(self.item.fileAttributes?.modificationDate)  // recreate to reload the changed file
                .frame(maxWidth: self.item.previewSize?.width, maxHeight: self.item.previewSize?.height, alignment: .center)
            Text(self.item.previewItemTitle)
                .fontWeight(.medium)
                .foregroundStyle(.secondary)
            
            HStack(spacing: 12) {
                if self.item.isAlias {
                    Button(.init("Show in Finder", table: "Document", comment: "verb; button")) {
                        let url = (self.item.contentAttributes as? LinkFileAttributes)?.destinationURL ?? self.item.previewItemURL!
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                    
                    if self.item.isFolderAlias {
                        Button(.init("Open in New Window", table: "Document", comment: "verb; button")) {
                            self.item.openLinkedFile()
                        }
                    } else {
                        Button(.init("Open Original", table: "Document",
                                     comment: "verb; button; “Original” refers to the target of an alias/symlink in macOS. Refer to Apple’s translation in the Finder.")) {
                            let menuItem = NSMenuItem()
                            menuItem.representedObject = self.item.previewItemURL
                            NSApp.sendAction(#selector(DirectoryDocument.openOriginalDocumentAsPlainText), to: nil, from: menuItem)
                        }
                    }
                    
                } else {
                    OpenWithExternalEditorMenu(url: self.item.previewItemURL)
                    
                    Button(.init("Open as Plain Text", table: "Document", comment: "verb; button")) {
                        let menuItem = NSMenuItem()
                        menuItem.representedObject = self.item.previewItemURL
                        NSApp.sendAction(#selector(DirectoryDocument.openDocumentAsPlainText), to: nil, from: menuItem)
                    }
                }
            }
            .fixedSize()
            .padding(.top)
            
            Form {
                LabeledContent(.init("Kind", table: "Document")) {
                    if let type = self.item.fileType, let typeName = UTType(type)?.localizedDescription {
                        Text(typeName)
                    } else {
                        Text(.unknown)
                            .italic()
                            .foregroundStyle(.secondary)
                            .textSelection(.disabled)
                    }
                }
                
                switch self.item.contentAttributes {
                    case let attributes as LinkFileAttributes:
                        LinkFileAttributesView(attributes: attributes)
                    case let attributes as ImageAttributes:
                        ImageAttributesView(attributes: attributes)
                    case let attributes as MovieAttributes:
                        MovieAttributesView(attributes: attributes)
                    case let attributes as AudioAttributes:
                        AudioAttributesView(attributes: attributes)
                    default:
                        EmptyView()
                }
            }
            .monospacedDigit()
            .formStyle(.grouped)
            .frame(maxWidth: 400)
            .accessibilityLabel(.init("Information", table: "Document", comment: "accessibility label"))
        }
    }
}


private struct QuickLookView: NSViewRepresentable {
    
    typealias NSViewType = QLPreviewView
    
    var item: any QLPreviewItem
    
    
    func makeNSView(context: Context) -> QLPreviewView {
        
        let view = QLPreviewView(frame: .zero, style: .compact) ?? QLPreviewView()
        view.shouldCloseWithWindow = false
        
        return view
    }
    
    
    func updateNSView(_ nsView: QLPreviewView, context: Context) {
        
        if nsView.previewItem !== self.item {
            nsView.previewItem = self.item
        }
    }
    
    
    static func dismantleNSView(_ nsView: QLPreviewView, coordinator: ()) {
        
        nsView.close()
    }
    
    
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: QLPreviewView, context: Context) -> CGSize? {
        
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 512, height: 512))
    }
}


// MARK: - File Attributes Views

struct LinkFileAttributesView: View {
    
    var attributes: LinkFileAttributes
    
    
    var body: some View {
        
        LabeledContent(.init("Original", table: "Document", comment: "label for the original path of alias/symlink; refer to Apple’s translation in the Finder")) {
            if let url = self.attributes.destinationURL {
                Text(url, format: .url.scheme(.never))
                    .multilineTextAlignment(.leading)
            } else {
                Text.none
            }
        }
    }
}


struct ImageAttributesView: View {
    
    var attributes: ImageAttributes
    
    
    var body: some View {
        
        LabeledContent(.init("Dimensions", table: "Document"),
                       value: self.attributes.dimensions.formatted)
        LabeledContent(.init("Image DPI", table: "Document", comment: "refer to Apple’s translation"),
                       value: String(localized: "\(self.attributes.dotsPerInch, format: .number) pixels/inch", table: "Document"))
        if let colorSpace = self.attributes.colorSpace {
            LabeledContent(.init("Color space", table: "Document", comment: "refer to Apple’s translation"),
                           optional: colorSpace.colorSpaceModel.localizedName)
            LabeledContent(.init("Color profile", table: "Document", comment: "refer to Apple’s translation"),
                           optional: colorSpace.localizedName)
        }
    }
}


struct MovieAttributesView: View {
    
    var attributes: MovieAttributes
    
    
    var body: some View {
        
        LabeledContent(.init("Dimensions", table: "Document"),
                       value: self.attributes.dimensions.formatted)
        LabeledContent(.init("Duration", table: "Document"),
                       value: self.attributes.duration,
                       format: .time(pattern: self.attributes.duration.naturalPattern))
    }
}


struct AudioAttributesView: View {
    
    var attributes: AudioAttributes
    
    
    var body: some View {
        
        LabeledContent(.init("Duration", table: "Document"),
                       value: self.attributes.duration,
                       format: .time(pattern: self.attributes.duration.naturalPattern))
    }
}


// MARK: - External Editor Menu

private struct OpenWithExternalEditorMenu: View {
    
    var url: URL
    
    @State private var isFileBrowserPresented = false
    @State private var error: any Error?
    
    
    var body: some View {
        
        Menu(.init("Open with External Editor", table: "Document")) {
            let (defaultEditor, remainingEditors, duplicateNames) = self.editors
            
            if let editor = defaultEditor {
                EditorButton(editor: editor, includesVersion: duplicateNames.contains(editor.displayName), isDefault: true) {
                    self.openURL(with: editor.url)
                }
                Divider()
            }
            
            ForEach(remainingEditors, id: \.url) { editor in
                EditorButton(editor: editor, includesVersion: duplicateNames.contains(editor.displayName)) {
                    self.openURL(with: editor.url)
                }
            }
            
            Divider()
            Button(.init("Other…", table: "Document")) {
                self.isFileBrowserPresented = true
            }
            
        } primaryAction: {
            NSWorkspace.shared.open(self.url)
        }
        .fileImporter(isPresented: $isFileBrowserPresented, allowedContentTypes: [.application]) { result in
            switch result {
                case .success(let url):
                    self.openURL(with: url)
                case .failure(let error):
                    self.error = error
            }
        }
        .fileDialogDefaultDirectory(.applicationDirectory)
        .alert(error: $error)
    }
    
    
    /// The default external editor, the remaining editors sorted by display name, and their duplicate names.
    private var editors: (defaultEditor: Editor?, remainingEditors: [Editor], duplicateNames: Set<String>) {
        
        let urls = NSWorkspace.shared.urlsForApplications(toOpen: self.url)
        let defaultURL = urls.first
        let editors = urls
            .filter { $0 != Bundle.main.bundleURL }
            .map(Editor.init(url:))
        let duplicateNames = Dictionary(grouping: editors, by: \.displayName)
            .filter { $0.value.count > 1 }
            .keys
        
        let defaultEditor = editors.first { $0.url == defaultURL }
        let remainingEditors = editors
            .filter { $0.url != defaultURL }
            .sorted(using: KeyPathComparator(\.displayName, comparator: .localizedStandard))
        
        return (defaultEditor, remainingEditors, Set(duplicateNames))
    }
    
    
    private struct EditorButton: View {
        
        var editor: Editor
        var includesVersion: Bool = false
        var isDefault: Bool = false
        var action: () -> Void
        
        
        var body: some View {
            
            Button(action: self.action) {
                Label {
                    Text(self.title)
                } icon: {
                    Image(nsImage: self.editor.icon)
                }
                .labelStyle(.titleAndIcon)
            }
        }
        
        
        /// The Attributed title to display.
        private var title: AttributedString {
            
            var title = AttributedString(self.editor.displayName)
            if self.isDefault {
                title += AttributedString(String(localized: " (default)", table: "Document",
                                                 comment: "suffix added to the app name of the default external editor"),
                                          attributes: .init().foregroundColor(.secondary))
            }
            if self.includesVersion, let version = self.editor.version, !version.isEmpty {
                title += AttributedString(" (\(version))", attributes: .init().foregroundColor(.secondary))
            }
            
            return title
        }
    }
    
    
    private struct Editor {
        
        var url: URL
        var displayName: String
        var icon: NSImage
        
        var version: String?  { Bundle(url: self.url)?.shortVersion }
        
        
        init(url: URL) {
            
            self.url = url
            self.displayName = FileManager.default.displayName(atPath: url.path).replacing(/\.app$/, with: "")
            self.icon = NSWorkspace.shared.icon(forFile: url.path)
            self.icon.size = NSSize(width: 16, height: 16)
        }
    }
    
    
    /// Opens the file with the application at the given URL.
    ///
    /// - Parameter applicationURL: The URL of the application to open with.
    private func openURL(with applicationURL: URL) {
        
        NSWorkspace.shared.open([self.url], withApplicationAt: applicationURL, configuration: NSWorkspace.OpenConfiguration())
    }
}


// MARK: - Extensions

private extension CGSize {
    
    /// The human-readable representation.
    var formatted: String {
        
        let hairSpace = "\u{200A}"
        
        return "\(Int(self.width))\(hairSpace)×\(hairSpace)\(Int(self.height))"
    }
}


private extension Duration {
    
    /// The natural format pattern based on the length.
    var naturalPattern: TimeFormatStyle.Pattern {
        
        (self.components.seconds >= 60 * 60) ? .hourMinuteSecond : .minuteSecond
    }
}


// MARK: - Preview

#Preview {
    let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")!
    let item = try! PreviewDocument(contentsOf: url, ofType: UTType.icns.identifier)
    
    FilePreviewView(item: item)
}

#Preview("ImageAttributesView") {
    ImageAttributesView(attributes: ImageAttributes(dimensions: .init(width: 1024, height: 900),
                                                    dotsPerInch: 72,
                                                    colorSpace: .extendedGenericGamma22Gray))
    
    ImageAttributesView(attributes: ImageAttributes(dimensions: .init(width: 0, height: 0),
                                                    dotsPerInch: 0.5))
}
