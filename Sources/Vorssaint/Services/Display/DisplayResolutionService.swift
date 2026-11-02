// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Samogon

import AppKit
import CoreGraphics
import Foundation

/// Represents a distinct display resolution / UI scaling option.
public struct DisplayResolutionOption: Identifiable, Equatable, Hashable {
    public var id: String {
        "\(width)x\(height)@\(pixelWidth)x\(pixelHeight)@\(Int(refreshRate.rounded()))@\(isHiDPI)"
    }
    public let width: Int
    public let height: Int
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let refreshRate: Double
    public let isHiDPI: Bool
    public let isNative: Bool
    public let rawMode: CGDisplayMode?

    public static func == (lhs: DisplayResolutionOption, rhs: DisplayResolutionOption) -> Bool {
        lhs.id == rhs.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    public var title: String {
        "\(width) × \(height)"
    }

    public var fullBadge: String {
        var tags: [String] = []
        if isNative { tags.append("Native") }
        if isHiDPI { tags.append("HiDPI") }
        let rate = Int(refreshRate.rounded())
        if rate > 0 { tags.append("\(rate)Hz") }
        return tags.isEmpty ? "" : " (" + tags.joined(separator: ", ") + ")"
    }
}

/// Service managing display resolutions, pure HiDPI UI scaling, and refresh rates like BetterDisplay.
///
/// Designed to guarantee that physical output to 4K / external monitors ALWAYS remains at maximum
/// hardware resolution (no blurry low-res video signals), while the slider and presets adjust
/// macOS Retina UI scaling ("Daha Büyük Metin" <-> "Daha Fazla Alan").
@MainActor
public final class DisplayResolutionService: ObservableObject {
    public static let shared = DisplayResolutionService()

    /// All distinct raw modes available for each display.
    @Published public private(set) var modesByDisplay: [CGDirectDisplayID: [DisplayResolutionOption]] = [:]
    /// Pure HiDPI & Native scaled resolutions for the resolution slider (ascending: larger UI -> more space).
    @Published public private(set) var sliderResolutionsByDisplay: [CGDirectDisplayID: [DisplayResolutionOption]] = [:]
    /// Current active resolution for each display.
    @Published public private(set) var currentResolutionByDisplay: [CGDirectDisplayID: DisplayResolutionOption] = [:]
    /// Current slider index (0.0 to sliderResolutions.count - 1).
    @Published public var sliderIndexByDisplay: [CGDirectDisplayID: Double] = [:]
    /// Whether only HiDPI modes are prioritized and enforced (default: true, exactly like BetterDisplay).
    @Published public var hiDPIOnlyByDisplay: [CGDirectDisplayID: Bool] = [:]
    /// Native panel hardware resolution per display (e.g. 3840x2160 for 4K).
    @Published public private(set) var nativeResolutionByDisplay: [CGDirectDisplayID: (width: Int, height: Int)] = [:]

    private init() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAll()
            }
        }
        refreshAll()
    }

    public func refreshAll() {
        for screen in NSScreen.screens {
            if let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID {
                refresh(displayID: id)
            }
        }
    }

    public func refresh(displayID: CGDirectDisplayID) {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        guard let rawModes = CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode] else {
            return
        }

        // 1. Determine the true physical panel resolution (largest 1:1 hardware mode)
        let nativeModes = rawModes.filter { $0.width == $0.pixelWidth && $0.height == $0.pixelHeight }
        let nativeWidth = nativeModes.map(\.width).max() ?? (rawModes.map(\.width).max() ?? 3840)
        let nativeHeight = nativeModes.map(\.height).max() ?? (rawModes.map(\.height).max() ?? 2160)
        nativeResolutionByDisplay[displayID] = (width: nativeWidth, height: nativeHeight)

        let nativeAspect = Double(nativeWidth) / Double(nativeHeight)

        // 2. Parse all options with accurate HiDPI and Native flags
        var allOptions: [DisplayResolutionOption] = []
        for mode in rawModes {
            let isHiDPI = mode.pixelWidth > mode.width || mode.pixelHeight > mode.height
            let isNative = (mode.width == nativeWidth && mode.height == nativeHeight)
            allOptions.append(
                DisplayResolutionOption(
                    width: mode.width,
                    height: mode.height,
                    pixelWidth: mode.pixelWidth,
                    pixelHeight: mode.pixelHeight,
                    refreshRate: mode.refreshRate,
                    isHiDPI: isHiDPI,
                    isNative: isNative,
                    rawMode: mode
                )
            )
        }
        modesByDisplay[displayID] = allOptions

        // 3. Current active mode
        if let currentMode = CGDisplayCopyDisplayMode(displayID) {
            let isHiDPI = currentMode.pixelWidth > currentMode.width || currentMode.pixelHeight > currentMode.height
            let isNative = (currentMode.width == nativeWidth && currentMode.height == nativeHeight)
            let current = DisplayResolutionOption(
                width: currentMode.width,
                height: currentMode.height,
                pixelWidth: currentMode.pixelWidth,
                pixelHeight: currentMode.pixelHeight,
                refreshRate: currentMode.refreshRate,
                isHiDPI: isHiDPI,
                isNative: isNative,
                rawMode: currentMode
            )
            currentResolutionByDisplay[displayID] = current
        }

        // 4. Default hiDPIOnly to true if not set
        if hiDPIOnlyByDisplay[displayID] == nil {
            hiDPIOnlyByDisplay[displayID] = true
        }
        let isHiDPIOnly = hiDPIOnlyByDisplay[displayID] ?? true

        // 5. Generate clean, pure HiDPI UI scaling slider stops
        // Only include modes matching native aspect ratio, and enforce HiDPI (or native 4K)
        var candidateOptions: [DisplayResolutionOption] = []
        for opt in allOptions {
            let aspect = Double(opt.width) / Double(opt.height)
            guard abs(aspect - nativeAspect) < 0.05 else { continue }

            if isHiDPIOnly {
                // HiDPI Scaling: ONLY accept Retina modes (pixelWidth > width) OR native panel mode!
                // Completely exclude low-res 1x modes (e.g. 1920x1080 pw:1920) which cause blurriness!
                guard (opt.isHiDPI || opt.isNative) && opt.width >= 1024 else { continue }
            }
            candidateOptions.append(opt)
        }

        // Deduplicate by logical resolution (width x height):
        // Pick the mode with the highest refresh rate, and if tied, highest pixelWidth (sharpest Retina backing store)
        var uniqueByLogical: [String: DisplayResolutionOption] = [:]
        for opt in candidateOptions {
            let key = "\(opt.width)x\(opt.height)"
            if let existing = uniqueByLogical[key] {
                if opt.refreshRate > existing.refreshRate ||
                    (opt.refreshRate == existing.refreshRate && opt.pixelWidth > existing.pixelWidth) {
                    uniqueByLogical[key] = opt
                }
            } else {
                uniqueByLogical[key] = opt
            }
        }

        // Sort ascending by desktop area (smaller logical size -> bigger UI, larger logical size -> more space)
        let sortedSlider = uniqueByLogical.values.sorted { ($0.width * $0.height) < ($1.width * $1.height) }
        sliderResolutionsByDisplay[displayID] = sortedSlider

        // 6. Match current slider index to active resolution
        if let current = currentResolutionByDisplay[displayID],
           let matchIndex = sortedSlider.firstIndex(where: { $0.width == current.width && $0.height == current.height }) {
            sliderIndexByDisplay[displayID] = Double(matchIndex)
        } else {
            sliderIndexByDisplay[displayID] = Double(max(0, sortedSlider.count - 1))
        }
    }

    /// Toggles the HiDPI enforcement filter on or off for the given display.
    public func toggleHiDPI(for displayID: CGDirectDisplayID) {
        let current = hiDPIOnlyByDisplay[displayID] ?? true
        hiDPIOnlyByDisplay[displayID] = !current
        refresh(displayID: displayID)
    }

    /// Sets the display mode using an atomic transaction to ensure zero screen flicker and crisp scaling.
    @discardableResult
    public func setResolution(_ option: DisplayResolutionOption, for displayID: CGDirectDisplayID) -> Bool {
        guard let mode = option.rawMode else { return false }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { return false }

        CGConfigureDisplayWithDisplayMode(config, displayID, mode, nil)
        let status = CGCompleteDisplayConfiguration(config, .permanently)

        if status == .success {
            currentResolutionByDisplay[displayID] = option
            if let sliderList = sliderResolutionsByDisplay[displayID],
               let idx = sliderList.firstIndex(where: { $0.width == option.width && $0.height == option.height }) {
                sliderIndexByDisplay[displayID] = Double(idx)
            }
            return true
        } else {
            return false
        }
    }

    /// Moves the resolution slider to the given index and applies the pure HiDPI scaling preset.
    public func applySliderStep(index: Int, for displayID: CGDirectDisplayID) {
        guard let sliderList = sliderResolutionsByDisplay[displayID],
              sliderList.indices.contains(index) else { return }
        let target = sliderList[index]
        setResolution(target, for: displayID)
    }

    /// Available refresh rates for the current active resolution.
    public func availableRefreshRates(for displayID: CGDirectDisplayID) -> [Double] {
        guard let current = currentResolutionByDisplay[displayID],
              let allModes = modesByDisplay[displayID] else { return [] }
        let matching = allModes.filter {
            $0.width == current.width &&
            $0.height == current.height &&
            $0.isHiDPI == current.isHiDPI
        }
        return Array(Set(matching.map(\.refreshRate))).sorted()
    }

    /// Sets the refresh rate for the current resolution.
    @discardableResult
    public func setRefreshRate(_ rate: Double, for displayID: CGDirectDisplayID) -> Bool {
        guard let current = currentResolutionByDisplay[displayID],
              let allModes = modesByDisplay[displayID] else { return false }
        if let targetMode = allModes.first(where: {
            $0.width == current.width &&
            $0.height == current.height &&
            $0.isHiDPI == current.isHiDPI &&
            abs($0.refreshRate - rate) < 0.5
        }) {
            return setResolution(targetMode, for: displayID)
        }
        return false
    }
}
