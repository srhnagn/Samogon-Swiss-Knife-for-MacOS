// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Samogon

import AppKit
import CoreGraphics
import Foundation

/// Represents a distinct display resolution / mode option.
public struct DisplayResolutionOption: Identifiable, Equatable, Hashable {
    public var id: String {
        "\(width)x\(height)@\(pixelWidth)x\(pixelHeight)@\(Int(refreshRate.rounded()))"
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

/// Service managing display resolutions, HiDPI modes and refresh rates like BetterDisplay.
@MainActor
public final class DisplayResolutionService: ObservableObject {
    public static let shared = DisplayResolutionService()

    /// All distinct modes available for each display.
    @Published public private(set) var modesByDisplay: [CGDirectDisplayID: [DisplayResolutionOption]] = [:]
    /// Curated distinct resolutions for the resolution slider (ascending: smallest to native).
    @Published public private(set) var sliderResolutionsByDisplay: [CGDirectDisplayID: [DisplayResolutionOption]] = [:]
    /// Current active resolution for each display.
    @Published public private(set) var currentResolutionByDisplay: [CGDirectDisplayID: DisplayResolutionOption] = [:]
    /// Current slider index (0.0 to sliderResolutions.count - 1).
    @Published public var sliderIndexByDisplay: [CGDirectDisplayID: Double] = [:]
    /// Whether only HiDPI modes should be prioritized.
    @Published public var hiDPIOnlyByDisplay: [CGDirectDisplayID: Bool] = [:]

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

        // Find max native pixel dimensions
        let maxPixelWidth = rawModes.map(\.pixelWidth).max() ?? 0
        let maxPixelHeight = rawModes.map(\.pixelHeight).max() ?? 0

        var allOptions: [DisplayResolutionOption] = []
        for mode in rawModes {
            let isHiDPI = mode.pixelWidth > mode.width || mode.pixelHeight > mode.height
            let isNative = (mode.pixelWidth == maxPixelWidth && mode.pixelHeight == maxPixelHeight && !isHiDPI)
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

        // Current mode
        if let currentMode = CGDisplayCopyDisplayMode(displayID) {
            let isHiDPI = currentMode.pixelWidth > currentMode.width || currentMode.pixelHeight > currentMode.height
            let isNative = (currentMode.pixelWidth == maxPixelWidth && currentMode.pixelHeight == maxPixelHeight && !isHiDPI)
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

        // Generate clean ascending slider resolution presets (unique by logical width x height)
        // Prefer HiDPI mode and highest refresh rate for each resolution step
        var uniqueByLogical: [String: DisplayResolutionOption] = [:]
        for opt in allOptions {
            let key = "\(opt.width)x\(opt.height)"
            if let existing = uniqueByLogical[key] {
                // Prefer HiDPI, then higher refresh rate
                if (!existing.isHiDPI && opt.isHiDPI) ||
                    (existing.isHiDPI == opt.isHiDPI && opt.refreshRate > existing.refreshRate) {
                    uniqueByLogical[key] = opt
                }
            } else {
                uniqueByLogical[key] = opt
            }
        }

        // Sort ascending (smaller resolution to larger 4K/retina)
        let sortedSlider = uniqueByLogical.values.sorted { ($0.width * $0.height) < ($1.width * $1.height) }
        sliderResolutionsByDisplay[displayID] = sortedSlider

        // Update slider index to match current resolution
        if let current = currentResolutionByDisplay[displayID],
           let matchIndex = sortedSlider.firstIndex(where: { $0.width == current.width && $0.height == current.height }) {
            sliderIndexByDisplay[displayID] = Double(matchIndex)
        } else {
            sliderIndexByDisplay[displayID] = Double(max(0, sortedSlider.count - 1))
        }
    }

    /// Sets the display mode using an atomic transaction to avoid screen flicker.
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

    /// Moves the resolution slider to the given index and applies it.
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
        let matching = allModes.filter { $0.width == current.width && $0.height == current.height }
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
