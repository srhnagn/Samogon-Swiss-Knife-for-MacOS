// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Samogon

import AppKit
import Foundation
import IOKit
import IOKit.hid
import SwiftUI

/// Native IOKit USB HID controller for Corsair K70 MK.2 RGB keyboard.
/// Supports full RGB color palette selection, software lighting, and writing directly
/// to the keyboard's internal hardware onboard EEPROM/flash memory.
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
    @Published public var selectedColor: Color = Color(red: 0.20, green: 0.92, blue: 0.55) { // Samogon Emerald default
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
            // Scan initially attached devices to pick the lighting interface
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

        // Only latch onto the vendor-specific lighting interface (0xFFC2 / 64 bytes), never the raw typing interface
        guard isLightingInterface(device) else { return }

        if let name = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String {
            deviceName = name
        }

        self.connectedDevice = device
        self.isConnected = true
        self.statusMessage = "Bağlandı: \(deviceName)"
    }

    private func deviceDetached(_ device: IOHIDDevice) {
        if connectedDevice == device {
            connectedDevice = nil
            isConnected = false
            statusMessage = "Klavye Bağlantısı Kesildi"
        }
    }

    private func sendPacket(_ bytes: [UInt8], to device: IOHIDDevice) -> IOReturn {
        var buf = [UInt8](repeating: 0, count: 64)
        for i in 0..<min(bytes.count, 64) {
            buf[i] = bytes[i]
        }
        return IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0, buf, 64)
    }

    /// Applies current selectedColor to the keyboard.
    public func applyCurrentColor(commitToHardware: Bool = true) {
        let nsColor = NSColor(selectedColor).usingColorSpace(.sRGB) ?? NSColor(selectedColor)
        let r = UInt8(clamping: Int((nsColor.redComponent * brightness * 255.0).rounded()))
        let g = UInt8(clamping: Int((nsColor.greenComponent * brightness * 255.0).rounded()))
        let b = UInt8(clamping: Int((nsColor.blueComponent * brightness * 255.0).rounded()))
        applyColor(red: r, green: g, blue: b, commitToHardware: commitToHardware)
    }

    /// Sets static color across all keys and optionally writes it to the internal onboard EEPROM memory.
    public func applyColor(red: UInt8, green: UInt8, blue: UInt8, commitToHardware: Bool = true) {
        guard let device = connectedDevice else {
            statusMessage = "Corsair Klavye Bulunamadı"
            return
        }

        // 1. Enable Software lighting mode
        _ = sendPacket([0x07, 0x05, 0x02, 0x00], to: device)

        // Helper to construct 3-packet bulk stream for a color channel (168 keys buffer)
        func sendChannel(val: UInt8, commitOpcode: UInt8, channelID: UInt8) {
            var p1 = [UInt8](repeating: val, count: 64)
            p1[0] = 0x7F; p1[1] = 0x01; p1[2] = 60; p1[3] = 0
            _ = sendPacket(p1, to: device)

            var p2 = [UInt8](repeating: val, count: 64)
            p2[0] = 0x7F; p2[1] = 0x02; p2[2] = 60; p2[3] = 0
            _ = sendPacket(p2, to: device)

            var p3 = [UInt8](repeating: val, count: 64)
            p3[0] = 0x7F; p3[1] = 0x03; p3[2] = 48; p3[3] = 0
            _ = sendPacket(p3, to: device)

            if commitOpcode == 0x28 {
                // Software live commit: CMD_SET (0x07), FIELD_KB_COLOR (0x28), Channel, 0x03, 0x01, 0x00
                _ = sendPacket([0x07, 0x28, channelID, 0x03, 0x01, 0x00], to: device)
            } else {
                // Hardware EEPROM commit: CMD_SET (0x07), FIELD_KB_HWCLR (0x14), 0x03, 0x01, 0x01, Mode(0x01), Channel
                _ = sendPacket([0x07, 0x14, 0x03, 0x01, 0x01, 0x01, channelID], to: device)
            }
        }

        // 2. Stream Software RGB
        sendChannel(val: red, commitOpcode: 0x28, channelID: 0x01)
        sendChannel(val: green, commitOpcode: 0x28, channelID: 0x02)
        sendChannel(val: blue, commitOpcode: 0x28, channelID: 0x03)

        // 3. If commitToHardware is requested, write to onboard flash profile & commit
        if commitToHardware {
            sendChannel(val: red, commitOpcode: 0x14, channelID: 0x01)
            sendChannel(val: green, commitOpcode: 0x14, channelID: 0x02)
            sendChannel(val: blue, commitOpcode: 0x14, channelID: 0x03)

            // HW End Save Packet: CMD_SET (0x07), FIELD_KB_HWCLR (0x14), 0x04, 0x01, 0x01
            _ = sendPacket([0x07, 0x14, 0x04, 0x01, 0x01], to: device)

            // Switch to Hardware playback mode: CMD_SET (0x07), FIELD_LIGHTING (0x05), MODE_HARDWARE (0x01), 0x00
            _ = sendPacket([0x07, 0x05, 0x01, 0x00], to: device)
            statusMessage = "✓ Dahili Belleğe (EEPROM) Yazıldı"
        } else {
            statusMessage = "✓ Canlı Renk Uygulandı"
        }

        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
    }

    /// Pitch Black Stealth mode (Turns off all LEDs and saves to hardware).
    public func setStealthMode() {
        selectedColor = .black
        applyColor(red: 0, green: 0, blue: 0, commitToHardware: true)
    }

    /// Samogon Emerald Green signature.
    public func setSamogonEmerald() {
        selectedColor = Color(red: 0.20, green: 0.92, blue: 0.55)
        applyColor(red: 50, green: 235, blue: 140, commitToHardware: true)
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
/// real-time hex preview, hardware EEPROM memory writer, and quick presets.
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
                    .help("Seçili rengi klavyenin dahili flash/EEPROM belleğine yazar. Mac kapansa bile renk donanımda kalır.")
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
