//
//  AssistantComposer.swift
//  NetNewsWire
//

import AppKit
import SwiftUI

// The message field: Return sends (never while an input method is composing), Shift-Return is a new line,
// typing @ opens the article list, and arrows / Return / Esc drive that list while it is open.
struct AssistantComposer: NSViewRepresentable {
	@Binding var text: String
	@Binding var height: CGFloat
	@Binding var isEmpty: Bool
	let focusRequest: Int
	let mentionActive: Bool
	let onSubmit: () -> Void
	let onMentionQuery: (String?) -> Void
	let onMentionMove: (Int) -> Void
	let onMentionPick: () -> Void
	let onDeleteEmpty: () -> Void

	func makeCoordinator() -> Coordinator { Coordinator(self) }

	func makeNSView(context: Context) -> NSScrollView {
		let scroll = NSScrollView()
		scroll.drawsBackground = false
		scroll.hasVerticalScroller = true
		scroll.autohidesScrollers = true
		scroll.borderType = .noBorder
		let textView = NSTextView()
		textView.delegate = context.coordinator
		textView.setAccessibilityIdentifier("assistantInput")
		textView.font = .systemFont(ofSize: 13)
		textView.textColor = .labelColor
		textView.drawsBackground = false
		textView.isRichText = false
		textView.allowsUndo = true
		textView.isAutomaticQuoteSubstitutionEnabled = false
		textView.isAutomaticDashSubstitutionEnabled = false
		textView.textContainerInset = NSSize(width: 0, height: 2)
		textView.isVerticallyResizable = true
		textView.autoresizingMask = [.width]
		textView.textContainer?.widthTracksTextView = true
		scroll.documentView = textView
		context.coordinator.textView = textView
		return scroll
	}

	func updateNSView(_ scroll: NSScrollView, context: Context) {
		let coordinator = context.coordinator
		coordinator.parent = self
		guard let textView = coordinator.textView else {
			return
		}
		if textView.string != text, !textView.hasMarkedText() {
			textView.string = text
			textView.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
			coordinator.measure()
		}
		if focusRequest != coordinator.lastFocus {
			coordinator.lastFocus = focusRequest
			DispatchQueue.main.async { textView.window?.makeFirstResponder(textView) }
		}
	}

	@MainActor final class Coordinator: NSObject, NSTextViewDelegate {
		var parent: AssistantComposer
		weak var textView: NSTextView?
		var lastFocus = 0

		init(_ parent: AssistantComposer) {
			self.parent = parent
			lastFocus = parent.focusRequest
		}

		func textDidChange(_ notification: Notification) {
			guard let textView else {
				return
			}
			parent.isEmpty = textView.string.isEmpty && !textView.hasMarkedText()
			guard !textView.hasMarkedText() else {
				return
			}
			parent.text = textView.string
			measure()
			parent.onMentionQuery(mentionQuery(textView))
		}

		// The text after an @ that starts a word, up to the caret; nil when the caret isn't in one.
		private func mentionQuery(_ textView: NSTextView) -> String? {
			let caret = textView.selectedRange().location
			let before = (textView.string as NSString).substring(to: min(caret, (textView.string as NSString).length))
			guard let at = before.range(of: "@", options: .backwards) else {
				return nil
			}
			let query = String(before[at.upperBound...])
			let start = before[..<at.lowerBound]
			guard !query.contains("\n"), query.count <= 40, start.isEmpty || start.last?.isWhitespace == true else {
				return nil
			}
			return query
		}

		func measure() {
			guard let textView, let container = textView.textContainer, let layout = textView.layoutManager else {
				return
			}
			layout.ensureLayout(for: container)
			let h = layout.usedRect(for: container).height + textView.textContainerInset.height * 2
			if abs(parent.height - h) > 0.5 {
				parent.height = h
			}
		}

		func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
			if textView.hasMarkedText() {
				return false   // the input method owns Return and arrows while composing
			}
			switch selector {
			case #selector(NSResponder.insertNewline(_:)):
				if parent.mentionActive {
					parent.onMentionPick()
					return true
				}
				if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
					textView.insertNewlineIgnoringFieldEditor(nil)
					return true
				}
				parent.onSubmit()
				return true
			case #selector(NSResponder.insertTab(_:)):
				guard parent.mentionActive else {
					return false
				}
				parent.onMentionPick()
				return true
			case #selector(NSResponder.moveUp(_:)):
				guard parent.mentionActive else {
					return false
				}
				parent.onMentionMove(-1)
				return true
			case #selector(NSResponder.moveDown(_:)):
				guard parent.mentionActive else {
					return false
				}
				parent.onMentionMove(1)
				return true
			case #selector(NSResponder.cancelOperation(_:)):
				parent.onMentionQuery(nil)
				return true
			case #selector(NSResponder.deleteBackward(_:)):
				guard textView.string.isEmpty else {
					return false
				}
				parent.onDeleteEmpty()
				return true
			default:
				return false
			}
		}
	}
}
