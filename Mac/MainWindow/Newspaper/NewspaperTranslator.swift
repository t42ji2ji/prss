//
//  NewspaperTranslator.swift
//  NetNewsWire
//

import Foundation
import Observation
import Translation

// The opened article's 翻譯 button: Apple's on-device translation into Traditional Chinese, each paragraph's
// translation placed under it. Free and offline; the first use may ask to download the language.
@MainActor @Observable final class NewspaperTranslator {

	private(set) var isOn = false
	private(set) var isWorking = false
	private(set) var error: String?
	var configuration: TranslationSession.Configuration?

	@ObservationIgnored var evaluate: ((String) async -> String?)?

	private struct Page: Codable {
		var title: String
		var texts: [String]
	}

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
		if configuration == nil {
			configuration = TranslationSession.Configuration(source: nil, target: Locale.Language(identifier: "zh-Hant"))
		} else {
			configuration?.invalidate()
		}
	}

	// A new article was opened: its page has no translations.
	func reset() {
		isOn = false
		error = nil
	}

	private var texts = 0

	// The page's paragraphs as requests; nil (with an error shown) when there's nothing to translate.
	func prepare() async -> [TranslationSession.Request]? {
		guard let json = await evaluate?("nnwTranslatableTexts()"),
			  let page = try? JSONDecoder().decode(Page.self, from: Data(json.utf8)) else {
			fail("讀不到這篇的內文。")
			return nil
		}
		let all = [page.title] + page.texts
		texts = all.count
		return all.enumerated().compactMap { index, text in
			text.isEmpty ? nil : TranslationSession.Request(sourceText: text, clientIdentifier: String(index))
		}
	}

	func apply(_ responses: [TranslationSession.Response]) async {
		defer { isWorking = false }
		var translated = Array(repeating: "", count: max(texts, 1))
		for response in responses {
			if let index = response.clientIdentifier.flatMap(Int.init), translated.indices.contains(index) {
				translated[index] = response.targetText
			}
		}
		let result = Page(title: translated[0], texts: Array(translated.dropFirst()))
		guard let data = try? JSONEncoder().encode(result), let literal = Self.jsStringLiteral(String(decoding: data, as: UTF8.self)) else {
			return
		}
		_ = await evaluate?("nnwInsertTranslations(\(literal))")
		isOn = true
	}

	func fail(_ message: String) {
		error = message
		isWorking = false
	}

	private static func jsStringLiteral(_ s: String) -> String? {
		guard let data = try? JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed]) else {
			return nil
		}
		return String(decoding: data, as: UTF8.self)
	}
}
