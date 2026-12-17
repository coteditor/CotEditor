//
//  HoleContentView.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2023-08-11.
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

import AppKit
import Combine

final class HoleContentView<HoleView: NSView>: NSView {
    
    // MARK: Private Properties
    
    @Invalidating(.display) private var holes: [NSRect] = []
    
    private var windowOpacityObserver: AnyCancellable?
    private var holeViewObserver: AnyCancellable?
    
    
    // MARK: View Methods
    
    override var isOpaque: Bool {
        
        self.holes.isEmpty
    }
    
    
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        
        super.viewWillMove(toWindow: newWindow)
        
        self.holeViewObserver?.cancel()
        self.holeViewObserver = nil
        
        self.windowOpacityObserver?.cancel()
        self.windowOpacityObserver = newWindow?.publisher(for: \.isOpaque, options: .initial)
            .sink { [unowned self] isOpaque in
                self.holes = isOpaque ? [] : self.holeRects(in: self)
                
                self.holeViewObserver?.cancel()
                self.holeViewObserver = if isOpaque {
                    nil
                } else {
                    NotificationCenter.default.publisher(for: NSView.frameDidChangeNotification)
                        .compactMap { $0.object as? HoleView }
                        .filter { $0.isDescendant(of: self) }
                        .sink { [unowned self] _ in self.holes = self.holeRects(in: self) }
                }
            }
    }
    
    
    override func draw(_ dirtyRect: NSRect) {
        
        guard self.window?.isOpaque == false else { return super.draw(dirtyRect) }
        
        let fillRect = dirtyRect.intersection(self.bounds)
        
        NSColor.windowBackgroundColor.setFill()
        fillRect.fill()
        
        for hole in self.holes {
            hole.intersection(fillRect).fill(using: .clear)
        }
    }
    
    
    // MARK: Private Methods
    
    /// Returns the nonempty safe areas of matching descendant views.
    ///
    /// - Parameter view: The view whose descendants to search.
    /// - Returns: The hole rectangles in the receiver’s coordinate system.
    private func holeRects(in view: NSView) -> [NSRect] {
        
        var rects: [NSRect] = []
        
        for subview in view.subviews {
            rects += self.holeRects(in: subview)
            
            guard subview is HoleView else { continue }
            
            let rect = subview.convert(subview.safeAreaRect, to: self)
            if !rect.isEmpty {
                rects.append(rect)
            }
        }
        
        return rects
    }
}
