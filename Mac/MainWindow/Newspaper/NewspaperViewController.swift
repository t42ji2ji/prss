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
	private(set) var isShowingArticle = false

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
		articleView.frame = bounds.offsetBy(dx: bounds.width, dy: 0)
		articleView.isHidden = false
		NSAnimationContext.runAnimationGroup { context in
			context.duration = 0.22
			context.timingFunction = CAMediaTimingFunction(name: .easeOut)
			articleView.animator().frame = bounds
		}
	}

	func hideArticle() {
		guard isShowingArticle else {
			return
		}
		isShowingArticle = false
		let bounds = view.bounds
		NSAnimationContext.runAnimationGroup { context in
			context.duration = 0.18
			context.timingFunction = CAMediaTimingFunction(name: .easeIn)
			articleView.animator().frame = bounds.offsetBy(dx: bounds.width, dy: 0)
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
		if let monitor = keyMonitor {
			NSEvent.removeMonitor(monitor)
			keyMonitor = nil
		}
		for pane in [timeline, detail as NSViewController] where pane.parent === self {
			pane.view.removeFromSuperview()
			pane.removeFromParent()
			pane.view.isHidden = false
			pane.view.translatesAutoresizingMaskIntoConstraints = true
		}
	}
}
