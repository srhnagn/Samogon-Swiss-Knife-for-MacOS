// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import UniformTypeIdentifiers

final class NotchLyricsService: ObservableObject {
    static let shared = NotchLyricsService()
    enum State: Equatable { case idle, consent, loading, unavailable, failed, ready }
    @Published private(set) var state: State = .idle
    @Published private var memory = NotchLyricsMemory()
    var lyrics: NotchLyrics? { memory.lyrics }
    var offset: Double { memory.offset }
    private var track: NotchMusicIdentity? { memory.track }
    private var generation = UUID()
    private var visible = false
    private var online = false
    private var settledAttempt: (track: NotchMusicIdentity, failed: Bool, expires: Date)?
    private var artistCache: [String: (identity: NotchLyricsSupport.ArtistIdentity?, failed: Bool, expires: Date)] = [:]
    private var aliasWork: DispatchWorkItem?
    private var lastAliasRequest: TimeInterval = 0
    private var importPanel: NSOpenPanel?
    var isImporting: Bool { importPanel != nil }

    private init() {}

    func update(playback: NotchPlayback?, visible: Bool) {
        guard NotchLyricsSupport.isEnabled() else { stop(); return }
        let next = playback.map(NotchMusicIdentity.init)
        let wanted = visible && next != nil
        let online = NotchLyricsSupport.onlineEnabled()
        let changedTrack = next != nil && next != track
        guard changedTrack || wanted != self.visible || online != self.online else { return }
        cancel()
        if changedTrack { memory.select(next); settledAttempt = nil }
        self.visible = wanted
        self.online = online
        guard wanted, let track else { state = lyrics == nil ? .idle : .ready; return }
        if lyrics != nil { state = .ready; return }
        guard online else { state = .consent; return }
        load(track)
    }

    /// Called for actual adapter metadata, including an explicit empty snapshot.
    /// A hidden view supplies no such evidence and must not discard an import.
    func playbackChanged(_ playback: NotchPlayback?) {
        guard NotchLyricsSupport.isEnabled() else { stop(); return }
        let next = playback.map(NotchMusicIdentity.init)
        guard next != track else { return }
        let wasVisible = visible
        cancel()
        memory.select(next)
        settledAttempt = nil
        visible = false
        state = .idle
        if let playback { update(playback: playback, visible: wasVisible) }
    }

    func retry() {
        guard visible, NotchLyricsSupport.onlineEnabled(), let track else { return }
        cancel()
        settledAttempt = nil
        let key = NotchLyricsSupport.artistCacheKey(for: track)
        if let cached = artistCache[key], cached.failed || cached.identity == nil {
            artistCache.removeValue(forKey: key)
        }
        load(track)
    }

    func adjustOffset(by amount: Double) { memory.adjustOffset(by: amount) }
    func resetOffset() { memory.resetOffset() }

    func hide() {
        cancel()
        visible = false
        if !NotchLyricsSupport.isEnabled() {
            memory.clear()
            settledAttempt = nil
            artistCache.removeAll()
        }
        state = lyrics == nil ? .idle : .ready
    }

    func stop() {
        cancel()
        visible = false
        online = false
        memory.clear()
        settledAttempt = nil
        artistCache.removeAll()
        state = .idle
    }

    private func cancel() {
        generation = UUID()
        aliasWork?.cancel()
        aliasWork = nil
        importPanel?.cancel(nil)
        importPanel = nil
    }

    private func load(_ track: NotchMusicIdentity) {
        finish(nil, for: track, failed: false)
    }

    private func acceptsResult(for track: NotchMusicIdentity, generation requested: UUID) -> Bool {
        visible && generation == requested && self.track == track && NotchLyricsSupport.onlineEnabled()
    }

    private func finish(_ lyrics: NotchLyrics?, for track: NotchMusicIdentity, failed: Bool) {
        guard memory.replace(lyrics, for: track) else { return }
        settledAttempt = lyrics == nil ? (track, failed, Date().addingTimeInterval(failed ? 15 : 60)) : nil
        state = lyrics != nil ? .ready : failed ? .failed : .unavailable
    }

    private func search(_ track: NotchMusicIdentity, urls: [URL], candidates: [NotchLyricsSupport.Candidate],
                        failed: Bool, generation requested: UUID,
                        verifiedArtistAliases: [String] = [], mayResolveAliases: Bool = true, mayDiscover: Bool = true) {
        finish(nil, for: track, failed: false)
    }

    private func resolveArtist(_ track: NotchMusicIdentity, generation requested: UUID) {
        finish(nil, for: track, failed: false)
    }

    private func requestArtistMetadata(_ url: URL, track: NotchMusicIdentity, generation requested: UUID,
                                       completion: @escaping (NotchLyricsDownloadResult) -> Void) {
        completion(.missing)
    }

    private func cacheArtist(_ identity: NotchLyricsSupport.ArtistIdentity?, for track: NotchMusicIdentity,
                             failed: Bool, generation requested: UUID) {
        guard acceptsResult(for: track, generation: requested) else { return }
        artistCache = artistCache.filter { $0.value.expires > Date() }
        if artistCache.count >= 32, let oldest = artistCache.min(by: { $0.value.expires < $1.value.expires })?.key {
            artistCache.removeValue(forKey: oldest)
        }
        artistCache[NotchLyricsSupport.artistCacheKey(for: track)] =
            (identity, failed, Date().addingTimeInterval(failed ? 15 : identity == nil ? 600 : 3600))
        searchArtist(track, identity: identity, failed: failed, generation: requested)
    }

    private func searchArtist(_ track: NotchMusicIdentity, identity: NotchLyricsSupport.ArtistIdentity?,
                              failed: Bool, generation requested: UUID) {
        guard acceptsResult(for: track, generation: requested) else { return }
        guard let identity else {
            if !failed && !NotchLyricsSupport.prefersDiscovery(for: track) {
                search(track, urls: NotchLyricsSupport.discoveryURLs(for: track), candidates: [], failed: false,
                       generation: requested, mayResolveAliases: false, mayDiscover: false)
            } else { finish(nil, for: track, failed: failed) }
            return
        }
        search(track, urls: NotchLyricsSupport.aliasSearchURLs(for: track, identity: identity),
               candidates: [], failed: false, generation: requested,
               verifiedArtistAliases: identity.names, mayResolveAliases: false,
               mayDiscover: !NotchLyricsSupport.prefersDiscovery(for: track))
    }

    func importLyrics() {
        guard visible, NotchLyricsSupport.isEnabled(), let track, importPanel == nil,
              let parent = NotchService.shared.presentationWindow,
              canReturnToLyrics(parent, track: track) else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "lrc") ?? .plainText, .plainText]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = FeatureStrings.notchMusicExtras(L10n.shared.language).importHint
        // An attached sheet moves/reskins a borderless island. Keep the chooser
        // independent and above its parent instead, without changing the pin.
        panel.level = NSWindow.Level(rawValue: parent.level.rawValue + 1)
        // Like the sheet it replaces, it stays up while another app is active.
        panel.hidesOnDeactivate = false
        importPanel = panel
        let requested = generation
        panel.begin { [weak self, weak panel, weak parent] response in
            guard let self, let panel, self.importPanel === panel else { return }
            let selectedURL = panel.url
            self.importPanel = nil
            guard let parent, self.generation == requested,
                  self.canReturnToLyrics(parent, track: track) else { return }
            defer {
                let returnGeneration = self.generation
                // Dismissal restores the old key window after this callback.
                DispatchQueue.main.async { [weak self, weak parent] in
                    guard let self, let parent, self.generation == returnGeneration,
                          self.importPanel == nil, self.canReturnToLyrics(parent, track: track) else { return }
                    NotchService.shared.open(.music, feedback: false)
                }
            }
            guard response == .OK, let url = selectedURL else { return }
            self.cancel()
            let importedGeneration = self.generation
            DispatchQueue.global(qos: .userInitiated).async {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                var lines: [NotchLyricLine] = []
                if let handle = try? FileHandle(forReadingFrom: url) {
                    defer { try? handle.close() }
                    if let data = try? handle.read(upToCount: NotchLyricsSupport.maximumBytes + 1),
                       data.count <= NotchLyricsSupport.maximumBytes,
                       let text = String(data: data, encoding: .utf8) {
                        lines = NotchLyricsSupport.parse(text, duration: track.duration)
                    }
                }
                let imported = lines
                DispatchQueue.main.async {
                    guard self.generation == importedGeneration, self.track == track, self.visible,
                          NotchLyricsSupport.isEnabled() else { return }
                    guard self.memory.replace(imported.isEmpty ? nil : NotchLyrics(lines: imported, plain: "", instrumental: false),
                                              for: track) else { return }
                    self.state = imported.isEmpty ? .failed : .ready
                }
            }
        }
        // isImporting keeps the music surface alive through activation and
        // pointer exit. Completion restores focus after native dismissal.
        NSApp.activate(ignoringOtherApps: true)
        // Activation alone can leave the nonactivating island holding focus.
        panel.makeKeyAndOrderFront(nil)
    }

    private func canReturnToLyrics(_ window: NSWindow, track expected: NotchMusicIdentity) -> Bool {
        let notch = NotchService.shared
        return visible && track == expected && NotchLyricsSupport.isEnabled()
            && notch.acceptsUserInteraction && notch.presentationWindow === window && window.isVisible
            && notch.expanded && notch.selected == .music && !notch.showingAppPanel
            && notch.selectedMetric == nil && notch.captureControls == nil
    }
}

