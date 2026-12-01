//
//  HelpURL.swift
//  NetNewsWire
//
//  Created by Brent Simmons on 9/29/25.
//  Copyright © 2025 Ranchero Software. All rights reserved.
//

import Foundation

enum HelpURL: String {

	case website = "https://prss.dorara.app/"
	case releaseNotes = "https://github.com/t42ji2ji/prss/releases/"
	case githubRepo = "https://github.com/t42ji2ji/prss"
	case bugTracker = "https://github.com/t42ji2ji/prss/issues"
	case themesGallery = "https://dave-atx.github.io/nnw-theme-marketplace/"

#if os(macOS)
	@MainActor func open() {
		Browser.open(self.rawValue, inBackground: false)
	}
#endif
}
