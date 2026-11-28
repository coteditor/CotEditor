//
//  DefaultsObservation.swift
//  Defaults
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-11-28.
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

public import Foundation

public extension UserDefaults {
    
    /// Observes the value identified by a default key, invoking the handler each time the value changes.
    ///
    /// The handler is invoked on the main actor: synchronously if the value changed on the main thread; otherwise, asynchronously.
    ///
    /// - Parameters:
    ///   - key: The default key of the value to observe.
    ///   - initial: If `true`, the handler is invoked with the current value, before this method returns when it is called on the main thread.
    ///   - handler: The closure to invoke with the new value.
    /// - Returns: An observation that stops observing when it is canceled or deallocated.
    func observe<Value: Sendable>(_ key: DefaultKey<Value>, initial: Bool = false, using handler: @escaping @MainActor (Value) -> Void) -> DefaultsObservation {
        
        DefaultsObservation(userDefaults: self, keys: [key], initial: initial) { value in
            let newValue: Value
            do {
                newValue = try key.newValue(from: value)
            } catch {
                return assertionFailure("DefaultsObservation could not obtain value for '.\(key)' key as \(Value.self).")
            }
            
            performOnMainActor {
                handler(newValue)
            }
        }
    }
    
    
    /// Observes the values identified by the given default keys, invoking the handler each time any of them changes.
    ///
    /// The handler is invoked on the main actor: synchronously if the value changed on the main thread; otherwise, asynchronously.
    ///
    /// - Parameters:
    ///   - keys: The default keys of the values to observe.
    ///   - initial: If `true`, the handler is invoked once, before this method returns when it is called on the main thread.
    ///   - handler: The closure to invoke.
    /// - Returns: An observation that stops observing when it is canceled or deallocated.
    func observe(_ keys: [DefaultKeys], initial: Bool = false, using handler: @escaping @MainActor () -> Void) -> DefaultsObservation {
        
        DefaultsObservation(userDefaults: self, keys: keys, initial: initial) { _ in
            performOnMainActor(handler)
        }
    }
}


/// Performs the given closure on the main actor, synchronously if the current thread is the main thread.
///
/// - Parameters:
///   - body: The closure to perform.
private func performOnMainActor(_ body: @escaping @MainActor () -> Void) {
    
    if Thread.isMainThread {
        MainActor.assumeIsolated(body)
    } else {
        Task { @MainActor in body() }
    }
}


public final class DefaultsObservation: NSObject {
    
    // MARK: Private Properties
    
    private var userDefaults: UserDefaults?
    private let keys: [String]
    private let handler: @Sendable (Any?) -> Void
    private var lastValues: [String: Any] = [:]
    
    
    // MARK: Lifecycle
    
    /// Returns a new `DefaultsObservation` that starts observing the given keys.
    ///
    /// - Parameters:
    ///   - userDefaults: The user defaults to observe.
    ///   - keys: The default keys to observe.
    ///   - initial: If `true`, the handler is invoked with the value of the first key before this initializer returns.
    ///   - handler: The closure to invoke with the new value of the changed key.
    init(userDefaults: UserDefaults, keys: [DefaultKeys], initial: Bool, handler: @escaping @Sendable (Any?) -> Void) {
        
        assert(Set(keys).count == keys.count)
        
        self.userDefaults = userDefaults
        self.keys = keys.map(\.rawValue)
        self.handler = handler
        
        super.init()
        
        for key in self.keys {
            self.lastValues[key] = userDefaults.object(forKey: key)
            unsafe userDefaults.addObserver(self, forKeyPath: key, options: .new, context: nil)
        }
        
        if initial {
            handler(self.keys.first.flatMap(userDefaults.object(forKey:)))
        }
    }
    
    
    deinit {
        self.cancel()
    }
    
    
    // MARK: Public Methods
    
    /// Stops observing the user defaults.
    public func cancel() {
        
        for key in self.keys {
            self.userDefaults?.removeObserver(self, forKeyPath: key)
        }
        self.userDefaults = nil
    }
    
    
    // MARK: KVO
    
    public override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        
        guard
            let keyPath,
            self.keys.contains(keyPath),
            object as? NSObject == self.userDefaults
        else { return unsafe super.observeValue(forKeyPath: keyPath, of: object, change: change, context: context) }
        
        let newValue = change?[.newKey].flatMap { $0 is NSNull ? nil : $0 }
        
        // -> KVO can be invoked multiple times with UserDefaults even if the value doesn't change.
        guard (newValue as? NSObject) != (self.lastValues[keyPath] as? NSObject) else { return }
        
        self.lastValues[keyPath] = newValue
        self.handler(newValue)
    }
}
