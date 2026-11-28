//
//  DefaultsObservationTests.swift
//  DefaultsTests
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

import Foundation
import Testing
@testable import Defaults

@MainActor struct DefaultsObservationTests {
    
    @Test func observeKey() {
        
        let key = DefaultKey<Bool>("Observation Test Key")
        defer { UserDefaults.standard.restore(key: key) }
        
        UserDefaults.standard[key] = false
        
        var values: [Bool] = []
        let observation = UserDefaults.standard.observe(key) { values.append($0) }
        
        UserDefaults.standard[key] = true
        UserDefaults.standard[key] = true
        
        observation.cancel()
        UserDefaults.standard[key] = false
        
        #expect(values == [true])
    }
    
    
    @Test func observeChangeOnBackgroundThread() async {
        
        let key = DefaultKey<Bool>("Observation Background Thread Test Key")
        defer { UserDefaults.standard.restore(key: key) }
        
        UserDefaults.standard[key] = false
        
        var observation: DefaultsObservation?
        let value = await withCheckedContinuation { continuation in
            observation = UserDefaults.standard.observe(key) { continuation.resume(returning: $0) }
            Thread.detachNewThread { UserDefaults.standard[key] = true }
        }
        observation?.cancel()
        
        #expect(value)
    }
    
    
    @Test func initialEmit() {
        
        let key = DefaultKey<Bool>("Observation Initial Emission Test Key")
        defer { UserDefaults.standard.restore(key: key) }
        
        UserDefaults.standard[key] = false
        
        var values: [Bool] = []
        let observation = UserDefaults.standard.observe(key, initial: true) { values.append($0) }
        
        #expect(values == [false])
        
        observation.cancel()
    }
    
    
    @Test func optionalKey() {
        
        let key = DefaultKey<String?>("Observation Optional Test Key")
        defer { UserDefaults.standard.restore(key: key) }
        
        UserDefaults.standard[key] = "cow"
        
        var values: [String?] = []
        let observation = UserDefaults.standard.observe(key) { values.append($0) }
        
        UserDefaults.standard[key] = nil
        
        observation.cancel()
        
        #expect(values == [nil])
    }
    
    
    @Test func rawRepresentable() {
        
        enum Clarus: Int { case dog, cow }
        
        let key = RawRepresentableDefaultKey<Clarus>("Observation Raw Representable Test Key")
        defer { UserDefaults.standard.restore(key: key) }
        
        UserDefaults.standard[key] = .dog
        
        var values: [Clarus] = []
        let observation = UserDefaults.standard.observe(key) { values.append($0) }
        
        UserDefaults.standard[key] = .cow
        
        observation.cancel()
        
        #expect(values == [.cow])
    }
    
    
    @Test func invalidRawRepresentableInitialEmit() {
        
        enum Clarus: Int { case dog, cow }
        
        let key = RawRepresentableDefaultKey<Clarus>("Observation Invalid Raw Representable Test Key")
        defer { UserDefaults.standard.restore(key: key) }
        
        UserDefaults.standard.set(99, forKey: key.rawValue)
        
        var values: [Clarus] = []
        let observation = UserDefaults.standard.observe(key, initial: true) { values.append($0) }
        
        #expect(values == [.dog])
        
        observation.cancel()
    }
    
    
    @Test func observeMultipleKeys() {
        
        let boolKey = DefaultKey<Bool>("Observation Multiple Bool Test Key")
        let intKey = DefaultKey<Int>("Observation Multiple Int Test Key")
        defer {
            UserDefaults.standard.restore(key: boolKey)
            UserDefaults.standard.restore(key: intKey)
        }
        
        UserDefaults.standard[boolKey] = false
        UserDefaults.standard[intKey] = 0
        
        var count = 0
        let observation = UserDefaults.standard.observe([boolKey, intKey], initial: true) { count += 1 }
        
        #expect(count == 1)
        
        UserDefaults.standard[boolKey] = true
        UserDefaults.standard[intKey] = 1
        UserDefaults.standard[intKey] = 1
        
        #expect(count == 3)
        
        observation.cancel()
    }
    
    
    @Test func release() {
        
        let key = DefaultKey<Bool>("Observation Release Test Key")
        defer { UserDefaults.standard.restore(key: key) }
        
        UserDefaults.standard[key] = false
        
        var values: [Bool] = []
        var observations: Set<DefaultsObservation> = [
            UserDefaults.standard.observe(key) { values.append($0) },
        ]
        
        UserDefaults.standard[key] = true
        observations.removeAll()
        UserDefaults.standard[key] = false
        
        #expect(values == [true])
    }
}
