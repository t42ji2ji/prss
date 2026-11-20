//
//  NewspaperTranslator.swift
//  NetNewsWire
//

import Foundation
import NaturalLanguage
import Observation

// The opened article's 翻譯 button: each paragraph translated into Traditional Chinese and placed right under it.
// The user's own Claude Code (haiku) does it, eight paragraphs per call, a few calls at once, so the first
// translations show within seconds. (Apple's on-device Translation took 40–140 s per call on this Mac.)
@MainActor @Observable final class NewspaperTranslator {

	private(set) var isOn = false
	private(set) var isWorking = false
	private(set) var done = 0
	private(set) var total = 0
	private(set) var error: String?

	@ObservationIgnored var evaluate: ((String) async -> String?)?
	@ObservationIgnored private var run = 0

	private struct Page: Codable {
		var title: String
		var texts: [String]
	}

	private static let batchSize = 8
	private static let parallel = 3

	func toggle() {
		guard !isWorking else {
			return
		}
		if isOn {
			isOn = false
			Task { _ = await evaluate?("nnwRemoveTranslations()") }
			return
		}
		error = nil
		isWorking = true
		run += 1
		let run = run
		Task { await start(run) }
	}

	// A new article was opened: its page has no translations, and any run in progress is dropped.
	func reset() {
		run += 1
		isOn = false
		isWorking = false
		error = nil
	}

	private func start(_ run: Int) async {
		guard let json = await evaluate?("nnwTranslatableTexts()"),
			  let page = try? JSONDecoder().decode(Page.self, from: Data(json.utf8)) else {
			fail("讀不到這篇的內文。")
			return
		}
		// Index 0 is the title; paragraph i is index i + 1.
		let items = ([page.title] + page.texts).enumerated().filter { !$0.element.isEmpty }.map { (index: $0.offset, text: $0.element) }
		let recognizer = NLLanguageRecognizer()
		recognizer.processString(items.prefix(20).map(\.text).joined(separator: "\n"))
		if recognizer.dominantLanguage?.rawValue.hasPrefix("zh") == true {
			fail("這篇已經是中文。")
			return
		}
		guard AgentCLI.launchers[.claude] != nil else {
			fail("翻譯要用到 Claude Code，這台 Mac 找不到它。")
			return
		}
		let batches = stride(from: 0, to: items.count, by: Self.batchSize).map { Array(items[$0..<min($0 + Self.batchSize, items.count)]) }
		total = items.count
		done = 0
		isOn = true
		var failed = 0
		await withTaskGroup(of: (batch: [(index: Int, text: String)], result: [String]?).self) { group in
			var next = 0
			func add() {
				guard next < batches.count else {
					return
				}
				let batch = batches[next]
				next += 1
				group.addTask { (batch, await Self.claudeTranslate(batch.map(\.text))) }
			}
			for _ in 0..<Self.parallel {
				add()
			}
			for await (batch, result) in group {
				guard run == self.run else {
					group.cancelAll()
					return
				}
				if let result, result.count == batch.count {
					var update = [String: String]()
					for (item, text) in zip(batch, result) {
						update[String(item.index)] = text
					}
					if let data = try? JSONEncoder().encode(update), let literal = Self.jsStringLiteral(String(decoding: data, as: UTF8.self)) {
						_ = await evaluate?("nnwAddTranslations(\(literal))")
					}
				} else {
					failed += batch.count
				}
				done += batch.count
				add()
			}
		}
		guard run == self.run else {
			return
		}
		isWorking = false
		if failed > 0 {
			error = "有 \(failed) 段沒翻成功，再按一次可以重試。"
		}
	}

	private func fail(_ message: String) {
		error = message
		isWorking = false
	}

	// One call to the user's Claude Code: a JSON array in, a JSON array of translations out.
	nonisolated private static func claudeTranslate(_ texts: [String]) async -> [String]? {
		guard let launcher = AgentCLI.launchers[.claude],
			  let input = try? JSONSerialization.data(withJSONObject: texts) else {
			return nil
		}
		let prompt = """
			Translate every string in this JSON array into Traditional Chinese with Taiwan usage (繁體中文). \
			Translate faithfully and naturally; keep names, code and numbers as they are. Reply with only a JSON \
			array of the translations, same length and order, nothing else.

			\(String(decoding: input, as: UTF8.self))
			"""
		let p = Process()
		p.executableURL = URL(fileURLWithPath: launcher.executable)
		p.arguments = ["-p", "--output-format", "json", "--model", "haiku", "--strict-mcp-config",
					   "--setting-sources", "", "--tools", ""]
		var env = ProcessInfo.processInfo.environment
		env["PATH"] = launcher.path
		p.environment = env
		p.currentDirectoryURL = FileManager.default.temporaryDirectory
		let stdin = Pipe(), stdout = Pipe()
		p.standardInput = stdin
		p.standardOutput = stdout
		p.standardError = FileHandle.nullDevice
		guard (try? p.run()) != nil else {
			return nil
		}
		stdin.fileHandleForWriting.write(Data(prompt.utf8))
		try? stdin.fileHandleForWriting.close()
		let data = await Task.detached { stdout.fileHandleForReading.readDataToEndOfFile() }.value
		guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
			  var reply = object["result"] as? String else {
			return nil
		}
		// Drop a code fence if the model added one.
		if let start = reply.firstIndex(of: "["), let end = reply.lastIndex(of: "]") {
			reply = String(reply[start...end])
		}
		return (try? JSONSerialization.jsonObject(with: Data(reply.utf8))) as? [String]
	}

	private static func jsStringLiteral(_ s: String) -> String? {
		guard let data = try? JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed]) else {
			return nil
		}
		return String(decoding: data, as: UTF8.self)
	}
}
