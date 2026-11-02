// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Air-Gapped Zero-Trust build: external Sparkle/JSON update feed fetching is disabled.
final class AppUpdateFeedLoader {
    static func load(_ url: URL, completion: @escaping (AppUpdateFeedSupport.LoadResult) -> Void) {
        completion(.failed)
    }
}
