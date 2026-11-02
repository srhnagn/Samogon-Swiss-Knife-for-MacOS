// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Samogon

import AppKit
import Foundation
import IOKit
import IOKit.hid

/// Native IOKit USB HID controller for Corsair K70 MK.2 RGB keyboard.
/// Supports software lighting, color modes, and committing to internal hardware onboard memory (EEPROM).
@MainActor
public final class CorsairK70Service: ObservableObject {
    public static let shared = CorsairK70Service()

    public static let corsairVendorID: Int = 0x1B1C
    public static let supportedProductIDs: Set<Int> = [
        0x1B49, // K70 RGB MK.2
        0x1B6B, // K70 RGB MK.2 Low Profile
        0x1B38, // K70 LUX RGB
        0x1B13, // K70 RGB (Legacy)
        0x1B33, // K95 Platinum
        0x1B36  // K68 RGB
    ]

    @Published public private(set) var isConnected: Bool = false
    @Published public private(set) var deviceName: String = "Corsair K70 RGB MK.2"
    @Published public var selectedColor: Color = .red
    @Published public var brightness: Double = 1.0
    @Published public var saveToOnboardMemory: Bool = true
    @Published public var statusMessage: String?

    private var hidManager: IOHIDManager?
    private var connectedDevice: IOHIDDevice?

    private init() {
        setupHIDManager()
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
        if openStatus != kIOReturnSuccess {
            statusMessage = "HID Manager Open: \(openStatus)"
        }
    }

    private func deviceAttached(_ device: IOHIDDevice) {
        guard let productID = IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int,
              Self.supportedProductIDs.contains(productID) else {
            return
        }

        if let name = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String {
            deviceName = name
        }

        self.connectedDevice = device
        self.isConnected = true
        self.statusMessage = "Connected: \(deviceName)"
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
    }

    private func deviceDetached(_ device: IOHIDDevice) {
        if connectedDevice == device {
            connectedDevice = nil
            isConnected = false
            statusMessage = "Disconnected"
        }
    }

    /// Sets static color across all keys, optionally committing to hardware EEPROM/flash memory.
    public func applyColor(red: UInt8, green: UInt8, blue: UInt8, commitToHardware: Bool = true) {
        guard let device = connectedDevice else {
            statusMessage = "Keyboard not connected"
            return
        }

        // Corsair Protocol: 64-byte command packet
        var packet = [UInt8](repeating: 0, count: 64)
        packet[0] = 0x07 // Lighting Command
        packet[1] = 0x02 // Software Write Mode
        packet[2] = red
        packet[3] = green
        packet[4] = blue
        packet[5] = UInt8(clamping: Int(brightness * 255))

        let reportResult = IOHIDDeviceSetReport(
            device,
            kIOHIDReportTypeOutput,
            0,
            packet,
            packet.count
        )

        if commitToHardware {
            // Commit to onboard flash memory command
            var commitPacket = [UInt8](repeating: 0, count: 64)
            commitPacket[0] = 0x07
            commitPacket[1] = 0x01 // Commit to EEPROM
            _ = IOHIDDeviceSetReport(
                device,
                kIOHIDReportTypeOutput,
                0,
                commitPacket,
                commitPacket.count
            )
        }

        if reportResult == kIOReturnSuccess {
            statusMessage = commitToHardware ? "Applied & Saved to Onboard Memory" : "Applied"
        } else {
            statusMessage = "Transfer result: \(reportResult)"
        }
    }

    /// Pitch Black Stealth mode (Turns off all LEDs and saves to hardware).
    public func setStealthMode() {
        applyColor(red: 0, green: 0, blue: 0, commitToHardware: true)
    }

    /// Samogon Emerald Green signature.
    public func setSamogonEmerald() {
        applyColor(red: 50, green: 235, blue: 140, commitToHardware: true)
    }
}

import SwiftUI

/// Quick control view for Corsair K70 MK.2 RGB keyboard.
public struct CorsairK70ControlCard: View {
    @ObservedObject private var service = CorsairK70Service.shared

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "keyboard.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(service.isConnected ? Color.green : Color.secondary)
                Text(service.deviceName)
                    .font(.system(size: 11.5, weight: .semibold))
                Spacer()
                Text(service.isConnected ? "USB Connected" : "Not Detected")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(service.isConnected ? Color.green : Color.secondary)
            }

            if service.isConnected {
                HStack(spacing: 8) {
                    Button {
                        service.setSamogonEmerald()
                    } label: {
                        HStack(spacing: 4) {
                            Circle().fill(Color(red: 0.20, green: 0.92, blue: 0.55)).frame(width: 8, height: 8)
                            Text("Samogon Emerald")
                                .font(.system(size: 10, weight: .medium))
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)

                    Button {
                        service.setStealthMode()
                    } label: {
                        HStack(spacing: 4) {
                            Circle().fill(Color.black).overlay(Circle().stroke(Color.white.opacity(0.3), lineWidth: 1)).frame(width: 8, height: 8)
                            Text("Stealth (Off)")
                                .font(.system(size: 10, weight: .medium))
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                }

                Toggle("Save to Onboard Memory (EEPROM)", isOn: $service.saveToOnboardMemory)
                    .font(.system(size: 10))
                    .toggleStyle(.checkbox)
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}
