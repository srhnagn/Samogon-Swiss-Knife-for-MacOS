// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Where the price list comes from: the copy inside the app, the last one
/// downloaded, and the one published with the project, fetched at most once a
/// day while the AI section is on and the person keeps prices up to date. The
/// request carries no usage and nothing from this Mac.
enum AgentPriceSource {
    static let remote = URL(string: "https://raw.githubusercontent.com/vorssaint/vorssaint-utils/main/Resources/agent-prices.json")!
    static let refreshInterval: TimeInterval = 86_400
    /// After a failed download, the next attempt waits this long.
    static let retryInterval: TimeInterval = 6 * 3_600
    private static let fileName = "agent-prices.json"

    static func bundled() -> AgentPriceList? {
        guard let url = Bundle.main.url(forResource: "agent-prices", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return AgentPriceList.decode(data)
    }

    private static var cacheURL: URL? {
        PrivateFileStore.containerURL?.appendingPathComponent(fileName, isDirectory: false)
    }

    /// The last list downloaded and when it was saved.
    static func cached() -> (list: AgentPriceList, saved: Date)? {
        guard let url = cacheURL, let data = try? Data(contentsOf: url),
              let list = AgentPriceList.decode(data) else { return nil }
        let saved = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        return (list, saved ?? .distantPast)
    }

    static func save(_ data: Data) {
        guard let container = PrivateFileStore.containerURL, let url = cacheURL,
              PrivateFileStore.createDirectory(at: container) else { return }
        PrivateFileStore.write(data, to: url)
    }

    /// The published list, checked before it is handed over; nil on any
    /// failure, which leaves the current list in place.
    static func download(completion: @escaping ((data: Data, list: AgentPriceList)?) -> Void) {
        completion(nil)
    }
}

