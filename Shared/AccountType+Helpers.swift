//
//  AccountType+Helpers.swift
//  NetNewsWire
//
//  Created by Stuart Breckenridge on 27/10/20.
//  Copyright © 2020 Ranchero Software. All rights reserved.
//

import Foundation
import Account
import AppKit
import SwiftUI

extension AccountType {

	// MARK: - Log Colors

	var logColor: NSColor {
		.onMyMacLogColor
	}

	// MARK: - SwiftUI Images
	@MainActor func image() -> Image {
		Image("accountLocal")
	}

}

extension NSColor {

	private static let onMyMacLogLightColor = NSColor(red: 0x4A / 255.0, green: 0x55 / 255.0, blue: 0x60 / 255.0, alpha: 1.0)
	private static let onMyMacLogDarkColor = NSColor(red: 0xB0 / 255.0, green: 0xBA / 255.0, blue: 0xC4 / 255.0, alpha: 1.0)

	/// Activity Log color for the On My Mac account. Slate gray — darker on light backgrounds, lighter on dark.
	static let onMyMacLogColor = NSColor(name: "onMyMacLogColor") { appearance in
		let isDark = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .accessibilityHighContrastDarkAqua, .accessibilityHighContrastVibrantDark]) != nil
		return isDark ? onMyMacLogDarkColor : onMyMacLogLightColor
	}
}
