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

	private(set) var articles: [Article] = []   // newest first; only the chosen day's when one is chosen
	@ObservationIgnored private var allArticles: [Article] = []
	// One day's paper, picked in the row of the past week's days; nil is the latest stories, newest first.
	private(set) var day: Date?
	private(set) var dayCounts: [Date: Int] = [:]   // stories per day (start of day), for the row of days
	private(set) var visibleBlocks = 4
	private(set) var imageVersion = 0   // bumped when a thumbnail arrives, so cards redraw
	private(set) var iconVersion = 0   // bumped when a feed icon arrives, so the source list redraws
	private(set) var unreadVersion = 0   // bumped when unread counts change, so the source list's counts redraw
	// Pictures found on the article's own page (og:image) for stories whose feed carries none; "" when the page has none.
	private(set) var pageImages: [String: String] = NewspaperModel.loadPageImages()
	private(set) var feeds: [Feed] = []
	// The sidebar's sources as the account keeps them: one group per folder, then the feeds in no folder.
	struct SourceGroup: Identifiable {
		let id: String
		let folder: Folder?
		let feeds: [Feed]
	}
	private(set) var groups: [SourceGroup] = []
	private(set) var collapsed: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "NewspaperCollapsedFolders") ?? [])
	// One source's own page (right-click ▸ 看這個來源的文章); nil is the paper.
	private(set) var focusedFeed: Feed?
	// The starred stories' own page (sidebar ▸ 收藏).
	private(set) var showingStarred = false
	// One folder's own front page (click its name in the sidebar); nil with no folder page showing.
	private(set) var focusedFolder: Folder?
	private(set) var excluded: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "NewspaperExcludedFeeds") ?? [])

	// Today's brief: the newest "今日閱讀重點" conversation the morning job (Tools/daily-digest) wrote.
	struct Digest {
		let id: UUID
		let text: String
		let updated: Date
	}
	private(set) var digests: [Digest] = []   // newest first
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
		NotificationCenter.default.addObserver(self, selector: #selector(childrenDidChange(_:)), name: .ChildrenDidChange, object: nil)
		NotificationCenter.default.addObserver(self, selector: #selector(unreadCountDidChange(_:)), name: .UnreadCountDidChange, object: nil)
		reloadFeeds()
		loadDigest()
	}

	// MARK: - Sources

	func reloadFeeds() {
		feeds = AccountManager.shared.activeAccounts.flatMap { $0.flattenedFeeds() }
			.sorted { $0.nameForDisplay.localizedCaseInsensitiveCompare($1.nameForDisplay) == .orderedAscending }
		IconImageCache.shared.prefetchImagesForFeeds(feeds)
		func sorted(_ feeds: Set<Feed>) -> [Feed] {
			feeds.sorted { $0.nameForDisplay.localizedCaseInsensitiveCompare($1.nameForDisplay) == .orderedAscending }
		}
		groups = AccountManager.shared.activeAccounts.flatMap { account in
			let folders = (account.folders ?? []).sorted { $0.nameForDisplay.localizedCaseInsensitiveCompare($1.nameForDisplay) == .orderedAscending }
			return folders.map { SourceGroup(id: account.accountID + "/" + $0.nameForDisplay, folder: $0, feeds: sorted($0.topLevelFeeds)) }
				+ [SourceGroup(id: account.accountID, folder: nil, feeds: sorted(account.topLevelFeeds))]
		}
	}

	// MARK: - Folders

	func isCollapsed(_ folder: Folder) -> Bool {
		collapsed.contains(folder.nameForDisplay)
	}

	func toggleCollapsed(_ folder: Folder) {
		if collapsed.remove(folder.nameForDisplay) == nil {
			collapsed.insert(folder.nameForDisplay)
		}
		UserDefaults.standard.set(Array(collapsed), forKey: "NewspaperCollapsedFolders")
	}

	// Moves sources (by feedID) into a folder, or out of every folder when it's nil. Changes the account itself.
	func move(_ feedIDs: [String], to folder: Folder?) {
		for feedID in feedIDs {
			guard let feed = feeds.first(where: { $0.feedID == feedID }), let account = feed.account else {
				continue
			}
			let from: Container = (account.folders ?? []).first { $0.has(feed) } ?? account
			let to: Container = folder ?? account
			guard folder?.account === account || folder == nil, from !== to else {
				continue
			}
			account.moveFeed(feed, from: from, to: to) { [weak self] _ in
				self?.reloadFeeds()
			}
		}
	}

	func addFolder(_ name: String) {
		let account = AccountManager.shared.defaultAccount
		Task {
			_ = try? await account.addFolder(name)
			reloadFeeds()
		}
	}

	func rename(_ folder: Folder, to name: String) {
		guard let account = folder.account else {
			return
		}
		let wasCollapsed = collapsed.remove(folder.nameForDisplay) != nil
		Task {
			try? await account.renameFolder(folder, to: name)
			if wasCollapsed {
				collapsed.insert(folder.nameForDisplay)
			}
			UserDefaults.standard.set(Array(collapsed), forKey: "NewspaperCollapsedFolders")
			reloadFeeds()
		}
	}

	@objc private func unreadCountDidChange(_ note: Notification) {
		unreadVersion += 1
	}

	@objc private func childrenDidChange(_ note: Notification) {
		reloadFeeds()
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
		day = nil
		focusedFeed = feed
		showingStarred = false
		focusedFolder = nil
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
		if focusedFeed != nil || showingStarred || focusedFolder != nil || day != nil {
			focus(nil)
		}
	}

	// A folder's front page: every source in it, ticked or not.
	func openFolder(_ folder: Folder) {
		closeArticle?()
		guard focusedFolder !== folder else {
			return
		}
		focus(nil)
		focusedFolder = folder
		sourcesDidChange?()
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
		if let focusedFeed {
			return [focusedFeed]
		}
		if let focusedFolder {
			return feeds.filter { focusedFolder.has($0) }
		}
		return selectedFeeds
	}

	func setIncluded(_ group: [Feed], _ included: Bool) {
		for feed in group {
			if included {
				excluded.remove(feed.feedID)
			} else {
				excluded.insert(feed.feedID)
			}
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
		allArticles = new.sorted { $0.logicalDatePublished > $1.logicalDatePublished }
		var counts: [Date: Int] = [:]
		for article in allArticles {
			counts[Calendar.current.startOfDay(for: article.logicalDatePublished), default: 0] += 1
		}
		dayCounts = counts
		filterByDay()
	}

	// Today and the six days before it, oldest first.
	var week: [Date] {
		let today = Calendar.current.startOfDay(for: .now)
		return (0..<7).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: today) }
	}

	func show(day: Date?) {
		closeArticle?()
		self.day = day
		visibleBlocks = 4
		filterByDay()
	}

	var isShowingToday: Bool {
		day.map { Calendar.current.isDateInToday($0) } ?? true
	}

	private func filterByDay() {
		if let day {
			articles = allArticles.filter { Calendar.current.isDate($0.logicalDatePublished, inSameDayAs: day) }
		} else {
			articles = allArticles
		}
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
		let found = files.compactMap { url -> Digest? in
			guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
				  let data = try? Data(contentsOf: url),
				  let saved = try? JSONDecoder().decode(SavedConversation.self, from: data),
				  saved.title.hasPrefix(AssistantModel.digestPrefix),
				  let text = saved.entries.first(where: { $0.type == "assistant" })?.text else {
				return nil
			}
			return Digest(id: id, text: text, updated: saved.updated)
		}.sorted { $0.updated > $1.updated }
		if found.map(\.id) != digests.map(\.id) {
			digests = found
		}
	}

	// The brief of the day showing: the newest one, or the one written on the chosen earlier day.
	var digest: Digest? {
		guard let day, !Calendar.current.isDateInToday(day) else {
			return digests.first
		}
		return digests.first { Calendar.current.isDate($0.updated, inSameDayAs: day) }
	}

	var digestIsToday: Bool {
		digest.map { Calendar.current.isDateInToday($0.updated) } ?? false
	}

	private static let digestScript = NSHomeDirectory() + "/me/prss/Tools/daily-digest"

	// The morning job is a script in the source checkout, so only a Mac with it set up can write a brief.
	var canRunDigest: Bool {
		FileManager.default.isExecutableFile(atPath: Self.digestScript)
	}

	// Runs the morning job now (the same script the LaunchAgent runs at 07:30).
	func runDigest() {
		guard !digestRunning else {
			return
		}
		let script = Self.digestScript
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
		return allArticles.first { article in
			[article.preferredLink, article.link, article.externalLink].compactMap { $0 }.contains {
				$0.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == target
			}
		}
	}
}
