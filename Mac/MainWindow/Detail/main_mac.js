function scrollDetection() {
	window.onscroll = function(event) {
		window.webkit.messageHandlers.windowDidScroll.postMessage(window.scrollY);
	}
}

function linkHover() {
	window.onmouseover = function(event) {
		var closestAnchor = event.target.closest('a')
		if (closestAnchor) {
			window.webkit.messageHandlers.mouseDidEnter.postMessage(closestAnchor.href);
		}
	}
	window.onmouseout = function(event) {
		var closestAnchor = event.target.closest('a')
		if (closestAnchor) {
			window.webkit.messageHandlers.mouseDidExit.postMessage(closestAnchor.href);
		}
	}
}

// The selection as an HTML fragment — links, bold, and so on included.
function selectedHTML() {
	var selection = window.getSelection();
	var container = document.createElement("div");
	for (var i = 0; i < selection.rangeCount; i++) {
		container.appendChild(selection.getRangeAt(i).cloneContents());
	}
	// Relative URLs would break outside this page.
	container.querySelectorAll("a[href]").forEach(function(anchor) {
		anchor.setAttribute("href", anchor.href);
	});
	// Images served from the timeline’s copy would break outside this page.
	container.querySelectorAll("img[data-nnw-src]").forEach(function(image) {
		image.setAttribute("src", image.getAttribute("data-nnw-src"));
		image.removeAttribute("data-nnw-src");
	});
	// A single-paragraph selection doesn't need its <p> wrapper.
	if (container.childNodes.length === 1 && container.firstChild.nodeName === "P") {
		return container.firstChild.innerHTML;
	}
	return container.innerHTML;
}

// Tells the AI assistant what text is selected, as plain text.
function selectionWatch() {
	var timer = null;
	document.addEventListener("selectionchange", function() {
		clearTimeout(timer);
		timer = setTimeout(function() {
			window.webkit.messageHandlers.selectionDidChange.postMessage(window.getSelection().toString());
		}, 150);
	});
}

// The article's text as shown (the extracted article when Reader view is on).
function articleText() {
	var body = document.getElementById("bodyContainer");
	return body ? body.innerText : document.body.innerText;
}

// Translation (the newspaper's 翻譯 button): the innermost text blocks, tagged so each translation goes right after its block.
function nnwTranslatableTexts() {
	var body = document.getElementById("bodyContainer") || document.body;
	var texts = [];
	body.querySelectorAll("p, li, h1, h2, h3, h4, h5, h6, blockquote, figcaption").forEach(function(node) {
		if (node.closest(".nnw-translation") || node.querySelector("p, li, blockquote, h1, h2, h3, h4")) {
			return;
		}
		var text = node.innerText.trim();
		if (!text) {
			return;
		}
		node.setAttribute("data-nnw-tr", texts.length);
		texts.push(text);
	});
	var title = document.querySelector(".articleTitle h1");
	return JSON.stringify({title: title ? title.innerText.trim() : "", texts: texts});
}

function nnwInsertTranslations(json) {
	var data = JSON.parse(json);
	nnwRemoveTranslations();
	if (!document.getElementById("nnw-translation-style")) {
		var style = document.createElement("style");
		style.id = "nnw-translation-style";
		style.textContent = ".nnw-translation { opacity: 0.85; border-left: 2px solid #e34f3a; padding-left: 10px; margin-top: -0.3em; } " +
			".nnw-translation-title { font-size: 1.35em; font-weight: 600; margin: 0.2em 0 0.8em; }";
		document.head.appendChild(style);
	}
	var title = document.querySelector(".articleTitle h1");
	if (title && data.title) {
		var heading = document.createElement("div");
		heading.className = "nnw-translation nnw-translation-title";
		heading.textContent = data.title;
		title.after(heading);
	}
	data.texts.forEach(function(text, i) {
		var node = document.querySelector('[data-nnw-tr="' + i + '"]');
		if (!node || !text) {
			return;
		}
		var translation = document.createElement(node.tagName === "LI" ? "div" : "p");
		translation.className = "nnw-translation";
		translation.textContent = text;
		if (node.tagName === "LI") {
			node.appendChild(translation);
		} else {
			node.after(translation);
		}
	});
}

// Adds translations for some paragraphs as they arrive: {"0": "title…", "3": "paragraph…"}.
function nnwAddTranslations(json) {
	var data = JSON.parse(json);
	if (!document.getElementById("nnw-translation-style")) {
		nnwInsertTranslations(JSON.stringify({title: "", texts: []}));
	}
	Object.keys(data).forEach(function(key) {
		var text = data[key];
		var index = Number(key);
		if (!text) {
			return;
		}
		if (index === 0) {
			var title = document.querySelector(".articleTitle h1");
			if (title && !title.nextElementSibling?.classList.contains("nnw-translation")) {
				var heading = document.createElement("div");
				heading.className = "nnw-translation nnw-translation-title";
				heading.textContent = text;
				title.after(heading);
			}
			return;
		}
		var node = document.querySelector('[data-nnw-tr="' + (index - 1) + '"]');
		if (!node) {
			return;
		}
		var translation = document.createElement(node.tagName === "LI" ? "div" : "p");
		translation.className = "nnw-translation";
		translation.textContent = text;
		if (node.tagName === "LI") {
			node.appendChild(translation);
		} else {
			node.after(translation);
		}
	});
}

function nnwRemoveTranslations() {
	document.querySelectorAll(".nnw-translation").forEach(function(node) { node.remove(); });
}

function postRenderProcessing() {
	scrollDetection();
	linkHover();
	selectionWatch();
}
