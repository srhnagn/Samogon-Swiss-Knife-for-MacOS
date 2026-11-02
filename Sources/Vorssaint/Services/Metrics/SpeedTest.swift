// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// Air-Gapped Zero-Trust build: external Cloudflare speed test is permanently disabled.
final class SpeedTest: NSObject, ObservableObject {
    static let shared = SpeedTest()

    typealias Clock = () -> TimeInterval
    typealias TimeBoxScheduler = (OperationQueue, TimeInterval, @escaping () -> Void) -> () -> Void

    enum Phase: Equatable {
        case idle, latency, download, upload, done
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var latencyMs: Double?
    @Published private(set) var downloadMbps: Double?
    @Published private(set) var uploadMbps: Double?

    var isRunning: Bool {
        switch phase { case .latency, .download, .upload: return true; default: return false }
    }

    override init() {
        super.init()
    }

    func start() {
        guard !isRunning else { return }
        latencyMs = nil
        downloadMbps = nil
        uploadMbps = nil
        phase = .failed("Air-Gapped (Offline)")
    }

    func cancel() {
        phase = .idle
    }
}
