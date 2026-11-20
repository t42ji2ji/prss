//
//  AssistantPanel.swift
//  NetNewsWire
//

import AppKit
import SwiftUI

// The floating button at the bottom right of the window; opens the panel (⌘J).
struct AssistantButton: View {
	let model: AssistantModel
	let action: () -> Void
	@State private var hovering = false

	var body: some View {
		Button(action: action) {
			BrandLogo(backend: model.backend, size: 20)
				.foregroundStyle(Color(nsColor: .textBackgroundColor))
				.frame(width: 44, height: 44)
				.background(Color.primary.opacity(hovering ? 0.8 : 1), in: Circle())
				.shadow(color: .black.opacity(0.28), radius: 8, y: 2)
				.overlay(alignment: .topTrailing) {
					if model.unseenDigest != nil {
						Circle().fill(Color.accentColor).frame(width: 12, height: 12)
							.overlay(Circle().stroke(Color(nsColor: .textBackgroundColor), lineWidth: 2))
					}
				}
				.contentShape(Circle())
		}
		.buttonStyle(.plain)
		.onHover { hovering = $0; hovering ? NSCursor.pointingHand.push() : NSCursor.pop() }
		.help(model.unseenDigest != nil
			  ? NSLocalizedString("Today's reading digest is ready (⌘J)", comment: "AI assistant")
			  : String(format: NSLocalizedString("AI Assistant · %@ (⌘J)", comment: "AI assistant"), model.backend.title))
		.padding(10)   // room for the shadow
	}
}

// The panel at a fixed width with its left edge line, so it slides in clipped rather than squeezed.
struct AssistantColumn: View {
	let model: AssistantModel
	let width: CGFloat
	let close: () -> Void

	var body: some View {
		AssistantPanel(model: model, close: close)
			.frame(width: width)
			.overlay(alignment: .leading) { Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: 1) }
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
	}
}

struct AssistantPanel: View {
	@Bindable var model: AssistantModel
	let close: () -> Void
	@State private var draft = ""
	@State private var composerHeight: CGFloat = 20
	@State private var composerEmpty = true
	@State private var mentionQuery: String?
	@State private var mentionIndex = 0
	@State private var showingHistory = false

	private let suggestions = ["幫我摘要這篇", "這篇的核心論點是什麼？哪裡站不住腳？", "跟我討論選取的這段"]

	var body: some View {
		VStack(spacing: 0) {
			header
			Divider()
			if model.isEmpty { empty } else { transcript }
			composer
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.background(Color(nsColor: .textBackgroundColor))
		.task { await model.resolveBackends() }
	}

	// MARK: - Header

	private var header: some View {
		HStack(spacing: 4) {
			BackendPicker(model: model)
			ModelMenu(model: model)
			IconButton(symbol: "square.and.pencil", help: NSLocalizedString("New Conversation", comment: "AI assistant")) {
				model.newConversation()
			}
			.disabled(model.isEmpty)
			IconButton(symbol: "clock.arrow.circlepath", help: NSLocalizedString("Past Conversations", comment: "AI assistant"), active: showingHistory) {
				showingHistory.toggle()
			}
			.disabled(model.conversations.isEmpty)
			.popover(isPresented: $showingHistory, arrowEdge: .bottom) { history }
			Spacer()
			IconButton(symbol: "xmark", help: NSLocalizedString("Close (⌘J)", comment: "AI assistant"), action: close)
		}
		.padding(.horizontal, 10)
		.padding(.vertical, 8)
	}

	private var history: some View {
		ScrollView {
			VStack(spacing: 0) {
				ForEach(model.conversations) { c in
					HistoryRow(summary: c, current: c.id == model.conversationID) {
						model.open(c.id)
						showingHistory = false
					} delete: {
						model.delete(c.id)
						if model.conversations.isEmpty {
							showingHistory = false
						}
					}
				}
			}
			.padding(6)
		}
		.frame(width: 300)
		.frame(maxHeight: 400)
		.fixedSize(horizontal: false, vertical: true)
	}

	// MARK: - Transcript

	private var empty: some View {
		VStack(alignment: .leading, spacing: 8) {
			Spacer()
			ForEach(suggestions, id: \.self) { prompt in
				Button(prompt) { model.send(prompt) }
					.buttonStyle(LineButtonStyle())
					.disabled(model.currentArticle == nil)
			}
		}
		.padding(16)
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
	}

	private var transcript: some View {
		ScrollView {
			// Not lazy: a lazy stack pinned to the bottom blanks for a frame when a send grows it.
			VStack(alignment: .leading, spacing: 12) {
				ForEach(model.entries) { entry in
					EntryRow(entry: entry, backend: model.backend)
				}
				if model.running, !showsProgress {
					ThinkingDots(size: 5).foregroundStyle(.primary).padding(.leading, 22).padding(.vertical, 4)
				}
			}
			.padding(.horizontal, 14)
			.padding(.vertical, 14)
		}
		.defaultScrollAnchor(.bottom)
		.defaultScrollAnchor(.bottom, for: .sizeChanges)
		.frame(maxHeight: .infinity)
	}

	// The last row already shows activity (streaming text or a running tool).
	private var showsProgress: Bool {
		switch model.entries.last?.kind {
		case .assistant(_, true), .tool(_, true, _): true
		default: false
		}
	}

	// MARK: - Composer

	private var mentionResults: [AssistantArticle] {
		mentionQuery.map(model.mentionCandidates) ?? []
	}

	private var composer: some View {
		VStack(alignment: .leading, spacing: 6) {
			if mentionQuery != nil {
				MentionList(results: mentionResults, selected: mentionIndex) { pick($0) }
			}
			VStack(alignment: .leading, spacing: 6) {
				attachments
				AssistantComposer(text: $draft, height: $composerHeight, isEmpty: $composerEmpty,
								  focusRequest: model.focusRequest, mentionActive: mentionQuery != nil && !mentionResults.isEmpty,
								  onSubmit: send, onMentionQuery: { query in
									  mentionQuery = query
									  mentionIndex = 0
								  }, onMentionMove: { delta in
									  let count = mentionResults.count
									  guard count > 0 else {
										  return
									  }
									  mentionIndex = (mentionIndex + delta + count) % count
								  }, onMentionPick: {
									  let results = mentionResults
									  guard results.indices.contains(mentionIndex) else {
										  return
									  }
									  pick(results[mentionIndex])
								  }, onDeleteEmpty: {
									  if !model.mentions.isEmpty { model.mentions.removeLast() }
								  })
					.frame(height: min(max(composerHeight, 20), 140))
					.overlay(alignment: .topLeading) {
						if composerEmpty {
							Text(model.currentArticle == nil
								 ? NSLocalizedString("Ask AI · @ to add articles", comment: "AI assistant")
								 : NSLocalizedString("Ask about this article · @ to add more", comment: "AI assistant"))
								.font(.system(size: 13))
								.foregroundStyle(.tertiary)
								.padding(.leading, 5)
								.allowsHitTesting(false)
						}
					}
				HStack {
					Button {
						draft += draft.isEmpty || draft.hasSuffix(" ") || draft.hasSuffix("\n") ? "@" : " @"
						mentionQuery = ""
						model.focusRequest += 1
					} label: {
						Text(NSLocalizedString("@ Article", comment: "AI assistant"))
							.font(.system(size: 11, weight: .medium))
							.foregroundStyle(.secondary)
							.contentShape(Rectangle())
					}
					.buttonStyle(.plain)
					.pointingHand()
					.help(NSLocalizedString("Add another article to the conversation", comment: "AI assistant"))
					Spacer()
					if model.running {
						IconButton(symbol: "stop.fill", help: NSLocalizedString("Stop", comment: "AI assistant")) { model.cancel() }
					} else {
						IconButton(symbol: "arrow.up", help: NSLocalizedString("Send (Return)", comment: "AI assistant")) { send() }
							.disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
					}
				}
			}
			.padding(.horizontal, 8)
			.padding(.vertical, 8)
			.background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
			.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(nsColor: .separatorColor)))
		}
		.padding(.horizontal, 12)
		.padding(.bottom, 12)
		.padding(.top, 6)
	}

	// The cards for what goes along: this article, the selection, @ articles.
	@ViewBuilder private var attachments: some View {
		let article = model.articleDismissed ? nil : model.currentArticle
		if article != nil || model.activeSelection != nil || !model.mentions.isEmpty {
			VStack(alignment: .leading, spacing: 6) {
				if let selection = model.activeSelection {
					QuoteCard(text: selection) { model.selectionDismissed = selection }
				}
				FlowChips {
					if let article {
						ArticleChip(article: article, current: true) { model.articleDismissed = true }
					}
					ForEach(model.mentions) { m in
						ArticleChip(article: m, current: false) { model.mentions.removeAll { $0 == m } }
					}
				}
			}
		}
	}

	private func pick(_ article: AssistantArticle) {
		model.addMention(article)
		// Drop the "@query" just typed.
		if let at = draft.range(of: "@", options: .backwards) {
			draft.removeSubrange(at.lowerBound...)
		}
		mentionQuery = nil
		model.focusRequest += 1
	}

	private func send() {
		guard !model.running, !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
			return
		}
		mentionQuery = nil
		model.send(draft)
		draft = ""
	}
}

// MARK: - Rows

private struct EntryRow: View {
	let entry: AssistantModel.Entry
	let backend: AgentBackend

	var body: some View {
		switch entry.kind {
		case .user(let text, let attachments):
			VStack(alignment: .trailing, spacing: 4) {
				ForEach(Array(attachments.enumerated()), id: \.offset) { _, a in
					switch a {
					case .article(let article):
						Label(article.title, systemImage: "doc.text")
							.font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
					case .selection(let text, _):
						Text("“\(text)”").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
					}
				}
				Text(text)
					.font(.system(size: 13))
					.foregroundStyle(Color(nsColor: .textBackgroundColor))
					.textSelection(.enabled)
					.padding(.horizontal, 12)
					.padding(.vertical, 8)
					.background(Color.primary, in: RoundedRectangle(cornerRadius: 12))
			}
			.padding(.leading, 40)
			.frame(maxWidth: .infinity, alignment: .trailing)
		case .assistant(let text, _):
			HStack(alignment: .top, spacing: 8) {
				BrandLogo(backend: backend, size: 13).foregroundStyle(.secondary).padding(.top, 2)
				Text(Markdown.attributed(text))
					.font(.system(size: 13))
					.lineSpacing(3)
					.textSelection(.enabled)
					.frame(maxWidth: .infinity, alignment: .leading)
			}
		case .tool(let label, let running, let failed):
			HStack(spacing: 6) {
				if running {
					ThinkingDots(size: 3)
				} else {
					Image(systemName: failed ? "exclamationmark.circle" : "checkmark").font(.system(size: 9, weight: .semibold))
				}
				Text(running ? label + "…" : label).lineLimit(1).truncationMode(.middle)
			}
			.font(.system(size: 12))
			.foregroundStyle(.secondary)
			.padding(.leading, 21)
		case .error(let text):
			HStack(alignment: .top, spacing: 6) {
				Image(systemName: "exclamationmark.circle")
				Text(text).textSelection(.enabled)
			}
			.font(.system(size: 12))
			.foregroundStyle(.secondary)
			.padding(.leading, 21)
		}
	}
}

// Inline Markdown keeps bold, links and code; headings and bullets are turned into what inline can show.
enum Markdown {
	static func attributed(_ text: String) -> AttributedString {
		let lines = text.components(separatedBy: "\n").map { line -> String in
			let trimmed = line.trimmingCharacters(in: .whitespaces)
			if let heading = trimmed.firstMatch(of: #/^#{1,6}\s+(.*)$/#) {
				return "**\(heading.1)**"
			}
			if let bullet = line.firstMatch(of: #/^(\s*)[-*]\s+(.*)$/#) {
				return "\(bullet.1)• \(bullet.2)"
			}
			return line
		}
		let source = lines.joined(separator: "\n")
		let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
		return (try? AttributedString(markdown: source, options: options)) ?? AttributedString(text)
	}
}

private struct HistoryRow: View {
	let summary: AssistantModel.Summary
	let current: Bool
	let open: () -> Void
	let delete: () -> Void
	@State private var hovering = false

	var body: some View {
		HStack(spacing: 8) {
			VStack(alignment: .leading, spacing: 2) {
				Text(summary.title).font(.system(size: 13, weight: current ? .semibold : .regular)).lineLimit(1)
				Text(summary.updated, format: .relative(presentation: .named))
					.font(.system(size: 11)).foregroundStyle(.secondary)
			}
			Spacer()
			IconButton(symbol: "trash", help: NSLocalizedString("Delete", comment: "AI assistant"), action: delete)
		}
		.padding(.horizontal, 8)
		.padding(.vertical, 6)
		.background(hovering ? Color.primary.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 6))
		.contentShape(Rectangle())
		.onTapGesture(perform: open)
		.onHover { hovering = $0 }
		.pointingHand()
	}
}

// MARK: - Composer parts

private struct QuoteCard: View {
	let text: String
	let dismiss: () -> Void

	var body: some View {
		HStack(alignment: .top, spacing: 8) {
			Rectangle().fill(Color.accentColor).frame(width: 2)
			VStack(alignment: .leading, spacing: 2) {
				Text(NSLocalizedString("Selection", comment: "AI assistant"))
					.font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
				Text(text).font(.system(size: 12)).lineLimit(3)
			}
			Spacer(minLength: 0)
			IconButton(symbol: "xmark", help: NSLocalizedString("Leave out the selection", comment: "AI assistant"), size: 9, action: dismiss)
		}
		.padding(8)
		.background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
		.fixedSize(horizontal: false, vertical: true)
	}
}

private struct ArticleChip: View {
	let article: AssistantArticle
	let current: Bool
	let remove: () -> Void

	var body: some View {
		HStack(spacing: 4) {
			Image(systemName: current ? "doc.text.fill" : "at").font(.system(size: 10))
			Text(article.title).lineLimit(1).truncationMode(.tail)
			Button(action: remove) {
				Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			.pointingHand()
			.help(current ? NSLocalizedString("Leave out this article", comment: "AI assistant")
				  : NSLocalizedString("Remove", comment: "AI assistant"))
		}
		.font(.system(size: 11, weight: .medium))
		.foregroundStyle(current ? Color.accentColor : .primary)
		.padding(.horizontal, 8)
		.padding(.vertical, 4)
		.frame(maxWidth: 260, alignment: .leading)
		.background((current ? Color.accentColor : Color.primary).opacity(0.1), in: Capsule())
		.help("\(article.title) · \(article.feed)")
	}
}

private struct FlowChips<Content: View>: View {
	@ViewBuilder let content: Content

	var body: some View {
		ChipLayout(spacing: 6) { content }
	}
}

// Wraps chips onto as many lines as they need.
private struct ChipLayout: Layout {
	var spacing: CGFloat

	func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
		let width = proposal.width ?? 300
		var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
		for s in subviews {
			let size = s.sizeThatFits(.init(width: width, height: nil))
			if x > 0, x + size.width > width {
				x = 0
				y += line + spacing
				line = 0
			}
			x += size.width + spacing
			line = max(line, size.height)
		}
		return CGSize(width: width, height: y + line)
	}

	func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
		var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
		for s in subviews {
			let size = s.sizeThatFits(.init(width: bounds.width, height: nil))
			if x > bounds.minX, x + size.width > bounds.maxX {
				x = bounds.minX
				y += line + spacing
				line = 0
			}
			s.place(at: CGPoint(x: x, y: y), proposal: .init(size))
			x += size.width + spacing
			line = max(line, size.height)
		}
	}
}

private struct MentionList: View {
	let results: [AssistantArticle]
	let selected: Int
	let pick: (AssistantArticle) -> Void

	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			if results.isEmpty {
				Text(NSLocalizedString("No matching articles in this list", comment: "AI assistant"))
					.font(.system(size: 12)).foregroundStyle(.secondary).padding(8)
			}
			ForEach(Array(results.enumerated()), id: \.element.id) { i, article in
				VStack(alignment: .leading, spacing: 1) {
					Text(article.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
					Text(article.feed).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
				}
				.padding(.horizontal, 8)
				.padding(.vertical, 5)
				.frame(maxWidth: .infinity, alignment: .leading)
				.background(i == selected ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 6))
				.contentShape(Rectangle())
				.onTapGesture { pick(article) }
				.pointingHand()
			}
		}
		.padding(4)
		.background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
		.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(nsColor: .separatorColor)))
		.shadow(color: .black.opacity(0.2), radius: 10, y: 3)
	}
}

// MARK: - Small parts

private struct BackendPicker: View {
	let model: AssistantModel

	var body: some View {
		HStack(spacing: 2) {
			ForEach(AgentBackend.allCases, id: \.self) { backend in
				let selected = model.backend == backend
				let missing = model.available[backend] == false
				Button {
					model.switchBackend(backend)
				} label: {
					HStack(spacing: 5) {
						BrandLogo(backend: backend, size: 12)
						Text(backend.title).font(.system(size: 12, weight: .medium))
					}
					.foregroundStyle(selected ? .primary : .secondary)
					.padding(.horizontal, 8)
					.frame(height: 24)
					.background(selected ? Color.primary.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 6))
					.contentShape(Rectangle())
				}
				.buttonStyle(.plain)
				.disabled(missing)
				.opacity(missing ? 0.35 : 1)
				.pointingHand()
				.help(missing ? String(format: NSLocalizedString("%@ not found", comment: "AI assistant"), backend.title)
					  : backend.title)
				.accessibilityLabel(backend.title)
			}
		}
	}
}

private struct ModelMenu: View {
	@Bindable var model: AssistantModel

	var body: some View {
		let options = model.models[model.backend] ?? []
		Menu {
			Button(NSLocalizedString("Default", comment: "AI assistant")) { model.model = "" }
			ForEach(options, id: \.self) { name in
				Button(name) { model.model = name }
			}
		} label: {
			Text(model.model.isEmpty ? NSLocalizedString("Default", comment: "AI assistant") : model.model)
				.font(.system(size: 11))
		}
		.menuStyle(.borderlessButton)
		.fixedSize()
		.help(NSLocalizedString("Model", comment: "AI assistant"))
	}
}

struct IconButton: View {
	let symbol: String
	let help: String
	var active = false
	var size: CGFloat = 13
	let action: () -> Void
	@State private var hovering = false
	@Environment(\.isEnabled) private var enabled

	var body: some View {
		Button(action: action) {
			Image(systemName: symbol)
				.font(.system(size: size, weight: .medium))
				.frame(width: size + 15, height: size + 15)
				.background(hovering || active ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 6))
				.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.foregroundStyle(enabled ? .primary : .tertiary)
		.onHover { hovering = $0 && enabled }
		.pointingHand()
		.help(help)
		.accessibilityLabel(help)
	}
}

private struct LineButtonStyle: ButtonStyle {
	func makeBody(configuration: Configuration) -> some View {
		LineButton(configuration: configuration)
	}

	private struct LineButton: View {
		let configuration: ButtonStyleConfiguration
		@State private var hovering = false
		@Environment(\.isEnabled) private var enabled

		var body: some View {
			configuration.label
				.font(.system(size: 13))
				.padding(.horizontal, 12)
				.padding(.vertical, 7)
				.background(Color.primary.opacity(configuration.isPressed ? 0.1 : hovering ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 8))
				.overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor)))
				.opacity(enabled ? 1 : 0.4)
				.onHover { hovering = $0 }
				.pointingHand()
		}
	}
}

struct ThinkingDots: View {
	let size: CGFloat

	var body: some View {
		TimelineView(.animation) { context in
			let t = context.date.timeIntervalSinceReferenceDate
			HStack(spacing: size * 0.8) {
				ForEach(0..<3) { i in
					Circle()
						.frame(width: size, height: size)
						.opacity(0.25 + 0.75 * max(0, sin(t * 4 - Double(i) * 0.7)))
				}
			}
		}
	}
}

struct BrandLogo: View {
	let backend: AgentBackend
	var size: CGFloat = 14

	var body: some View {
		Image(backend == .claude ? "ClaudeLogo" : "OpenAILogo")
			.renderingMode(.template)
			.resizable()
			.aspectRatio(contentMode: .fit)
			.frame(width: size, height: size)
	}
}

extension View {
	func pointingHand() -> some View {
		onHover { inside in
			if inside {
				NSCursor.pointingHand.push()
			} else {
				NSCursor.pop()
			}
		}
	}
}
