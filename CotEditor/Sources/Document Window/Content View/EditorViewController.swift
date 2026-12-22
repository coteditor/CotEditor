//
//  EditorViewController.swift
//
//  CotEditor
//  https://coteditor.com
//
//  Created by nakamuxu on 2006-03-18.
//
//  ---------------------------------------------------------------------------
//
//  © 2004-2007 nakamuxu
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
import Defaults

final class EditorViewController: NSSplitViewController {
    
    // MARK: Public Properties
    
    var textView: EditorTextView  { self.textViewController.textView }
    
    
    // MARK: Private Properties
    
    private let document: TextDocument
    private let splitState: SplitState
    
    private lazy var outlineNavigator = OutlineNavigator()
    private lazy var textViewController = EditorTextViewController(document: self.document)
    private lazy var textViewItem = NSSplitViewItem(viewController: self.textViewController)
    private var navigationBarItem: NSSplitViewItem?
    private var navigationBarController: NSSplitViewItemAccessoryViewController?
    
    private var outlineObserver: Task<Void, Never>?
    private var defaultObservers: Set<DefaultsObservation> = []
    
    
    // MARK: Lifecycle
    
    init(document: TextDocument, splitState: SplitState) {
        
        self.document = document
        self.splitState = splitState
        
        super.init(nibName: nil, bundle: nil)
    }
    
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        
        fatalError("init(coder:) has not been implemented")
    }
    
    
    override func viewDidLoad() {
        
        super.viewDidLoad()
        
        self.splitView.isVertical = false
        
        self.addSplitViewItem(self.textViewItem)
        
        // setup navigation bar
        self.updateNavigationBarPlacement()
        self.defaultObservers = [
            UserDefaults.standard.observe(.showNavigationBar) { [weak self] in
                self?.setNavigationBarHidden(!$0, animate: true)
            },
            UserDefaults.standard.observe(.prefersOpaqueBarBackground) { [weak self] _ in
                self?.updateNavigationBarPlacement()
            },
        ]
        
        self.outlineNavigator.textView = self.textView
        
        // set accessibility
        self.view.setAccessibilityElement(true)
        self.view.setAccessibilityRole(.group)
        self.view.setAccessibilityLabel(String(localized: "Editor", table: "Document", comment: "accessibility label"))
    }
    
    
    override func viewWillAppear() {
        
        super.viewWillAppear()
        
        self.outlineObserver = Task { [weak self, document] in
            for await items in Observations({ document.syntaxController.outlineItems }) {
                self?.outlineNavigator.items = items
            }
        }
    }
    
    
    override func viewDidDisappear() {
        
        super.viewDidDisappear()
        
        self.outlineObserver?.cancel()
    }
    
    
    // MARK: Split View Controller Methods
    
    override func splitView(_ splitView: NSSplitView, effectiveRect proposedEffectiveRect: NSRect, forDrawnRect drawnRect: NSRect, ofDividerAt dividerIndex: Int) -> NSRect {
        
        // avoid showing draggable cursor for the navigation bar boundary
        .zero
    }
    
    
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        
        switch item.action {
            case #selector(toggleNavigationBar):
                (item as? NSMenuItem)?.title = !self.isNavigationBarHidden
                    ? String(localized: "Hide Navigation Bar", table: "MainMenu", comment: "verb; menu item")
                    : String(localized: "Show Navigation Bar", table: "MainMenu", comment: "verb; menu item")
                
            case #selector(openOutlineMenu):
                return self.outlineNavigator.items?.isEmpty == false
                
            case #selector(selectPrevItemOfOutlineMenu):
                return self.outlineNavigator.canSelectPreviousItem
                
            case #selector(selectNextItemOfOutlineMenu):
                return self.outlineNavigator.canSelectNextItem
                
            default: break
        }
        
        return super.validateUserInterfaceItem(item)
    }
    
    
    // MARK: Action Messages
    
    /// Toggles visibility of navigation bar with fancy animation (sync all documents).
    @IBAction func toggleNavigationBar(_ sender: Any?) {
        
        // toggle based on the actual state, because the outline menu command shows the bar without changing the setting
        let isHidden = !self.isNavigationBarHidden
        
        UserDefaults.standard[.showNavigationBar] = !isHidden
        self.setNavigationBarHidden(isHidden, animate: true)
    }
    
    
    /// Shows the menu items of the outline menu in the navigation bar.
    @IBAction func openOutlineMenu(_ sender: Any) {
        
        // place the outline menu in the window before opening it
        self.setNavigationBarHidden(false)
        self.view.layoutSubtreeIfNeeded()
        
        self.outlineNavigator.isOutlinePickerPresented = true
    }
    
    
    /// Selects the previous outline item.
    @IBAction func selectPrevItemOfOutlineMenu(_ sender: Any?) {
        
        self.outlineNavigator.selectPreviousItem()
    }
    
    
    /// Selects the next outline item.
    @IBAction func selectNextItemOfOutlineMenu(_ sender: Any?) {
        
        self.outlineNavigator.selectNextItem()
    }
    
    
    // MARK: Private Methods
    
    /// Whether the navigation bar is currently hidden.
    private var isNavigationBarHidden: Bool {
        
        self.navigationBarController?.isHidden ?? self.navigationBarItem?.isCollapsed ?? true
    }
    
    
    /// Places the navigation bar either over the text view, to blend it with the toolbar, or above the text view, to keep both opaque.
    private func updateNavigationBarPlacement() {
        
        let isOpaque = if #available(macOS 27.3, *) {
            UserDefaults.standard[.prefersOpaqueBarBackground]
        } else {
            // avoid using the accessory, which has no background in the lower split pane (2026-07, macOS 27-beta.3, fixed in macOS 27.3, FB23877520)
            true
        }
        
        guard isOpaque ? self.navigationBarItem == nil : self.navigationBarController == nil else { return }
        
        let navigationBar = NavigationBar(outlineNavigator: self.outlineNavigator, splitState: self.splitState, isOpaque: isOpaque)
        if isOpaque {
            self.textViewItem.topAlignedAccessoryViewControllers = []
            self.navigationBarController = nil
            
            let item = NSSplitViewItem(viewController: NSHostingController(rootView: navigationBar))
            self.insertSplitViewItem(item, at: 0)
            self.navigationBarItem = item
        } else {
            if let item = self.navigationBarItem {
                self.removeSplitViewItem(item)
                self.navigationBarItem = nil
            }
            
            let controller = NSSplitViewItemAccessoryViewController()
            controller.view = NSHostingView(rootView: navigationBar)
            controller.automaticallyAppliesContentInsets = false
            self.textViewItem.addTopAlignedAccessoryViewController(controller)
            self.navigationBarController = controller
        }
        self.setNavigationBarHidden(!UserDefaults.standard[.showNavigationBar])
    }
    
    
    /// Shows or hides the navigation bar.
    ///
    /// - Parameters:
    ///   - isHidden: Whether to hide the navigation bar.
    ///   - animate: Whether to animate the change.
    private func setNavigationBarHidden(_ isHidden: Bool, animate: Bool = false) {
        
        if let controller = self.navigationBarController {
            (animate ? controller.animator() : controller).isHidden = isHidden
        } else if let item = self.navigationBarItem {
            (animate ? item.animator() : item).isCollapsed = isHidden
        }
    }
}
