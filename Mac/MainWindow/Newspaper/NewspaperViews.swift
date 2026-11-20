//
//  NewspaperViews.swift
//  NetNewsWire
//

import AppKit
import SwiftUI
import Translation
import Account
import Articles

// Proportions and colors follow the front-page reference she picked: a bold geometric headline face, small red
// section labels (here: the feed), thin black rules over each column, and a black panel for the wide feature.
enum Paper {
	static let red = Color(red: 0.89, green: 0.31, blue: 0.23)
	static func headline(_ size: CGFloat) -> Font { .custom("Avenir Next", size: size).weight(.bold) }
	static func title(_ size: CGFloat) -> Font { .custom("Avenir Next", size: size).weight(.semibold) }
	static let label = Font.system(size: 10, weight: .semibold)
	static let meta = Font.system(size: 11)
	static let maxWidth: CGFloat = 1120
}

struct NewspaperView: View {
	let model: NewspaperModel

	var body: some View {
		GeometryReader { geometry in
			ScrollView {
				LazyVStack(alignment: .leading, spacing: 44) {
					Masthead(model: model)
					TodayBrief(model: model, width: min(geometry.size.width - 64, Paper.maxWidth))
					if model.articles.isEmpty {
						Text(model.selectedFeeds.isEmpty
							 ? NSLocalizedString("Tick the sources for your paper in the sidebar.", comment: "Newspaper")
							 : NSLocalizedString("No articles from these sources yet.", comment: "Newspaper"))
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
				.padding(.vertical, 28)
				.frame(maxWidth: .infinity)
			}
		}
		.background(Color(nsColor: .textBackgroundColor))
	}
}

private struct Masthead: View {
	let model: NewspaperModel

	var body: some View {
		VStack(alignment: .leading, spacing: 10) {
			HStack(alignment: .lastTextBaseline) {
				Text(Date.now, format: .dateTime.weekday(.wide).month(.wide).day())
					.font(Paper.headline(28))
				Spacer()
				let unread = model.articles.filter { !$0.status.read }.count
				Text(String(format: NSLocalizedString("%ld unread · %ld sources", comment: "Newspaper"), unread, model.selectedFeeds.count))
					.font(Paper.meta)
					.foregroundStyle(.secondary)
			}
			Rectangle().fill(Color.primary).frame(height: 2)
		}
	}
}

// 今日重點: the morning digest, in Chinese, at the top of the paper.
private struct TodayBrief: View {
	let model: NewspaperModel
	let width: CGFloat

	var body: some View {
		let side = VStack(alignment: .leading, spacing: 12) {
			Text("今日重點")
				.font(Paper.headline(26))
			if let digest = model.digest {
				Text(digest.updated, format: .dateTime.month().day().hour().minute())
					.font(Paper.meta)
					.foregroundStyle(.secondary)
			}
			if model.digestRunning {
				HStack(spacing: 6) {
					ThinkingDots(size: 4)
					Text("整理中…").font(.system(size: 12))
				}
				.foregroundStyle(.secondary)
			} else {
				Button(model.digestIsToday ? "重新整理" : "整理今天的重點") { model.runDigest() }
					.buttonStyle(.link)
					.font(.system(size: 13, weight: .medium))
					.pointerStyle(.link)
					.help("讓 AI 讀過去 24 小時的新文章，重寫這一段（約 15–60 秒）")
					.accessibilityIdentifier("digest-run")
			}
			if let digest = model.digest {
				Button("在 AI 側欄接著聊") { model.continueDigest?(digest.id) }
					.buttonStyle(.link)
					.font(.system(size: 13, weight: .medium))
					.pointerStyle(.link)
					.help("打開 AI 側欄，接著這份重點討論")
			}
			if let error = model.digestError {
				Text(error).font(.system(size: 11)).foregroundStyle(Paper.red)
			}
		}
		VStack(alignment: .leading, spacing: 0) {
			Rectangle().fill(Paper.red).frame(height: 3)
			Group {
				if width >= 760 {
					HStack(alignment: .top, spacing: 40) {
						side.frame(width: 200, alignment: .leading)
						brief
					}
				} else {
					VStack(alignment: .leading, spacing: 18) {
						side
						brief
					}
				}
			}
			.padding(.vertical, 22)
			Rectangle().fill(Color.primary).frame(height: 1)
		}
	}

	@ViewBuilder private var brief: some View {
		if let digest = model.digest {
			Text(Markdown.attributed(digest.text))
				.font(.system(size: 15))
				.lineSpacing(6)
				.textSelection(.enabled)
				.tint(Paper.red)
				.frame(maxWidth: 720, alignment: .leading)
				.environment(\.openURL, OpenURLAction { url in
					guard let article = model.article(for: url) else {
						return .systemAction
					}
					model.open?(article)
					return .handled
				})
				.opacity(model.digestRunning ? 0.4 : 1)
		} else {
			Text("還沒有今天的重點。按左邊的「整理今天的重點」，AI 會讀過去 24 小時的新文章，用中文整理給你；之後每天早上 7:30 會自動整理。")
				.font(.system(size: 15))
				.lineSpacing(6)
				.foregroundStyle(.secondary)
				.frame(maxWidth: 720, alignment: .leading)
		}
	}
}

private struct BlockView: View {
	let block: NewspaperModel.Block
	let model: NewspaperModel
	let width: CGFloat

	var body: some View {
		VStack(alignment: .leading, spacing: 36) {
			if width >= 860 {
				HStack(alignment: .top, spacing: 24) {
					LeadCard(article: block.lead, model: model).frame(width: floor(width * 0.42))
					VStack(alignment: .leading, spacing: 28) {
						ForEach(block.pictures, id: \.articleID) { PictureCard(article: $0, model: model) }
					}
					.frame(width: floor(width * 0.25))
					VStack(alignment: .leading, spacing: 0) {
						ForEach(block.column, id: \.articleID) { ColumnItem(article: $0, model: model) }
					}
					.frame(maxWidth: .infinity)
				}
			} else {
				LeadCard(article: block.lead, model: model)
				HStack(alignment: .top, spacing: 20) {
					ForEach(block.pictures, id: \.articleID) { PictureCard(article: $0, model: model).frame(maxWidth: .infinity) }
				}
				VStack(alignment: .leading, spacing: 0) {
					ForEach(block.column, id: \.articleID) { ColumnItem(article: $0, model: model) }
				}
			}
			if let feature = block.feature {
				FeatureCard(article: feature, model: model, wide: width >= 700)
			}
		}
	}
}

// MARK: - Cards

private struct Card<Content: View>: View {
	let article: Article
	let model: NewspaperModel
	@ViewBuilder let content: Content
	@State private var hovering = false

	var body: some View {
		Button {
			model.open?(article)
		} label: {
			content
				.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.onHover { hovering = $0 }
		.pointerStyle(.link)
		// Hover turns the headline red rather than drawing a box, as on a news site.
		.environment(\.newspaperHover, hovering)
		.environment(\.newspaperRead, article.status.read)
		.accessibilityIdentifier("article-" + article.articleID)
		.accessibilityLabel(article.title ?? "")
		.help(article.title ?? "")
	}
}

private struct HoverKey: EnvironmentKey {
	static let defaultValue = false
}

private struct ReadKey: EnvironmentKey {
	static let defaultValue = false
}

extension EnvironmentValues {
	var newspaperHover: Bool {
		get { self[HoverKey.self] }
		set { self[HoverKey.self] = newValue }
	}

	// Read stories look the same, with a check by their date.
	var newspaperRead: Bool {
		get { self[ReadKey.self] }
		set { self[ReadKey.self] = newValue }
	}
}

private struct Headline: View {
	let text: String
	let font: Font
	var color: Color = .primary
	var lines = 4
	@Environment(\.newspaperHover) private var hovering

	var body: some View {
		Text(text)
			.font(font)
			.foregroundStyle(hovering ? Paper.red : color)
			.lineLimit(lines)
			.multilineTextAlignment(.leading)
			.fixedSize(horizontal: false, vertical: true)
	}
}

private struct SourceLabel: View {
	let article: Article

	var body: some View {
		Text((article.feed?.nameForDisplay ?? "").uppercased())
			.font(Paper.label)
			.tracking(0.6)
			.foregroundStyle(Paper.red)
			.lineLimit(1)
	}
}

private struct Meta: View {
	let article: Article
	var color: Color = .secondary
	@Environment(\.newspaperRead) private var read

	var body: some View {
		HStack(spacing: 5) {
			if read {
				Image(systemName: "checkmark.circle.fill")
					.foregroundStyle(.green)
					.help(NSLocalizedString("Read", comment: "Newspaper"))
			}
			Text(article.logicalDatePublished, format: .relative(presentation: .named))
				.foregroundStyle(color)
		}
		.font(Paper.meta)
	}
}

private struct Picture: View {
	let article: Article
	let model: NewspaperModel
	let height: CGFloat

	var body: some View {
		Color(nsColor: .quaternaryLabelColor).opacity(0.25)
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

@MainActor private func title(_ article: Article) -> String {
	let t = article.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
	return t.isEmpty ? ArticleStringFormatter.shared.truncatedSummary(article) : t
}

@MainActor private func summary(_ article: Article) -> String {
	ArticleStringFormatter.shared.truncatedSummary(article)
}

private struct LeadCard: View {
	let article: Article
	let model: NewspaperModel

	var body: some View {
		Card(article: article, model: model) {
			VStack(alignment: .leading, spacing: 0) {
				Rectangle().fill(Color.primary).frame(height: 2)
				VStack(alignment: .leading, spacing: 14) {
					SourceLabel(article: article)
					Headline(text: title(article), font: Paper.headline(30), lines: 5)
					Meta(article: article)
				}
				.padding(.vertical, 18)
				if model.imageURL(article) != nil {
					Picture(article: article, model: model, height: 300)
				} else {
					Text(summary(article))
						.font(.system(size: 15))
						.lineSpacing(4)
						.foregroundStyle(.secondary)
						.lineLimit(8)
				}
			}
		}
	}
}

private struct PictureCard: View {
	let article: Article
	let model: NewspaperModel

	var body: some View {
		Card(article: article, model: model) {
			VStack(alignment: .leading, spacing: 10) {
				if model.imageURL(article) != nil {
					Picture(article: article, model: model, height: 150)
				} else {
					Rectangle().fill(Color.primary).frame(height: 1)
				}
				SourceLabel(article: article)
				Headline(text: title(article), font: Paper.title(17))
				if model.imageURL(article) == nil {
					Text(summary(article)).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(4)
				}
				Meta(article: article)
			}
		}
	}
}

private struct ColumnItem: View {
	let article: Article
	let model: NewspaperModel

	var body: some View {
		Card(article: article, model: model) {
			VStack(alignment: .leading, spacing: 8) {
				Rectangle().fill(Color.primary).frame(height: 1)
				SourceLabel(article: article).padding(.top, 6)
				HStack(alignment: .top, spacing: 10) {
					if model.imageURL(article) != nil {
						Picture(article: article, model: model, height: 52).frame(width: 52)
					}
					Headline(text: title(article), font: Paper.title(15))
				}
				Meta(article: article).padding(.bottom, 14)
			}
		}
	}
}

private struct FeatureCard: View {
	let article: Article
	let model: NewspaperModel
	let wide: Bool

	var body: some View {
		Card(article: article, model: model) {
			let panel = VStack(alignment: .leading, spacing: 12) {
				SourceLabel(article: article)
				Headline(text: title(article), font: Paper.headline(24), color: .white, lines: 5)
				Text(summary(article))
					.font(.system(size: 13))
					.lineSpacing(3)
					.foregroundStyle(.white.opacity(0.75))
					.lineLimit(5)
				Meta(article: article, color: .white.opacity(0.5))
			}
			.padding(20)
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
			.background(Color(white: 0.06))
			if model.image(article) == nil {
				panel   // no picture (yet, or it failed): the panel takes the row
			} else if wide {
				HStack(spacing: 0) {
					Picture(article: article, model: model, height: 320).frame(maxWidth: .infinity)
					panel.frame(width: 340, height: 320)
				}
			} else {
				VStack(spacing: 0) {
					Picture(article: article, model: model, height: 220)
					panel
				}
			}
		}
	}
}

// MARK: - Sources

struct NewspaperSources: View {
	let model: NewspaperModel

	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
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
			List {
				ForEach(model.feeds, id: \.feedID) { feed in
					SourceRow(feed: feed, model: model)
				}
			}
			.listStyle(.sidebar)
		}
	}
}

private struct SourceRow: View {
	let feed: Feed
	let model: NewspaperModel

	var body: some View {
		let included = model.isIncluded(feed)
		let _ = model.iconVersion
		Toggle(isOn: Binding(get: { included }, set: { model.setIncluded(feed, $0) })) {
			HStack(spacing: 6) {
				if let icon = IconImageCache.shared.imageForFeed(feed)?.image {
					Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit).frame(width: 18, height: 18).clipShape(RoundedRectangle(cornerRadius: 4))
				}
				Text(feed.nameForDisplay).lineLimit(1)
				Spacer()
				if feed.unreadCount > 0 {
					Text("\(feed.unreadCount)").font(.system(size: 11)).foregroundStyle(.secondary)
				}
			}
			.opacity(included ? 1 : 0.5)
		}
		.toggleStyle(.checkbox)
		.pointerStyle(.link)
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
					Text("翻譯中…").font(.system(size: 12))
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
				.help(translator.isOn ? "拿掉譯文，只看原文" : "用 macOS 內建翻譯譯成繁體中文，譯文放在每段原文下面（離線、免費）")
				.accessibilityIdentifier("newspaper-translate")
			}
		}
		.translationTask(translator.configuration) { session in
			guard let prepared = await translator.prepare() else {
				return
			}
			// The session belongs to this task alone; the compiler can't tell across Translation's API.
			nonisolated(unsafe) let task = session
			nonisolated(unsafe) let requests = prepared
			do {
				let responses = try await task.translations(from: requests)
				await translator.apply(responses)
			} catch {
				translator.fail("翻譯失敗：" + error.localizedDescription)
			}
		}
		.padding(.horizontal, 16)
		.frame(height: 36)
		.background(Color(nsColor: .textBackgroundColor))
		.overlay(alignment: .bottom) { Divider() }
	}
}
