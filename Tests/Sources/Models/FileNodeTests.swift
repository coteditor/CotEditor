//
//  FileNodeTests.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-04-12.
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

import Foundation
import Testing
import DocumentFile
@testable import CotEditor

struct FileNodeTests {
    
    @Test func findingNodeSkipsSymbolicLinkToFolder() throws {
        
        let urls = try self.makeDirectoryTree()
        defer { try? FileManager.default.removeItem(at: urls.rootURL) }
        
        let linkURL = urls.rootURL.appending(path: "a link", directoryHint: .notDirectory)
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: urls.folderURL)
        
        let rootNode = FileNode(file: try File(at: urls.rootURL))
        
        #expect(rootNode.node(at: urls.leafURL) != nil)
    }
    
    
    @Test func readOnlyFileInWritableFolderCanBeRenamed() throws {
        
        let urls = try self.makeDirectoryTree()
        defer { try? FileManager.default.removeItem(at: urls.rootURL) }
        
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: urls.leafURL.path(percentEncoded: false))
        
        let rootNode = FileNode(file: try File(at: urls.rootURL))
        let leafNode = try #require(rootNode.node(at: urls.leafURL))
        
        #expect(leafNode.isRenamable)
        #expect(leafNode.isMovable)
    }
    
    
    @Test func renamingFolderUpdatesCachedDescendantURLs() throws {
        
        let urls = try self.makeDirectoryTree()
        defer { try? FileManager.default.removeItem(at: urls.rootURL) }
        
        let rootNode = FileNode(file: try File(at: urls.rootURL))
        let folderNode = try #require(rootNode.node(at: urls.folderURL))
        let childNode = try #require(rootNode.node(at: urls.childFolderURL))
        let leafNode = try #require(rootNode.node(at: urls.leafURL))
        
        folderNode.rename(with: "renamed")
        
        let renamedFolderURL = urls.rootURL.appending(path: "renamed", directoryHint: .isDirectory).standardizedFileURL
        
        #expect(self.path(of: folderNode.file.fileURL) == self.path(of: renamedFolderURL))
        #expect(self.path(of: childNode.file.fileURL) == self.path(of: renamedFolderURL.appending(path: "child", directoryHint: .isDirectory)))
        #expect(self.path(of: leafNode.file.fileURL) == self.path(of: renamedFolderURL.appending(path: "child/leaf.txt", directoryHint: .notDirectory)))
    }
    
    
    @Test func movingFolderUpdatesNestedDescendantURLs() throws {
        
        let urls = try self.makeDirectoryTree()
        defer { try? FileManager.default.removeItem(at: urls.rootURL) }
        
        let rootNode = FileNode(file: try File(at: urls.rootURL))
        let folderNode = try #require(rootNode.node(at: urls.folderURL))
        let destinationNode = try #require(rootNode.node(at: urls.destinationURL))
        let childNode = try #require(rootNode.node(at: urls.childFolderURL))
        let leafNode = try #require(rootNode.node(at: urls.leafURL))
        let movedFolderURL = urls.destinationURL.appending(path: "folder", directoryHint: .isDirectory).standardizedFileURL
        
        folderNode.move(to: destinationNode, fileURL: movedFolderURL)
        
        #expect(folderNode.parent === destinationNode)
        #expect(self.path(of: folderNode.file.fileURL) == self.path(of: movedFolderURL))
        #expect(self.path(of: childNode.file.fileURL) == self.path(of: movedFolderURL.appending(path: "child", directoryHint: .isDirectory)))
        #expect(self.path(of: leafNode.file.fileURL) == self.path(of: movedFolderURL.appending(path: "child/leaf.txt", directoryHint: .notDirectory)))
    }
    
    
    @Test func renamingFolderKeepsReflectingChangesInSubfolder() throws {
        
        let urls = try self.makeDirectoryTree()
        defer { try? FileManager.default.removeItem(at: urls.rootURL) }
        
        let rootNode = FileNode(file: try File(at: urls.rootURL))
        let folderNode = try #require(rootNode.node(at: urls.folderURL))
        let childNode = try #require(rootNode.node(at: urls.childFolderURL))
        _ = childNode.children
        
        let renamedFolderURL = urls.rootURL.appending(path: "renamed", directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: urls.folderURL, to: renamedFolderURL)
        folderNode.rename(with: "renamed")
        
        let newFileURL = renamedFolderURL.appending(path: "child/new.txt", directoryHint: .notDirectory)
        try Data().write(to: newFileURL)
        
        #expect(rootNode.invalidateChildren(at: newFileURL) === childNode)
        #expect(childNode.children?.contains { $0.file.name == "new.txt" } == true)
    }
    
    
    @Test func invalidatingChildrenReflectsItemStartingWithCombiningMark() throws {
        
        let urls = try self.makeDirectoryTree()
        defer { try? FileManager.default.removeItem(at: urls.rootURL) }
        
        let rootNode = FileNode(file: try File(at: urls.rootURL))
        let childNode = try #require(rootNode.node(at: urls.childFolderURL))
        _ = childNode.children
        
        let newFileURL = urls.childFolderURL.appending(path: "\u{0301}new.txt", directoryHint: .notDirectory)
        try Data().write(to: newFileURL)
        
        #expect(rootNode.invalidateChildren(at: newFileURL) === childNode)
    }
    
    
    @Test func renamingOnlyCaseLeavesNoNodeWithOldName() throws {
        
        let rootURL = try FileManager.default.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: rootURL) }
        
        let oldURL = rootURL.appending(path: "readme", directoryHint: .notDirectory)
        let newURL = rootURL.appending(path: "README", directoryHint: .notDirectory)
        try Data().write(to: oldURL)
        
        let rootNode = FileNode(file: try File(at: rootURL))
        let node = try #require(rootNode.node(at: oldURL))
        
        try FileManager.default.moveItem(at: oldURL, to: newURL)
        node.rename(with: "README")
        
        _ = rootNode.invalidateChildren(at: newURL)
        _ = rootNode.invalidateChildren(at: oldURL)
        
        #expect(rootNode.children?.map(\.file.name) == ["README"])
    }
    
    
    @Test func renamingDotFileKeepsHiddenFlag() throws {
        
        let rootURL = try FileManager.default.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: rootURL) }
        
        var oldURL = rootURL.appending(path: ".hidden", directoryHint: .notDirectory)
        let newURL = rootURL.appending(path: "hidden", directoryHint: .notDirectory)
        try Data().write(to: oldURL)
        var resourceValues = URLResourceValues()
        resourceValues.isHidden = true
        try oldURL.setResourceValues(resourceValues)
        
        let rootNode = FileNode(file: try File(at: rootURL))
        let node = try #require(rootNode.node(at: oldURL))
        
        try FileManager.default.moveItem(at: oldURL, to: newURL)
        node.rename(with: "hidden")
        
        #expect(node.file.isHidden)
    }
    
    
    @Test func invalidatingChildrenReplacesNodeWhenFileBecomesFolder() throws {
        
        let urls = try self.makeTypeChangeTree(itemIsDirectory: false)
        defer { try? FileManager.default.removeItem(at: urls.rootURL) }
        
        let rootNode = FileNode(file: try File(at: urls.rootURL))
        let originalNode = try #require(rootNode.node(at: urls.itemURL))
        
        let replacementLeafURL = try self.replaceItem(at: urls.itemURL, withDirectory: true)
        let updatedNode = rootNode.invalidateChildren(at: urls.rootURL.appending(path: "item", directoryHint: .isDirectory))
        
        #expect(updatedNode === rootNode)
        
        let reloadedNode = try #require(rootNode.node(at: urls.itemURL))
        #expect(reloadedNode !== originalNode)
        #expect(reloadedNode.file.isDirectory)
        #expect(rootNode.node(at: replacementLeafURL) != nil)
    }
    
    
    @Test func invalidatingChildrenReplacesNodeWhenFolderBecomesFile() throws {
        
        let urls = try self.makeTypeChangeTree(itemIsDirectory: true)
        defer { try? FileManager.default.removeItem(at: urls.rootURL) }
        
        let rootNode = FileNode(file: try File(at: urls.rootURL))
        let originalNode = try #require(rootNode.node(at: urls.itemURL))
        let originalLeafURL = try #require(urls.leafURL)
        #expect(rootNode.node(at: originalLeafURL) != nil)
        
        try self.replaceItem(at: urls.itemURL, withDirectory: false)
        let updatedNode = rootNode.invalidateChildren(at: urls.rootURL.appending(path: "item", directoryHint: .notDirectory))
        
        #expect(updatedNode === rootNode)
        
        let reloadedNode = try #require(rootNode.node(at: urls.itemURL))
        #expect(reloadedNode !== originalNode)
        #expect(!reloadedNode.file.isDirectory)
        #expect(rootNode.node(at: originalLeafURL) == nil)
    }
    
    
    @Test func invalidatingChildrenKeepsSiblingNodesWhenItemKindChanges() throws {
        
        let urls = try self.makeDirectoryTree()
        defer { try? FileManager.default.removeItem(at: urls.rootURL) }
        
        let itemURL = urls.rootURL.appending(path: "item", directoryHint: .notDirectory)
        try Data().write(to: itemURL)
        
        let rootNode = FileNode(file: try File(at: urls.rootURL))
        let folderNode = try #require(rootNode.node(at: urls.folderURL))
        
        try self.replaceItem(at: itemURL, withDirectory: true)
        _ = rootNode.invalidateChildren(at: urls.rootURL.appending(path: "item", directoryHint: .isDirectory))
        
        #expect(rootNode.node(at: urls.folderURL) === folderNode)
    }
    
    
    @Test func filteringSkipsUnreadableFolder() async throws {
        
        let urls = try self.makeDirectoryTree()
        defer { try? FileManager.default.removeItem(at: urls.rootURL) }
        
        let lockedURL = urls.rootURL.appending(path: "locked", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: lockedURL, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: lockedURL.path(percentEncoded: false))
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: lockedURL.path(percentEncoded: false)) }
        
        let rootNode = FileNode(file: try File(at: urls.rootURL))
        let matchedNodes = try await rootNode.filter(with: "leaf", includesHiddenFiles: false)
        
        #expect(matchedNodes.map(\.file.name) == ["leaf.txt"])
    }
    
    
    @Test @MainActor func filteringKeepsChildrenReadDuringFiltering() async throws {
        
        let urls = try self.makeDirectoryTree()
        defer { try? FileManager.default.removeItem(at: urls.rootURL) }
        
        let rootNode = FileNode(file: try File(at: urls.rootURL))
        let task = Task { _ = try await rootNode.filter(with: "leaf", includesHiddenFiles: false) }
        await Task.yield()
        let children = rootNode.children
        try await task.value
        
        #expect(rootNode.children?.first === children?.first)
    }
    
    
    @Test func filteringShowsOnlyIncludedNodes() async throws {
        
        let urls = try self.makeDirectoryTree()
        defer { try? FileManager.default.removeItem(at: urls.rootURL) }
        
        let rootNode = FileNode(file: try File(at: urls.rootURL))
        let matchedNodes = try await rootNode.filter(with: "", includesHiddenFiles: false) { $0.file.name != "destination" }
        
        #expect(matchedNodes.map(\.file.name) == ["folder", "child", "leaf.txt"])
        #expect(rootNode.filteredChildren(includesHiddenNodes: false)?.map(\.file.name) == ["folder"])
    }
    
    
    @Test func filteringDoesNotMatchCombiningMarkFoundAsEmptyRange() throws {
        
        let urls = try self.makeDirectoryTree()
        defer { try? FileManager.default.removeItem(at: urls.rootURL) }
        
        let rootNode = FileNode(file: try File(at: urls.rootURL))
        let leafNode = try #require(rootNode.node(at: urls.leafURL))
        
        #expect(!leafNode.updateFilter(with: "\u{0902}", hasMatchedDescendant: false))
    }
    
    
    /// Finds a combining mark in a filename without matching unrelated names.
    ///
    /// - Parameters:
    ///   - filename: The filename containing the combining mark.
    ///   - expectedRange: The UTF-16 range to highlight in the filename.
    /// - Throws: An error if preparing the files or filtering fails.
    @Test(arguments: [
        ("\u{0902}", NSRange(location: 0, length: 1)),
        ("k\u{0902}m.txt", NSRange(location: 1, length: 1)),
        ("😀\u{0902}.txt", NSRange(location: 2, length: 1)),
    ])
    func filteringFindsCombiningMarkInFilename(filename: String, expectedRange: NSRange) async throws {
        
        let rootURL = try FileManager.default.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: rootURL) }
        
        try Data().write(to: rootURL.appending(path: filename, directoryHint: .notDirectory))
        try Data().write(to: rootURL.appending(path: "plain.txt", directoryHint: .notDirectory))
        
        let rootNode = FileNode(file: try File(at: rootURL))
        let matchedNodes = try await rootNode.filter(with: "\u{0902}", includesHiddenFiles: false)
        
        #expect(matchedNodes.map(\.file.name) == [filename])
        #expect(matchedNodes.first?.filterState?.matchedRange == expectedRange)
    }
    
    
    // MARK: Private Methods
    
    private struct DirectoryTree {
        
        var rootURL: URL
        var folderURL: URL
        var childFolderURL: URL
        var leafURL: URL
        var destinationURL: URL
    }
    
    
    private func makeDirectoryTree() throws -> DirectoryTree {
        
        let rootURL = try FileManager.default.makeTemporaryDirectory()
        let folderURL = rootURL.appending(path: "folder", directoryHint: .isDirectory)
        let childFolderURL = folderURL.appending(path: "child", directoryHint: .isDirectory)
        let leafURL = childFolderURL.appending(path: "leaf.txt", directoryHint: .notDirectory)
        let destinationURL = rootURL.appending(path: "destination", directoryHint: .isDirectory)
        
        try FileManager.default.createDirectory(at: childFolderURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: destinationURL, withIntermediateDirectories: true)
        try Data().write(to: leafURL)
        
        return DirectoryTree(rootURL: rootURL, folderURL: folderURL, childFolderURL: childFolderURL, leafURL: leafURL, destinationURL: destinationURL)
    }
    
    
    private func makeTypeChangeTree(itemIsDirectory: Bool) throws -> (rootURL: URL, itemURL: URL, leafURL: URL?) {
        
        let rootURL = try FileManager.default.makeTemporaryDirectory()
        let itemURL = rootURL.appending(path: "item", directoryHint: itemIsDirectory ? .isDirectory : .notDirectory)
        
        if itemIsDirectory {
            let leafURL = itemURL.appending(path: "leaf.txt", directoryHint: .notDirectory)
            try FileManager.default.createDirectory(at: itemURL, withIntermediateDirectories: true)
            try Data().write(to: leafURL)
            return (rootURL, itemURL, leafURL)
        } else {
            try Data().write(to: itemURL)
            return (rootURL, itemURL, nil)
        }
    }
    
    
    @discardableResult
    private func replaceItem(at itemURL: URL, withDirectory isDirectory: Bool) throws -> URL {
        
        try FileManager.default.removeItem(at: itemURL)
        
        if isDirectory {
            let leafURL = itemURL.appending(path: "leaf.txt", directoryHint: .notDirectory)
            try FileManager.default.createDirectory(at: itemURL, withIntermediateDirectories: true)
            try Data().write(to: leafURL)
            return leafURL
        } else {
            try Data().write(to: itemURL)
            return itemURL
        }
    }
    
    
    private func path(of url: URL) -> String {
        
        NSString(string: url.standardizedFileURL.path(percentEncoded: false)).standardizingPath
    }
}
