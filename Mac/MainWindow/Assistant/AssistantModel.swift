//
//  AssistantModel.swift
//  NetNewsWire
//

import AppKit
import Observation

// An article the user can talk about: the one open, or one picked with @.
struct AssistantArticle: Codable, Hashable, Identifiable, Sendable {
	let id: String   // articleID
	let title: String
	let feed: String
	let link: String?
}

// What went along with a message, shown as cards above it.
enum AssistantAttachment: Codable, Hashable, Sendable {
	case article(AssistantArticle)
	case selection(String, from: String)
}

@MainActor @Observable final class AssistantModel {

	enum Kind {
		case user(String, [AssistantAttachment])
		case assistant(String, streaming: Bool)
		case tool(String, running: Bool, failed: Bool)
		case error(String)
	}

	struct Entry: Identifiable {
		let id: Int
		var key: String?
		var kind: Kind
	}

	struct Summary: Identifiable {
		let id: UUID
		let title: String
		let updated: Date
	}

	// MARK: - Panel state

	var isOpen = UserDefaults.standard.bool(forKey: "AssistantOpen") {
		didSet { UserDefaults.standard.set(isOpen, forKey: "AssistantOpen") }
	}
	private(set) var entries: [Entry] = []
	private(set) var running = false
	private(set) var activity: String?
	private(set) var backend: AgentBackend {
		didSet { UserDefaults.standard.set(backend.rawValue, forKey: "AssistantBackend") }
	}
	// Per backend; empty is the CLI's default.
	var model: String {
		get {
			access(keyPath: \.backend)
			return UserDefaults.standard.string(forKey: "AssistantModel." + backend.rawValue) ?? ""
		}
		set {
			withMutation(keyPath: \.backend) {
				UserDefaults.standard.set(newValue, forKey: "AssistantModel." + backend.rawValue)
			}
		}
	}
	private(set) var available: [AgentBackend: Bool] = [:]
	private(set) var models: [AgentBackend: [String]] = [:]
	private(set) var conversations: [Summary] = []
	private(set) var conversationID = UUID()
	var focusRequest = 0
	// Today's reading digest (written each morning by Tools/daily-digest), until the user opens it.
	private(set) var unseenDigest: UUID?

	// MARK: - Composer context

	// The article open in the detail pane; it goes along unless the user removed its card.
	var currentArticle: AssistantArticle? {
		didSet {
			guard currentArticle != oldValue else {
				return
			}
			articleDismissed = false
			selection = nil
			selectionDismissed = nil
		}
	}
	var articleDismissed = false
	// The text selected in the article, live from the web view.
	var selection: String?
	var selectionDismissed: String?
	var mentions: [AssistantArticle] = []

	var activeSelection: String? {
		guard let selection, !selection.isEmpty, selection != selectionDismissed else {
			return nil
		}
		return selection
	}

	// Set by the window: the text of an article, and the articles @ can pick from.
	@ObservationIgnored var articleText: ((AssistantArticle) async -> String?)?
	@ObservationIgnored var candidates: (() -> [AssistantArticle])?

	// MARK: - Turn state

	private var sessionID: String?
	private var sentArticles: Set<String> = []
	@ObservationIgnored private var process: Process?
	@ObservationIgnored private var run = 0
	@ObservationIgnored private var nextEntryID = 0
	@ObservationIgnored private var streamed: Set<String> = []
	@ObservationIgnored private var sawResult = false
	@ObservationIgnored private var silentError: String?

	init() {
		backend = AgentBackend(rawValue: UserDefaults.standard.string(forKey: "AssistantBackend") ?? "") ?? .claude
		if let current = UserDefaults.standard.string(forKey: "AssistantConversation").flatMap(UUID.init(uuidString:)) {
			load(current)
		}
		conversations = Self.history()
		refreshDigest()
	}

	var isEmpty: Bool { entries.isEmpty }

	static let digestPrefix = "今日閱讀重點"

	// Looks for a digest newer than the last one the user opened.
	func refreshDigest() {
		conversations = Self.history()
		let seen = UserDefaults.standard.string(forKey: "AssistantSeenDigest")
		unseenDigest = conversations.first {
			$0.title.hasPrefix(Self.digestPrefix) && $0.updated.timeIntervalSinceNow > -20 * 3600
		}.flatMap { $0.id.uuidString == seen ? nil : $0.id }
	}

	// Opening the panel shows a waiting digest unless a reply is still coming in.
	func openUnseenDigest() {
		guard let id = unseenDigest, !running else {
			return
		}
		open(id)
		UserDefaults.standard.set(id.uuidString, forKey: "AssistantSeenDigest")
		unseenDigest = nil
	}

	// Finds the CLIs once (login shell) so the picker can grey out a missing one, then each one's models.
	func resolveBackends() async {
		guard available.isEmpty else {
			return
		}
		let (found, models) = await Task.detached {
			let found = Dictionary(uniqueKeysWithValues: AgentBackend.allCases.map { ($0, AgentCLI.launchers[$0] != nil) })
			let models = Dictionary(uniqueKeysWithValues: AgentBackend.allCases.map { ($0, AgentCLI.models(for: $0)) })
			return (found, models)
		}.value
		available = found
		self.models = models
	}

	func mentionCandidates(_ query: String) -> [AssistantArticle] {
		let all = candidates?() ?? []
		let q = query.trimmingCharacters(in: .whitespaces)
		let picked = Set(mentions.map(\.id))
		let matches = all.filter { !picked.contains($0.id) && (q.isEmpty || $0.title.localizedCaseInsensitiveContains(q) || $0.feed.localizedCaseInsensitiveContains(q)) }
		return Array(matches.prefix(8))
	}

	func addMention(_ article: AssistantArticle) {
		guard !mentions.contains(article) else {
			return
		}
		mentions.append(article)
	}

	// MARK: - Conversations

	func newConversation() {
		cancel()
		entries = []
		sessionID = nil
		sentArticles = []
		streamed = []
		conversationID = UUID()
		UserDefaults.standard.removeObject(forKey: "AssistantConversation")
		focusRequest += 1
	}

	// Sessions don't carry over between the CLIs, so a non-empty conversation starts over.
	func switchBackend(_ new: AgentBackend) {
		guard new != backend else {
			return
		}
		if !entries.isEmpty {
			newConversation()
		}
		backend = new
	}

	func cancel() {
		guard running else {
			return
		}
		run += 1   // drop whatever the old process still prints
		process?.terminate()
		process = nil
		finishTurn()
	}

	// MARK: - Sending

	func send(_ text: String) {
		let shown = text.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !shown.isEmpty, !running else {
			return
		}
		var attachments: [AssistantAttachment] = []
		var articles: [AssistantArticle] = []
		if let currentArticle, !articleDismissed {
			articles.append(currentArticle)
		}
		articles += mentions.filter { !articles.contains($0) }
		attachments += articles.map { .article($0) }
		let quote = activeSelection
		if let quote {
			attachments.append(.selection(quote, from: currentArticle?.title ?? ""))
			selectionDismissed = quote   // sent once; a new selection brings the card back
		}
		mentions = []
		append(.user(shown, attachments))
		running = true
		activity = nil
		sawResult = false
		silentError = nil
		run += 1
		let run = run, backend = backend
		Task {
			let prompt = await self.prompt(shown, articles: articles, quote: quote)
			let launcher = await Task.detached { AgentCLI.launchers[backend] }.value
			guard run == self.run else {
				return
			}
			guard let launcher else {
				self.append(.error(backend == .claude
					? NSLocalizedString("Claude Code not found. Install it and run claude in Terminal to sign in, then try again.", comment: "AI assistant")
					: NSLocalizedString("Codex not found. Install the Codex CLI and sign in, then try again.", comment: "AI assistant")))
				self.finishTurn()
				return
			}
			self.start(launcher, backend: backend, prompt: prompt, run: run)
		}
	}

	// The message plus what it points at. An article's text goes once per conversation.
	private func prompt(_ text: String, articles: [AssistantArticle], quote: String?) async -> String {
		var prompt = text
		for article in articles {
			let header = "--- Article: “\(article.title)” (\(article.feed))\(article.link.map { " \($0)" } ?? "") ---"
			if sentArticles.contains(article.id) {
				prompt += "\n\n\(header)\n(Already provided earlier in this conversation.)"
				continue
			}
			let body = await articleText?(article) ?? ""
			prompt += "\n\n\(header)\n" + String(body.prefix(60000))
			sentArticles.insert(article.id)
		}
		if let quote {
			prompt += "\n\n--- Selected passage from “\(currentArticle?.title ?? "")” ---\n" + quote
		}
		return prompt
	}

	private static let systemPrompt = """
		You are the reading companion inside NetNewsWire, an RSS reader. The user reads articles and talks them over \
		with you. Be concise and direct; push back when an argument is weak. Reply in the user's language; for Chinese \
		always use Traditional Chinese with Taiwan usage (繁體中文), never Simplified.
		Messages can carry what the user pointed at: "--- Article: … ---" sections hold an article's full text, and \
		"--- Selected passage from … ---" is text the user highlighted. An article already sent earlier in the \
		conversation is not repeated; refer back to it. You may search the web or fetch a link when the question \
		needs it.
		The `nnw` command is how you act on the user's NetNewsWire library; run `nnw -h` for the details. \
		Reading: `nnw articles --since 24h [--unread]`, `nnw read ARTICLE_ID`, `nnw search QUERY`, `nnw feeds` (with each \
		feed's folder). Use them when the user asks about other articles, what's new, or what they read before. Many \
		feeds carry only a summary: when `nnw read` gives just a few paragraphs and the article has a link, fetch the \
		link for the full text.
		Changing, when the user asks: `nnw subscribe URL [--folder NAME]` (a site's homepage is enough; pick the folder \
		from `nnw feeds` that fits, or the one the user names), `nnw unsubscribe FEED`, `nnw mark ARTICLE_ID \
		--read|--unread|--star|--unstar`. An email-only newsletter with no feed (Kit / ConvertKit pages, for one): \
		`nnw newsletter "NEWSLETTER NAME" [--folder NAME]` makes an email-to-RSS inbox and subscribes to it; give the \
		user the printed address and the signup page, since signing up may need a human check only the user can pass. \
		Once they've signed up, `nnw confirm "NEWSLETTER NAME"` clicks the confirmation email's link (if it says no \
		articles yet, the email hasn't arrived; ask them to try again in a minute). The inbox only gets new issues; for \
		a Kit newsletter, `nnw kit-archive SITE_URL [--folder NAME]` adds its past posts as a feed of their own.
		Don't run any other command.
		"""

	private func claudeArguments() -> [String] {
		var args = ["-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
					"--strict-mcp-config", "--setting-sources", "",
					"--tools", "Bash,WebSearch,WebFetch", "--allowedTools", "WebSearch,WebFetch,Bash(nnw:*)",
					"--permission-mode", "default",
					"--append-system-prompt", Self.systemPrompt]
		if !model.isEmpty {
			args += ["--model", model]
		}
		if let sessionID {
			args += ["--resume", sessionID]
		}
		return args
	}

	// A read-only sandbox with web search; the user's config.toml is ignored.
	private func codexArguments() -> [String] {
		func toml(_ s: String) -> String {
			// A JSON string literal is a valid TOML basic string once slashes are left unescaped.
			guard let data = try? JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed, .withoutEscapingSlashes]) else {
				return "\"\""
			}
			return String(decoding: data, as: UTF8.self)
		}
		var args = ["exec"]
		if sessionID != nil {
			args.append("resume")
		}
		args += ["--json", "--skip-git-repo-check", "--ignore-user-config", "--ignore-rules",
				 "-c", "sandbox_mode=\"read-only\"", "-c", "approval_policy=\"never\"", "-c", "web_search=\"live\""]
		for feature in ["apps", "plugins", "browser_use", "browser_use_external", "in_app_browser", "computer_use",
						"image_generation", "multi_agent"] {
			args += ["--disable", feature]
		}
		args += ["-c", "developer_instructions=\(toml(Self.systemPrompt))"]
		if !model.isEmpty {
			args += ["-c", "model=\(toml(model))"]
		}
		if let sessionID {
			args.append(sessionID)
		}
		args.append("-")
		return args
	}

	// An empty folder: nothing for the CLI to read, and no project settings to pick up.
	private static var workingDirectory: URL {
		let url = folder.appendingPathComponent("Workspace", isDirectory: true)
		try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
		return url
	}

	private final class Output: @unchecked Sendable {
		let lock = NSLock()
		var errors = Data()
	}

	private func start(_ launcher: AgentCLI.Launcher, backend: AgentBackend, prompt: String, run: Int) {
		let p = Process()
		p.executableURL = URL(fileURLWithPath: launcher.executable)
		p.arguments = backend == .claude ? claudeArguments() : codexArguments()
		p.currentDirectoryURL = Self.workingDirectory
		var env = ProcessInfo.processInfo.environment
		env["PATH"] = launcher.path
		p.environment = env
		// The prompt goes through stdin so text starting with "-" is never read as an option.
		let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
		p.standardInput = stdin
		p.standardOutput = stdout
		p.standardError = stderr
		let output = Output()
		let finished = DispatchGroup()
		finished.enter()
		p.terminationHandler = { _ in finished.leave() }
		do {
			try p.run()
		} catch {
			append(.error(String(format: NSLocalizedString("Couldn't start %@: %@", comment: "AI assistant"), backend.title, error.localizedDescription)))
			finishTurn()
			return
		}
		process = p
		stdin.fileHandleForWriting.write(Data(prompt.utf8))
		try? stdin.fileHandleForWriting.close()

		let errHandle = stderr.fileHandleForReading
		let outHandle = stdout.fileHandleForReading
		let drained = DispatchGroup()
		drained.enter()
		// stderr is drained on its own thread so a chatty child cannot stall.
		Thread.detachNewThread {
			let data = errHandle.readDataToEndOfFile()
			output.lock.withLock { output.errors = data }
			drained.leave()
		}
		Thread.detachNewThread {
			var buffer = AgentStream.LineBuffer()
			while true {
				let data = outHandle.availableData
				let lines = data.isEmpty ? buffer.finish() : buffer.append(data)
				let events = backend == .claude
					? lines.map(AgentStream.parse).filter { $0 != .ignored }
					: lines.flatMap(AgentStream.parseCodex).map { $0.scoped("\(run)/") }
				if !events.isEmpty {
					DispatchQueue.main.async {
						MainActor.assumeIsolated { events.forEach { self.handle($0, run: run) } }
					}
				}
				if data.isEmpty {
					break
				}
			}
			finished.wait()
			drained.wait()
			let text = output.lock.withLock { String(decoding: output.errors, as: UTF8.self) }
			DispatchQueue.main.async {
				MainActor.assumeIsolated { self.exited(backend, stderr: text, run: run) }
			}
		}
	}

	private func exited(_ backend: AgentBackend, stderr: String, run: Int) {
		guard run == self.run else {
			return
		}
		let status = process?.terminationStatus ?? 0
		process = nil
		if !sawResult || silentError != nil {
			let line = stderr.split(separator: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
			append(.error(line.map { String($0.prefix(300)) } ?? silentError
				?? String(format: NSLocalizedString("%@ exited (code %ld)", comment: "AI assistant"), backend.title, Int(status))))
		}
		finishTurn()
	}

	private func finishTurn() {
		running = false
		activity = nil
		for i in entries.indices {
			switch entries[i].kind {
			case .assistant(let text, true):
				entries[i].kind = .assistant(text, streaming: false)
			case .tool(let label, true, let failed):
				entries[i].kind = .tool(label, running: false, failed: failed)
			default:
				continue
			}
		}
		save()
	}

	private func append(_ kind: Kind, key: String? = nil) {
		nextEntryID += 1
		entries.append(Entry(id: nextEntryID, key: key, kind: kind))
	}

	// MARK: - Stream events

	private func handle(_ event: AgentEvent, run: Int) {
		guard run == self.run else {
			return
		}
		switch event {
		case .initialized(let session):
			sessionID = session

		case .textDelta(let message, let index, let text):
			streamed.insert(message)
			let key = "\(message)#\(index)"
			if let i = entries.lastIndex(where: { $0.key == key }), case .assistant(let old, true) = entries[i].kind {
				entries[i].kind = .assistant(old + text, streaming: true)
			} else {
				append(.assistant(text, streaming: true), key: key)
			}

		case .assistant(let message, let blocks):
			for block in blocks {
				switch block {
				case .text(let text):
					// With deltas, each full block finalizes the oldest still-streaming block of that message.
					if streamed.contains(message) {
						if let i = entries.firstIndex(where: {
							guard $0.key?.hasPrefix(message + "#") == true, case .assistant(_, true) = $0.kind else {
								return false
							}
							return true
						}) {
							entries[i].kind = .assistant(text, streaming: false)
						}
					} else if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
						append(.assistant(text, streaming: false), key: message)
					}
				case .toolUse(let use):
					guard !entries.contains(where: { $0.key == use.id }) else {
						continue
					}
					let label = Self.activity(use.name, AgentStream.object(use.input) ?? [:])
					activity = label
					append(.tool(label, running: true, failed: false), key: use.id)
				}
			}

		case .toolResult(let id, let isError):
			activity = nil
			if let i = entries.firstIndex(where: { $0.key == id }), case .tool(let label, _, _) = entries[i].kind {
				entries[i].kind = .tool(label, running: false, failed: isError)
			}

		case .result(let session, let isError, let subtype, let text):
			sawResult = true
			if let session {
				sessionID = session
			}
			if isError || subtype != "success" {
				if text.isEmpty {
					silentError = subtype
				} else {
					append(.error(String(text.prefix(300))))
				}
			}

		case .failure(let text):
			append(.error(String(text.prefix(300))))

		case .ignored:
			break
		}
	}

	// A short line for what the agent is doing.
	private static func activity(_ tool: String, _ input: [String: Any]) -> String {
		switch tool {
		case "WebSearch":
			return String(format: NSLocalizedString("Search the web “%@”", comment: "AI assistant"), input["query"] as? String ?? "")
		case "WebFetch":
			let url = (input["url"] as? String).flatMap(URL.init(string:))?.host() ?? ""
			return String(format: NSLocalizedString("Read %@", comment: "AI assistant"), url)
		case "Bash":
			return String(format: NSLocalizedString("Run %@", comment: "AI assistant"), String((input["command"] as? String ?? "").prefix(60)))
		default:
			return tool
		}
	}
}

// MARK: - History

// Each conversation is a JSON file in Application Support/NetNewsWire/Assistant.
extension AssistantModel {

	private struct Saved: Codable {
		var backend: String
		var sessionID: String?
		var updated: Date
		var title: String
		var sentArticles: [String]
		var entries: [SavedEntry]
	}

	private struct SavedEntry: Codable {
		var type: String   // user, assistant, tool, error
		var text: String
		var failed: Bool?
		var attachments: [AssistantAttachment]?
	}

	fileprivate static var folder: URL {
		let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
		return base.appendingPathComponent("NetNewsWire/Assistant", isDirectory: true)
	}

	private static func file(_ id: UUID) -> URL {
		folder.appendingPathComponent(id.uuidString + ".json")
	}

	func save() {
		guard !entries.isEmpty else {
			return
		}
		let saved = Saved(backend: backend.rawValue, sessionID: sessionID, updated: Date(), title: title,
						  sentArticles: Array(sentArticles), entries: entries.map { entry in
			switch entry.kind {
			case .user(let t, let a): SavedEntry(type: "user", text: t, attachments: a)
			case .assistant(let t, _): SavedEntry(type: "assistant", text: t)
			case .tool(let t, _, let failed): SavedEntry(type: "tool", text: t, failed: failed)
			case .error(let t): SavedEntry(type: "error", text: t)
			}
		})
		try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
		guard let data = try? JSONEncoder().encode(saved) else {
			return
		}
		try? data.write(to: Self.file(conversationID), options: .atomic)
		UserDefaults.standard.set(conversationID.uuidString, forKey: "AssistantConversation")
		conversations = Self.history()
	}

	// The first question, shortened.
	private var title: String {
		for entry in entries {
			if case .user(let t, _) = entry.kind {
				return String(t.replacingOccurrences(of: "\n", with: " ").prefix(40))
			}
		}
		return NSLocalizedString("Conversation", comment: "AI assistant")
	}

	func open(_ id: UUID) {
		cancel()
		load(id)
	}

	private func load(_ id: UUID) {
		guard let data = try? Data(contentsOf: Self.file(id)), let saved = try? JSONDecoder().decode(Saved.self, from: data) else {
			return
		}
		conversationID = id
		backend = AgentBackend(rawValue: saved.backend) ?? .claude
		sessionID = saved.sessionID
		sentArticles = Set(saved.sentArticles)
		streamed = []
		entries = []
		for s in saved.entries {
			switch s.type {
			case "user": append(.user(s.text, s.attachments ?? []))
			case "assistant": append(.assistant(s.text, streaming: false))
			case "tool": append(.tool(s.text, running: false, failed: s.failed ?? false))
			default: append(.error(s.text))
			}
		}
		UserDefaults.standard.set(id.uuidString, forKey: "AssistantConversation")
	}

	// Newest first.
	private static func history() -> [Summary] {
		let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
		return files.compactMap { url -> Summary? in
			guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
				  let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode(Saved.self, from: data) else {
				return nil
			}
			return Summary(id: id, title: saved.title, updated: saved.updated)
		}.sorted { $0.updated > $1.updated }
	}

	func delete(_ id: UUID) {
		try? FileManager.default.removeItem(at: Self.file(id))
		if id == conversationID {
			newConversation()
		}
		conversations = Self.history()
	}
}
