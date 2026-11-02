// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import ImageIO

/// Finds a cover for a Firefox-family browser, which publishes none to Now
/// Playing, or a 60-pixel one for YouTube Music. The playing tab's YouTube
/// thumbnail comes first, found through the browser's saved session. YouTube
/// Music keeps playing while the tab shows another page, and then the session
/// holds no video, so Apple's catalog supplies the album art instead. All of
/// it waits for its option in Settings. Covers stay in memory for the few
/// most recent tracks, and nothing is written to disk.
final class NotchBrowserArtwork {
    static let shared = NotchBrowserArtwork()

    /// Firefox saves the session up to fifteen seconds after a change, so a
    /// track that just started may not carry its title there yet.
    private static let attemptDelays: [TimeInterval] = [0, 2, 5, 10, 18, 30]
    /// A track whose tab never showed up is not looked up again for a while.
    private static let failureCooldown: TimeInterval = 60
    private static let rememberedCovers = 8

    private let queue = DispatchQueue(label: "com.vorssaint.notch-browser-artwork", qos: .utility)
    private let lock = NSLock()
    private var covers: [String: Data] = [:]
    private var coverOrder: [String] = []
    private var failedAt: [String: Date] = [:]
    private var wanted: String?
    private var inFlight: String?
    private var generation = UUID()
    /// The YouTube tabs of the last session file read, or nil when it could
    /// not be read, so an attempt that finds the same file unchanged decodes
    /// nothing. Every other tab is dropped as the file is read, and these go
    /// once no lookup runs. Lookup queue only.
    private var session: (file: URL, modified: Date, size: Int, tabs: [NotchBrowserArtworkSupport.SessionTab]?)?

    private struct Lookup {
        let key: String
        let generation: UUID
        let bundle: String
        let title: String
        let artist: String?
        /// A session saved after this lists the tab of whatever plays now.
        let started: Date
        let found: () -> Void
    }

    func artwork(for playback: NotchPlayback) -> Data? {
        guard let key = NotchBrowserArtworkSupport.lookupKey(for: playback) else { return nil }
        return lock.withLock { covers[key] }
    }

    /// Starts one lookup per track. `found` runs on the lookup queue once a
    /// cover is ready for `artwork(for:)`. Repeated readings of the same track
    /// keep the running lookup and its `found` callback. A reading with
    /// nothing to look up, or none at all, stops the previous lookup.
    func request(for playback: NotchPlayback?, found: @escaping () -> Void) {
        guard let playback, let key = NotchBrowserArtworkSupport.lookupKey(for: playback),
              let bundle = playback.track.appBundleIdentifier,
              let title = playback.track.title else { return cancel() }
        let requested = lock.withLock { () -> UUID? in
            wanted = key
            guard inFlight != key else { return nil }
            generation = UUID()
            inFlight = nil
            guard covers[key] == nil,
                  failedAt[key].map({ Date().timeIntervalSince($0) >= Self.failureCooldown }) ?? true else { return nil }
            inFlight = key
            return generation
        }
        guard let requested else {
            queue.async { [self] in
                if lock.withLock({ inFlight == nil }) { session = nil }
            }
            return
        }
        attempt(0, Lookup(key: key, generation: requested, bundle: bundle, title: title, artist: playback.track.artist,
                          started: Date(), found: found))
    }

    /// Stops the download too. A late reply cannot continue a cancelled lookup,
    /// even when the same track has already started a new one.
    func cancel() {
        lock.withLock {
            generation = UUID()
            wanted = nil
            inFlight = nil
        }
        queue.async { [self] in
            if lock.withLock({ inFlight == nil }) { session = nil }
        }
    }

    private func accepts(_ lookup: Lookup) -> Bool {
        NotchBrowserArtworkSupport.isEnabled()
            && lock.withLock { generation == lookup.generation && wanted == lookup.key && inFlight == lookup.key }
    }

    private func load(_ url: URL, accept: String, for lookup: Lookup, completion: @escaping (Data?) -> Void) {
        queue.async { [self] in
            guard accepts(lookup) else { return finish(lookup, failed: false) }
            completion(nil)
        }
    }

    private func attempt(_ index: Int, _ lookup: Lookup, askedApple: Bool = false) {
        queue.asyncAfter(deadline: .now() + Self.attemptDelays[index]) { [self] in
            // A newer track took over, music stopped or the option went off.
            // A newer track's own request runs its own lookup.
            guard accepts(lookup) else {
                return finish(lookup, failed: false)
            }
            let saved = youTubeTabs(bundle: lookup.bundle)
            let urls = NotchBrowserArtworkSupport.artworkURLs(forTrack: lookup.title, artist: lookup.artist,
                                                              in: saved?.tabs ?? [])
            if !urls.isEmpty {
                download(urls, for: lookup) { [self] data in
                    if let data { store(data, for: lookup) } else { finish(lookup, failed: true) }
                }
                return
            }
            // Apple is asked once per lookup, and only when a session that
            // could be read, saved since the lookup began, shows YouTube Music.
            guard !askedApple, let saved, NotchBrowserArtworkSupport.asksAppleMusic(
                      tabs: saved.tabs, savedAt: saved.modified, lookupStarted: lookup.started),
                  let search = NotchBrowserArtworkSupport.appleMusicSearchURL(
                      title: lookup.title, artist: lookup.artist, country: Locale.current.region?.identifier)
            else { return retry(index, lookup, askedApple: askedApple) }
            load(search, accept: "application/json", for: lookup) { [self] reply in
                guard let reply, let cover = NotchBrowserArtworkSupport.appleMusicArtworkURL(
                    inSearch: reply, title: lookup.title, artist: lookup.artist)
                else { return retry(index, lookup, askedApple: true) }
                download([cover], for: lookup) { [self] data in
                    if let data { store(data, for: lookup) } else { retry(index, lookup, askedApple: true) }
                }
            }
        }
    }

    private func retry(_ index: Int, _ lookup: Lookup, askedApple: Bool) {
        guard accepts(lookup) else { return finish(lookup, failed: false) }
        if index + 1 < Self.attemptDelays.count {
            attempt(index + 1, lookup, askedApple: askedApple)
        } else {
            finish(lookup, failed: true)
        }
    }

    private func store(_ data: Data, for lookup: Lookup) {
        guard accepts(lookup) else { return finish(lookup, failed: false) }
        let stored = lock.withLock { () -> Bool in
            guard generation == lookup.generation, wanted == lookup.key else { return false }
            covers[lookup.key] = data
            coverOrder.removeAll { $0 == lookup.key }
            coverOrder.append(lookup.key)
            while coverOrder.count > Self.rememberedCovers { covers[coverOrder.removeFirst()] = nil }
            return true
        }
        guard stored else { return }
        finish(lookup, failed: false)
        lookup.found()
    }

    /// Runs on the lookup queue whenever a lookup ends.
    private func finish(_ lookup: Lookup, failed: Bool) {
        let idle = lock.withLock { () -> Bool in
            guard generation == lookup.generation else { return false }
            let key = lookup.key
            if inFlight == key { inFlight = nil }
            if failed {
                // Only failures still inside their cooldown matter.
                let now = Date()
                failedAt = failedAt.filter { now.timeIntervalSince($0.value) < Self.failureCooldown }
                failedAt[key] = now
            }
            return inFlight == nil
        }
        if idle { session = nil }
    }

    /// The YouTube tabs of the browser's newest session file and when it was
    /// saved, or nil when it cannot be read. The file is decoded again only
    /// once its date or size changes.
    private func youTubeTabs(bundle: String) -> (modified: Date, tabs: [NotchBrowserArtworkSupport.SessionTab])? {
        guard let file = latestSessionFile(bundle: bundle) else { return nil }
        if let session, session.file == file.url, session.modified == file.modified, session.size == file.size {
            return session.tabs.map { (file.modified, $0) }
        }
        let tabs = autoreleasepool { () -> [NotchBrowserArtworkSupport.SessionTab]? in
            guard file.size <= NotchBrowserArtworkSupport.maximumSessionFileBytes,
                  let json = (try? Data(contentsOf: file.url)).flatMap(NotchBrowserArtworkSupport.decodeMozLZ4)
            else { return nil }
            return NotchBrowserArtworkSupport.youTubeTabs(NotchBrowserArtworkSupport.openTabs(inSession: json))
        }
        session = (file.url, file.modified, file.size, tabs)
        return tabs.map { (file.modified, $0) }
    }

    /// The running profile keeps rewriting its recovery file, so the newest
    /// file across the browser's profiles belongs to the window playing now.
    private func latestSessionFile(bundle: String) -> (url: URL, modified: Date, size: Int)? {
        guard let folder = NotchBrowserArtworkSupport.profileFolders[bundle],
              let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        let profiles = (try? FileManager.default.contentsOfDirectory(
            at: support.appendingPathComponent(folder, isDirectory: true), includingPropertiesForKeys: nil)) ?? []
        return profiles
            .flatMap { profile in NotchBrowserArtworkSupport.sessionFiles.map { profile.appendingPathComponent($0) } }
            .compactMap { file -> (url: URL, modified: Date, size: Int)? in
                guard let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
                      let modified = values.contentModificationDate, let size = values.fileSize else { return nil }
                return (file, modified, size)
            }
            .max { $0.modified < $1.modified }
    }

    /// Tries each address in turn and keeps the first real image.
    private func download(_ urls: [URL], for lookup: Lookup, completion: @escaping (Data?) -> Void) {
        guard accepts(lookup) else { return finish(lookup, failed: false) }
        guard let url = urls.first else { return completion(nil) }
        load(url, accept: "image/jpeg", for: lookup) { [self] data in
            if let data, let square = Self.squareCover(data) {
                completion(square)
            } else {
                download(Array(urls.dropFirst()), for: lookup, completion: completion)
            }
        }
    }

    /// The island shrinks a cover to 320 pixels on its long edge before it
    /// crops a square. A 16:9 thumbnail would keep only 180 pixels of height
    /// and blur when stretched, so the cover arrives as its centre square.
    /// For YouTube Music that square is the album art without the side bars.
    private static func squareCover(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let square = image.cropping(to: NotchBrowserArtworkSupport.centreSquare(
                  width: image.width, height: image.height)) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "public.jpeg" as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, square,
                                   [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }
}

