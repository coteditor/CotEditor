//
//  RMateServerTests.swift
//  RMateTests
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-10-18.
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
import RMate

@MainActor @Suite(.serialized, .timeLimit(.minutes(1)))
struct RMateServerTests {
    
    /// Tests saving and closing files through a client connection.
    ///
    /// - Throws: An error if the client could not communicate with the server.
    @Test func saveAndClose() async throws {
        
        let recorder = Recorder()
        let server = recorder.makeServer()
        let port = try availablePort()
        server.listen(port: port)
        
        let client = try await RMateClient.connect(port: port)
        #expect(client.greeting == "Test rmate 1")
        
        try client.send(Self.openRequests(tokens: ["a", "b"]))
        try await waitUntil { recorder.files.count == 2 }
        #expect(recorder.files.map(\.metadata.displayName) == ["a", "b"])
        #expect(recorder.files.allSatisfy { $0.isConnected })
        
        let content = Data("日本語\n".utf8)
        try await recorder.files[0].save(content)
        try await client.wait { $0.responses.count == 1 }
        #expect(client.payload == Data("save\ntoken: a\ndata: 10\n".utf8) + content + Data("\n".utf8))
        
        for file in recorder.files {
            file.close()
        }
        try await client.wait { $0.isClosed }
        #expect(client.responses.count == 3)
        #expect(Set(client.responses.dropFirst()) == [
            RMateClient.Response(command: "close", token: "a"),
            RMateClient.Response(command: "close", token: "b"),
        ])
        #expect(recorder.errors.isEmpty)
        #expect(server.error == nil)
    }
    
    
    /// Tests that a file failed to open is closed without affecting the other files.
    ///
    /// - Throws: An error if the client could not communicate with the server.
    @Test func closeOnlyFailedFile() async throws {
        
        let recorder = Recorder(failingNames: ["b"])
        let server = recorder.makeServer()
        let port = try availablePort()
        server.listen(port: port)
        
        let client = try await RMateClient.connect(port: port)
        try client.send(Self.openRequests(tokens: ["a", "b", "c"]))
        try await waitUntil { recorder.files.count == 2 && recorder.errors.count == 1 }
        try await client.wait { $0.responses.count == 1 }
        #expect(client.responses == [RMateClient.Response(command: "close", token: "b")])
        #expect(recorder.errors.first is TestError)
        
        #expect(recorder.files.map(\.metadata.displayName) == ["a", "c"])
        #expect(recorder.files.allSatisfy { $0.isConnected })
        try await recorder.files[0].save(Data("A".utf8))
        try await recorder.files[1].save(Data("C".utf8))
        try await client.wait { $0.responses.count == 3 }
        #expect(client.responses.dropFirst() == [
            RMateClient.Response(command: "save", token: "a", data: Data("A".utf8)),
            RMateClient.Response(command: "save", token: "c", data: Data("C".utf8)),
        ])
        #expect(!client.isClosed)
        
        for file in recorder.files {
            file.close()
        }
        try await client.wait { $0.isClosed }
        #expect(client.responses.count == 5)
        #expect(recorder.errors.count == 1)
        #expect(server.error == nil)
    }
    
    
    /// Tests that files exceeding the limit are closed and reported only once.
    ///
    /// - Throws: An error if the client could not communicate with the server.
    @Test func tooManyFiles() async throws {
        
        let recorder = Recorder()
        let server = recorder.makeServer()
        let port = try availablePort()
        server.listen(port: port)
        
        let tokens = (0..<66).map { "f\($0)" }
        let client = try await RMateClient.connect(port: port)
        try client.send(Self.openRequests(tokens: tokens))
        try await waitUntil { recorder.files.count == 64 }
        try await client.wait { $0.responses.count == 2 }
        #expect(Set(client.responses) == [
            RMateClient.Response(command: "close", token: "f64"),
            RMateClient.Response(command: "close", token: "f65"),
        ])
        #expect(recorder.files.map(\.metadata.displayName) == Array(tokens.prefix(64)))
        #expect(recorder.files.allSatisfy { $0.isConnected })
        #expect(!client.isClosed)
        
        #expect(recorder.errors.count == 1)
        switch try #require(recorder.errors.first as? RMateServer.ReceiveError) {
            case .tooManyFiles(let maximumCount):
                #expect(maximumCount == 64)
            case let error:
                Issue.record("Unexpected error: \(error)")
        }
        
        for file in recorder.files {
            file.close()
        }
        try await client.wait { $0.isClosed }
        #expect(client.responses.count == 66)
        #expect(Set(client.responses.compactMap(\.token)) == Set(tokens))
        #expect(recorder.errors.count == 1)
        #expect(server.error == nil)
    }
    
    
    /// Tests that the connection closes when the only file failed to open.
    ///
    /// - Throws: An error if the client could not communicate with the server.
    @Test func failOnlyFile() async throws {
        
        let recorder = Recorder(failingNames: ["a"])
        let server = recorder.makeServer()
        let port = try availablePort()
        server.listen(port: port)
        
        let client = try await RMateClient.connect(port: port)
        try client.send(Self.openRequests(tokens: ["a"]))
        try await client.wait { $0.isClosed }
        #expect(client.responses == [RMateClient.Response(command: "close", token: "a")])
        #expect(recorder.files.isEmpty)
        #expect(recorder.errors.count == 1)
        #expect(recorder.errors.first is TestError)
        #expect(server.error == nil)
    }
    
    
    /// Tests that an invalid request is reported.
    ///
    /// - Throws: An error if the client could not communicate with the server.
    @Test func invalidRequest() async throws {
        
        let recorder = Recorder()
        let server = recorder.makeServer()
        let port = try availablePort()
        server.listen(port: port)
        
        // a file name that is not UTF-8
        let client = try await RMateClient.connect(port: port)
        try client.send(Data("open\ntoken: caf".utf8) + Data([0xE9]) + Data("\ndata-on-save: yes\ndata: 0\n\n.\n".utf8))
        try await waitUntil { !recorder.errors.isEmpty }
        #expect(recorder.files.isEmpty)
        #expect(recorder.errors.count == 1)
        switch try #require(recorder.errors.first as? RMateServer.ReceiveError) {
            case .invalidRequest:
                break
            case let error:
                Issue.record("Unexpected error: \(error)")
        }
    }
    
    
    /// Tests accepting connections on the IPv6 loopback address.
    ///
    /// - Throws: An error if the client could not communicate with the server.
    @Test func ipv6Loopback() async throws {
        
        let recorder = Recorder()
        let server = recorder.makeServer()
        let port = try availablePort()
        server.listen(port: port)
        
        let client = try await RMateClient.connect(port: port, addressFamily: AF_INET6)
        #expect(client.greeting == "Test rmate 1")
        #expect(server.error == nil)
    }
    
    
    /// Tests restarting listening on the same port while keeping the existing connection.
    ///
    /// - Throws: An error if the client could not communicate with the server.
    @Test func relisten() async throws {
        
        let recorder = Recorder()
        let server = recorder.makeServer()
        let port = try availablePort()
        server.listen(port: port)
        
        let client = try await RMateClient.connect(port: port)
        #expect(client.greeting == "Test rmate 1")
        
        server.listen(port: nil)
        server.listen(port: port)
        
        // the restart can require some quick retries until the stopped listener releases the port
        let newClient = try await RMateClient.connect(port: port, timeout: .seconds(2))
        #expect(newClient.greeting == "Test rmate 1")
        #expect(server.error == nil)
        
        // the connection accepted before restarting remains available
        try client.send(Self.openRequests(tokens: ["a"]))
        try await waitUntil { recorder.files.count == 1 }
        #expect(recorder.files.first?.isConnected == true)
    }
    
    
    /// Tests that the server starts accepting connections once the port becomes available.
    ///
    /// - Throws: An error if the port could not be occupied or the client could not communicate with the server.
    @Test func listenAfterPortRelease() async throws {
        
        let recorder = Recorder()
        let server = recorder.makeServer()
        let port = try availablePort()
        let fileDescriptor = try makeListeningSocket(port: port)
        server.listen(port: port)
        
        // release the port also when the test fails so as not to affect the following tests
        let result = await Result { try await waitUntil { server.error != nil } }
        Darwin.close(fileDescriptor)
        try result.get()
        
        let client = try await RMateClient.connect(port: port)
        #expect(client.greeting == "Test rmate 1")
        try await waitUntil { server.error == nil }
    }
    
    
    // MARK: Private Methods
    
    /// Makes `open` requests for empty files followed by the end of the requests.
    ///
    /// - Parameter tokens: The tokens of the files to open.
    /// - Returns: The encoded requests.
    private static func openRequests(tokens: [String]) -> Data {
        
        let requests = tokens.map { "open\ntoken: \($0)\ndata-on-save: yes\ndata: 0\n\n" }
        
        return Data((requests.joined() + ".\n").utf8)
    }
}


// MARK: -

private struct TestError: Error { }


/// Records the files and errors passed to the server handlers.
@MainActor private final class Recorder {
    
    private(set) var files: [RMateFile] = []
    private(set) var errors: [any Error] = []
    
    private let failingNames: Set<String>
    
    
    /// Initializes a recorder.
    ///
    /// - Parameter failingNames: The display names of the files that fail to open.
    init(failingNames: Set<String> = []) {
        
        self.failingNames = failingNames
    }
    
    
    /// Makes a server that reports to the receiver.
    ///
    /// - Returns: A new server.
    func makeServer() -> RMateServer {
        
        RMateServer(applicationName: "Test") { file, _ in
            guard !self.failingNames.contains(file.metadata.displayName) else { throw TestError() }
            
            self.files.append(file)
        } onError: { error in
            self.errors.append(error)
        }
    }
}


/// A minimal `rmate` client using a loopback POSIX socket.
private final class RMateClient {
    
    struct Response: Hashable {
        
        var command: String
        var token: String?
        var data: Data?
    }
    
    
    // MARK: Internal Properties
    
    private(set) var received = Data()
    private(set) var isClosed = false
    
    
    // MARK: Private Properties
    
    private let fileDescriptor: Int32
    
    
    // MARK: Lifecycle
    
    /// Connects to the server and waits for the greeting.
    ///
    /// Connection attempts are repeated until the server sends the greeting.
    ///
    /// - Parameters:
    ///   - port: The loopback TCP port.
    ///   - addressFamily: The address family of the loopback address, `AF_INET` or `AF_INET6`.
    ///   - timeout: The maximum duration to wait for the greeting.
    /// - Returns: A connected client.
    /// - Throws: `TimeoutError` if the server does not accept the connection in time.
    static func connect(port: Int, addressFamily: Int32 = AF_INET, timeout: Duration = .seconds(10)) async throws -> RMateClient {
        
        var client: RMateClient?
        try await waitUntil(timeout: timeout) {
            if client == nil {
                client = RMateClient(port: port, addressFamily: addressFamily)
            }
            guard let current = client else { return false }
            
            do {
                try current.receive()
            } catch let error as POSIXError where error.code == .ECONNRESET {
                // a listener that stops resets the connections it has not accepted yet
                client = nil
                return false
            }
            if current.isClosed {
                client = nil
            }
            return current.greeting != nil
        }
        
        return try #require(client)
    }
    
    
    /// Opens a connection to a loopback port.
    ///
    /// - Parameters:
    ///   - port: The loopback TCP port.
    ///   - addressFamily: The address family of the loopback address, `AF_INET` or `AF_INET6`.
    private init?(port: Int, addressFamily: Int32) {
        
        let fileDescriptor = Darwin.socket(addressFamily, SOCK_STREAM, 0)
        
        guard fileDescriptor >= 0 else { return nil }
        
        var noSigPipe: Int32 = 1
        _ = unsafe setsockopt(fileDescriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
        
        let result: Int32
        if addressFamily == AF_INET6 {
            var address = sockaddr_in6(loopbackPort: port)
            result = withUnsafePointer(to: &address) {
                unsafe $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    unsafe Darwin.connect(fileDescriptor, $0, socklen_t(MemoryLayout<sockaddr_in6>.size))
                }
            }
        } else {
            var address = sockaddr_in(loopbackPort: port)
            result = withUnsafePointer(to: &address) {
                unsafe $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    unsafe Darwin.connect(fileDescriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        
        guard result == 0 else {
            Darwin.close(fileDescriptor)
            return nil
        }
        
        self.fileDescriptor = fileDescriptor
    }
    
    
    deinit {
        Darwin.close(self.fileDescriptor)
    }
    
    
    // MARK: Internal Methods
    
    /// The greeting line without its line terminator, or `nil` if not received yet.
    var greeting: String? {
        
        guard let newline = self.received.firstIndex(of: 0x0A) else { return nil }
        
        return String(bytes: self.received[..<newline], encoding: .utf8)
    }
    
    
    /// The data received after the greeting.
    var payload: Data {
        
        guard let newline = self.received.firstIndex(of: 0x0A) else { return Data() }
        
        return Data(self.received[(newline + 1)...])
    }
    
    
    /// The complete responses received after the greeting.
    var responses: [Response] {
        
        let payload = self.payload
        var index = payload.startIndex
        var responses: [Response] = []
        
        /// Reads a line from the current position.
        ///
        /// - Returns: The line without its terminator, or `nil` if the line is incomplete.
        func readLine() -> String? {
            
            guard let newline = payload[index...].firstIndex(of: 0x0A) else { return nil }
            
            defer { index = newline + 1 }
            return String(bytes: payload[index..<newline], encoding: .utf8)
        }
        
        parsing: while let command = readLine() {
            var response = Response(command: command)
            
            while true {
                guard let line = readLine() else { break parsing }
                
                if line.isEmpty { break }
                
                if line.hasPrefix("token: ") {
                    response.token = String(line.dropFirst("token: ".count))
                    
                } else if line.hasPrefix("data: "), let length = Int(line.dropFirst("data: ".count)) {
                    // data is followed by a line terminator
                    guard payload.endIndex - index > length else { break parsing }
                    
                    response.data = Data(payload[index..<(index + length)])
                    index += length + 1
                    break
                }
            }
            responses.append(response)
        }
        
        return responses
    }
    
    
    /// Sends data to the server.
    ///
    /// - Parameter data: The data to send.
    /// - Throws: `POSIXError` if sending failed.
    func send(_ data: Data) throws {
        
        var offset = 0
        while offset < data.count {
            let count = unsafe data[offset...].withUnsafeBytes {
                unsafe Darwin.send(self.fileDescriptor, $0.baseAddress, $0.count, 0)
            }
            
            guard count >= 0 else { throw POSIXError.current }
            
            offset += count
        }
    }
    
    
    /// Waits until the received data satisfies the condition.
    ///
    /// - Parameter condition: The condition to wait for.
    /// - Throws: `POSIXError` if receiving failed, or `TimeoutError` if the condition is not satisfied in time.
    func wait(until condition: (RMateClient) -> Bool) async throws {
        
        try await waitUntil {
            try self.receive()
            return condition(self)
        }
    }
    
    
    // MARK: Private Methods
    
    /// Reads all available data without blocking.
    ///
    /// - Throws: `POSIXError` if receiving failed.
    private func receive() throws {
        
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        
        while !self.isClosed {
            let count = buffer.withUnsafeMutableBytes {
                unsafe Darwin.recv(self.fileDescriptor, $0.baseAddress, $0.count, MSG_DONTWAIT)
            }
            
            switch count {
                case 0:
                    self.isClosed = true
                case 1...:
                    self.received.append(contentsOf: buffer[..<count])
                case _ where errno == EAGAIN:
                    return
                default:
                    throw POSIXError.current
            }
        }
    }
}


// MARK: -

private struct TimeoutError: Error { }


/// Polls the condition at a short interval until it is satisfied.
///
/// - Parameters:
///   - timeout: The maximum duration to wait.
///   - condition: The condition to wait for.
/// - Throws: `TimeoutError` if the condition is not satisfied in time, or an error thrown by the condition.
private func waitUntil(timeout: Duration = .seconds(10), _ condition: () throws -> Bool) async throws {
    
    let deadline = ContinuousClock.now + timeout
    
    while try !condition() {
        guard ContinuousClock.now < deadline else { throw TimeoutError() }
        
        try await Task.sleep(for: .milliseconds(10))
    }
}


/// Finds a TCP port that no socket uses on any local address.
///
/// - Returns: The port number.
/// - Throws: `POSIXError` if no port could be assigned.
private func availablePort() throws -> Int {
    
    let fileDescriptor = socket(AF_INET6, SOCK_STREAM, 0)
    
    guard fileDescriptor >= 0 else { throw POSIXError.current }
    
    defer { close(fileDescriptor) }
    
    // -> Network.framework cannot listen even on loopback on a port in use on another address
    //    A dual-stack socket fails to bind to a port in use on any IPv4 or IPv6 address.
    while true {
        let port = Int.random(in: 49152...65535)
        var address = sockaddr_in6()
        address.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        address.sin6_family = sa_family_t(AF_INET6)
        address.sin6_port = UInt16(port).bigEndian
        let result = withUnsafePointer(to: &address) {
            unsafe $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                unsafe bind(fileDescriptor, $0, socklen_t(MemoryLayout<sockaddr_in6>.size))
            }
        }
        
        if result == 0 {
            return port
        }
        
        guard errno == EADDRINUSE else { throw POSIXError.current }
    }
}


/// Opens a TCP socket listening on a loopback port.
///
/// - Parameter port: The loopback TCP port.
/// - Returns: The file descriptor of the socket.
/// - Throws: `POSIXError` if the port could not be bound.
private func makeListeningSocket(port: Int) throws -> Int32 {
    
    let fileDescriptor = socket(AF_INET, SOCK_STREAM, 0)
    
    guard fileDescriptor >= 0 else { throw POSIXError.current }
    
    var address = sockaddr_in(loopbackPort: port)
    let result = withUnsafePointer(to: &address) {
        unsafe $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            unsafe bind(fileDescriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
    
    guard result == 0, listen(fileDescriptor, 1) == 0 else {
        let error = POSIXError.current
        close(fileDescriptor)
        throw error
    }
    
    return fileDescriptor
}


private extension sockaddr_in {
    
    /// Initializes an IPv4 loopback address.
    ///
    /// - Parameter port: The TCP port.
    init(loopbackPort port: Int) {
        
        self.init()
        self.sin_len = UInt8(MemoryLayout<Self>.size)
        self.sin_family = sa_family_t(AF_INET)
        self.sin_port = UInt16(port).bigEndian
        self.sin_addr = in_addr(s_addr: UInt32(0x7F00_0001).bigEndian)
    }
}


private extension sockaddr_in6 {
    
    /// Initializes an IPv6 loopback address.
    ///
    /// - Parameter port: The TCP port.
    init(loopbackPort port: Int) {
        
        self.init()
        self.sin6_len = UInt8(MemoryLayout<Self>.size)
        self.sin6_family = sa_family_t(AF_INET6)
        self.sin6_port = UInt16(port).bigEndian
        self.sin6_addr = in6addr_loopback
    }
}


private extension POSIXError {
    
    /// The error for the current `errno`.
    static var current: POSIXError {
        
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
