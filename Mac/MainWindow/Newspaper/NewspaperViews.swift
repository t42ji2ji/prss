//
//  NewspaperViews.swift
//  NetNewsWire
//

import AppKit
import SwiftUI
import Account
import Articles

// A modern front page: soft gray canvas, rounded white cards with large pictures and gentle shadows,
// a hero story with its title over the picture, and the morning brief on top.
enum Paper {
	static let red = Color(red: 0.89, green: 0.31, blue: 0.23)
	static let radius: CGFloat = 16
	static func headline(_ size: CGFloat) -> Font { .system(size: size, weight: .bold) }
	static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold) }
	static let meta = Font.system(size: 12)
	static let maxWidth: CGFloat = 1180
	static let canvas = Color(nsColor: NSColor(name: nil) { appearance in
		appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 0.09, alpha: 1) : NSColor(red: 0.957, green: 0.957, blue: 0.965, alpha: 1)
	})
	static let card = Color(nsColor: NSColor(name: nil) { appearance in
		appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 0.15, alpha: 1) : .white
	})
}

struct NewspaperView: View {
	let model: NewspaperModel

	var body: some View {
		GeometryReader { geometry in
			ScrollView {
				LazyVStack(alignment: .leading, spacing: 28) {
					if let feed = model.focusedFeed {
						SourceHeader(feed: feed, model: model)
					} else if model.showingStarred {
						StarredHeader(model: model)
					} else {
						WeekRow(model: model)
						Masthead(model: model)
						if model.focusedFolder == nil, (model.isShowingToday && model.canRunDigest) || model.digest != nil {
							TodayBrief(model: model, width: min(geometry.size.width - 64, Paper.maxWidth))
						}
					}
					if model.articles.isEmpty {
						Text(model.showingStarred ? "還沒有收藏的文章。打開文章後按上方的星號就會收在這裡。" : model.selectedFeeds.isEmpty ? "在左邊勾選要放進報紙的來源。" : "這些來源還沒有文章。")
							.font(.system(size: 15))
							.foregroundStyle(.secondary)
					}
					let blocks = model.blocks
					let width = min(geometry.size.width - 64, Paper.maxWidth)
					ForEach(blocks) { block in
						BlockView(block: block, model: model, width: width)
							.onAppear {
								if block.id == blocks.last?.id {
									model.loadMore()
								}
							}
					}
				}
				.frame(maxWidth: Paper.maxWidth)
				.padding(.horizontal, 32)
				.padding(.top, 24)
				.padding(.bottom, 48)
				.frame(maxWidth: .infinity)
			}
		}
		.background(Paper.canvas)
	}
}

private struct Masthead: View {
	let model: NewspaperModel

	var body: some View {
		HStack(alignment: .lastTextBaseline) {
			VStack(alignment: .leading, spacing: 2) {
				let date = model.day ?? Date.now
				Text(date.formatted(Date.FormatStyle(locale: Locale(identifier: "zh_TW")).weekday(.wide)))
					.font(.system(size: 13, weight: .semibold))
					.foregroundStyle(Paper.red)
				// A folder's front page carries the folder's name instead of the date.
				if let folder = model.focusedFolder {
					Text(folder.nameForDisplay)
						.font(Paper.headline(34))
				} else {
					Text(date, format: .dateTime.month(.defaultDigits).day().locale(Locale(identifier: "zh-Hant-TW")))
						.font(Paper.headline(34))
				}
			}
			Spacer()
			let unread = model.articles.filter { !$0.status.read }.count
			Text("\(unread) 篇未讀 · \(model.shownFeeds.count) 個來源")
				.font(Paper.meta)
				.foregroundStyle(.secondary)
		}
	}
}

// The past week, one button per day: a day's own paper, like picking up that morning's edition. 最新 is the usual
// front page, every story newest first.
private struct WeekRow: View {
	let model: NewspaperModel

	var body: some View {
		HStack(spacing: 8) {
			DayButton(top: "最新", bottom: "全部", count: nil, selected: model.day == nil, enabled: true) { model.show(day: nil) }
				.accessibilityIdentifier("day-latest")
			ForEach(model.week, id: \.self) { day in
				let count = model.dayCounts[day] ?? 0
				let today = Calendar.current.isDateInToday(day)
				DayButton(top: today ? "今天" : day.formatted(Date.FormatStyle(locale: Locale(identifier: "zh_TW")).weekday(.abbreviated)),
						  bottom: day.formatted(.dateTime.month(.defaultDigits).day()),
						  count: count, selected: model.day == day, enabled: count > 0) {
					model.show(day: model.day == day ? nil : day)
				}
				.accessibilityIdentifier("day-\(day.formatted(.iso8601.year().month().day()))")
			}
		}
	}
}

private struct DayButton: View {
	let top: String
	let bottom: String
	let count: Int?
	let selected: Bool
	let enabled: Bool
	let action: () -> Void
	@State private var hovering = false

	var body: some View {
		Button(action: action) {
			VStack(spacing: 2) {
				Text(top).font(.system(size: 12, weight: .semibold))
				Text(bottom).font(.system(size: 17, weight: .bold)).monospacedDigit()
				Text(count.map { "\($0) 篇" } ?? " ").font(.system(size: 10)).opacity(0.7)
			}
			.foregroundStyle(selected ? Color.white : Color.primary)
			.frame(maxWidth: .infinity)
			.padding(.vertical, 8)
			.background(selected ? Paper.red : Paper.card.opacity(hovering ? 1 : 0.7), in: RoundedRectangle(cornerRadius: 12))
			.contentShape(RoundedRectangle(cornerRadius: 12))
		}
		.buttonStyle(.plain)
		.disabled(!enabled)
		.opacity(enabled ? 1 : 0.35)
		.onHover { hovering = $0 }
		.pointerStyle(.link)
	}
}

// The starred stories' page.
private struct StarredHeader: View {
	let model: NewspaperModel

	var body: some View {
		VStack(alignment: .leading, spacing: 14) {
			PillButton(title: "回到報紙", symbol: "chevron.left", help: "回到所有來源的頭版") { model.showFrontPage() }
				.accessibilityIdentifier("starred-back")
			HStack(spacing: 14) {
				Image(systemName: "star.fill").font(.system(size: 30)).foregroundStyle(.yellow)
				VStack(alignment: .leading, spacing: 4) {
					Text("收藏").font(Paper.headline(30))
					Text("\(model.articles.count) 篇").font(Paper.meta).foregroundStyle(.secondary)
				}
			}
		}
	}
}

// One source's page: its icon and name, back to the paper, and its website.
private struct SourceHeader: View {
	let feed: Feed
	let model: NewspaperModel

	var body: some View {
		let _ = model.iconVersion
		VStack(alignment: .leading, spacing: 14) {
			PillButton(title: "回到報紙", symbol: "chevron.left", help: "回到所有來源的頭版") { model.focus(nil) }
				.accessibilityIdentifier("source-back")
			HStack(spacing: 14) {
				if let icon = IconImageCache.shared.imageForFeed(feed)?.image {
					Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit).frame(width: 44, height: 44)
						.clipShape(RoundedRectangle(cornerRadius: 10))
				}
				VStack(alignment: .leading, spacing: 4) {
					Text(feed.nameForDisplay).font(Paper.headline(30)).lineLimit(1)
					Text("\(model.articles.count) 篇 · \(feed.unreadCount) 篇未讀").font(Paper.meta).foregroundStyle(.secondary)
				}
				Spacer()
				if let home = feed.homePageURL.flatMap(URL.init(string:)) {
					PillButton(title: "打開網站", symbol: "safari", help: home.absoluteString) { NSWorkspace.shared.open(home) }
				}
			}
		}
	}
}

// 今日重點: the morning digest, in Chinese, at the top of the paper.
private struct TodayBrief: View {
	let model: NewspaperModel
	let width: CGFloat
	@State private var expanded = false

	var body: some View {
		let side = VStack(alignment: .leading, spacing: 10) {
			HStack(spacing: 6) {
				Image(systemName: "sparkles").foregroundStyle(Paper.red)
				Text(model.isShowingToday ? "今日重點" : "當日重點").font(Paper.headline(22))
			}
			if let digest = model.digest {
				Text(digest.updated, format: .dateTime.month().day().hour().minute())
					.font(Paper.meta)
					.foregroundStyle(.secondary)
			}
			if !model.isShowingToday {
				EmptyView()
			} else if model.digestRunning {
				HStack(spacing: 6) {
					ThinkingDots(size: 4)
					Text("整理中…").font(.system(size: 12))
				}
				.foregroundStyle(.secondary)
				.padding(.top, 4)
			} else {
				PillButton(title: model.digestIsToday ? "重新整理" : "整理今天的重點", symbol: "arrow.clockwise",
						   help: "讓 AI 讀過去 24 小時的新文章，重寫這一段（約 15–60 秒）") { model.runDigest() }
					.accessibilityIdentifier("digest-run")
					.padding(.top, 4)
			}
			if let digest = model.digest {
				PillButton(title: "在 AI 側欄接著聊", symbol: "bubble.left.and.text.bubble.right",
						   help: "打開 AI 側欄，接著這份重點討論") { model.continueDigest?(digest.id) }
			}
			if let error = model.digestError {
				Text(error).font(.system(size: 11)).foregroundStyle(Paper.red)
			}
		}
		Group {
			if width >= 760 {
				HStack(alignment: .top, spacing: 36) {
					side.frame(width: 190, alignment: .leading)
					brief
				}
			} else {
				VStack(alignment: .leading, spacing: 16) {
					side
					brief
				}
			}
		}
		.padding(26)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(Paper.card, in: RoundedRectangle(cornerRadius: Paper.radius + 4))
		.overlay(alignment: .top) {
			LinearGradient(colors: [Paper.red, .orange, .pink], startPoint: .leading, endPoint: .trailing)
				.frame(height: 4)
				.clipShape(UnevenRoundedRectangle(topLeadingRadius: Paper.radius + 4, topTrailingRadius: Paper.radius + 4))
		}
		.shadow(color: .black.opacity(0.06), radius: 14, y: 4)
	}

	@ViewBuilder private var brief: some View {
		if let digest = model.digest {
			VStack(alignment: .leading, spacing: 10) {
				LinkText(text: Markdown.attributed(digest.text), lineLimit: expanded ? nil : 9) { url in
					guard let article = model.article(for: url) else {
						return false
					}
					model.open?(article)
					return true
				}
				Button(expanded ? "收合" : "展開全文") { withAnimation(.easeOut(duration: 0.2)) { expanded.toggle() } }
					.buttonStyle(.link)
					.font(.system(size: 13, weight: .medium))
					.tint(Paper.red)
					.pointerStyle(.link)
					.accessibilityIdentifier("digest-expand")
			}
			.frame(maxWidth: 720, alignment: .leading)
				.opacity(model.digestRunning ? 0.4 : 1)
		} else {
			Text("還沒有今天的重點。按「整理今天的重點」，AI 會讀過去 24 小時的新文章，用中文整理給你；之後每天早上 7:30 會自動整理。")
				.font(.system(size: 15))
				.lineSpacing(6)
				.foregroundStyle(.secondary)
				.frame(maxWidth: 720, alignment: .leading)
		}
	}
}

// The brief's text, in an NSTextView because SwiftUI's selectable Text never shows the pointing hand over links.
// open returns false for links that aren't articles, which then go to the browser.
private struct LinkText: NSViewRepresentable {
	let text: AttributedString
	let lineLimit: Int?
	let open: (URL) -> Bool

	func makeNSView(context: Context) -> NSTextView {
		let view = NSTextView(usingTextLayoutManager: false)
		view.isEditable = false
		view.isSelectable = true
		view.drawsBackground = false
		view.textContainerInset = .zero
		view.textContainer?.lineFragmentPadding = 0
		view.linkTextAttributes = [.foregroundColor: NSColor(Paper.red), .cursor: NSCursor.pointingHand]
		view.delegate = context.coordinator
		return view
	}

	func updateNSView(_ view: NSTextView, context: Context) {
		context.coordinator.open = open
		view.textContainer?.maximumNumberOfLines = lineLimit ?? 0
		view.textContainer?.lineBreakMode = lineLimit == nil ? .byWordWrapping : .byTruncatingTail
		view.textStorage?.setAttributedString(rendered)
	}

	func sizeThatFits(_ proposal: ProposedViewSize, nsView view: NSTextView, context: Context) -> CGSize? {
		guard let container = view.textContainer, let layout = view.layoutManager else {
			return nil
		}
		let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 720
		container.size = NSSize(width: width, height: .greatestFiniteMagnitude)
		layout.ensureLayout(for: container)
		return CGSize(width: width, height: ceil(layout.usedRect(for: container).height))
	}

	func makeCoordinator() -> Coordinator {
		Coordinator(open: open)
	}

	final class Coordinator: NSObject, NSTextViewDelegate {
		var open: (URL) -> Bool

		init(open: @escaping (URL) -> Bool) {
			self.open = open
		}

		func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
			guard let url = link as? URL ?? (link as? String).flatMap(URL.init(string:)) else {
				return false
			}
			return open(url)
		}
	}

	private var rendered: NSAttributedString {
		let size: CGFloat = 15
		let paragraph = NSMutableParagraphStyle()
		paragraph.lineSpacing = 6
		let result = NSMutableAttributedString()
		for run in text.runs {
			let intent = run.inlinePresentationIntent ?? []
			var font = NSFont.systemFont(ofSize: size, weight: intent.contains(.stronglyEmphasized) ? .bold : .regular)
			if intent.contains(.emphasized) {
				font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
			}
			if intent.contains(.code) {
				font = .monospacedSystemFont(ofSize: size - 1, weight: .regular)
			}
			var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph]
			if let link = run.link {
				attributes[.link] = link
			}
			result.append(NSAttributedString(string: String(text[run.range].characters), attributes: attributes))
		}
		return result
	}
}

private struct PillButton: View {
	let title: String
	let symbol: String
	let help: String
	let action: () -> Void
	@State private var hovering = false

	var body: some View {
		Button(action: action) {
			HStack(spacing: 5) {
				Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
				Text(title).font(.system(size: 12, weight: .medium))
			}
			.padding(.horizontal, 10)
			.padding(.vertical, 6)
			.background(Color.primary.opacity(hovering ? 0.1 : 0.05), in: Capsule())
			.contentShape(Capsule())
		}
		.buttonStyle(.plain)
		.onHover { hovering = $0 }
		.pointerStyle(.link)
		.help(help)
	}
}

private struct BlockView: View {
	let block: NewspaperModel.Block
	let model: NewspaperModel
	let width: CGFloat

	var body: some View {
		let gap: CGFloat = 20
		VStack(alignment: .leading, spacing: gap) {
			if width >= 860 {
				let sideWidth = floor((width - gap) / 3)
				HStack(alignment: .top, spacing: gap) {
					HeroCard(article: block.hero, model: model, height: 2 * 210 + gap)
					VStack(spacing: gap) {
						ForEach(block.side, id: \.articleID) { SideCard(article: $0, model: model) }
					}
					.frame(width: sideWidth)
				}
			} else {
				HeroCard(article: block.hero, model: model, height: 340)
				HStack(alignment: .top, spacing: gap) {
					ForEach(block.side, id: \.articleID) { SideCard(article: $0, model: model) }
				}
			}
			if !block.row.isEmpty {
				let columns = width >= 860 ? 3 : 2
				LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap, alignment: .top), count: columns), spacing: gap) {
					ForEach(block.row, id: \.articleID) { RowCard(article: $0, model: model) }
				}
			}
		}
	}
}

// MARK: - Cards

private struct Card<Content: View>: View {
	let article: Article
	let model: NewspaperModel
	var plain = false   // the hero draws its own background
	@ViewBuilder let content: Content
	@State private var hovering = false

	var body: some View {
		Button {
			model.open?(article)
		} label: {
			content
				.frame(maxWidth: .infinity, alignment: .topLeading)
				.background(plain ? Color.clear : Paper.card)
				.clipShape(RoundedRectangle(cornerRadius: Paper.radius))
				.shadow(color: .black.opacity(hovering ? 0.14 : 0.06), radius: hovering ? 18 : 10, y: hovering ? 8 : 3)
				.scaleEffect(hovering ? 1.01 : 1)
				.animation(.easeOut(duration: 0.15), value: hovering)
				.contentShape(RoundedRectangle(cornerRadius: Paper.radius))
		}
		.buttonStyle(.plain)
		.onHover { hovering = $0 }
		.pointerStyle(.link)
		.environment(\.newspaperRead, article.status.read)
		.accessibilityIdentifier("article-" + article.articleID)
		.accessibilityLabel(article.title ?? "")
		.help(article.title ?? "")
	}
}

private struct ReadKey: EnvironmentKey {
	static let defaultValue = false
}

extension EnvironmentValues {
	// Read stories look the same, with a check by their date.
	var newspaperRead: Bool {
		get { self[ReadKey.self] }
		set { self[ReadKey.self] = newValue }
	}
}

// The feed's icon and name, then how long ago, then a check when read.
private struct Byline: View {
	let article: Article
	let model: NewspaperModel
	var light = false
	@Environment(\.newspaperRead) private var read

	var body: some View {
		let _ = model.iconVersion
		HStack(spacing: 6) {
			if let feed = article.feed, let icon = IconImageCache.shared.imageForFeed(feed)?.image {
				Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit).frame(width: 14, height: 14)
					.clipShape(RoundedRectangle(cornerRadius: 3))
			}
			Text(article.feed?.nameForDisplay ?? "").fontWeight(.semibold).lineLimit(1)
			Text("·")
			Text(article.logicalDatePublished, format: .relative(presentation: .named)).lineLimit(1)
			if read {
				Image(systemName: "checkmark.circle.fill")
					.foregroundStyle(.green)
					.help("已讀")
			}
		}
		.font(Paper.meta)
		.foregroundStyle(light ? Color.white.opacity(0.85) : Color.secondary)
	}
}

private struct Picture: View {
	let article: Article
	let model: NewspaperModel
	let height: CGFloat

	var body: some View {
		Placeholder(article: article)
			.frame(height: height)
			.frame(maxWidth: .infinity)
			.overlay {
				if let image = model.image(article) {
					Image(nsImage: image)
						.resizable()
						.aspectRatio(contentMode: .fill)
				}
			}
			.clipped()
	}
}

// A soft gradient in the feed's own hue while the picture loads, or when there is none.
private struct Placeholder: View {
	let article: Article

	var body: some View {
		let name = article.feed?.nameForDisplay ?? ""
		let hue = Double(name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 360 }) / 360   // stable across launches
		LinearGradient(colors: [Color(hue: hue, saturation: 0.35, brightness: 0.95), Color(hue: hue + 0.08, saturation: 0.5, brightness: 0.8)],
					   startPoint: .topLeading, endPoint: .bottomTrailing)
	}
}

@MainActor private func title(_ article: Article) -> String {
	let t = article.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
	return t.isEmpty ? ArticleStringFormatter.shared.truncatedSummary(article) : t
}

@MainActor private func summary(_ article: Article) -> String {
	ArticleStringFormatter.shared.truncatedSummary(article)
}

private struct HeroCard: View {
	let article: Article
	let model: NewspaperModel
	let height: CGFloat

	var body: some View {
		Card(article: article, model: model, plain: true) {
			ZStack(alignment: .bottomLeading) {
				Picture(article: article, model: model, height: height)
				LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
				VStack(alignment: .leading, spacing: 10) {
					Byline(article: article, model: model, light: true)
					Text(title(article))
						.font(Paper.headline(30))
						.foregroundStyle(.white)
						.lineLimit(3)
						.multilineTextAlignment(.leading)
					let text = summary(article)
					if !text.isEmpty {
						Text(text)
							.font(.system(size: 14))
							.foregroundStyle(.white.opacity(0.85))
							.lineLimit(2)
					}
				}
				.padding(24)
			}
			.frame(height: height)
		}
	}
}

private struct SideCard: View {
	let article: Article
	let model: NewspaperModel

	var body: some View {
		Card(article: article, model: model) {
			VStack(alignment: .leading, spacing: 0) {
				Picture(article: article, model: model, height: 118)
				VStack(alignment: .leading, spacing: 6) {
					Byline(article: article, model: model)
					Text(title(article))
						.font(Paper.title(15))
						.foregroundStyle(.primary)
						.lineLimit(2)
						.multilineTextAlignment(.leading)
						.frame(maxWidth: .infinity, alignment: .leading)
				}
				.padding(14)
			}
			.frame(height: 210, alignment: .top)
		}
	}
}

private struct RowCard: View {
	let article: Article
	let model: NewspaperModel

	var body: some View {
		Card(article: article, model: model) {
			VStack(alignment: .leading, spacing: 0) {
				Picture(article: article, model: model, height: 150)
				VStack(alignment: .leading, spacing: 8) {
					Byline(article: article, model: model)
					Text(title(article))
						.font(Paper.title(17))
						.foregroundStyle(.primary)
						.lineLimit(3)
						.multilineTextAlignment(.leading)
					Text(summary(article))
						.font(.system(size: 13))
						.foregroundStyle(.secondary)
						.lineLimit(2)
				}
				.padding(16)
			}
			.frame(height: 300, alignment: .top)
		}
	}
}

// MARK: - Sources

struct NewspaperSources: View {
	let model: NewspaperModel

	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			SidebarLink(title: "頭版", symbol: "newspaper", help: "回到所有來源的頭版", selected: model.focusedFeed == nil && !model.showingStarred && model.focusedFolder == nil, action: model.showFrontPage)
				.accessibilityIdentifier("newspaper-front-page")
				.padding(.top, 10)
			SidebarLink(title: "收藏", symbol: "star", help: "收藏的文章", selected: model.showingStarred, action: model.showStarred)
				.accessibilityIdentifier("newspaper-starred")
			HStack {
				Text(NSLocalizedString("Sources", comment: "Newspaper")).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
				Spacer()
				Button(NSLocalizedString("All", comment: "Newspaper")) { model.setAll(true) }
					.help(NSLocalizedString("Put every source in the paper", comment: "Newspaper"))
				Button(NSLocalizedString("None", comment: "Newspaper")) { model.setAll(false) }
					.help(NSLocalizedString("Take every source out of the paper", comment: "Newspaper"))
			}
			.buttonStyle(.borderless)
			.pointerStyle(.link)
			.font(.system(size: 11))
			.padding(.horizontal, 14)
			.padding(.top, 10)
			.padding(.bottom, 6)
			.contentShape(Rectangle())
			.dropDestination(for: String.self) { ids, _ in
				model.move(ids, to: nil)
				return true
			}
			.contextMenu {
				Button("新增資料夾…") { newFolder(model) }
			}
			List {
				ForEach(model.groups) { group in
					if let folder = group.folder {
						FolderRow(folder: folder, feeds: group.feeds, model: model)
						if !model.isCollapsed(folder) {
							ForEach(group.feeds, id: \.feedID) { feed in
								SourceRow(feed: feed, folder: folder, model: model)
									.padding(.leading, 16)
							}
						}
					} else {
						ForEach(group.feeds, id: \.feedID) { feed in
							SourceRow(feed: feed, folder: nil, model: model)
						}
					}
				}
			}
			.listStyle(.sidebar)
			.contextMenu {
				Button("新增資料夾…") { newFolder(model) }
			}
		}
	}
}

// A row at the top of the sidebar: 頭版, 收藏.
private struct SidebarLink: View {
	let title: String
	let symbol: String
	let help: String
	let selected: Bool
	let action: () -> Void

	var body: some View {
		Button(action: action) {
			HStack(spacing: 8) {
				Image(systemName: selected ? symbol + ".fill" : symbol).font(.system(size: 13)).frame(width: 18)
				Text(title).font(.system(size: 13, weight: .medium))
				Spacer()
			}
			.padding(.horizontal, 8)
			.padding(.vertical, 6)
			.background(selected ? Paper.red.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 6))
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.pointerStyle(.link)
		.help(help)
		.padding(.horizontal, 8)
	}
}

// Asks for a folder name; nil when cancelled or empty.
@MainActor private func askName(_ title: String, initial: String = "") -> String? {
	let alert = NSAlert()
	alert.messageText = title
	let field = NSTextField(string: initial)
	field.frame = NSRect(x: 0, y: 0, width: 240, height: 24)
	alert.accessoryView = field
	alert.addButton(withTitle: "好")
	alert.addButton(withTitle: "取消")
	alert.window.initialFirstResponder = field
	guard alert.runModal() == .alertFirstButtonReturn else {
		return nil
	}
	let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
	return name.isEmpty ? nil : name
}

@MainActor private func newFolder(_ model: NewspaperModel) {
	if let name = askName("新增資料夾") {
		model.addFolder(name)
	}
}

// A folder's header: collapse, name, unread, and a checkbox for the whole group. Sources dropped on it move into it.
private struct FolderRow: View {
	let folder: Folder
	let feeds: [Feed]
	let model: NewspaperModel

	var body: some View {
		let collapsed = model.isCollapsed(folder)
		let _ = model.unreadVersion
		let unread = feeds.reduce(0) { $0 + $1.unreadCount }
		// The arrow folds the folder; the name opens the folder's own front page.
		HStack(spacing: 6) {
			Button {
				withAnimation(.easeOut(duration: 0.15)) { model.toggleCollapsed(folder) }
			} label: {
				Image(systemName: "chevron.right")
					.font(.system(size: 10, weight: .semibold))
					.rotationEffect(.degrees(collapsed ? 0 : 90))
					.foregroundStyle(.secondary)
					.frame(width: 16, height: 20)
					.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			.help(collapsed ? "展開資料夾" : "收合資料夾")
			.accessibilityIdentifier("folder-disclosure-" + folder.nameForDisplay)
			HStack(spacing: 6) {
				Image(systemName: "folder").foregroundStyle(.secondary)
				Text(folder.nameForDisplay).fontWeight(.semibold).lineLimit(1)
				Spacer()
				if unread > 0 {
					Text("\(unread)").font(.system(size: 11)).foregroundStyle(.secondary)
				}
			}
			.contentShape(Rectangle())
			.onTapGesture { model.openFolder(folder) }
			.help("只看「\(folder.nameForDisplay)」的頭版")
			Toggle(sources: feeds.map { feed in Binding(get: { model.isIncluded(feed) }, set: { model.setIncluded(feed, $0) }) }, isOn: \.self) {
				EmptyView()
			}
			.toggleStyle(.checkbox)
			.labelsHidden()
			.help("整個資料夾放進或拿出頭版")
			.accessibilityIdentifier("folder-toggle-" + folder.nameForDisplay)
		}
		.pointerStyle(.link)
		.listRowBackground(model.focusedFolder === folder ? RoundedRectangle(cornerRadius: 6).fill(Paper.red.opacity(0.15)) : nil)
		.dropDestination(for: String.self) { ids, _ in
			model.move(ids, to: folder)
			return true
		}
		.contextMenu {
			Button("重新命名資料夾…") {
				if let name = askName("重新命名資料夾", initial: folder.nameForDisplay), name != folder.nameForDisplay {
					model.rename(folder, to: name)
				}
			}
			Button("新增資料夾…") { newFolder(model) }
		}
		.accessibilityIdentifier("folder-" + folder.nameForDisplay)
	}
}

private struct SourceRow: View {
	let feed: Feed
	let folder: Folder?
	let model: NewspaperModel

	var body: some View {
		let included = model.isIncluded(feed)
		let _ = model.iconVersion
		let _ = model.unreadVersion
		// Clicking the row opens the source's own page; only the checkbox on the right puts it in or out of the paper.
		HStack(spacing: 6) {
			if let icon = IconImageCache.shared.imageForFeed(feed)?.image {
				Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit).frame(width: 18, height: 18).clipShape(RoundedRectangle(cornerRadius: 4))
			}
			Text(feed.nameForDisplay).lineLimit(1)
			Spacer()
			if feed.unreadCount > 0 {
				Text("\(feed.unreadCount)").font(.system(size: 11)).foregroundStyle(.secondary)
			}
			Toggle("", isOn: Binding(get: { included }, set: { model.setIncluded(feed, $0) }))
				.toggleStyle(.checkbox)
				.labelsHidden()
				.help(included ? "從頭版拿掉這個來源" : "放進頭版")
				.accessibilityIdentifier("source-toggle-" + feed.feedID)
		}
		.opacity(included ? 1 : 0.5)
		.contentShape(Rectangle())
		.onTapGesture { model.openSource(feed) }
		.pointerStyle(.link)
		// Drag a source onto a folder (or onto a source in it) to move it there; onto the Sources header or a loose source to take it out.
		.draggable(feed.feedID)
		.dropDestination(for: String.self) { ids, _ in
			model.move(ids, to: folder)
			return true
		}
		.contextMenu {
			Button("看這個來源的文章") { model.openSource(feed) }
			Menu("移到資料夾") {
				ForEach(model.groups.compactMap(\.folder), id: \.folderID) { target in
					Button(target.nameForDisplay) { model.move([feed.feedID], to: target) }
						.disabled(target === folder)
				}
				Divider()
				Button("不放資料夾") { model.move([feed.feedID], to: nil) }
					.disabled(folder == nil)
				Button("新增資料夾…") { newFolder(model) }
			}
			if let home = feed.homePageURL.flatMap(URL.init(string:)) {
				Button("打開網站首頁") { NSWorkspace.shared.open(home) }
			}
			Divider()
			Button("取消訂閱「\(feed.nameForDisplay)」", role: .destructive) {
				model.unsubscribe?(feed)
			}
		}
		.listRowBackground(model.focusedFeed?.feedID == feed.feedID ? RoundedRectangle(cornerRadius: 6).fill(Paper.red.opacity(0.15)) : nil)
		.accessibilityIdentifier("source-" + feed.feedID)
	}
}

// The bar over an opened article: back to the paper, and 翻譯.
struct NewspaperArticleBar: View {
	let translator: NewspaperTranslator
	let close: () -> Void

	var body: some View {
		HStack {
			Button(action: close) {
				HStack(spacing: 4) {
					Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold))
					Text(NSLocalizedString("Paper", comment: "Newspaper")).font(.system(size: 13, weight: .medium))
				}
				.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			.pointerStyle(.link)
			.help(NSLocalizedString("Back to the paper (Esc)", comment: "Newspaper"))
			.accessibilityIdentifier("newspaper-back")
			Spacer()
			if let error = translator.error {
				Text(error).font(.system(size: 11)).foregroundStyle(Paper.red).lineLimit(1)
			}
			if translator.isWorking {
				HStack(spacing: 6) {
					ThinkingDots(size: 4)
					Text(translator.total > 0 ? "翻譯中 \(translator.done)/\(translator.total)" : "翻譯中…")
						.font(.system(size: 12).monospacedDigit())
				}
				.foregroundStyle(.secondary)
			} else {
				Button {
					translator.toggle()
				} label: {
					HStack(spacing: 4) {
						Image(systemName: "character.bubble").font(.system(size: 12))
						Text(translator.isOn ? "顯示原文" : "翻譯").font(.system(size: 13, weight: .medium))
					}
					.padding(.horizontal, 8)
					.padding(.vertical, 4)
					.background(translator.isOn ? Paper.red.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 6))
					.contentShape(Rectangle())
				}
				.buttonStyle(.plain)
				.pointerStyle(.link)
				.help(translator.isOn ? "拿掉譯文，只看原文" : "用你的 Claude Code 譯成繁體中文，譯文放在每段原文下面")
				.accessibilityIdentifier("newspaper-translate")
			}
		}
		.padding(.horizontal, 16)
		.frame(height: 36)
		.background(Color(nsColor: .textBackgroundColor))
		.overlay(alignment: .bottom) { Divider() }
	}
}
