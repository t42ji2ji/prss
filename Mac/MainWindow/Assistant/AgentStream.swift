//
//  AgentStream.swift
//  NetNewsWire
//

import Foundation

// The assistant runs the user's own Claude Code or Codex CLI, one process per turn.

enum AgentBackend: String, CaseIterable, Codable, Sendable {
	case claude, codex

	var title: String { self == .claude ? "Claude Code" : "Codex" }
}

// One line of `claude -p --output-format stream-json --verbose --include-partial-messages` or `codex exec --json`,
// reduced to what the panel shows.
enum AgentEvent: Equatable, Sendable {
	struct ToolUse: Equatable, Sendable {
		var id: String
		var name: String
		var input: String   // compact JSON
	}

	enum Block: Equatable, Sendable {
		case text(String)
		case toolUse(ToolUse)
	}

	case initialized(sessionID: String)
	case textDelta(messageID: String, index: Int, text: String)
	case assistant(messageID: String, blocks: [Block])
	case toolResult(toolUseID: String, isError: Bool)
	case result(sessionID: String?, isError: Bool, subtype: String, text: String)
	case failure(String)
	case ignored
}

enum AgentStream {

	static func parse(_ line: String) -> AgentEvent {
		guard let obj = object(line) else {
			return .ignored
		}
		switch obj["type"] as? String {
		case "system":
			guard obj["subtype"] as? String == "init", let session = obj["session_id"] as? String else {
				return .ignored
			}
			return .initialized(sessionID: session)

		case "stream_event":
			guard let event = obj["event"] as? [String: Any], event["type"] as? String == "content_block_delta",
				  let delta = event["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
				  let text = delta["text"] as? String, let index = event["index"] as? Int,
				  let messageID = obj["api_message_id"] as? String else {
				return .ignored
			}
			return .textDelta(messageID: messageID, index: index, text: text)

		case "assistant":
			guard let message = obj["message"] as? [String: Any], let id = message["id"] as? String else {
				return .ignored
			}
			let blocks: [AgentEvent.Block] = (message["content"] as? [[String: Any]] ?? []).compactMap { block in
				switch block["type"] as? String {
				case "text":
					return (block["text"] as? String).map { .text($0) }
				case "tool_use":
					guard let id = block["id"] as? String, let name = block["name"] as? String else {
						return nil
					}
					return .toolUse(.init(id: id, name: name, input: json(block["input"] ?? [String: Any]())))
				default:
					return nil
				}
			}
			return .assistant(messageID: id, blocks: blocks)

		case "user":
			// Tool results come back as a user message.
			guard let message = obj["message"] as? [String: Any],
				  let content = message["content"] as? [[String: Any]],
				  let block = content.first(where: { $0["type"] as? String == "tool_result" }),
				  let id = block["tool_use_id"] as? String else {
				return .ignored
			}
			return .toolResult(toolUseID: id, isError: block["is_error"] as? Bool ?? false)

		case "result":
			return .result(sessionID: obj["session_id"] as? String, isError: obj["is_error"] as? Bool ?? false,
						   subtype: obj["subtype"] as? String ?? "", text: obj["result"] as? String ?? "")

		default:
			return .ignored
		}
	}

	// Codex has no text deltas: messages, commands and tool calls arrive as whole items.
	static func parseCodex(_ line: String) -> [AgentEvent] {
		guard let obj = object(line) else {
			return []
		}
		switch obj["type"] as? String {
		case "thread.started":
			return (obj["thread_id"] as? String).map { [.initialized(sessionID: $0)] } ?? []
		case "turn.completed":
			return [.result(sessionID: nil, isError: false, subtype: "success", text: "")]
		case "turn.failed":
			let error = obj["error"] as? [String: Any]
			return [.result(sessionID: nil, isError: true, subtype: "error", text: error?["message"] as? String ?? "")]
		case "item.started", "item.completed":
			guard let item = obj["item"] as? [String: Any], let id = item["id"] as? String else {
				return []
			}
			let completed = obj["type"] as? String == "item.completed"
			switch item["type"] as? String {
			case "agent_message":
				guard completed, let text = item["text"] as? String else {
					return []
				}
				return [.assistant(messageID: id, blocks: [.text(text)])]
			case "web_search":
				let use = AgentEvent.assistant(messageID: id, blocks: [.toolUse(.init(
					id: id, name: "WebSearch", input: json(["query": item["query"] as? String ?? ""])))])
				return completed ? [use, .toolResult(toolUseID: id, isError: false)] : [use]
			case "command_execution":
				let use = AgentEvent.assistant(messageID: id, blocks: [.toolUse(.init(
					id: id, name: "Bash", input: json(["command": item["command"] as? String ?? ""])))])
				guard completed else {
					return [use]
				}
				return [use, .toolResult(toolUseID: id, isError: (item["exit_code"] as? Int ?? 0) != 0)]
			case "error":
				return (item["message"] as? String).map { [.failure($0)] } ?? []
			default:
				return []
			}
		default:
			return []
		}
	}

	static func json(_ value: Any) -> String {
		guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) else {
			return "{}"
		}
		return String(decoding: data, as: UTF8.self)
	}

	static func object(_ json: String) -> [String: Any]? {
		(try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
	}

	// Splits a byte stream into lines; one JSON line can arrive over many reads.
	struct LineBuffer {
		private var pending = Data()

		mutating func append(_ data: Data) -> [String] {
			pending.append(data)
			var lines: [String] = []
			while let newline = pending.firstIndex(of: UInt8(ascii: "\n")) {
				lines.append(String(decoding: pending[pending.startIndex..<newline], as: UTF8.self))
				pending.removeSubrange(pending.startIndex...newline)
			}
			return lines
		}

		mutating func finish() -> [String] {
			defer { pending = Data() }
			return pending.isEmpty ? [] : [String(decoding: pending, as: UTF8.self)]
		}
	}
}

extension AgentEvent {
	// Codex numbers items per turn (item_0, item_1…); prefixing keeps keys unique across turns.
	func scoped(_ prefix: String) -> AgentEvent {
		switch self {
		case .assistant(let id, let blocks):
			return .assistant(messageID: prefix + id, blocks: blocks.map {
				guard case .toolUse(var use) = $0 else {
					return $0
				}
				use.id = prefix + use.id
				return .toolUse(use)
			})
		case .toolResult(let id, let isError):
			return .toolResult(toolUseID: prefix + id, isError: isError)
		default:
			return self
		}
	}
}

// Finding the CLIs and their models. Apps started from Finder get a minimal PATH, so ask the login shell.
enum AgentCLI {
	struct Launcher: Sendable {
		var executable: String
		var path: String
	}

	// Resolved once, on first use; blocks while the login shell answers, so touch it off the main thread first.
	static let launchers: [AgentBackend: Launcher] = resolve()

	private static func resolve() -> [AgentBackend: Launcher] {
		let p = Process()
		p.executableURL = URL(fileURLWithPath: "/bin/zsh")
		p.arguments = ["-lc", "command -v claude; command -v codex; print -r -- $PATH"]
		let out = Pipe()
		p.standardOutput = out
		p.standardError = FileHandle.nullDevice
		p.standardInput = FileHandle.nullDevice
		var lines: [String] = []
		if (try? p.run()) != nil {
			let data = out.fileHandleForReading.readDataToEndOfFile()
			p.waitUntilExit()
			lines = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
		}
		let home = NSHomeDirectory()
		let path = lines.last { $0.contains(":") } ?? ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
		let nvm = "\(home)/.nvm/versions/node"
		let npm = ((try? FileManager.default.contentsOfDirectory(atPath: nvm)) ?? [])
			.sorted { $0.compare($1, options: .numeric) == .orderedDescending }.map { "\(nvm)/\($0)/bin/codex" }
		let fallbacks: [AgentBackend: [String]] = [
			.claude: ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"],
			.codex: ["\(home)/.local/share/mise/shims/codex"] + npm + ["/opt/homebrew/bin/codex", "/usr/local/bin/codex",
					"/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex"]
		]
		var result: [AgentBackend: Launcher] = [:]
		for backend in AgentBackend.allCases {
			let candidates = lines.filter { $0.hasSuffix("/" + backend.rawValue) } + fallbacks[backend, default: []]
			guard let exe = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
				continue
			}
			result[backend] = Launcher(executable: exe, path: (exe as NSString).deletingLastPathComponent + ":" + path)
		}
		return result
	}

	// Claude Code's aliases for the latest of each family; Codex's listed models, asked from the CLI.
	static func models(for backend: AgentBackend) -> [String] {
		backend == .claude ? ["fable", "opus", "sonnet", "haiku"] : codexModels
	}

	private static let codexModels: [String] = {
		guard let launcher = launchers[.codex] else {
			return []
		}
		let p = Process()
		p.executableURL = URL(fileURLWithPath: launcher.executable)
		p.arguments = ["debug", "models"]
		var env = ProcessInfo.processInfo.environment
		env["PATH"] = launcher.path
		p.environment = env
		let out = Pipe()
		p.standardOutput = out
		p.standardError = FileHandle.nullDevice
		p.standardInput = FileHandle.nullDevice
		guard (try? p.run()) != nil else {
			return []
		}
		let data = out.fileHandleForReading.readDataToEndOfFile()
		p.waitUntilExit()
		let models = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["models"] as? [[String: Any]] ?? []
		return models.filter { $0["visibility"] as? String == "list" }.compactMap { $0["slug"] as? String }
	}()
}
