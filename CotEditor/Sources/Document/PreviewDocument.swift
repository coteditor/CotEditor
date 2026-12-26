//
//  PreviewDocument.swift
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

import AppKit
import QuickLookUI
import AVFoundation
import DocumentFile
import URLUtils

protocol FileContentAttributes: Sendable, Equatable { }


@Observable final class PreviewDocument: DataDocument {
    
    // MARK: Public Properties
    
    private(set) var isAlias = false
    private(set) var isFolderAlias = false
    
    private(set) var previewSize: CGSize?
    private(set) var contentAttributes: any FileContentAttributes?
    
    
    // MARK: Document Methods
    
    override nonisolated static var autosavesInPlace: Bool {
        
        true
    }
    
    
    override nonisolated var fileURL: URL? {
        
        // make the inherited property observable
        get {
            self.access(keyPath: \PreviewDocument.fileURL)
            return super.fileURL
        }
        
        set {
            self.withMutation(keyPath: \PreviewDocument.fileURL) {
                super.fileURL = newValue
            }
        }
    }
    
    
    override nonisolated func read(from url: URL, ofType typeName: String) throws {
        
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
        let fileAttributes = FileAttributes(dictionary: attributes)
        let isAlias = try url.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile == true
        let destinationURL = isAlias ? try? URL(resolvingAliasFileAt: url) : nil
        let isFolderAlias = (try? destinationURL?.isDirectory) == true
        let imageRep = isAlias ? nil : NSImageRep(contentsOf: url)
        let previewSize = imageRep?.size
        let contentAttributes: any FileContentAttributes? = if isAlias {
            LinkFileAttributes(destinationURL: destinationURL)
        } else if let attributes = imageRep?.attributes, !attributes.dotsPerInch.isZero {
            attributes
        } else {
            nil
        }
        
        DispatchQueue.syncOnMain {
            self.fileAttributes = fileAttributes
            self.isAlias = isAlias
            self.isFolderAlias = isFolderAlias
            self.previewSize = previewSize
            self.contentAttributes = contentAttributes
        }
        
        guard !isAlias, imageRep == nil, let type = UTType(typeName) else { return }
        
        // load media attributes asynchronously
        // -> Discard the result if the file has been reloaded in the meantime.
        if type.conforms(to: .movie) {
            Task {
                guard let attributes = try? await AVURLAsset(url: url).movieAttributes else { return }
                
                await MainActor.run {
                    guard self.fileAttributes == fileAttributes else { return }
                    
                    self.previewSize = attributes.dimensions
                    self.contentAttributes = attributes
                }
            }
            
        } else if type.conforms(to: .audio) {
            Task {
                guard let attributes = try? await AVURLAsset(url: url).audioAttributes else { return }
                
                await MainActor.run {
                    guard self.fileAttributes == fileAttributes else { return }
                    
                    self.contentAttributes = attributes
                }
            }
        }
    }
    
    
    // MARK: File Presenter Methods
    
    override nonisolated func presentedItemDidChange() {
        
        // reload the file if changed
        // -> The default implementation ignores changes made without file coordination (2026-12, macOS 27.3).
        self.continueAsynchronousWorkOnMainActor {
            guard
                let fileURL = self.fileURL,
                let fileType = self.fileType,
                let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path(percentEncoded: false)),
                FileAttributes(dictionary: attributes) != self.fileAttributes
            else { return }
            
            try? self.revert(toContentsOf: fileURL, ofType: fileType)
        }
    }
    
    
    // MARK: Public Methods
    
    /// Opens the file targeted by this document when it represents an alias.
    ///
    /// This method assumes the document URL points to an alias file.
    func openLinkedFile() {
        
        assert(self.isAlias)
        
        guard
            let fileURL = self.fileURL
        else { return assertionFailure() }
        
        var destinationURL: URL
        do {
            destinationURL = try URL(resolvingAliasFileAt: fileURL)
            try destinationURL.grantAccess(isDirectory: self.isFolderAlias)
        } catch is CancellationError {
            return
        } catch {
            NSApp.presentError(error)
            return
        }
        
        NSDocumentController.shared.openDocument(withContentsOf: destinationURL, display: true) { _, _, error in
            if let error {
                NSApp.presentError(error)
            }
        }
    }
}


// MARK: QLPreviewItem Protocol

// -> Quick Look can access the item from a background thread.
extension PreviewDocument: QLPreviewItem {
    
    nonisolated var previewItemURL: URL! {
        
        self.fileURL
    }
    
    
    nonisolated var previewItemTitle: String! {
        
        self.fileURL?.lastPathComponent
    }
}
