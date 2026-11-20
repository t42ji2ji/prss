//
//  MainWindowContentViewController.swift
//  NetNewsWire
//
//  Created by Brent Simmons on 10/11/26.
//  Copyright © 2026 Ranchero Software. All rights reserved.
//

import AppKit
import SwiftUI

/// The main window’s content where the status bar is available: the split view controller above the status bar.
/// The split view controller is swapped when the timeline layout changes. The status bar stays.
final class MainWindowContentViewController: NSViewController {

	let statusBarView = MainWindowStatusBarView()

	var splitViewController: NSSplitViewController? {
		didSet {
			if splitViewController !== oldValue {
				replaceSplitViewController(oldValue)
			}
		}
	}

	var isStatusBarHidden = false {
		didSet {
			if isStatusBarHidden != oldValue {
				updateStatusBarVisibility()
			}
		}
	}

	private var splitViewBottomToStatusBarConstraint: NSLayoutConstraint?
	private var splitViewBottomToEdgeConstraint: NSLayoutConstraint?

	// The AI assistant: a column pushed in at the right edge, and the button that opens it.
	let assistant = AssistantModel()
	private static let assistantWidth: CGFloat = 380
	private var assistantWidthConstraint: NSLayoutConstraint?
	private lazy var assistantPanel: NSHostingView<AssistantColumn> = {
		let host = NSHostingView(rootView: AssistantColumn(model: assistant, width: Self.assistantWidth) { [weak self] in self?.toggleAssistant() })
		host.sizingOptions = []
		host.clipsToBounds = true
		return host
	}()
	private lazy var assistantButton: NSHostingView<AssistantButton> = {
		NSHostingView(rootView: AssistantButton(model: assistant) { [weak self] in self?.toggleAssistant() })
	}()

	override func loadView() {
		view = NSView()

		statusBarView.translatesAutoresizingMaskIntoConstraints = false
		assistantPanel.translatesAutoresizingMaskIntoConstraints = false
		assistantButton.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(statusBarView)
		view.addSubview(assistantButton)
		view.addSubview(assistantPanel)
		let width = assistantPanel.widthAnchor.constraint(equalToConstant: assistant.isOpen ? Self.assistantWidth : 0)
		assistantWidthConstraint = width
		NSLayoutConstraint.activate([
			statusBarView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			statusBarView.trailingAnchor.constraint(equalTo: assistantPanel.leadingAnchor),
			statusBarView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
			assistantPanel.topAnchor.constraint(equalTo: view.topAnchor),
			assistantPanel.bottomAnchor.constraint(equalTo: view.bottomAnchor),
			assistantPanel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			width,
			assistantButton.trailingAnchor.constraint(equalTo: assistantPanel.leadingAnchor, constant: -8),
			assistantButton.bottomAnchor.constraint(equalTo: statusBarView.topAnchor, constant: -8)
		])
		assistantPanel.isHidden = !assistant.isOpen
		assistantButton.isHidden = assistant.isOpen
		if assistant.isOpen {
			assistant.openUnseenDigest()
		}

		NotificationCenter.default.addObserver(self, selector: #selector(selectionDidChange(_:)), name: .assistantSelectionDidChange, object: nil)
		NotificationCenter.default.addObserver(self, selector: #selector(appDidBecomeActive(_:)), name: NSApplication.didBecomeActiveNotification, object: nil)
	}

	@objc private func appDidBecomeActive(_ note: Notification) {
		assistant.refreshDigest()
		if assistant.isOpen {
			assistant.openUnseenDigest()
		}
	}

	func toggleAssistant() {
		assistant.isOpen.toggle()
		let open = assistant.isOpen
		if open {
			assistant.openUnseenDigest()
		}
		assistantButton.isHidden = open
		assistantPanel.isHidden = false
		NSAnimationContext.runAnimationGroup { context in
			context.duration = 0.18
			context.allowsImplicitAnimation = true
			assistantWidthConstraint?.animator().constant = open ? Self.assistantWidth : 0
			view.layoutSubtreeIfNeeded()
		} completionHandler: {
			MainActor.assumeIsolated {
				self.assistantPanel.isHidden = !self.assistant.isOpen
				if self.assistant.isOpen {
					self.assistant.focusRequest += 1
				}
			}
		}
	}

	@objc private func selectionDidChange(_ note: Notification) {
		guard note.object as? NSWindow === view.window, let text = note.userInfo?["text"] as? String else {
			return
		}
		assistant.selection = text.isEmpty ? nil : text
	}
}

// MARK: - Private

private extension MainWindowContentViewController {

	func replaceSplitViewController(_ oldSplitViewController: NSSplitViewController?) {
		if let oldSplitViewController {
			oldSplitViewController.view.removeFromSuperview()
			oldSplitViewController.removeFromParent()
		}
		splitViewBottomToStatusBarConstraint = nil
		splitViewBottomToEdgeConstraint = nil

		guard let splitViewController else {
			return
		}

		addChild(splitViewController)
		let splitView = splitViewController.view
		splitView.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(splitView, positioned: .below, relativeTo: statusBarView)

		splitViewBottomToStatusBarConstraint = splitView.bottomAnchor.constraint(equalTo: statusBarView.topAnchor)
		splitViewBottomToEdgeConstraint = splitView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
		NSLayoutConstraint.activate([
			splitView.topAnchor.constraint(equalTo: view.topAnchor),
			splitView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			splitView.trailingAnchor.constraint(equalTo: assistantPanel.leadingAnchor)
		])
		updateStatusBarVisibility()
	}

	func updateStatusBarVisibility() {
		statusBarView.isHidden = isStatusBarHidden
		// Deactivate before activating so the two bottom constraints never conflict.
		splitViewBottomToStatusBarConstraint?.isActive = false
		splitViewBottomToEdgeConstraint?.isActive = false
		let activeConstraint = isStatusBarHidden ? splitViewBottomToEdgeConstraint : splitViewBottomToStatusBarConstraint
		activeConstraint?.isActive = true
	}
}
