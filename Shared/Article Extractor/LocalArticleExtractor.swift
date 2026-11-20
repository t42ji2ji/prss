//
//  LocalArticleExtractor.swift
//  NetNewsWire
//

import Foundation
import WebKit

/// Reader View without an extraction service: fetches the page and runs Mozilla's Readability on it
/// in an offscreen web view. Page scripts never run; the HTML is only parsed (DOMParser), so nothing it links to loads.
@MainActor final class LocalArticleExtractor: NSObject, WKNavigationDelegate {

	static let isAvailable = readability != nil

	private static let readability: String? = Bundle.main.url(forResource: "Readability", withExtension: "js")
		.flatMap { try? String(contentsOf: $0, encoding: .utf8) }

	private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

	private static let parse = """
		const doc = new DOMParser().parseFromString(html, "text/html");
		const base = doc.createElement("base");
		base.href = url;
		doc.head.prepend(base);
		// Readability scores a block down when its class or id says media, share, meta… and then drops it, which
		// takes article images in containers like "media-column" with it. Clear those names around content images.
		const unlikely = /-ad-|hidden|banner|combx|comment|com-|contact|footer|gdpr|masthead|media|meta|outbrain|promo|related|scroll|share|shoutbox|sidebar|skyscraper|sponsor|shopping|tags|widget/i;
		for (const img of doc.querySelectorAll("figure img, picture img, img[width]")) {
			if (!img.closest("figure, picture") && Number(img.getAttribute("width")) < 200) {
				continue;
			}
			for (let el = img.parentElement; el && el !== doc.body; el = el.parentElement) {
				if (unlikely.test(el.className) || unlikely.test(el.id)) {
					el.removeAttribute("class");
					el.removeAttribute("id");
				}
			}
		}
		const article = new Readability(doc).parse();
		return article ? JSON.stringify(article) : null;
		"""

	private var webView: WKWebView?
	private var loaded: CheckedContinuation<Void, Never>?

	func extract(_ link: String) async throws -> ExtractedArticle {
		guard let readability = Self.readability, let url = URL(string: link) else {
			throw URLError(.unsupportedURL)
		}
		var request = URLRequest(url: url)
		request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
		let (data, response) = try await URLSession.shared.data(for: request)
		let html = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
		let pageURL = response.url ?? url

		let configuration = WKWebViewConfiguration()
		configuration.defaultWebpagePreferences.allowsContentJavaScript = false
		let webView = WKWebView(frame: .zero, configuration: configuration)
		webView.navigationDelegate = self
		self.webView = webView
		defer { self.webView = nil }
		await withCheckedContinuation { continuation in
			loaded = continuation
			webView.loadHTMLString("<html><head></head><body></body></html>", baseURL: nil)
		}

		let result = try await webView.callAsyncJavaScript(readability + "\n" + Self.parse,
														   arguments: ["html": html, "url": pageURL.absoluteString],
														   contentWorld: .defaultClient)
		guard let json = result as? String,
			  let object = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
			  let content = object["content"] as? String, !content.isEmpty else {
			throw URLError(.cannotParseResponse)
		}
		return ExtractedArticle(title: object["title"] as? String, author: object["byline"] as? String,
								datePublished: object["publishedTime"] as? String, dek: nil, leadImageURL: nil,
								content: content, nextPageURL: nil, url: pageURL.absoluteString, domain: pageURL.host(),
								excerpt: object["excerpt"] as? String, wordCount: nil, direction: object["dir"] as? String,
								totalPages: nil, renderedPages: nil)
	}

	func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
		loaded?.resume()
		loaded = nil
	}

	func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
		loaded?.resume()
		loaded = nil
	}
}
