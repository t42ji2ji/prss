//
//  TimelineLayout.swift
//  NetNewsWire
//
//  Created by Brent Simmons on 9/19/26.
//  Copyright © 2026 Ranchero Software. All rights reserved.
//

import Foundation

/// Standard: one custom-drawn column, article view to the right.
/// Column: multi-column table with a header, article view below, like Mail’s Use Column Layout.
/// Newspaper: a front page of the sources ticked in its own sidebar; an opened article slides in over it.
enum TimelineLayout {
	case standard
	case column
	case newspaper
}

extension AppDefaults {

	static var timelineLayout: TimelineLayout {
		if useNewspaperLayout {
			return .newspaper
		}
		return useColumnLayout ? .column : .standard
	}

	static var useNewspaperLayout: Bool {
		get { UserDefaults.standard.bool(forKey: "useNewspaperLayout") }
		set { UserDefaults.standard.set(newValue, forKey: "useNewspaperLayout") }
	}
}
