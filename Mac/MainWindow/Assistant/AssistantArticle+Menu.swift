//
//  AssistantArticle+Menu.swift
//  NetNewsWire
//

import AppKit
import Articles
import RSCore

extension AssistantArticle {
	@MainActor init(_ article: Article) {
		let title = article.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
		self.init(id: article.articleID,
				  title: title.isEmpty ? (article.body?.strippingHTML(maxCharacters: 60) ?? "Untitled") : title,
				  feed: article.feed?.nameForDisplay ?? "",
				  link: article.preferredLink)
	}
}

extension Notification.Name {
	// object: the window; userInfo["text"]: the selection as plain text, empty when nothing is selected.
	static let assistantSelectionDidChange = Notification.Name("AssistantSelectionDidChange")
}

extension AppDelegate {

	// View ▸ AI Assistant (⌘J). Jump to Selection gives up ⌘J, which is the assistant key across these apps.
	func installAssistantMenuItem() {
		guard let mainMenu = NSApp.mainMenu else {
			return
		}
		func all(_ menu: NSMenu) -> [NSMenuItem] {
			menu.items.flatMap { [$0] + ($0.submenu.map(all) ?? []) }
		}
		for item in all(mainMenu) where item.action == #selector(NSResponder.centerSelectionInVisibleArea(_:)) {
			item.keyEquivalent = ""
		}
		guard let viewMenu = mainMenu.items.compactMap(\.submenu).first(where: { menu in
			menu.items.contains { $0.action == #selector(NSSplitViewController.toggleSidebar(_:)) }
		}) else {
			return
		}
		viewMenu.addItem(.separator())
		viewMenu.addItem(NSMenuItem(title: NSLocalizedString("AI Assistant", comment: "AI assistant"),
									action: #selector(MainWindowController.toggleAssistant(_:)), keyEquivalent: "j"))
	}
}
