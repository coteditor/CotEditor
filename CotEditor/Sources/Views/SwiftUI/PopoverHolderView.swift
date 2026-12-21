//
//  PopoverHolderView.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2023-09-28.
//
//  ---------------------------------------------------------------------------
//
//  © 2023-2026 1024jp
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
import AppKit

extension View {
    
    /// Presents a detachable popover when a given condition is true.
    ///
    /// - Parameters:
    ///   - isPresented: A binding to a Boolean value that determines whether to present the popover content.
    ///   - arrowEdge: The edge of the bounds that defines the location of the popover’s arrow.
    ///   - content: A closure returning the content of the popover.
    /// - Returns: Some view.
    func detachablePopover<Content>(isPresented: Binding<Bool>, arrowEdge: Edge = .top, @ContentBuilder content: () -> Content) -> some View where Content: View {
        
        self.background(PopoverHolderView(isPresented: isPresented, arrowEdge: arrowEdge, content: content))
    }
}


private extension Edge {
    
    var rectEdge: NSRectEdge {
        
        switch self {
            case .trailing: .maxX
            case .leading:  .minX
            case .top:      .minY
            case .bottom:   .maxY
        }
    }
}


private struct PopoverHolderView<Content: View>: NSViewRepresentable {
    
    @Binding var isPresented: Bool
    var arrowEdge: Edge
    @ContentBuilder var content: Content
    
    
    func makeNSView(context: Context) -> NSView {
        
        NSView()
    }
    
    
    func updateNSView(_ nsView: NSView, context: Context) {
        
        context.coordinator.update(self, in: nsView)
    }
    
    
    func makeCoordinator() -> Coordinator {
        
        Coordinator(self)
    }
    
    
    @MainActor final class Coordinator: NSObject, NSPopoverDelegate {
        
        private let popover = NSPopover()
        private let hostingController: NSHostingController<Content>
        private var isPresented: Binding<Bool>
        
        
        init(_ holder: PopoverHolderView) {
            
            self.hostingController = NSHostingController(rootView: holder.content)
            self.isPresented = holder.$isPresented
            
            super.init()
            
            self.popover.delegate = self
            self.popover.contentViewController = self.hostingController
            self.popover.behavior = .transient
        }
        
        
        /// Updates the content and visibility of the popover.
        ///
        /// - Parameters:
        ///   - holder: The current popover holder.
        ///   - view: The view relative to which the popover should be positioned.
        func update(_ holder: PopoverHolderView, in view: NSView) {
            
            self.isPresented = holder.$isPresented
            self.hostingController.rootView = holder.content
            
            if holder.isPresented {
                self.popover.show(relativeTo: view.bounds, of: view, preferredEdge: holder.arrowEdge.rectEdge)
            } else {
                self.popover.close()
            }
        }
        
        
        func popoverDidClose(_ notification: Notification) {
            
            self.isPresented.wrappedValue = false
        }
        
        
        func popoverShouldDetach(_ popover: NSPopover) -> Bool {
            
            true
        }
    }
}
