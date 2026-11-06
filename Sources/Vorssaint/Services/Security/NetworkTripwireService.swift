// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Samogon

import Darwin
import Foundation
import ObjectiveC

/// API-level poison trap: intercepts any Foundation URL loading request globally
/// and triggers immediate process termination if invoked.
final class ZeroTrustTripwireProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool {
        let destination = request.url?.absoluteString ?? "unknown"
        fputs("🚨 [ZERO-TRUST VIOLATION] Unauthorized network attempt intercepted via URLProtocol: \(destination)\n", stderr)
        kill(getpid(), SIGKILL)
        fatalError("ZERO-TRUST VIOLATION: Unauthorized network attempt!")
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        kill(getpid(), SIGKILL)
        fatalError("ZERO-TRUST VIOLATION: Unauthorized network attempt!")
    }

    override func stopLoading() {}
}

/// Enforces a multi-layer zero-trust air-gap guard in Samogon:
/// 1. API Level: Global URLProtocol tripwire + dynamic runtime method poisoning for URLSession.
/// 2. Kernel Level: Background socket watchdog scanning open file descriptors (0..<1024)
///    via getsockname. Any active AF_INET (IPv4) or AF_INET6 (IPv6) socket triggers immediate SIGKILL.
/// 3. Entitlements Level: No com.apple.security.network.* capabilities granted.
/// 4. Build Guard Level: Static symbol audit in build.sh via nm -u.
final class NetworkTripwireService {
    static let shared = NetworkTripwireService()

    private var watchdogTimer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "com.samogon.security.tripwire", qos: .background)
    private var isArmed = false

    private init() {}

    /// Arms the API tripwires and launches the background socket watchdog.
    func arm() {
        guard !isArmed else { return }
        isArmed = true

        // Layer 1: API-Level Poisoning
        URLProtocol.registerClass(ZeroTrustTripwireProtocol.self)
        poisonRuntimeURLSession()

        // Layer 2: Kernel-Level Socket Watchdog
        startSocketWatchdog()
    }

    private func poisonRuntimeURLSession() {
        guard let urlSessionClass = NSClassFromString("NSURLSession") else { return }

        let poisonBlock: @convention(block) () -> AnyObject? = {
            fputs("🚨 [ZERO-TRUST VIOLATION] Unauthorized network attempt intercepted via URLSession.shared!\n", stderr)
            kill(getpid(), SIGKILL)
            fatalError("ZERO-TRUST VIOLATION: Unauthorized network attempt!")
        }
        let imp = imp_implementationWithBlock(poisonBlock)
        if let sharedMethod = class_getClassMethod(urlSessionClass, NSSelectorFromString("sharedSession")) {
            method_setImplementation(sharedMethod, imp)
        }

        let poisonConfigBlock: @convention(block) (AnyObject, AnyObject?) -> AnyObject? = { _, _ in
            fputs("🚨 [ZERO-TRUST VIOLATION] Unauthorized network attempt intercepted via URLSession(configuration:)!\n", stderr)
            kill(getpid(), SIGKILL)
            fatalError("ZERO-TRUST VIOLATION: Unauthorized network attempt!")
        }
        let impConfig = imp_implementationWithBlock(poisonConfigBlock)
        if let configMethod = class_getClassMethod(urlSessionClass, NSSelectorFromString("sessionWithConfiguration:")) {
            method_setImplementation(configMethod, impConfig)
        }
    }

    private func startSocketWatchdog() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1.0, repeating: .seconds(2))
        timer.setEventHandler { [weak self] in
            self?.inspectOpenDescriptors()
        }
        watchdogTimer = timer
        timer.resume()
    }

    func inspectOpenDescriptors() {
        var rl = rlimit()
        let maxFD: Int32
        if getrlimit(RLIMIT_NOFILE, &rl) == 0 {
            maxFD = min(Int32(rl.rlim_cur), 1024)
        } else {
            maxFD = 256
        }

        var addr = sockaddr_storage()
        var addrLen = socklen_t(MemoryLayout<sockaddr_storage>.size)

        for fd in 0..<maxFD {
            addrLen = socklen_t(MemoryLayout<sockaddr_storage>.size)
            let result = withUnsafeMutablePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                    Darwin.getsockname(fd, saPtr, &addrLen)
                }
            }
            if result == 0 {
                let family = Int32(addr.ss_family)
                // AF_INET (IPv4) or AF_INET6 (IPv6)
                if family == AF_INET || family == AF_INET6 {
                    fputs("🚨 [ZERO-TRUST VIOLATION] Active network socket detected on fd \(fd) (family: \(family))! Emergency SIGKILL.\n", stderr)
                    kill(getpid(), SIGKILL)
                    exit(1)
                }
            }
        }
    }
}
