//
//  GitExecutableTests.swift
//  GitClientTests
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-11-23.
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
@testable import GitClient

struct GitExecutableTests {
    
    @Test func parseVersion() {
        
        #expect(GitExecutable.version(in: "git version 2.54.0 (Apple Git-157)\n") == "2.54.0")
        #expect(GitExecutable.version(in: "git version 2.51.0\n") == "2.51.0")
        #expect(GitExecutable.version(in: "xcrun: error: cannot be used within an App Sandbox.\n") == nil)
        #expect(GitExecutable.version(in: "") == nil)
    }
    
    
    @Test func toolName() {
        
        let xcode = GitExecutable(url: URL(filePath: "/Applications/Xcode-beta.app/Contents/Developer/usr/bin/git"), version: "2.54.0")
        let commandLineTools = GitExecutable(url: URL(filePath: "/Library/Developer/CommandLineTools/usr/bin/git"), version: "2.54.0")
        
        #expect(xcode.toolName == "Xcode-beta")
        #expect(commandLineTools.toolName == "Command Line Tools")
    }
    
    
    @Test func findInstalled() async throws {
        
        let executables = await GitExecutable.installed()
        let executable = try #require(executables.first)
        
        #expect(!executable.version.isEmpty)
        #expect(Set(executables).count == executables.count)
    }
    
    
    @Test func validateInvalidExecutable() async {
        
        #expect(await GitExecutable(url: URL(filePath: "/usr/bin/true")) == nil)
        #expect(await GitExecutable(url: URL(filePath: "/nonexistent/git")) == nil)
    }
    
    
    @Test func parseBatchOutput() {
        
        let output = Data("""
            0123abc blob 5
            line1
            :./file missing
            :./my file missing
            0456def tree 3
            abc
            0789abc blob 0
            
            
            """.utf8)
        
        #expect(GitFileRevisions.blobs(batchOutput: output) == [Data("line1".utf8), nil, nil, nil, Data()])
        #expect(GitFileRevisions.blobs(batchOutput: Data()).isEmpty)
    }
    
    
    @Test func readRevisions() async throws {
        
        let git = try #require(await GitExecutable.installed().first)
        let directoryURL = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        
        let fileURL = directoryURL.appending(component: "file.txt")
        try Data("committed\n".utf8).write(to: fileURL)
        
        // not in a repository
        #expect(try await git.revisions(of: fileURL) == nil)
        
        // untracked
        #expect(try await git.run(["init"], in: directoryURL).status == 0)
        #expect(try await git.revisions(of: fileURL) == nil)
        
        // committed
        #expect(try await git.run(["add", "file.txt"], in: directoryURL).status == 0)
        #expect(try await git.run(["-c", "user.name=test", "-c", "user.email=test@example.com", "commit", "--message=test"], in: directoryURL).status == 0)
        #expect(try await git.revisions(of: fileURL) == GitFileRevisions(head: Data("committed\n".utf8), index: Data("committed\n".utf8)))
        
        // modified
        try Data("staged\n".utf8).write(to: fileURL)
        #expect(try await git.revisions(of: fileURL) == GitFileRevisions(head: Data("committed\n".utf8), index: Data("committed\n".utf8)))
        
        // staged
        #expect(try await git.run(["add", "file.txt"], in: directoryURL).status == 0)
        #expect(try await git.revisions(of: fileURL) == GitFileRevisions(head: Data("committed\n".utf8), index: Data("staged\n".utf8)))
        
        // removed from the index
        #expect(try await git.run(["rm", "--cached", "file.txt"], in: directoryURL).status == 0)
        #expect(try await git.revisions(of: fileURL) == GitFileRevisions(head: Data("committed\n".utf8), index: nil))
        
        // another file in the same repository
        #expect(try await git.revisions(of: directoryURL.appending(component: "other.txt")) == nil)
    }
    
    
    @Test func readRevisionsOfSymbolicLink() async throws {
        
        let git = try #require(await GitExecutable.installed().first)
        let directoryURL = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: directoryURL.appending(component: "folder"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        
        let fileURL = directoryURL.appending(components: "folder", "file.txt")
        let linkURL = directoryURL.appending(component: "link.txt")
        try Data("committed\n".utf8).write(to: fileURL)
        try FileManager.default.createSymbolicLink(atPath: linkURL.path(percentEncoded: false), withDestinationPath: "folder/file.txt")
        
        #expect(try await git.run(["init"], in: directoryURL).status == 0)
        #expect(try await git.run(["add", "."], in: directoryURL).status == 0)
        #expect(try await git.run(["-c", "user.name=test", "-c", "user.email=test@example.com", "commit", "--message=test"], in: directoryURL).status == 0)
        
        #expect(try await git.revisions(of: linkURL)?.head == Data("committed\n".utf8))
    }
    
    
    @Test func readRevisionsOfDecomposedFilename() async throws {
        
        let git = try #require(await GitExecutable.installed().first)
        let directoryURL = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: directoryURL.appending(component: "folder"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        
        let filename = "ガイド.txt".decomposedStringWithCanonicalMapping
        let fileURL = directoryURL.appending(components: "folder", filename)
        try Data("committed\n".utf8).write(to: fileURL)
        
        #expect(try await git.run(["init"], in: directoryURL).status == 0)
        #expect(try await git.run(["add", "."], in: directoryURL).status == 0)
        #expect(try await git.run(["-c", "user.name=test", "-c", "user.email=test@example.com", "commit", "--message=test"], in: directoryURL).status == 0)
        
        #expect(try await git.revisions(of: fileURL)?.head == Data("committed\n".utf8))
    }
    
    
    @Test func readRevisionsOfConvertedFile() async throws {
        
        let git = try #require(await GitExecutable.installed().first)
        let directoryURL = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        
        let fileURL = directoryURL.appending(component: "file.txt")
        try Data("committed\n".utf8).write(to: fileURL)
        
        #expect(try await git.run(["init"], in: directoryURL).status == 0)
        #expect(try await git.run(["add", "."], in: directoryURL).status == 0)
        #expect(try await git.run(["-c", "user.name=test", "-c", "user.email=test@example.com", "commit", "--message=test"], in: directoryURL).status == 0)
        
        let attributesURL = directoryURL.appending(components: ".git", "info", "attributes")
        try Data("*.txt -filter\n".utf8).write(to: attributesURL)
        #expect(try await git.revisions(of: fileURL) != nil)
        
        try Data("*.txt filter=lfs\n".utf8).write(to: attributesURL)
        #expect(try await git.revisions(of: fileURL) == nil)
    }
    
    
    @Test func parseStatusOutput() {
        
        let output = Data([
            "1 .M N... 100644 100644 100644 0123abc 0123abc modified.txt",
            "1 M. N... 100644 100644 100644 0123abc 0456def folder/staged file.txt",
            "1 A. N... 000000 100644 100644 0000000 0123abc folder/added.txt",
            "1 AM N... 000000 100644 100644 0000000 0123abc added and modified.txt",
            "1 .D N... 100644 100644 000000 0123abc 0123abc deleted.txt",
            "2 R. N... 100644 100644 100644 0123abc 0123abc R100 renamed.txt", "original.txt",
            "u UU N... 100644 100644 100644 100644 0123abc 0456def 0789abc conflicted.txt",
            "? untracked.txt",
            "? untracked folder/",
            "? \u{301}mark.txt",
            "? folder/\u{301}mark.txt",
            "! ignored.txt",
            "",
        ].joined(separator: "\0").utf8)
        
        #expect(GitFileStatus.statuses(porcelainOutput: output) == [
            "modified.txt": .modified,
            "folder/staged file.txt": .modified,
            "folder/added.txt": .added,
            "added and modified.txt": .added,
            "deleted.txt": .deleted,
            "renamed.txt": .renamed,
            "conflicted.txt": .conflicted,
            "untracked.txt": .untracked,
            "untracked folder": .untracked,
            "\u{301}mark.txt": .untracked,
            "folder/\u{301}mark.txt": .untracked,
        ])
        #expect(GitFileStatus.statuses(porcelainOutput: output, prefix: "folder/") == [
            "staged file.txt": .modified,
            "added.txt": .added,
            "\u{301}mark.txt": .untracked,
        ])
        #expect(GitFileStatus.statuses(porcelainOutput: Data("? untracked folder/\0".utf8), prefix: "untracked folder/inner/") == ["": .untracked])
        #expect(GitFileStatus.statuses(porcelainOutput: Data()).isEmpty)
    }
    
    
    @Test func markItems() {
        
        let status = GitWorkingTreeStatus(statuses: [
            "modified.txt": .modified,
            "folder/inner/added.txt": .added,
            "removed/deleted.txt": .deleted,
            "untracked folder": .untracked,
        ])
        
        #expect(status.mark(forItemAt: "modified.txt", isDirectory: false) == .modified)
        #expect(status.mark(forItemAt: "folder", isDirectory: true) == .containsChanges)
        #expect(status.mark(forItemAt: "folder/inner", isDirectory: true) == .containsChanges)
        #expect(status.mark(forItemAt: "folder/inner/added.txt", isDirectory: false) == .added)
        #expect(status.mark(forItemAt: "folder/inner/clean.txt", isDirectory: false) == nil)
        #expect(status.mark(forItemAt: "removed", isDirectory: true) == nil)
        #expect(status.mark(forItemAt: "untracked folder", isDirectory: true) == .untracked)
        #expect(status.mark(forItemAt: "untracked folder/inner/file.txt", isDirectory: false) == .untracked)
        #expect(status.mark(forItemAt: "untracked folder/\u{301}mark.txt", isDirectory: false) == .untracked)
        #expect(status.mark(forItemAt: "clean", isDirectory: true) == nil)
        #expect(GitWorkingTreeStatus(statuses: ["folder/\u{301}mark/added.txt": .added]).mark(forItemAt: "folder", isDirectory: true) == .containsChanges)
        
        // in an untracked folder
        #expect(GitWorkingTreeStatus(statuses: ["": .untracked]).mark(forItemAt: "file.txt", isDirectory: false) == .untracked)
    }
    
    
    @Test func readStatuses() async throws {
        
        let git = try #require(await GitExecutable.installed().first)
        let directoryURL = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        let folderURL = directoryURL.appending(component: "フォルダ".decomposedStringWithCanonicalMapping)
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        
        try Data("committed\n".utf8).write(to: directoryURL.appending(component: "modified.txt"))
        try Data("committed\n".utf8).write(to: folderURL.appending(component: "staged.txt"))
        try Data("committed\n".utf8).write(to: folderURL.appending(component: "deleted.txt"))
        
        // not in a repository
        #expect(try await git.workingTreeStatus(in: directoryURL) == nil)
        
        // clean
        #expect(try await git.run(["init"], in: directoryURL).status == 0)
        #expect(try await git.run(["add", "."], in: directoryURL).status == 0)
        #expect(try await git.run(["-c", "user.name=test", "-c", "user.email=test@example.com", "commit", "--message=test"], in: directoryURL).status == 0)
        #expect(try await git.workingTreeStatus(in: directoryURL)?.statuses.isEmpty == true)
        
        // changed
        try Data("modified\n".utf8).write(to: directoryURL.appending(component: "modified.txt"))
        try Data("staged\n".utf8).write(to: folderURL.appending(component: "staged.txt"))
        try Data("added\n".utf8).write(to: folderURL.appending(component: "added.txt"))
        try Data("untracked\n".utf8).write(to: directoryURL.appending(component: "untracked.txt"))
        try Data().write(to: folderURL.appending(component: ".DS_Store"))
        try FileManager.default.removeItem(at: folderURL.appending(component: "deleted.txt"))
        #expect(try await git.run(["add", "staged.txt", "added.txt"], in: folderURL).status == 0)
        #expect(try await git.workingTreeStatus(in: directoryURL)?.statuses == [
            "modified.txt": .modified,
            "フォルダ/staged.txt": .modified,
            "フォルダ/added.txt": .added,
            "フォルダ/deleted.txt": .deleted,
            "untracked.txt": .untracked,
        ])
        
        // in a subfolder
        #expect(try await git.workingTreeStatus(in: folderURL)?.statuses == [
            "staged.txt": .modified,
            "added.txt": .added,
            "deleted.txt": .deleted,
        ])
    }
    
    
    @Test func markItemsInUntrackedFolder() async throws {
        
        let git = try #require(await GitExecutable.installed().first)
        let directoryURL = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        let folderURL = directoryURL.appending(component: "output")
        let cacheURL = folderURL.appending(component: "cache")
        try FileManager.default.createDirectory(at: cacheURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        
        #expect(try await git.run(["init"], in: directoryURL).status == 0)
        try Data("*.log\n!keep.log\n".utf8).write(to: directoryURL.appending(component: ".gitignore"))
        let ignoreURL = directoryURL.appending(path: ".git/ignore")
        try Data("cache/\n".utf8).write(to: ignoreURL)
        try Data().write(to: folderURL.appending(component: "keep.log"))
        try Data().write(to: folderURL.appending(component: "debug.log"))
        try Data().write(to: cacheURL.appending(component: "item.txt"))
        
        let status = try #require(await git.workingTreeStatus(in: directoryURL, globalIgnoreFile: .file(ignoreURL)))
        #expect(status.mark(forItemAt: "output", isDirectory: true) == .untracked)
        #expect(status.mark(forItemAt: "output/keep.log", isDirectory: false) == .untracked)
        #expect(status.mark(forItemAt: "output/debug.log", isDirectory: false) == nil)
        #expect(status.mark(forItemAt: "output/cache", isDirectory: true) == nil)
        #expect(status.mark(forItemAt: "output/cache/item.txt", isDirectory: false) == nil)
        
        let subfolderStatus = try #require(await git.workingTreeStatus(in: folderURL))
        #expect(subfolderStatus.mark(forItemAt: "keep.log", isDirectory: false) == .untracked)
        #expect(subfolderStatus.mark(forItemAt: "debug.log", isDirectory: false) == nil)
        #expect(subfolderStatus.mark(forItemAt: "cache/item.txt", isDirectory: false) == .untracked)
    }
    
    
    @Test func ignoreFileSystemMonitor() async throws {
        
        let git = try #require(await GitExecutable.installed().first)
        let directoryURL = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        
        let fileURL = directoryURL.appending(component: "file.txt")
        try Data("committed\n".utf8).write(to: fileURL)
        
        #expect(try await git.run(["init"], in: directoryURL).status == 0)
        #expect(try await git.run(["add", "."], in: directoryURL).status == 0)
        #expect(try await git.run(["-c", "user.name=test", "-c", "user.email=test@example.com", "commit", "--message=test"], in: directoryURL).status == 0)
        #expect(try await git.run(["config", "core.fsmonitor", "touch executed #"], in: directoryURL).status == 0)
        
        #expect(try await git.workingTreeStatus(in: directoryURL)?.statuses.isEmpty == true)
        #expect(try await git.revisions(of: fileURL) != nil)
        #expect(!FileManager.default.fileExists(atPath: directoryURL.appending(component: "executed").path(percentEncoded: false)))
    }
    
    
    @Test func ignoreFilters() async throws {
        
        let git = try #require(await GitExecutable.installed().first)
        let directoryURL = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        
        let fileURL = directoryURL.appending(component: "file.txt")
        try Data("committed\n".utf8).write(to: fileURL)
        
        #expect(try await git.run(["init"], in: directoryURL).status == 0)
        #expect(try await git.run(["add", "."], in: directoryURL).status == 0)
        #expect(try await git.run(["-c", "user.name=test", "-c", "user.email=test@example.com", "commit", "--message=test"], in: directoryURL).status == 0)
        #expect(try await git.run(["config", "filter.test.clean", "touch executed; cat"], in: directoryURL).status == 0)
        #expect(try await git.run(["config", "filter.test.required", "true"], in: directoryURL).status == 0)
        try Data("*.txt filter=test\n".utf8).write(to: directoryURL.appending(components: ".git", "info", "attributes"))
        
        // -> Git compares the contents only when the size is the same.
        try Data("modified!\n".utf8).write(to: fileURL)
        #expect(try await git.workingTreeStatus(in: directoryURL)?.statuses == ["file.txt": .modified])
        #expect(!FileManager.default.fileExists(atPath: directoryURL.appending(component: "executed").path(percentEncoded: false)))
        
        #expect(GitFileStatus.filterOverrides(configOutput: Data("filter.a.b.clean\0filter.c.process\0".utf8)) == ["-c", "filter.a.b.clean=", "-c", "filter.a.b.required=false", "-c", "filter.c.process=", "-c", "filter.c.required=false"])
        #expect(GitFileStatus.filterOverrides(configOutput: Data("filter.a=b.clean\0".utf8)) == nil)
        #expect(GitFileStatus.filterOverrides(configOutput: Data("filter.a=\u{301}b.clean\0".utf8)) == nil)
    }
    
    
    @Test func applyGlobalIgnoreFile() async throws {
        
        let git = try #require(await GitExecutable.installed().first)
        let directoryURL = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        let repositoryURL = directoryURL.appending(component: "repository")
        let homeURL = directoryURL.appending(component: "home")
        try FileManager.default.createDirectory(at: repositoryURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: homeURL.appending(path: ".config/git"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        
        try Data().write(to: repositoryURL.appending(component: "file.log"))
        try Data().write(to: repositoryURL.appending(component: "file.tmp"))
        #expect(try await git.run(["init"], in: repositoryURL).status == 0)
        #expect(try await git.workingTreeStatus(in: repositoryURL)?.statuses == ["file.log": .untracked, "file.tmp": .untracked])
        
        // the default file
        let defaultFileURL = homeURL.appending(path: ".config/git/ignore")
        try Data("*.tmp\n".utf8).write(to: defaultFileURL)
        let defaultFilePath = await git.globalIgnoreFilePath(homeDirectoryURL: homeURL)
        #expect(defaultFilePath == defaultFileURL.path(percentEncoded: false))
        #expect(try await git.workingTreeStatus(in: repositoryURL, globalIgnoreFile: .userSettings(homeDirectoryURL: homeURL))?.statuses == ["file.log": .untracked])
        
        // the file in the user's settings
        try Data("[core]\n\texcludesfile = ~/ignore file\n".utf8).write(to: homeURL.appending(component: ".gitconfig"))
        try Data("*.log\n".utf8).write(to: homeURL.appending(component: "ignore file"))
        let filePath = await git.globalIgnoreFilePath(homeDirectoryURL: homeURL)
        #expect(filePath == homeURL.appending(component: "ignore file").path(percentEncoded: false))
        #expect(try await git.workingTreeStatus(in: repositoryURL, globalIgnoreFile: .userSettings(homeDirectoryURL: homeURL))?.statuses == ["file.tmp": .untracked])
        
        // the file in the settings that the user's settings include
        try Data("[include]\n\tpath = ~/included\n".utf8).write(to: homeURL.appending(component: ".gitconfig"))
        try Data("[core]\n\texcludesfile = ~/ignore file\n".utf8).write(to: homeURL.appending(component: "included"))
        #expect(await git.globalIgnoreFilePath(homeDirectoryURL: homeURL) == filePath)
        
        // a relative path in the user's settings, which Git reads from the top of the working tree
        try Data("[core]\n\texcludesfile = relative-ignore\n".utf8).write(to: homeURL.appending(component: ".gitconfig"))
        try Data("file.*\n".utf8).write(to: repositoryURL.appending(component: "relative-ignore"))
        let relativeFilePath = await git.globalIgnoreFilePath(homeDirectoryURL: homeURL)
        #expect(relativeFilePath == "relative-ignore")
        #expect(try await git.workingTreeStatus(in: repositoryURL, globalIgnoreFile: .userSettings(homeDirectoryURL: homeURL))?.statuses == ["relative-ignore": .untracked])
        
        // the file the user chose, regardless of the user's settings
        #expect(try await git.workingTreeStatus(in: repositoryURL, globalIgnoreFile: .file(defaultFileURL))?.statuses == ["file.log": .untracked, "relative-ignore": .untracked])
    }
    
    
    @Test func ignorePromisorRemote() async throws {
        
        let git = try #require(await GitExecutable.installed().first)
        let directoryURL = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        
        let fileURL = directoryURL.appending(component: "file.txt")
        try Data("committed\n".utf8).write(to: fileURL)
        
        #expect(try await git.run(["init"], in: directoryURL).status == 0)
        #expect(try await git.run(["add", "."], in: directoryURL).status == 0)
        #expect(try await git.run(["-c", "user.name=test", "-c", "user.email=test@example.com", "commit", "--message=test"], in: directoryURL).status == 0)
        
        // pretend a partial clone that lacks the content of the file and fetches it by running a command
        let hash = try #require(String(bytes: try await git.run(["rev-parse", "HEAD:file.txt"], in: directoryURL).data.dropLast(), encoding: .utf8))
        try FileManager.default.removeItem(at: directoryURL.appending(components: ".git", "objects", String(hash.prefix(2)), String(hash.dropFirst(2))))
        for (key, value) in [
            ("core.repositoryformatversion", "1"),
            ("extensions.partialClone", "origin"),
            ("remote.origin.promisor", "true"),
            ("remote.origin.url", "ext::touch executed"),
            ("protocol.ext.allow", "always"),
        ] {
            #expect(try await git.run(["config", key, value], in: directoryURL).status == 0)
        }
        
        #expect(try await git.revisions(of: fileURL) == nil)
        #expect(!FileManager.default.fileExists(atPath: directoryURL.appending(component: "executed").path(percentEncoded: false)))
    }
    
    
    @Test func expandHomeInRepositorySettings() async throws {
        
        let git = try #require(await GitExecutable.installed().first)
        let directoryURL = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        
        let fileURL = directoryURL.appending(component: "file.txt")
        try Data("committed\n".utf8).write(to: fileURL)
        
        #expect(try await git.run(["init"], in: directoryURL).status == 0)
        #expect(try await git.run(["add", "."], in: directoryURL).status == 0)
        #expect(try await git.run(["-c", "user.name=test", "-c", "user.email=test@example.com", "commit", "--message=test"], in: directoryURL).status == 0)
        #expect(try await git.run(["config", "include.path", "~/missing"], in: directoryURL).status == 0)
        
        #expect(try await git.workingTreeStatus(in: directoryURL)?.statuses.isEmpty == true)
        #expect(try await git.revisions(of: fileURL) != nil)
    }
    
    
    @Test(.timeLimit(.minutes(1))) func cancelWaitingGit() async throws {
        
        let git = try #require(await GitExecutable.installed().first)
        let directoryURL = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        
        // -> Git waits until something writes to the FIFO in the settings.
        let fifoPath = directoryURL.appending(components: ".git", "fifo").path(percentEncoded: false)
        #expect(try await git.run(["init"], in: directoryURL).status == 0)
        #expect(unsafe mkfifo(fifoPath, 0o600) == 0)
        #expect(try await git.run(["config", "include.path", "fifo"], in: directoryURL).status == 0)
        defer { close(unsafe open(fifoPath, O_WRONLY | O_NONBLOCK)) }  // release the Git if it still waits
        
        let task = Task { try await git.workingTreeStatus(in: directoryURL) }
        try await Task.sleep(for: .milliseconds(500))
        task.cancel()
        
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
