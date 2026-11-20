//
//  NewspaperModel.swift
//  NetNewsWire
//

import AppKit
import Observation
import Account
import Articles
import Images

extension Notification.Name {
	// object: the TimelineViewController whose articles changed.
	static let timelineArticlesDidChange = Notification.Name("TimelineArticlesDidChange")
}

// The newspaper layout: the timeline's articles (from the sources ticked in its sidebar) laid out as a front page,
// block after block as the user scrolls. Opening a card selects the article in the timeline, so the article view,
// Reader View and the AI panel all work as in the other layouts.
@MainActor @Observable final class NewspaperModel {

	// One screenful: a lead story, two picture stories, a column of short items, and a wide feature.
	struct Block: Identifiable {
		let id: String
		let lead: Article
		let pictures: [Article]
		let column: [Article]
		let feature: Article?
	}

	static let articlesPerBlock = 8

	private(set) var articles: [Article] = []   // newest first
	private(set) var visibleBlocks = 4
	private(set) var imageVersion = 0   // bumped when a thumbnail arrives, so cards redraw
	private(set) var feeds: [Feed] = []
	private(set) var excluded: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "NewspaperExcludedFeeds") ?? [])

	@ObservationIgnored var open: ((Article) -> Void)?
	@ObservationIgnored var sourcesDidChange: (() -> Void)?
	@ObservationIgnored private var imageURLs = [String: String]()
	@ObservationIgnored private var noImage = Set<String>()

	init() {
		NotificationCenter.default.addObserver(self, selector: #selector(thumbnailDidBecomeAvailable(_:)), name: .thumbnailDidBecomeAvailable, object: nil)
		reloadFeeds()
	}

	// MARK: - Sources

	func reloadFeeds() {
		feeds = AccountManager.shared.activeAccounts.flatMap { $0.flattenedFeeds() }
			.sorted { $0.nameForDisplay.localizedCaseInsensitiveCompare($1.nameForDisplay) == .orderedAscending }
	}

	var selectedFeeds: [Feed] {
		feeds.filter { !excluded.contains($0.feedID) }
	}

	func isIncluded(_ feed: Feed) -> Bool {
		!excluded.contains(feed.feedID)
	}

	func setIncluded(_ feed: Feed, _ included: Bool) {
		if included {
			excluded.remove(feed.feedID)
		} else {
			excluded.insert(feed.feedID)
		}
		saveExcluded()
	}

	func setAll(_ included: Bool) {
		excluded = included ? [] : Set(feeds.map(\.feedID))
		saveExcluded()
	}

	private func saveExcluded() {
		UserDefaults.standard.set(Array(excluded), forKey: "NewspaperExcludedFeeds")
		visibleBlocks = 4
		sourcesDidChange?()
	}

	// MARK: - Articles

	func setArticles(_ new: [Article]) {
		articles = new.sorted { $0.logicalDatePublished > $1.logicalDatePublished }
	}

	func loadMore() {
		guard visibleBlocks * Self.articlesPerBlock < articles.count else {
			return
		}
		visibleBlocks += 3
	}

	// Pictures go where pictures show; the rest fill the column. Within a block, newest first.
	var blocks: [Block] {
		var result: [Block] = []
		var rest = articles.prefix(visibleBlocks * Self.articlesPerBlock)[...]
		while !rest.isEmpty {
			let chunk = Array(rest.prefix(Self.articlesPerBlock))
			rest = rest.dropFirst(Self.articlesPerBlock)
			var pictured = chunk.filter { imageURL($0) != nil }
			var plain = chunk.filter { imageURL($0) == nil }
			func next(_ preferPicture: Bool) -> Article? {
				if preferPicture, !pictured.isEmpty {
					return pictured.removeFirst()
				}
				if !plain.isEmpty {
					return plain.removeFirst()
				}
				return pictured.isEmpty ? nil : pictured.removeFirst()
			}
			guard let lead = next(true) else {
				break
			}
			let pictures = [next(true), next(true)].compactMap { $0 }
			let feature = chunk.count == Self.articlesPerBlock ? next(true) : nil
			let column = (pictured + plain).sorted { $0.logicalDatePublished > $1.logicalDatePublished }
			result.append(Block(id: lead.articleID, lead: lead, pictures: pictures, column: column, feature: feature))
		}
		return result
	}

	// MARK: - Images

	func imageURL(_ article: Article) -> String? {
		if let url = imageURLs[article.articleID] {
			return url
		}
		if noImage.contains(article.articleID) {
			return nil
		}
		guard let url = ArticleThumbnailFinder.shared.thumbnailURL(for: article, mode: .large) else {
			noImage.insert(article.articleID)
			return nil
		}
		imageURLs[article.articleID] = url
		return url
	}

	func image(_ article: Article) -> NSImage? {
		_ = imageVersion
		guard let url = imageURL(article) else {
			return nil
		}
		return ThumbnailDownloader.shared.thumbnail(url: url, mode: .large, feedName: article.feed?.nameForDisplay, articleTitle: article.title)
	}

	@objc private func thumbnailDidBecomeAvailable(_ note: Notification) {
		imageVersion += 1
	}
}
