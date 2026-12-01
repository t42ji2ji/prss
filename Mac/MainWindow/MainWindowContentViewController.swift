//
//  MainWindowContentViewController.swift
//  NetNewsWire
//
//  Created by Brent Simmons on 10/11/26.
//  Copyright © 2026 Ranchero Software. All rights reserved.
//

import AppKit
import SwiftUI

/// The main window’s content: the split view controller beside the AI assistant column.
/// The split view controller is swapped when the timeline layout changes.
final class MainWindowContentViewController: NSViewController {

	var splitViewController: NSSplitViewController? {
		didSet {
			if splitViewController !== oldValue {
				replaceSplitViewController(oldValue)
			}
		}
	}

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

		assistantPanel.translatesAutoresizingMaskIntoConstraints = false
		assistantButton.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(assistantButton)
		view.addSubview(assistantPanel)
		let width = assistantPanel.widthAnchor.constraint(equalToConstant: assistant.isOpen ? Self.assistantWidth : 0)
		assistantWidthConstraint = width
		NSLayoutConstraint.activate([
			assistantPanel.topAnchor.constraint(equalTo: view.topAnchor),
			assistantPanel.bottomAnchor.constraint(equalTo: view.bottomAnchor),
			assistantPanel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			width,
			assistantButton.trailingAnchor.constraint(equalTo: assistantPanel.leadingAnchor, constant: -8),
			assistantButton.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8)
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
		guard let splitViewController else {
			return
		}

		addChild(splitViewController)
		let splitView = splitViewController.view
		splitView.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(splitView, positioned: .below, relativeTo: assistantButton)

		NSLayoutConstraint.activate([
			splitView.topAnchor.constraint(equalTo: view.topAnchor),
			splitView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
			splitView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			splitView.trailingAnchor.constraint(equalTo: assistantPanel.leadingAnchor)
		])
	}
}
