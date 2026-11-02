// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Samogon

import AppKit
import Foundation
import IOKit
import IOKit.hid
import SwiftUI

/// Native IOKit USB HID controller for Corsair K70 MK.2 RGB keyboard.
/// Fully implements the OpenRGB Corsair hardware profile protocol:
/// Writes directly to the keyboard's internal flash/EEPROM profile (`lght_00.d`)
/// and streams live RGB frames so colors persist across reboots and unplugging.
@MainActor
public final class CorsairK70Service: ObservableObject {
    public static let shared = CorsairK70Service()

    public static let corsairVendorID: Int = 0x1B1C
    public static let supportedProductIDs: Set<Int> = [
        0x1B49, // K70 RGB MK.2
        0x1B6B, // K70 RGB MK.2 Low Profile
        0x1B55, // K70 RGB MK.2 LP Variant
        0x1B38, // K70 LUX RGB
        0x1B13, // K70 RGB (Legacy)
        0x1B33, // K95 Platinum
        0x1B36  // K68 RGB
    ]

    @Published public private(set) var isConnected: Bool = false
    @Published public private(set) var deviceName: String = "Corsair K70 RGB MK.2"
    @Published public var selectedColor: Color = Color(red: 0.20, green: 0.92, blue: 0.55) { // Samogon Emerald
        didSet {
            if autoApplyOnColorChange {
                applyCurrentColor(commitToHardware: saveToOnboardMemory)
            }
        }
    }
    @Published public var brightness: Double = 1.0
    @Published public var saveToOnboardMemory: Bool = true
    @Published public var autoApplyOnColorChange: Bool = true
    @Published public var statusMessage: String?

    private var hidManager: IOHIDManager?
    private var connectedDevice: IOHIDDevice?
    private var isInitialized: Bool = false

    private init() {
        setupHIDManager()
    }

    private func isLightingInterface(_ device: IOHIDDevice) -> Bool {
        let usagePage = IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? Int ?? 0
        let maxOut = IOHIDDeviceGetProperty(device, kIOHIDMaxOutputReportSizeKey as CFString) as? Int ?? 0
        let maxFeat = IOHIDDeviceGetProperty(device, kIOHIDMaxFeatureReportSizeKey as CFString) as? Int ?? 0
        // Corsair vendor lighting interface uses usagePage 0xFFC2 (65474) or output report >= 64 bytes
        return usagePage == 0xFFC2 || maxOut >= 64 || maxFeat >= 64
    }

    private func setupHIDManager() {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        self.hidManager = manager

        let matchingCriteria: [String: Any] = [
            kIOHIDVendorIDKey: Self.corsairVendorID
        ]
        IOHIDManagerSetDeviceMatching(manager, matchingCriteria as CFDictionary)

        let matchingCallback: IOHIDDeviceCallback = { context, result, sender, device in
            guard let context else { return }
            let service = Unmanaged<CorsairK70Service>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor in
                service.deviceAttached(device)
            }
        }

        let removalCallback: IOHIDDeviceCallback = { context, result, sender, device in
            guard let context else { return }
            let service = Unmanaged<CorsairK70Service>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor in
                service.deviceDetached(device)
            }
        }

        let unsafeContext = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, matchingCallback, unsafeContext)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, removalCallback, unsafeContext)

        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        let openStatus = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        if openStatus == kIOReturnSuccess {
            if let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> {
                for dev in devices {
                    deviceAttached(dev)
                }
            }
        }
    }

    private func deviceAttached(_ device: IOHIDDevice) {
        guard let productID = IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int,
              Self.supportedProductIDs.contains(productID) else {
            return
        }

        // Only attach to the vendor-specific lighting interface (0xFFC2 / 64 bytes)
        guard isLightingInterface(device) else { return }

        if let name = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String {
            deviceName = name
        }

        self.connectedDevice = device
        self.isConnected = true
        self.statusMessage = "Bağlandı: \(deviceName)"

        initializeDeviceIfNeeded()
    }

    private func deviceDetached(_ device: IOHIDDevice) {
        if connectedDevice == device {
            connectedDevice = nil
            isConnected = false
            isInitialized = false
            statusMessage = "Klavye Bağlantısı Kesildi"
        }
    }

    @discardableResult
    private func sendPacket(_ bytes: [UInt8], to device: IOHIDDevice) -> IOReturn {
        var buf = [UInt8](repeating: 0, count: 64)
        for i in 0..<min(bytes.count, 64) {
            buf[i] = bytes[i]
        }
        return IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0, buf, 64)
    }

    /// Initializes K70 MK.2 lighting controllers according to OpenRGB specifications.
    private func initializeDeviceIfNeeded() {
        guard let device = connectedDevice, !isInitialized else { return }
        isInitialized = true

        // 1. SpecialFunctionControl: write 0x07, property 0x04, value 0x02
        sendPacket([0x07, 0x04, 0x02], to: device)

        // 2. LightingControl: write 0x07, property 0x05, mode software 0x02, brightness 0x03 (MAX)
        var lc = [UInt8](repeating: 0, count: 64)
        lc[0] = 0x07; lc[1] = 0x05; lc[2] = 0x02; lc[3] = 0x00; lc[4] = 0x03
        sendPacket(lc, to: device)

        // 3. SetupLightingControl header
        var s1 = [UInt8](repeating: 0, count: 64)
        s1[0] = 0x07; s1[1] = 0x05; s1[2] = 0x08; s1[3] = 0x00; s1[4] = 0x01
        sendPacket(s1, to: device)

        // 4. Matrix mapping: sequence of 120 key IDs
        let skipped: Set<UInt8> = [0x3F, 0x41, 0x42, 0x50, 0x53, 0x55, 0x6F, 0x78, 0x79, 0x7A, 0x7B, 0x7C, 0x7D, 0x7E, 0x7F, 0x80, 0x81]
        var identifier: UInt8 = 0
        for _ in 0..<4 {
            var pkt = [UInt8](repeating: 0, count: 64)
            pkt[0] = 0x07; pkt[1] = 0x40; pkt[2] = 0x1E
            for j in 0..<30 {
                while skipped.contains(identifier) {
                    identifier &+= 1
                }
                pkt[4 + 2 * j] = identifier
                pkt[4 + 2 * j + 1] = 0xC0
                identifier &+= 1
            }
            sendPacket(pkt, to: device)
        }
    }

    /// Applies the current selectedColor.
    public func applyCurrentColor(commitToHardware: Bool = true) {
        let nsColor = NSColor(selectedColor).usingColorSpace(.sRGB) ?? NSColor(selectedColor)
        let r = UInt8(clamping: Int((nsColor.redComponent * brightness * 255.0).rounded()))
        let g = UInt8(clamping: Int((nsColor.greenComponent * brightness * 255.0).rounded()))
        let b = UInt8(clamping: Int((nsColor.blueComponent * brightness * 255.0).rounded()))
        applyColor(red: r, green: g, blue: b, commitToHardware: commitToHardware)
    }

    /// Writes solid RGB color to hardware flash memory and streams live frame.
    public func applyColor(red: UInt8, green: UInt8, blue: UInt8, commitToHardware: Bool = true) {
        guard let device = connectedDevice else {
            statusMessage = "Corsair Klavye Bulunamadı"
            return
        }

        // 1. Direct 24-Bit RGB Live Streaming
        // Channel streaming helper (60 + 60 + 24 = 144 bytes per channel)
        func streamChannel(val: UInt8, channel: UInt8, finishVal: UInt8) {
            var p1 = [UInt8](repeating: val, count: 64)
            p1[0] = 0x7F; p1[1] = 0x01; p1[2] = 60; p1[3] = 0x00
            sendPacket(p1, to: device)

            var p2 = [UInt8](repeating: val, count: 64)
            p2[0] = 0x7F; p2[1] = 0x02; p2[2] = 60; p2[3] = 0x00
            sendPacket(p2, to: device)

            var p3 = [UInt8](repeating: val, count: 64)
            p3[0] = 0x7F; p3[1] = 0x03; p3[2] = 24; p3[3] = 0x00
            sendPacket(p3, to: device)

            var sub = [UInt8](repeating: 0, count: 64)
            sub[0] = 0x07; sub[1] = 0x28; sub[2] = channel; sub[3] = 0x03; sub[4] = finishVal
            sendPacket(sub, to: device)
        }

        streamChannel(val: red, channel: 1, finishVal: 1)
        streamChannel(val: green, channel: 2, finishVal: 1)
        streamChannel(val: blue, channel: 3, finishVal: 2)

        // 2. Hardware EEPROM / Flash Memory Write (`lght_00.d`)
        if commitToHardware {
            // Set hardware brightness level (0 to 3)
            let hwBrightness: UInt8 = (red == 0 && green == 0 && blue == 0) ? 0 : 3
            var bPkt = [UInt8](repeating: 0, count: 64)
            bPkt[0] = 0x07; bPkt[1] = 0x05; bPkt[2] = 0x02; bPkt[4] = hwBrightness
            sendPacket(bPkt, to: device)

            // Select onboard profile file "lght_00.d"
            var namePkt = [UInt8](repeating: 0, count: 64)
            namePkt[0] = 0x07; namePkt[1] = 0x17; namePkt[2] = 0x05
            let nameBytes: [UInt8] = [0x6C, 0x67, 0x68, 0x74, 0x5F, 0x30, 0x30, 0x2E, 0x64] // "lght_00.d"
            for (idx, b) in nameBytes.enumerated() {
                namePkt[4 + idx] = b
            }
            sendPacket(namePkt, to: device)

            // Stream solid static color data (ColorShift with identical color points)
            var modePkt = [UInt8](repeating: 0, count: 64)
            modePkt[0] = 0x7F; modePkt[1] = 0x01; modePkt[2] = 0x0D
            modePkt[4] = 0x00 // Mode 0x00 = ColorShift
            modePkt[5] = 0x01 // speed
            modePkt[6] = 0x03 // MODE_COLORS_MODE_SPECIFIC
            modePkt[7] = 0x00 // direction
            modePkt[9] = red
            modePkt[10] = green
            modePkt[11] = blue
            modePkt[12] = 0xFF
            modePkt[13] = red
            modePkt[14] = green
            modePkt[15] = blue
            modePkt[16] = 0xFF
            sendPacket(modePkt, to: device)

            // Stop stream and commit to flash
            var stop1 = [UInt8](repeating: 0, count: 64)
            stop1[0] = 0x07; stop1[1] = 0x17; stop1[2] = 0x09
            sendPacket(stop1, to: device)

            var stop2 = [UInt8](repeating: 0, count: 64)
            stop2[0] = 0x07; stop2[1] = 0x17; stop2[2] = 0x08
            sendPacket(stop2, to: device)

            // Switch to hardware playback mode
            var hwPkt = [UInt8](repeating: 0, count: 64)
            hwPkt[0] = 0x07; hwPkt[1] = 0x04; hwPkt[2] = 0x01
            sendPacket(hwPkt, to: device)

            var hwLight = [UInt8](repeating: 0, count: 64)
            hwLight[0] = 0x07; hwLight[1] = 0x05; hwLight[2] = 0x01
            sendPacket(hwLight, to: device)

            statusMessage = "✓ Dahili Belleğe (EEPROM) Yazıldı"
        } else {
            statusMessage = "✓ Canlı Renk Uygulandı"
        }

        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
    }

    /// Pitch Black Stealth mode (Turns off all LEDs and commits to hardware flash).
    public func setStealthMode() {
        selectedColor = .black
        applyColor(red: 0, green: 0, blue: 0, commitToHardware: true)
    }

    /// Samogon Emerald Green signature.
    public func setSamogonEmerald() {
        selectedColor = Color(red: 0.20, green: 0.92, blue: 0.55)
        applyColor(red: 50, green: 235, blue: 140, commitToHardware: true)
    }

    /// Restores factory hardware playback mode.
    public func restoreHardwareDefault() {
        guard let device = connectedDevice else { return }
        var hwPkt = [UInt8](repeating: 0, count: 64)
        hwPkt[0] = 0x07; hwPkt[1] = 0x04; hwPkt[2] = 0x01
        sendPacket(hwPkt, to: device)

        var hwLight = [UInt8](repeating: 0, count: 64)
        hwLight[0] = 0x07; hwLight[1] = 0x05; hwLight[2] = 0x01
        sendPacket(hwLight, to: device)

        statusMessage = "✓ Donanım Varsayılanı Geri Yüklendi"
    }

    public var currentHexColor: String {
        let nsColor = NSColor(selectedColor).usingColorSpace(.sRGB) ?? NSColor(selectedColor)
        let r = Int((nsColor.redComponent * 255.0).rounded())
        let g = Int((nsColor.greenComponent * 255.0).rounded())
        let b = Int((nsColor.blueComponent * 255.0).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}

/// Rich RGB Control Card for Corsair K70 MK.2 with full ColorPicker palette,
/// real-time hex preview, hardware EEPROM flash writer, and quick presets.
public struct CorsairK70ControlCard: View {
    @ObservedObject private var service = CorsairK70Service.shared

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header: Device status & USB connection indicator
            HStack(spacing: 6) {
                Image(systemName: "keyboard.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(service.isConnected ? Color(red: 0.20, green: 0.92, blue: 0.55) : Color.secondary)
                Text(service.deviceName)
                    .font(.system(size: 11.5, weight: .semibold))
                Spacer()
                HStack(spacing: 4) {
                    Circle()
                        .fill(service.isConnected ? Color.green : Color.red)
                        .frame(width: 6, height: 6)
                    Text(service.isConnected ? "USB Aktif" : "Algılanmadı")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(service.isConnected ? Color.green : Color.secondary)
                }
            }

            if service.isConnected {
                // Interactive Color Palette Row
                HStack(spacing: 8) {
                    // Native macOS ColorPicker with full color wheel & spectrum
                    ColorPicker("", selection: $service.selectedColor, supportsOpacity: false)
                        .labelsHidden()
                        .frame(width: 28, height: 24)

                    // Hex preview badge
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(service.selectedColor)
                            .frame(width: 14, height: 14)
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.white.opacity(0.3), lineWidth: 0.5))
                        Text(service.currentHexColor)
                            .font(.system(size: 10, weight: .bold).monospaced())
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 5))

                    Spacer()

                    // Write to Onboard Memory Button
                    Button {
                        service.applyCurrentColor(commitToHardware: true)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "memorychip")
                                .font(.system(size: 9, weight: .bold))
                            Text("Belleğe Yaz")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(red: 0.20, green: 0.92, blue: 0.55).opacity(0.2))
                        .foregroundStyle(Color(red: 0.20, green: 0.92, blue: 0.55))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .help("Seçili rengi klavyenin dahili flash/EEPROM belleğine yazar. Mac kapansa veya kablo sökülse bile renk donanımda kalır.")
                }

                // Quick Palette Presets
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        presetChip(name: "Samogon", color: Color(red: 0.20, green: 0.92, blue: 0.55))
                        presetChip(name: "Beyaz", color: .white)
                        presetChip(name: "Kehribar", color: Color(red: 1.0, green: 0.65, blue: 0.0))
                        presetChip(name: "Buz Mavi", color: Color(red: 0.0, green: 0.85, blue: 1.0))
                        presetChip(name: "Kızıl", color: Color(red: 1.0, green: 0.15, blue: 0.15))
                        presetChip(name: "Stealth", color: .black)
                    }
                }

                // Options Row: Save to EEPROM toggle
                HStack {
                    Toggle("Dahili Belleğe Otomatik Kaydet (EEPROM)", isOn: $service.saveToOnboardMemory)
                        .font(.system(size: 9.5))
                        .toggleStyle(.checkbox)

                    Spacer()

                    if let msg = service.statusMessage {
                        Text(msg)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(Color.secondary)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func presetChip(name: String, color: Color) -> some View {
        Button {
            service.selectedColor = color
            service.applyCurrentColor(commitToHardware: service.saveToOnboardMemory)
        } label: {
            HStack(spacing: 4) {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                    .overlay(Circle().stroke(Color.white.opacity(0.3), lineWidth: 0.5))
                Text(name)
                    .font(.system(size: 9.5, weight: .medium))
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color.white.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
    }
}
