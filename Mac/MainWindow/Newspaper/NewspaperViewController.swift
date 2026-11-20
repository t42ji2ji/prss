//
//  NewspaperViewController.swift
//  NetNewsWire
//

import AppKit
import SwiftUI

// The content pane of the newspaper layout: the front page, and the article view sliding in over it from the right.
// The timeline lives here too, hidden: it still loads and selects the articles, so everything keyed to its
// selection (the article view, Reader View, the AI panel, read status) keeps working.
final class NewspaperViewController: NSViewController {

	let model: NewspaperModel
	private let translator = NewspaperTranslator()
	private let timeline: NSViewController
	private let detail: DetailViewController
	private let articleView = NSView()
	private var keyMonitor: Any?
	private var navigationMonitor: Any?
	private(set) var isShowingArticle = false
	private var lastArticleClosed = false   // forward (mouse button, swipe, ⌘]) reopens it
	private var swipeX: CGFloat = 0         // a two-finger horizontal swipe in progress
	private var swipeDone = false

	init(model: NewspaperModel, timeline: NSViewController, detail: DetailViewController) {
		self.model = model
		self.timeline = timeline
		self.detail = detail
		super.init(nibName: nil, bundle: nil)
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) {
		fatalError("init(coder:) is not supported")
	}

	override func loadView() {
		let root = NSView()
		let page = NSHostingView(rootView: NewspaperView(model: model))
		page.frame = root.bounds
		page.autoresizingMask = [.width, .height]
		root.addSubview(page)

		addChild(timeline)
		timeline.view.isHidden = true
		timeline.view.frame = NSRect(x: 0, y: 0, width: 400, height: 400)
		root.addSubview(timeline.view)

		articleView.wantsLayer = true
		articleView.layer?.backgroundColor = NSColor.textBackgroundColor.cgColor
		articleView.shadow = {
			let shadow = NSShadow()
			shadow.shadowBlurRadius = 18
			shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
			return shadow
		}()
		articleView.isHidden = true
		articleView.frame = root.bounds
		articleView.autoresizingMask = [.width, .height]
		translator.evaluate = { [weak detail] script in
			await detail?.evaluateInArticle(script)
		}
		let bar = NSHostingView(rootView: NewspaperArticleBar(translator: translator) { [weak self] in self?.hideArticle() })
		bar.translatesAutoresizingMaskIntoConstraints = false
		addChild(detail)
		detail.view.translatesAutoresizingMaskIntoConstraints = false
		articleView.addSubview(bar)
		articleView.addSubview(detail.view)
		NSLayoutConstraint.activate([
			bar.topAnchor.constraint(equalTo: articleView.safeAreaLayoutGuide.topAnchor),
			bar.leadingAnchor.constraint(equalTo: articleView.leadingAnchor),
			bar.trailingAnchor.constraint(equalTo: articleView.trailingAnchor),
			bar.heightAnchor.constraint(equalToConstant: 36),
			detail.view.topAnchor.constraint(equalTo: bar.bottomAnchor),
			detail.view.leadingAnchor.constraint(equalTo: articleView.leadingAnchor),
			detail.view.trailingAnchor.constraint(equalTo: articleView.trailingAnchor),
			detail.view.bottomAnchor.constraint(equalTo: articleView.bottomAnchor)
		])
		root.addSubview(articleView)
		view = root

		// Back and forward like a browser: the mouse's side buttons, a swipe, ⌘[ and ⌘].
		navigationMonitor = NSEvent.addLocalMonitorForEvents(matching: [.otherMouseDown, .swipe, .keyDown, .scrollWheel]) { [weak self] event in
			guard let self, event.window === self.view.window else {
				return event
			}
			var back = false, forward = false
			switch event.type {
			case .otherMouseDown:
				back = event.buttonNumber == 3
				forward = event.buttonNumber == 4
			case .swipe:
				back = event.deltaX > 0
				forward = event.deltaX < 0
			case .scrollWheel:
				// Two fingers sideways, like Safari's back and forward; mostly-vertical scrolling is left alone.
				if event.phase == .began {
					swipeX = 0
					swipeDone = false
				}
				guard event.phase == .changed, !swipeDone, abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) * 2 else {
					return event
				}
				swipeX += event.scrollingDeltaX
				if swipeX > 140 {
					back = true
					swipeDone = true
				} else if swipeX < -140 {
					forward = true
					swipeDone = true
				}
			case .keyDown:
				guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else {
					return event
				}
				back = event.charactersIgnoringModifiers == "["
				forward = event.charactersIgnoringModifiers == "]"
			default:
				break
			}
			if back, self.isShowingArticle {
				self.hideArticle()
				return nil
			}
			if forward, !self.isShowingArticle, self.lastArticleClosed {
				self.showArticle()
				return nil
			}
			return event
		}

		// Esc goes back to the paper, unless a text field (the AI composer, search) has the keyboard.
		keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
			guard let self, event.keyCode == 53, self.isShowingArticle, event.window === self.view.window,
				  !(event.window?.firstResponder is NSText) else {
				return event
			}
			self.hideArticle()
			return nil
		}
	}

	// Another article is showing: its page starts untranslated.
	func articleDidChange() {
		translator.reset()
	}

	func showArticle() {
		guard !isShowingArticle else {
			return
		}
		isShowingArticle = true
		let bounds = view.bounds
		// A short glide with a fade rather than a full-width slide, so the eye isn't dragged across the window.
		articleView.frame = bounds.offsetBy(dx: min(bounds.width * 0.18, 160), dy: 0)
		articleView.alphaValue = 0
		articleView.isHidden = false
		NSAnimationContext.runAnimationGroup { context in
			context.duration = 0.32
			context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
			articleView.animator().frame = bounds
			articleView.animator().alphaValue = 1
		}
	}

	func hideArticle() {
		guard isShowingArticle else {
			return
		}
		isShowingArticle = false
		lastArticleClosed = true
		let bounds = view.bounds
		NSAnimationContext.runAnimationGroup { context in
			context.duration = 0.22
			context.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.6, 1)
			articleView.animator().frame = bounds.offsetBy(dx: min(bounds.width * 0.18, 160), dy: 0)
			articleView.animator().alphaValue = 0
		} completionHandler: {
			MainActor.assumeIsolated {
				if !self.isShowingArticle {
					self.articleView.isHidden = true
				}
			}
		}
	}

	// The panes go back to being parentless, for the other layouts' split views.
	func releasePanes() {
		for monitor in [keyMonitor, navigationMonitor].compactMap({ $0 }) {
			NSEvent.removeMonitor(monitor)
		}
		keyMonitor = nil
		navigationMonitor = nil
		for pane in [timeline, detail as NSViewController] where pane.parent === self {
			pane.view.removeFromSuperview()
			pane.removeFromParent()
			pane.view.isHidden = false
			pane.view.translatesAutoresizingMaskIntoConstraints = true
		}
	}
}
