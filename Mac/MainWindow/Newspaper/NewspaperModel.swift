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

	// One screenful: a hero story, two stories beside it, and a row of three.
	struct Block: Identifiable {
		let id: String
		let hero: Article
		let side: [Article]
		let row: [Article]
	}

	static let articlesPerBlock = 6

	private(set) var articles: [Article] = []   // newest first
	private(set) var visibleBlocks = 4
	private(set) var imageVersion = 0   // bumped when a thumbnail arrives, so cards redraw
	private(set) var iconVersion = 0   // bumped when a feed icon arrives, so the source list redraws
	// Pictures found on the article's own page (og:image) for stories whose feed carries none; "" when the page has none.
	private(set) var pageImages: [String: String] = NewspaperModel.loadPageImages()
	private(set) var feeds: [Feed] = []
	// One source's own page (right-click ▸ 看這個來源的文章); nil is the paper.
	private(set) var focusedFeed: Feed?
	// The starred stories' own page (sidebar ▸ 收藏).
	private(set) var showingStarred = false
	private(set) var excluded: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "NewspaperExcludedFeeds") ?? [])

	// Today's brief: the newest "今日閱讀重點" conversation the morning job (Tools/daily-digest) wrote.
	struct Digest {
		let id: UUID
		let text: String
		let updated: Date
	}
	private(set) var digest: Digest?
	private(set) var digestRunning = false
	private(set) var digestError: String?

	@ObservationIgnored var open: ((Article) -> Void)?
	@ObservationIgnored var continueDigest: ((UUID) -> Void)?
	@ObservationIgnored var unsubscribe: ((Feed) -> Void)?
	@ObservationIgnored var sourcesDidChange: (() -> Void)?
	@ObservationIgnored var closeArticle: (() -> Void)?
	@ObservationIgnored private var pageImageQueue: [(id: String, link: String)] = []
	@ObservationIgnored private var pageImageLookups = Set<String>()
	@ObservationIgnored private var pageImageTasks = 0
	@ObservationIgnored private var savePending = false

	init() {
		NotificationCenter.default.addObserver(self, selector: #selector(thumbnailDidBecomeAvailable(_:)), name: .thumbnailDidBecomeAvailable, object: nil)
		NotificationCenter.default.addObserver(self, selector: #selector(feedIconDidChange(_:)), name: .feedIconImageDidChange, object: nil)
		NotificationCenter.default.addObserver(self, selector: #selector(appDidBecomeActive(_:)), name: NSApplication.didBecomeActiveNotification, object: nil)
		reloadFeeds()
		loadDigest()
	}

	// MARK: - Sources

	func reloadFeeds() {
		feeds = AccountManager.shared.activeAccounts.flatMap { $0.flattenedFeeds() }
			.sorted { $0.nameForDisplay.localizedCaseInsensitiveCompare($1.nameForDisplay) == .orderedAscending }
		IconImageCache.shared.prefetchImagesForFeeds(feeds)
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

	func focus(_ feed: Feed?) {
		focusedFeed = feed
		showingStarred = false
		visibleBlocks = 4
		sourcesDidChange?()
	}

	// One source's own page, from wherever the user is.
	func openSource(_ feed: Feed) {
		closeArticle?()
		if focusedFeed?.feedID != feed.feedID || showingStarred {
			focus(feed)
		}
	}

	// Back to the front page of every ticked source, from a source's own page or an open story.
	func showFrontPage() {
		closeArticle?()
		if focusedFeed != nil || showingStarred {
			focus(nil)
		}
	}

	func showStarred() {
		closeArticle?()
		guard !showingStarred else {
			return
		}
		focus(nil)
		showingStarred = true
		sourcesDidChange?()
	}

	// The feeds the timeline shows: the focused source alone, or every ticked one.
	var shownFeeds: [Feed] {
		focusedFeed.map { [$0] } ?? selectedFeeds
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
		findPageImages()
	}

	func loadMore() {
		guard visibleBlocks * Self.articlesPerBlock < articles.count else {
			return
		}
		visibleBlocks += 3
		findPageImages()
	}

	// Pictures go where pictures show biggest; within a block, newest first.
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
			guard let hero = next(true) else {
				break
			}
			let side = [next(true), next(true)].compactMap { $0 }
			let row = (pictured + plain).sorted { $0.logicalDatePublished > $1.logicalDatePublished }
			result.append(Block(id: hero.articleID, hero: hero, side: side, row: row))
		}
		return result
	}

	// MARK: - Images

	// The feed's own picture, else the one on the article's page.
	func imageURL(_ article: Article) -> String? {
		if let url = ArticleThumbnailFinder.shared.thumbnailURL(for: article, mode: .large) {
			return url
		}
		guard let url = pageImages[article.articleID], !url.isEmpty else {
			return nil
		}
		return url
	}

	// Looks up page pictures for the stories on screen and the next blocks, a few pages at a time.
	private func findPageImages() {
		let upcoming = articles.prefix((visibleBlocks + 3) * Self.articlesPerBlock)
		for article in upcoming where pageImages[article.articleID] == nil && !pageImageLookups.contains(article.articleID) {
			guard ArticleThumbnailFinder.shared.thumbnailURL(for: article, mode: .large) == nil, let link = article.preferredLink else {
				continue
			}
			pageImageLookups.insert(article.articleID)
			pageImageQueue.append((article.articleID, link))
		}
		while pageImageTasks < 4, !pageImageQueue.isEmpty {
			let next = pageImageQueue.removeFirst()
			pageImageTasks += 1
			Task {
				let url = await Self.pageImage(next.link)
				pageImageTasks -= 1
				pageImages[next.id] = url ?? ""
				schedulePageImageSave()
				findPageImages()
			}
		}
	}

	nonisolated private static let metaImage = try? NSRegularExpression(
		pattern: #"<meta[^>]+(?:property|name)\s*=\s*["'](?:og:image|og:image:url|twitter:image)["'][^>]*>"#, options: [.caseInsensitive])
	nonisolated private static let contentAttribute = try? NSRegularExpression(pattern: #"content\s*=\s*["']([^"']+)["']"#, options: [.caseInsensitive])

	nonisolated private static func pageImage(_ link: String) async -> String? {
		guard let url = URL(string: link) else {
			return nil
		}
		var request = URLRequest(url: url, timeoutInterval: 15)
		request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
		guard let (data, response) = try? await URLSession.shared.data(for: request) else {
			return nil
		}
		// The meta tags are in the head; no need to read a whole long page.
		let html = String(decoding: data.prefix(400_000), as: UTF8.self)
		let range = NSRange(html.startIndex..., in: html)
		guard let tag = metaImage?.firstMatch(in: html, range: range).flatMap({ Range($0.range, in: html) }).map({ String(html[$0]) }),
			  let value = contentAttribute?.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)).flatMap({ Range($0.range(at: 1), in: tag) }) else {
			return nil
		}
		let raw = String(tag[value]).replacingOccurrences(of: "&amp;", with: "&")
		return URL(string: raw, relativeTo: response.url ?? url)?.absoluteString
	}

	private static var pageImagesFile: URL {
		FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
			.appendingPathComponent("NetNewsWire/NewspaperPageImages.json")
	}

	private static func loadPageImages() -> [String: String] {
		guard let data = try? Data(contentsOf: pageImagesFile) else {
			return [:]
		}
		return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
	}

	private func schedulePageImageSave() {
		guard !savePending else {
			return
		}
		savePending = true
		Task {
			try? await Task.sleep(for: .seconds(2))
			savePending = false
			if let data = try? JSONEncoder().encode(pageImages) {
				try? data.write(to: Self.pageImagesFile, options: .atomic)
			}
		}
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

	@objc private func feedIconDidChange(_ note: Notification) {
		iconVersion += 1
	}

	@objc private func appDidBecomeActive(_ note: Notification) {
		loadDigest()
	}

	// MARK: - Today's brief

	private struct SavedConversation: Decodable {
		struct Entry: Decodable {
			let type: String
			let text: String
		}
		let title: String
		let updated: Date
		let entries: [Entry]
	}

	func loadDigest() {
		let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
			.appendingPathComponent("NetNewsWire/Assistant", isDirectory: true)
		let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
		let newest = files.compactMap { url -> Digest? in
			guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
				  let data = try? Data(contentsOf: url),
				  let saved = try? JSONDecoder().decode(SavedConversation.self, from: data),
				  saved.title.hasPrefix(AssistantModel.digestPrefix),
				  let text = saved.entries.first(where: { $0.type == "assistant" })?.text else {
				return nil
			}
			return Digest(id: id, text: text, updated: saved.updated)
		}.max { $0.updated < $1.updated }
		if newest?.id != digest?.id {
			digest = newest
		}
	}

	var digestIsToday: Bool {
		digest.map { Calendar.current.isDateInToday($0.updated) } ?? false
	}

	// Runs the morning job now (the same script the LaunchAgent runs at 07:30).
	func runDigest() {
		guard !digestRunning else {
			return
		}
		let script = NSHomeDirectory() + "/me/NetNewsWire/Tools/daily-digest"
		guard FileManager.default.isExecutableFile(atPath: script) else {
			digestError = NSLocalizedString("找不到整理程式（Tools/daily-digest）。", comment: "Newspaper")
			return
		}
		digestRunning = true
		digestError = nil
		Task {
			let (status, output) = await Self.run("/usr/bin/env", ["python3", script])
			digestRunning = false
			if status != 0 {
				digestError = output.split(separator: "\n").last.map(String.init) ?? NSLocalizedString("整理失敗。", comment: "Newspaper")
			}
			loadDigest()
		}
	}

	nonisolated private static func run(_ executable: String, _ arguments: [String]) async -> (Int32, String) {
		await withCheckedContinuation { continuation in
			let p = Process()
			p.executableURL = URL(fileURLWithPath: executable)
			p.arguments = arguments
			var env = ProcessInfo.processInfo.environment
			env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
			p.environment = env
			let pipe = Pipe()
			p.standardOutput = pipe
			p.standardError = pipe
			p.terminationHandler = { process in
				let data = pipe.fileHandleForReading.readDataToEndOfFile()
				continuation.resume(returning: (process.terminationStatus, String(decoding: data, as: UTF8.self)))
			}
			do {
				try p.run()
			} catch {
				continuation.resume(returning: (-1, error.localizedDescription))
			}
		}
	}

	// A link in the brief that points at a story in the paper opens it here.
	func article(for url: URL) -> Article? {
		let target = url.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
		return articles.first { article in
			[article.preferredLink, article.link, article.externalLink].compactMap { $0 }.contains {
				$0.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == target
			}
		}
	}
}
