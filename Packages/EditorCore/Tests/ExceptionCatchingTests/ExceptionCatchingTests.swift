//
//  ExceptionCatchingTests.swift
//  ExceptionCatchingTests
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2026-12-09.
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
import ExceptionCatching

struct ExceptionCatchingTests {
    
    @Test func catchException() {
        
        let exception = NSException.catching {
            NSException(name: .rangeException, reason: "reason", userInfo: nil).raise()
        }
        
        #expect(exception?.name == .rangeException)
        #expect(exception?.reason == "reason")
    }
    
    
    @Test func noException() {
        
        var isPerformed = false
        let exception = NSException.catching {
            isPerformed = true
        }
        
        #expect(exception == nil)
        #expect(isPerformed)
    }
}
