//
//  FindPanelContentViewController.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by 1024jp on 2016-06-26.
//
//  ---------------------------------------------------------------------------
//
//  © 2014-2026 1024jp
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
import SwiftUI

final class FindPanelContentViewController: NSSplitViewController {
    
    // MARK: Private Properties
    
    private static let defaultResultViewHeight: Double = 200
    
    private let resultModel = FindPanelResultView.Model()
    
    @ViewLoading private var fieldSplitViewItem: NSSplitViewItem
    @ViewLoading private var resultSplitViewItem: NSSplitViewItem
    
    private var resultObserver: NotificationCenter.ObservationToken?
    private var resultCollapseObserver: NSKeyValueObservation?
    
    
    // MARK: Lifecycle
    
    override func loadView() {
        
        self.splitView = FindPanelSplitView()
        self.splitView.isVertical = false
        self.splitView.dividerStyle = .thin
        
        self.view = NSView()
        
        self.splitView.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(self.splitView)
        
        NSLayoutConstraint.activate([
            self.view.topAnchor.constraint(equalTo: self.splitView.topAnchor),
            self.view.bottomAnchor.constraint(equalTo: self.splitView.bottomAnchor),
            self.view.leadingAnchor.constraint(equalTo: self.splitView.leadingAnchor),
            self.view.trailingAnchor.constraint(equalTo: self.splitView.trailingAnchor),
        ])
    }
    
    
    override func viewDidLoad() {
        
        super.viewDidLoad()
        
        let fieldViewItem = NSSplitViewItem(viewController: NSHostingController(rootView: FindPanelFieldView()))
        self.fieldSplitViewItem = fieldViewItem
        
        let resultViewItem = NSSplitViewItem(viewController: NSHostingController(rootView: FindPanelResultView(model: self.resultModel)))
        resultViewItem.isCollapsed = true
        resultViewItem.collapseBehavior = .preferResizingSplitViewWithFixedSiblings
        self.resultSplitViewItem = resultViewItem
        
        let buttonViewItem = NSSplitViewItem(viewController: NSHostingController(rootView: FindPanelButtonView()))
        
        self.splitViewItems = [fieldViewItem, resultViewItem, buttonViewItem]
        
        self.resultObserver = NotificationCenter.default.addObserver(for: TextFinder.DidFindAllMessage.self) { [weak self] message in
            self?.didFinishFindAll(message.matches, sourceString: message.sourceString, for: message.findString, in: message.client)
        }
        self.resultCollapseObserver = resultViewItem.observe(\.isCollapsed, options: .new) { [weak self] _, change in
            guard change.newValue == true else { return }
            
            MainActor.assumeIsolated {
                self?.resultModel.sourceString = nil
                
                guard let textStorage = self?.resultModel.target?.textStorage else { return }
                NotificationCenter.default.post(TextFinder.ClearFindAllHighlightsMessage(), subject: textStorage)
            }
        }
    }
    
    
    override func viewWillAppear() {
        
        super.viewWillAppear()
        
        self.fieldSplitViewItem.holdingPriority = .defaultLow + 1
    }
    
    
    override func viewDidDisappear() {
        
        super.viewDidDisappear()
        
        self.fieldSplitViewItem.holdingPriority = .defaultHigh
        self.resultSplitViewItem.isCollapsed = true
    }
    
    
    // MARK: Split View Controller Methods
    
    override func splitViewDidResizeSubviews(_ notification: Notification) {
        
        super.splitViewDidResizeSubviews(notification)
        
        // re-evaluated in viewDidEndLiveResize() of FindPanelSplitView
        if !self.splitView.inLiveResize {
            self.collapseResultViewIfNeeded()
        }
    }
    
    
    override func splitView(_ splitView: NSSplitView, effectiveRect proposedEffectiveRect: NSRect, forDrawnRect drawnRect: NSRect, ofDividerAt dividerIndex: Int) -> NSRect {
        
        // avoid showing draggable cursor when result view collapsed
        self.resultSplitViewItem.isCollapsed ? .zero : proposedEffectiveRect
    }
    
    
    // MARK: Action Messages
    
    /// Closes the find result view.
    @IBAction func closeResultView(_ sender: Any?) {
        
        self.setResultShown(false)
    }
    
    
    // MARK: Private Methods
    
    /// Collapses the result view if the view is dragged to close.
    ///
    /// - Note:
    ///   Do not invoke this method during live resize; otherwise, the panel can unexpectedly resize.
    ///   cf. [#2123](https://github.com/coteditor/CotEditor/issues/2123)
    fileprivate func collapseResultViewIfNeeded() {
        
        assert(!self.splitView.inLiveResize)
        
        let item = self.resultSplitViewItem
        
        guard
            let view = item.viewController.viewIfLoaded,
            view.frame.height < 1
        else { return }
        
        // switch the collapse behavior temporarily to let the field view absorb
        // the vanishing divider space instead of shrinking the panel by it
        item.collapseBehavior = .preferResizingSiblingsWithFixedSplitView
        defer { item.collapseBehavior = .preferResizingSplitViewWithFixedSiblings }
        
        item.isCollapsed = true
    }
    
    
    /// Notifies the completion of the Find All command.
    ///
    /// - Parameters:
    ///   - matches: The all found matches.
    ///   - sourceString: The searched string if the matches need it to restore truncated lines.
    ///   - findString: The find string.
    ///   - client: The text view where searched.
    private func didFinishFindAll(_ matches: [FindAllMatch], sourceString: String?, for findString: String, in client: NSTextView?) {
        
        // clear the highlights of the previous results in another document
        if let textStorage = self.resultModel.target?.textStorage, textStorage !== client?.textStorage {
            NotificationCenter.default.post(TextFinder.ClearFindAllHighlightsMessage(), subject: textStorage)
        }
        
        self.resultModel.matches = matches
        self.resultModel.findString = findString
        self.resultModel.sourceString = sourceString
        self.resultModel.documentName = client?.documentName
        self.resultModel.target = client
        
        guard !matches.isEmpty else { return }
        
        self.setResultShown(true)
        self.splitView.window?.windowController?.showWindow(self)
    }
    
    
    /// Toggles the visibility of the result view with animation.
    ///
    /// - Parameter shown: `true` to open the result view; otherwise, `false`.
    private func setResultShown(_ shown: Bool) {
        
        let item = self.resultSplitViewItem
        
        if shown {
            item.viewController.view.frame.size.height.clamp(to: Self.defaultResultViewHeight...(.infinity))
        }
        item.animator().isCollapsed = !shown
    }
}


private extension NSTextView {
    
    var documentName: String? {
        
        (self.window?.windowController as? DocumentWindowController)?.fileDocument?.displayName
    }
}


private final class FindPanelSplitView: NSSplitView {
    
    // MARK: Split View Methods
    
    override func viewDidEndLiveResize() {
        
        super.viewDidEndLiveResize()
        
        // a divider drag also runs as a live resize session
        (self.delegate as? FindPanelContentViewController)?.collapseResultViewIfNeeded()
    }
    
    
    override func drawDivider(in rect: NSRect) {
        
        // hide divider completely when the second view (Find All result) is collapsed
        guard
            let subview = self.subviews[safe: 1],
            !self.isSubviewCollapsed(subview),
            subview.frame.height > 1
        else { return }
        
        super.drawDivider(in: rect)
    }
    
    
    // MARK: Accessibility
    
    override func accessibilityChildren() -> [Any]? {
        
        // ignore separators
        super.accessibilityChildren()?
            .filter { ($0 as? any NSAccessibilityProtocol)?.accessibilityRole() != .splitter }
    }
}
