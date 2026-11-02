// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Samogon

import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
@preconcurrency import ScreenCaptureKit
import Vision

/// State of the native Smart Scrolling Capture engine.
public enum SmartScrollingCaptureState: Equatable, Sendable {
    case idle
    case selectingRegion
    case capturing(frameCount: Int)
    case stitching
    case completed(String)
    case failed(String)

    public var statusLabel: String {
        switch self {
        case .idle:
            return "Ready"
        case .selectingRegion:
            return "Select scrollable area on screen..."
        case .capturing(let count):
            return "Auto-scrolling & capturing (\(count) frames)... Esc/Right-Click to finish"
        case .stitching:
            return "Stitching frames via Apple Vision..."
        case .completed(let summary):
            return summary
        case .failed(let reason):
            return reason
        }
    }
}

/// Native Shottr-like Automated Scrolling Screenshot Engine using `ScreenCaptureKit`, synthetic scroll pacing, and Apple `Vision` (`VNTranslationalImageRegistrationRequest`).
@MainActor
public final class SmartScrollingCaptureEngine: ObservableObject {
    public static let shared = SmartScrollingCaptureEngine()

    @Published public private(set) var state: SmartScrollingCaptureState = .idle
    public var onCaptureCompleted: ((URL, CGImage) -> Void)?

    private var selectionPanel: ScrollingRegionOverlayPanel?
    private var stopCaptureFlag: Bool = false
    private var escapeKeyMonitor: Any?

    private init() {}

    // MARK: - Public Entry Point

    public func start() {
        guard state != .selectingRegion else { return }
        if case .capturing = state {
            stopCaptureFlag = true
            return
        }

        if !CGPreflightScreenCaptureAccess() {
            _ = CGRequestScreenCaptureAccess()
        }
        if !AXIsProcessTrusted() {
            let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }

        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)

        // Close any open popovers or panels
        NotificationCenter.default.post(name: NSNotification.Name("SamogonCollapsePanels"), object: nil)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.presentRegionSelectorOverlay()
        }
    }

    public func stop() {
        stopCaptureFlag = true
    }

    // MARK: - Step 1: Interactive Screen Region Selection

    private func presentRegionSelectorOverlay() {
        let mouseLoc = NSEvent.mouseLocation
        guard let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(mouseLoc) }) ?? NSScreen.main else {
            state = .failed("No active display found")
            return
        }

        state = .selectingRegion
        stopCaptureFlag = false

        let panel = ScrollingRegionOverlayPanel(screen: targetScreen)
        panel.onRegionSelected = { [weak self] selectedAppKitRect in
            guard let self else { return }
            self.dismissSelectionOverlay()
            Task { @MainActor in
                await self.executeScrollingCaptureLoop(appKitRect: selectedAppKitRect, screen: targetScreen)
            }
        }
        panel.onCancelled = { [weak self] in
            guard let self else { return }
            self.dismissSelectionOverlay()
            self.state = .idle
        }

        self.selectionPanel = panel
        panel.makeKeyAndOrderFront(nil)
        NSCursor.crosshair.push()
    }

    private func dismissSelectionOverlay() {
        NSCursor.pop()
        selectionPanel?.orderOut(nil)
        selectionPanel = nil
    }

    // MARK: - Step 2: Automated Scroll + Vision Stitching Loop

    private func executeScrollingCaptureLoop(appKitRect: CGRect, screen: NSScreen) async {
        state = .capturing(frameCount: 1)
        stopCaptureFlag = false

        let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) ?? 0
        let scale = screen.backingScaleFactor

        let localX = appKitRect.minX - screen.frame.minX
        let localTopY = screen.frame.maxY - appKitRect.maxY
        let localCropRect = CGRect(
            x: max(0, localX),
            y: max(0, localTopY),
            width: appKitRect.width,
            height: appKitRect.height
        )

        let primaryScreenHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let cgCenterPoint = CGPoint(
            x: appKitRect.midX,
            y: primaryScreenHeight - appKitRect.midY
        )

        let targetPID = Self.findTopmostApplicationPID(at: cgCenterPoint)
        if targetPID > 0, let targetApp = NSRunningApplication(processIdentifier: targetPID) {
            targetApp.activate()
        }

        CGWarpMouseCursorPosition(cgCenterPoint)
        if let moveEvent = CGEvent(
            mouseEventSource: nil,
            mouseType: .mouseMoved,
            mouseCursorPosition: cgCenterPoint,
            mouseButton: .left
        ) {
            moveEvent.post(tap: .cghidEventTap)
        }

        try? await Task.sleep(nanoseconds: 120_000_000)

        installStopKeyMonitors()
        defer { removeStopKeyMonitors() }

        var capturedFrames: [CGImage] = []
        var verticalPixelShifts: [Int] = []

        guard let firstFrame = await captureScreenRegion(
            displayID: displayID,
            cropRectInPoints: localCropRect,
            scale: scale
        ) else {
            state = .failed("Screen Recording permission required")
            return
        }

        capturedFrames.append(firstFrame)

        let maxFrames = 32
        let scrollPointsPerStep = Int32(max(130, min(320, appKitRect.height * 0.42)))

        for frameIndex in 2...maxFrames {
            if stopCaptureFlag { break }

            postSmoothScrollWheel(
                at: cgCenterPoint,
                totalDeltaYPoints: -scrollPointsPerStep,
                targetPID: targetPID
            )

            try? await Task.sleep(nanoseconds: 140_000_000)
            if stopCaptureFlag { break }

            guard let nextFrame = await captureScreenRegion(
                displayID: displayID,
                cropRectInPoints: localCropRect,
                scale: scale
            ) else {
                break
            }

            let previousFrame = capturedFrames[capturedFrames.count - 1]
            var shiftPixels = Self.computeVerticalPixelShift(from: previousFrame, to: nextFrame)

            if shiftPixels < 8 && !stopCaptureFlag {
                postSmoothScrollWheel(
                    at: cgCenterPoint,
                    totalDeltaYPoints: -(scrollPointsPerStep * 2),
                    targetPID: targetPID
                )
                try? await Task.sleep(nanoseconds: 150_000_000)
                if let retryFrame = await captureScreenRegion(
                    displayID: displayID,
                    cropRectInPoints: localCropRect,
                    scale: scale
                ) {
                    shiftPixels = Self.computeVerticalPixelShift(from: previousFrame, to: retryFrame)
                    if shiftPixels >= 8 {
                        capturedFrames.append(retryFrame)
                        verticalPixelShifts.append(shiftPixels)
                        state = .capturing(frameCount: frameIndex)
                        continue
                    }
                }
                break
            }

            capturedFrames.append(nextFrame)
            verticalPixelShifts.append(shiftPixels)
            state = .capturing(frameCount: frameIndex)
        }

        state = .stitching
        guard let stitchedCGImage = Self.stitchCapturedFrames(
            frames: capturedFrames,
            shifts: verticalPixelShifts
        ) else {
            state = .failed("Failed to stitch captured frames")
            return
        }

        saveAndPublishStitchedImage(stitchedCGImage, frameCount: capturedFrames.count)
    }

    private static func findTopmostApplicationPID(at cgPoint: CGPoint) -> pid_t {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        guard let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return 0
        }
        for win in windowList {
            guard let layer = win[kCGWindowLayer as String] as? Int, layer == 0,
                  let ownerPID = win[kCGWindowOwnerPID as String] as? pid_t, ownerPID != selfPID,
                  let boundsDict = win[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = boundsDict["X"], let y = boundsDict["Y"],
                  let w = boundsDict["Width"], let h = boundsDict["Height"] else {
                continue
            }
            let rect = CGRect(x: x, y: y, width: w, height: h)
            if rect.contains(cgPoint) {
                return ownerPID
            }
        }
        return 0
    }

    private func captureScreenRegion(
        displayID: CGDirectDisplayID,
        cropRectInPoints: CGRect,
        scale: CGFloat
    ) async -> CGImage? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            if let scDisplay = content.displays.first(where: { $0.displayID == displayID }) ?? content.displays.first {
                let filter = SCContentFilter(display: scDisplay, excludingWindows: [])
                let config = SCStreamConfiguration()
                config.width = max(1, Int((CGFloat(scDisplay.width) * scale).rounded()))
                config.height = max(1, Int((CGFloat(scDisplay.height) * scale).rounded()))
                config.showsCursor = false
                config.capturesAudio = false

                let fullImage = try await SCScreenshotManager.captureImage(
                    contentFilter: filter,
                    configuration: config
                )

                let scaleX = CGFloat(fullImage.width) / max(1, CGFloat(scDisplay.width))
                let scaleY = CGFloat(fullImage.height) / max(1, CGFloat(scDisplay.height))
                let pixelRect = CGRect(
                    x: (cropRectInPoints.minX * scaleX).rounded(),
                    y: (cropRectInPoints.minY * scaleY).rounded(),
                    width: max(1, (cropRectInPoints.width * scaleX).rounded()),
                    height: max(1, (cropRectInPoints.height * scaleY).rounded())
                )
                return fullImage.cropping(to: pixelRect)
            }
        } catch {
            return nil
        }
        return nil
    }

    private func postSmoothScrollWheel(at cgPoint: CGPoint, totalDeltaYPoints: Int32, targetPID: pid_t) {
        let isAXTrusted = AXIsProcessTrusted()
        let subSteps = 5
        let stepDelta = totalDeltaYPoints / Int32(subSteps)

        for stepIdx in 0..<subSteps {
            if let scrollEvent = CGEvent(
                scrollWheelEvent2Source: nil,
                units: .pixel,
                wheelCount: 1,
                wheel1: stepDelta,
                wheel2: 0,
                wheel3: 0
            ) {
                scrollEvent.location = cgPoint
                scrollEvent.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                scrollEvent.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(stepDelta))
                let phase: Int64 = (stepIdx == 0) ? 1 : (stepIdx == subSteps - 1 ? 4 : 2)
                scrollEvent.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)

                if isAXTrusted {
                    scrollEvent.post(tap: .cghidEventTap)
                } else if targetPID > 0 {
                    scrollEvent.postToPid(targetPID)
                } else {
                    scrollEvent.post(tap: .cghidEventTap)
                }
            }
            usleep(7_000)
        }
    }

    // MARK: - Apple Vision Image Registration

    nonisolated private static func computeVerticalPixelShift(from prev: CGImage, to next: CGImage) -> Int {
        let width = prev.width
        let height = prev.height
        guard width > 40, height > 80, next.width == width, next.height == height else { return 0 }

        let insetY = Int(Double(height) * 0.10)
        let interiorHeight = height - (insetY * 2)
        let interiorRect = CGRect(x: 0, y: insetY, width: width, height: interiorHeight)

        guard let prevInterior = prev.cropping(to: interiorRect),
              let nextInterior = next.cropping(to: interiorRect) else {
            return 0
        }

        let request = VNTranslationalImageRegistrationRequest(targetedCGImage: prevInterior, options: [:])
        let handler = VNImageRequestHandler(cgImage: nextInterior, options: [:])
        if (try? handler.perform([request])) != nil,
           let observation = request.results?.first as? VNImageTranslationAlignmentObservation {
            let dy = abs(Int(observation.alignmentTransform.ty.rounded()))
            if dy >= 8 && dy <= Int(Double(interiorHeight) * 0.85) {
                return dy
            }
        }

        return computeRowProfileShiftFallback(prev: prevInterior, next: nextInterior)
    }

    nonisolated private static func computeRowProfileShiftFallback(prev: CGImage, next: CGImage) -> Int {
        let w = min(prev.width, 160)
        let h = prev.height
        guard h > 60 else { return 0 }

        func rowSignature(for img: CGImage) -> [Double] {
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            guard let ctx = CGContext(
                data: &bytes,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return [] }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))

            var profile = [Double](repeating: 0, count: h)
            for y in 0..<h {
                var sum = 0
                let rowOffset = y * w * 4
                for x in 0..<w {
                    let p = rowOffset + x * 4
                    sum += Int(bytes[p]) + Int(bytes[p + 1]) * 2 + Int(bytes[p + 2])
                }
                profile[y] = Double(sum) / Double(w * 4)
            }
            return profile
        }

        let profPrev = rowSignature(for: prev)
        let profNext = rowSignature(for: next)
        guard profPrev.count == h, profNext.count == h else { return 0 }

        var zeroShiftDiff = 0.0
        for y in 0..<h {
            zeroShiftDiff += abs(profPrev[y] - profNext[y])
        }
        if (zeroShiftDiff / Double(h)) < 0.35 {
            return 0
        }

        let minShift = 10
        let maxShift = min(Int(Double(h) * 0.65), h - 24)
        guard maxShift > minShift else { return 0 }

        var bestShift = 0
        var bestScore = Double.greatestFiniteMagnitude

        for dy in minShift...maxShift {
            let overlap = h - dy
            var diff = 0.0
            for y in 0..<overlap {
                diff += abs(profPrev[y + dy] - profNext[y])
            }
            let normalized = diff / Double(overlap)
            if normalized < bestScore {
                bestScore = normalized
                bestShift = dy
            }
        }

        return bestScore < 12.0 ? bestShift : 0
    }

    nonisolated private static func stitchCapturedFrames(frames: [CGImage], shifts: [Int]) -> CGImage? {
        guard let first = frames.first else { return nil }
        if frames.count == 1 || shifts.isEmpty {
            return first
        }

        let width = first.width
        let frameHeight = first.height
        let totalShift = shifts.reduce(0, +)
        let totalHeight = frameHeight + totalShift

        guard let colorSpace = first.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: totalHeight,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return first
        }

        let bottomFooterMargin = Int(Double(frameHeight) * 0.08)
        var currentTopY = totalHeight

        let firstDestRect = CGRect(x: 0, y: currentTopY - frameHeight, width: width, height: frameHeight)
        context.draw(first, in: firstDestRect)
        currentTopY -= frameHeight

        for (index, shift) in shifts.enumerated() {
            let frame = frames[index + 1]
            let isLastFrame = (index == shifts.count - 1)
            let margin = isLastFrame ? 0 : bottomFooterMargin

            let cropY = max(0, frameHeight - margin - shift)
            let cropHeight = min(shift + margin, frameHeight - cropY)
            let cropRect = CGRect(x: 0, y: cropY, width: width, height: cropHeight)

            if let strip = frame.cropping(to: cropRect) {
                let destY = currentTopY + margin - cropHeight
                let destRect = CGRect(x: 0, y: destY, width: width, height: cropHeight)
                context.draw(strip, in: destRect)
            }
            currentTopY -= shift
        }

        return context.makeImage()
    }

    private func saveAndPublishStitchedImage(_ cgImage: CGImage, frameCount: Int) {
        let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([nsImage])

        let picturesDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Pictures/Samogon Captures", isDirectory: true)
        try? FileManager.default.createDirectory(at: picturesDir, withIntermediateDirectories: true)

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let fileName = "Samogon-Scroll-\(formatter.string(from: Date())).png"
        let fileURL = picturesDir.appendingPathComponent(fileName)

        let bitmapRep = NSBitmapImageRep(cgImage: cgImage)
        if let pngData = bitmapRep.representation(using: .png, properties: [:]) {
            try? pngData.write(to: fileURL, options: .atomic)
            onCaptureCompleted?(fileURL, cgImage)
        }

        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
        state = .completed("Saved (\(frameCount) frames • \(cgImage.width)×\(cgImage.height)px) → Clipboard & Files")
    }

    private func installStopKeyMonitors() {
        escapeKeyMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.keyDown, .rightMouseDown]
        ) { [weak self] event in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if event.type == .keyDown && event.keyCode == 53 {
                    self.stopCaptureFlag = true
                } else if event.type == .rightMouseDown {
                    self.stopCaptureFlag = true
                }
            }
        }
    }

    private func removeStopKeyMonitors() {
        if let monitor = escapeKeyMonitor {
            NSEvent.removeMonitor(monitor)
            escapeKeyMonitor = nil
        }
    }
}

// MARK: - Interactive Selection Overlay Window

@MainActor
private final class ScrollingRegionOverlayPanel: NSPanel {
    var onRegionSelected: ((CGRect) -> Void)?
    var onCancelled: (() -> Void)?

    init(screen: NSScreen) {
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.level = .screenSaver
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.ignoresMouseEvents = false
        self.acceptsMouseMovedEvents = true
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let selectionView = RegionDragSelectionNSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        selectionView.onSelectionCompleted = { [weak self] localRect in
            guard let self else { return }
            let globalRect = CGRect(
                x: screen.frame.minX + localRect.minX,
                y: screen.frame.minY + localRect.minY,
                width: localRect.width,
                height: localRect.height
            )
            self.onRegionSelected?(globalRect)
        }
        selectionView.onCancel = { [weak self] in
            self?.onCancelled?()
        }
        self.contentView = selectionView
    }

    override var canBecomeKey: Bool { true }
}

@MainActor
private final class RegionDragSelectionNSView: NSView {
    var onSelectionCompleted: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?

    private var startPoint: NSPoint?
    private var currentPoint: NSPoint?

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onCancel?()
        }
    }

    override func mouseDown(with event: NSEvent) {
        startPoint = convert(event.locationInWindow, from: nil)
        currentPoint = startPoint
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        currentPoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let start = startPoint, let end = currentPoint else {
            onCancel?()
            return
        }
        let rect = normalizedRect(from: start, to: end)
        if rect.width >= 60 && rect.height >= 60 {
            onSelectionCompleted?(rect)
        } else {
            onCancel?()
        }
    }

    private func normalizedRect(from p1: NSPoint, to p2: NSPoint) -> NSRect {
        NSRect(
            x: min(p1.x, p2.x),
            y: min(p1.y, p2.y),
            width: abs(p2.x - p1.x),
            height: abs(p2.y - p1.y)
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.35).setFill()
        dirtyRect.fill()

        let bannerText = "SAMOGON SCROLLING CAPTURE • Drag to select scroll area (Esc to cancel • Esc/Right-Click to finish)" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let textSize = bannerText.size(withAttributes: attrs)
        let bannerRect = NSRect(
            x: (bounds.width - textSize.width - 28) / 2,
            y: bounds.height - 85,
            width: textSize.width + 28,
            height: 32
        )
        let bannerPath = NSBezierPath(roundedRect: bannerRect, xRadius: 16, yRadius: 16)
        NSColor.black.withAlphaComponent(0.85).setFill()
        bannerPath.fill()
        bannerText.draw(
            at: NSPoint(x: bannerRect.minX + 14, y: bannerRect.minY + 7),
            withAttributes: attrs
        )

        if let start = startPoint, let end = currentPoint {
            let sel = normalizedRect(from: start, to: end)
            NSColor.clear.setFill()
            sel.fill(using: .copy)

            let borderPath = NSBezierPath(roundedRect: sel, xRadius: 6, yRadius: 6)
            borderPath.lineWidth = 2.0
            NSColor(srgbRed: 0.20, green: 0.90, blue: 0.58, alpha: 0.95).setStroke()
            borderPath.stroke()
        }
    }
}
