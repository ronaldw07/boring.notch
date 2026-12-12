//
//  EventLink.swift
//  boringNotch
//
//  Which links in a calendar event can be opened. Anyone can send an invite,
//  so its notes can hold links that open files, network drives or Shortcuts.
//

import Foundation

enum EventLink {
    private static let allowedSchemes: Set<String> = ["https", "http", "mailto", "tel"]

    static func isAllowed(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return allowedSchemes.contains(scheme)
    }

    /// The link over https, or nil if it isn't a web link. A bare
    /// "meet.google.com/abc" is read as http, so http is upgraded.
    static func secured(_ url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        components.scheme = "https"
        return components.url
    }
}
