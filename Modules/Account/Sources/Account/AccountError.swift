//
//  AccountError.swift
//  NetNewsWire
//
//  Created by Maurice Parker on 5/26/19.
//  Copyright © 2019 Ranchero Software, LLC. All rights reserved.
//

import Foundation
import RSWeb

public enum AccountError: LocalizedError {

	case createErrorNotFound
	case createErrorAlreadySubscribed
	case invalidParameter

	public var errorDescription: String? {
		switch self {
		case .createErrorNotFound:
			return NSLocalizedString("The feed couldn’t be found and can’t be added.", comment: "Not found")
		case .createErrorAlreadySubscribed:
			return NSLocalizedString("You are already subscribed to this feed and can’t add it again.", comment: "Already subscribed")
		case .invalidParameter:
			return NSLocalizedString("Couldn’t fulfill the request due to an invalid parameter.", comment: "Invalid parameter")
		}
	}

	public var recoverySuggestion: String? {
		switch self {
		case .createErrorNotFound:
			return nil
		case .createErrorAlreadySubscribed:
			return nil
		default:
			return NSLocalizedString("Please try again later.", comment: "Try later")
		}
	}
}

// MARK: - Detailed Error Message

extension AccountError {

	/// Returns a description that includes the error domain, code, and any underlying error.
	static func detailedErrorMessage(_ error: Error) -> String {
		// A parser diagnostic wouldn't help anybody — this usually means the
		// service is down and returning an error page.
		if error is DecodingError {
			return NSLocalizedString("The service returned an invalid response.", comment: "Invalid response from service")
		}

		let nsError = error as NSError
		var message = error.localizedDescription
		if !nsError.domain.isEmpty {
			message += " (\(nsError.domain) \(nsError.code))"
		}
		if let underlyingError = nsError.userInfo[NSUnderlyingErrorKey] as? Error {
			let underlyingNSError = underlyingError as NSError
			message += " -- underlying: \(underlyingError.localizedDescription) (\(underlyingNSError.domain) \(underlyingNSError.code))"
		}
		if case WebserviceError.httpError(_, let responseBody) = error, let responseBody {
			message += " -- server response: \(responseBody)"
		}
		return message
	}
}
