// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Panel section with one brightness slider per adjustable display. Values
/// refresh whenever the section appears, so changes made with the keyboard,
/// in System Settings or on the monitor itself are picked up.
struct BrightnessSection: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = BrightnessService.shared
    @ObservedObject private var permissions = Permissions.shared
    @AppStorage(DefaultsKey.brightnessOSDEnabled) private var brightnessOSDEnabled = false
    @AppStorage(DefaultsKey.brightnessKeysEnabled) private var brightnessKeysEnabled = false
    @State private var optionsExpanded = false
    var collapsible = true

    private var strings: BrightnessFeatureStrings { FeatureStrings.brightness(l10n.language) }

    var body: some View {
        PanelSection(.brightness, title: strings.pageTitle, collapsible: collapsible) {
            VStack(alignment: .leading, spacing: 10) {
                if service.displays.isEmpty {
                    Text(strings.noDisplays)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(service.displays) { display in
                        row(display)
                    }
                }
                if let failure = service.displayControlFailure {
                    Text(displayControlFailureText(failure, strings: strings))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.red)
                }
                if service.keyboardLightEnabled != nil {
                    Divider()
                    keyboardLightRow
                }

                if service.brightnessOSDSupported {
                    Divider()
                    Toggle(strings.osdToggle, isOn: $brightnessOSDEnabled)
                        .font(.system(size: 10.5, weight: .medium))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .help(strings.osdCaption)
                        .onChange(of: brightnessOSDEnabled) { _, isOn in
                            if isOn { permissions.requestAccessibility() }
                            service.syncWithPreferences()
                        }
                }
                if AppFeature.extraBrightness.isAvailable {
                    Divider()
                    ExtraBrightnessPanelToggle()
                }
                Divider()
                optionsDisclosure
            }
            .panelCard()
            .onAppear {
                service.refresh()
                service.refreshInputSources()
                service.refreshKeyboardLight()
                DisplayResolutionService.shared.refreshAll()
            }
        }
    }

    private var optionsDisclosure: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                optionsExpanded.toggle()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 12)
                        .rotationEffect(.degrees(optionsExpanded ? 90 : 0))
                    Text(l10n.s.keepAwakeOptions)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if optionsExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(strings.keysToggle, isOn: $brightnessKeysEnabled)
                        .onChange(of: brightnessKeysEnabled) { _, isOn in
                            if isOn { permissions.requestAccessibility() }
                            service.syncWithPreferences()
                        }
                    Text(strings.keysCaption)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if brightnessKeysEnabled, !permissions.accessibility {
                        Button {
                            permissions.openAccessibilitySettings()
                        } label: {
                            Label(l10n.s.permissionOpenSettings, systemImage: "hand.raised")
                        }
                        .buttonStyle(.link)
                    }
                    DisplayBrightnessShortcutControls()
                }
                .font(.system(size: 11.5, weight: .medium))
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .padding(.leading, 19)
            }
        }
    }

    private func row(_ display: BrightnessDisplay) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text(display.name)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                if display.isActive, display.method != nil {
                    Text("\(Int((display.brightness * 100).rounded()))%")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                } else if !display.isActive {
                    Text(strings.displayOff)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                DisplayPowerButton(display: display, compact: true)
            }
            if display.isActive, display.method != nil {
                Slider(value: brightnessBinding(display), in: 0...1)
                    .controlSize(.small)
                    .disabled(service.isDisplayPending(display.id))
                    .accessibilityLabel(display.name)
            }
            SoftwareDimmingButton(display: display, compact: true)
            if !display.isBuiltIn, display.isActive, display.method == .ddc {
                DisplayInputSourceRow(displayID: display.id)
            }
            if display.isActive {
                Divider().opacity(0.4)
                DisplayResolutionControls(displayID: display.id)
            }
        }
    }

    /// Sits with the display sliders because it is the same control. The
    /// Quick toggles switch stays the place to flip it off and back on, and
    /// the slider reaches 0, so the row carries no switch of its own.
    private var keyboardLightRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "keyboard")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text(strings.keyboardLight)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(Int(((service.keyboardLightLevel ?? 0) * 100).rounded()))%")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: keyboardLightBinding, in: 0...1,
                   onEditingChanged: service.keyboardLightDragChanged)
                .controlSize(.small)
                .accessibilityLabel(strings.keyboardLight)
        }
    }

    private var keyboardLightBinding: Binding<Double> {
        Binding(get: { Double(service.keyboardLightLevel ?? 0) },
                set: { service.setKeyboardLightLevel(Float($0)) })
    }

    private func brightnessBinding(_ display: BrightnessDisplay) -> Binding<Double> {
        Binding(get: { display.brightness },
                set: { service.setBrightness($0, for: display.id,
                                             showOSD: brightnessOSDEnabled) })
    }
}

private struct ExtraBrightnessPanelToggle: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = ExtraBrightnessService.shared
    @AppStorage(DefaultsKey.extraBrightnessEnabled) private var enabled = false

    var body: some View {
        Toggle(l10n.s.extraBrightnessName, isOn: $enabled)
            .font(.system(size: 10.5, weight: .medium))
            .toggleStyle(.switch)
            .controlSize(.mini)
            .disabled(!service.supported && !enabled)
            .help(service.supported ? l10n.s.extraBrightnessCaption : l10n.s.extraBrightnessUnsupported)
            .onChange(of: enabled) { _, _ in service.syncWithPreferences() }
            .onAppear { service.syncWithPreferences() }
    }
}

/// Shared routing choice, on every surface that shows the display rows: the
/// slider is just as dead on the Energy page as in the panel, so the way out
/// has to be there too.
///
/// On readable DDC displays, the choice extends the slider below the panel's
/// hardware minimum and is offered in Settings. On write-only DDC paths, it
/// keeps the existing fallback to software control on both surfaces (issue
/// #1589). Either choice stays visible until cleared.
struct SoftwareDimmingButton: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = BrightnessService.shared
    let display: BrightnessDisplay
    var compact = false

    private var strings: BrightnessFeatureStrings { FeatureStrings.brightness(l10n.language) }
    private var extendedChosen: Bool { service.extendedDimmingPreferred.contains(display.id) }
    private var softwareChosen: Bool { service.softwareDimmingPreferred.contains(display.id) }
    private var chosen: Bool { extendedChosen || softwareChosen }
    private var usesExtendedDimming: Bool {
        !softwareChosen && (extendedChosen || (display.method == .ddc && display.readable))
    }

    private var offered: Bool {
        guard display.isActive, !display.isBuiltIn, display.canChooseDimming else { return false }
        if chosen { return true }
        guard display.method == .ddc else { return false }
        // The panel keeps only the write-only way out; extra dimming is
        // offered in Settings and joins the panel once it is on.
        return !(compact && display.readable)
    }

    var body: some View {
        if offered {
            Button {
                if usesExtendedDimming {
                    service.setExtendedDimmingPreferred(!extendedChosen, for: display.id)
                } else {
                    service.setSoftwareDimmingPreferred(!softwareChosen, for: display.id)
                }
            } label: {
                HStack(spacing: compact ? 4 : 5) {
                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle.lefthalf.filled")
                        .font(.system(size: compact ? 9.5 : 11, weight: .semibold))
                    Text(usesExtendedDimming ? strings.extendedDimming : strings.softwareDimming)
                        .font(.system(size: compact ? 10 : 12, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(chosen ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .disabled(service.isDisplayPending(display.id))
            .accessibilityLabel("\(display.name): \(usesExtendedDimming ? strings.extendedDimming : strings.softwareDimming)")
        }
    }
}

/// Shared power affordance used by Settings and the menu bar panel. It stays
/// icon-only in the row, with a localized tooltip and accessibility label.
struct DisplayPowerButton: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = BrightnessService.shared
    let display: BrightnessDisplay
    var compact = false

    private var strings: BrightnessFeatureStrings { FeatureStrings.brightness(l10n.language) }
    private var pending: Bool { service.isDisplayPending(display.id) }
    private var enabled: Bool { service.canToggleDisplay(display) }

    private var label: String {
        if !service.displaySwitchingAvailable { return strings.switchUnavailable }
        if display.isActive, !enabled { return strings.lastDisplayCaption }
        return display.isActive ? strings.turnOffDisplay : strings.turnOnDisplay
    }

    var body: some View {
        Group {
            if pending {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: compact ? 16 : 20, height: 18)
                    .accessibilityLabel(label)
            } else {
                Button {
                    service.toggleDisplay(display)
                } label: {
                    Image(systemName: display.isActive ? "power" : "power.circle.fill")
                        .font(.system(size: compact ? 10.5 : 12, weight: .semibold))
                        .foregroundStyle(display.isActive ? AnyShapeStyle(.secondary)
                                                         : AnyShapeStyle(.green))
                        .frame(width: compact ? 16 : 20, height: 18)
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
                .help(label)
                .accessibilityLabel(label)
            }
        }
    }
}

func displayControlFailureText(_ failure: BrightnessService.DisplayControlFailure,
                               strings: BrightnessFeatureStrings) -> String {
    switch failure {
    case .unavailable: return strings.switchUnavailable
    case .lastActive: return strings.lastDisplayCaption
    case .failed: return strings.switchFailed
    case .closedLid: return strings.openLidToEnable
    }
}

private struct DisplayResolutionControls: View {
    let displayID: CGDirectDisplayID
    @ObservedObject private var resService = DisplayResolutionService.shared

    var body: some View {
        let current = resService.currentResolutionByDisplay[displayID]
        let sliderList = resService.sliderResolutionsByDisplay[displayID] ?? []
        let isHiDPIOnly = resService.hiDPIOnlyByDisplay[displayID] ?? true

        if !sliderList.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                // Header: Resolution title + Current mode badge + Display Mode Dropdown
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up.left.and.down.right.and.arrow.up.right.and.down.left")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 16)
                    Text("Resolution")
                        .font(.system(size: 11, weight: .medium))
                    Spacer(minLength: 4)
                    if let current {
                        Menu {
                            Section("HiDPI Scaled (Retina - Crystal Sharp)") {
                                ForEach((resService.modesByDisplay[displayID] ?? []).filter { $0.isHiDPI || $0.isNative }) { opt in
                                    Button {
                                        resService.setResolution(opt, for: displayID)
                                    } label: {
                                        HStack {
                                            if opt.width == current.width && opt.height == current.height && opt.isHiDPI == current.isHiDPI {
                                                Image(systemName: "checkmark")
                                            }
                                            Text(opt.title + opt.fullBadge)
                                        }
                                    }
                                }
                            }
                            if !isHiDPIOnly {
                                Section("Low Resolution (1x Non-HiDPI)") {
                                    ForEach((resService.modesByDisplay[displayID] ?? []).filter { !$0.isHiDPI && !$0.isNative }) { opt in
                                        Button {
                                            resService.setResolution(opt, for: displayID)
                                        } label: {
                                            HStack {
                                                if opt.width == current.width && opt.height == current.height && opt.isHiDPI == current.isHiDPI {
                                                    Image(systemName: "checkmark")
                                                }
                                                Text(opt.title + opt.fullBadge)
                                            }
                                        }
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(current.title)
                                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                if current.isHiDPI {
                                    Text("HiDPI")
                                        .font(.system(size: 8, weight: .bold))
                                        .padding(.horizontal, 3)
                                        .padding(.vertical, 1)
                                        .background(Color.blue.opacity(0.2))
                                        .foregroundStyle(.blue)
                                        .clipShape(RoundedRectangle(cornerRadius: 3))
                                } else if current.isNative {
                                    Text("Native")
                                        .font(.system(size: 8, weight: .bold))
                                        .padding(.horizontal, 3)
                                        .padding(.vertical, 1)
                                        .background(Color.green.opacity(0.2))
                                        .foregroundStyle(.green)
                                        .clipShape(RoundedRectangle(cornerRadius: 3))
                                }
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 7, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .menuStyle(.borderlessButton)
                    }
                }

                // Pure HiDPI Scaling Slider (Physical raster stays 4K, UI scales crisply)
                if sliderList.count > 1 {
                    Slider(
                        value: Binding(
                            get: { resService.sliderIndexByDisplay[displayID] ?? Double(sliderList.count - 1) },
                            set: { newVal in
                                resService.sliderIndexByDisplay[displayID] = newVal
                                let targetIdx = Int(newVal.rounded())
                                resService.applySliderStep(index: targetIdx, for: displayID)
                            }
                        ),
                        in: 0...Double(sliderList.count - 1),
                        step: 1
                    )
                    .controlSize(.mini)
                }

                // BetterDisplay style High Resolution (HiDPI) pill + Refresh Rate selectors
                HStack(spacing: 6) {
                    Button {
                        resService.toggleHiDPI(for: displayID)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isHiDPIOnly ? "sparkles" : "circle")
                                .font(.system(size: 8.5, weight: .bold))
                            Text(isHiDPIOnly ? "High Resolution (HiDPI)" : "HiDPI: Kapalı")
                                .font(.system(size: 9.5, weight: .medium))
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(isHiDPIOnly ? Color.blue.opacity(0.22) : Color.white.opacity(0.06))
                        .foregroundStyle(isHiDPIOnly ? Color.blue : Color.secondary)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("HiDPI aktifken ekran her zaman en yüksek 4K donanımsal çözünürlükte kalır ve görüntü asla bulanıklaşmaz.")

                    Spacer()

                    let rates = resService.availableRefreshRates(for: displayID)
                    if rates.count > 1, let current {
                        HStack(spacing: 4) {
                            ForEach(rates, id: \.self) { rate in
                                let isSelected = abs(current.refreshRate - rate) < 0.5
                                Button {
                                    resService.setRefreshRate(rate, for: displayID)
                                } label: {
                                    Text("\(Int(rate.rounded()))Hz")
                                        .font(.system(size: 8.5, weight: isSelected ? .bold : .medium))
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1.5)
                                        .background(isSelected ? Color.white.opacity(0.2) : Color.white.opacity(0.05))
                                        .clipShape(RoundedRectangle(cornerRadius: 3))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.top, 1)
            }
            .padding(.top, 2)
            .padding(.bottom, 2)
        }
    }
}

private struct DisplayInputSourceRow: View {
    let displayID: CGDirectDisplayID
    @ObservedObject private var service = BrightnessService.shared

    private var currentLabel: String {
        if let code = service.inputSourceByDisplay[displayID] {
            return BrightnessSupport.DDCInputSource.label(for: code) ?? String(format: "0x%02X", code)
        }
        return "Switch"
    }

    var body: some View {
        let activeCode = service.inputSourceByDisplay[displayID]
        HStack(spacing: 6) {
            Image(systemName: "rectangle.connected.to.line.below")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text("Input")
                .font(.system(size: 11, weight: .medium))
            Spacer(minLength: 4)
            Menu {
                ForEach(BrightnessSupport.DDCInputSource.allCases) { source in
                    Button {
                        service.setInputSource(source, for: displayID)
                    } label: {
                        HStack {
                            if activeCode == source.rawValue {
                                Image(systemName: "checkmark")
                            }
                            Text(source.label)
                        }
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Text(currentLabel)
                        .font(.system(size: 10, weight: .semibold))
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 7, weight: .bold))
                        .foregroundStyle(.secondary)
                }
            }
            .menuStyle(.borderlessButton)
        }
    }
}
