import AppKit
import AudioToolbox
import CoreAudio
import CoreWLAN
import IOBluetooth
import SmoothCore

@MainActor
final class AudioBrightnessService: ObservableObject {
    @Published var volume: Double = 0.5
    @Published var isMuted: Bool = false
    @Published var outputDeviceName: String = "MacBook Speakers"
    @Published var brightness: Double = 0.7
    @Published var wifiName: String = "Wi-Fi"
    @Published var wifiConnected: Bool = false
    @Published var bluetoothPoweredOn: Bool = false
    @Published var isDarkMode: Bool = true
    @Published var recentVolumeHUD: Bool = false

    private var timer: Timer?
    private var hudTask: Task<Void, Never>?

    init() {
        refreshAll()
        let t = Timer.scheduledTimer(withTimeInterval: 12.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshAll()
            }
        }
        t.tolerance = 3.0
        timer = t
    }

    deinit {
        timer?.invalidate()
    }

    func refreshAll() {
        readAudioState()
        readConnectivity()
        readSystemAppearance()
    }

    // MARK: - CoreAudio Volume

    private func defaultOutputDeviceID() -> AudioDeviceID? {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            0,
            nil,
            &size,
            &deviceID
        )
        return status == noErr && deviceID != 0 ? deviceID : nil
    }

    private func readAudioState() {
        guard let dev = defaultOutputDeviceID() else { return }

        // Volume scalar
        var vol = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(dev, &volAddr),
           AudioObjectGetPropertyData(dev, &volAddr, 0, nil, &size, &vol) == noErr {
            volume = Double(min(max(vol, 0), 1))
        }

        // Mute state
        var muted = UInt32(0)
        var muteSize = UInt32(MemoryLayout<UInt32>.size)
        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(dev, &muteAddr),
           AudioObjectGetPropertyData(dev, &muteAddr, 0, nil, &muteSize, &muted) == noErr {
            isMuted = (muted != 0)
        }

        // Device name
        var cfName: Unmanaged<CFString>?
        var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var nameAddr = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectGetPropertyData(dev, &nameAddr, 0, nil, &nameSize, &cfName) == noErr,
           let name = cfName?.takeRetainedValue() as String? {
            outputDeviceName = name
        }
    }

    func setVolume(_ newValue: Double, showHUD: Bool = true) {
        let clamped = min(max(newValue, 0.0), 1.0)
        volume = clamped
        guard let dev = defaultOutputDeviceID() else { return }

        var vol = Float32(clamped)
        let size = UInt32(MemoryLayout<Float32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(dev, &addr) {
            AudioObjectSetPropertyData(dev, &addr, 0, nil, size, &vol)
        }
        if clamped > 0.01 && isMuted {
            setMuted(false)
        }
        if showHUD {
            triggerVolumeHUD()
        }
    }

    func setMuted(_ muted: Bool) {
        isMuted = muted
        guard let dev = defaultOutputDeviceID() else { return }
        var val: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(dev, &addr) {
            AudioObjectSetPropertyData(dev, &addr, 0, nil, size, &val)
        }
        triggerVolumeHUD()
    }

    private func triggerVolumeHUD() {
        recentVolumeHUD = true
        hudTask?.cancel()
        hudTask = Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if !Task.isCancelled {
                recentVolumeHUD = false
            }
        }
    }

    // MARK: - Connectivity & Appearance

    private func readConnectivity() {
        if let iface = CWWiFiClient.shared().interface() {
            wifiConnected = iface.powerOn() && iface.serviceActive()
            if let ssid = iface.ssid(), !ssid.isEmpty {
                wifiName = ssid
            } else {
                wifiName = wifiConnected ? "Connected" : "Off"
            }
        } else {
            wifiConnected = false
            wifiName = "Wi-Fi"
        }

        if let bt = IOBluetoothHostController.default() {
            bluetoothPoweredOn = (bt.powerState == kBluetoothHCIPowerStateON)
        }
    }

    private func readSystemAppearance() {
        let match = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
        isDarkMode = (match == .darkAqua)
    }

    func toggleSystemDarkMode() {
        let script = """
        tell application "System Events"
            tell appearance preferences
                set dark mode to not dark mode
            end tell
        end tell
        """
        runAppleScriptAsync(script) { [weak self] in
            Task { @MainActor in
                self?.readSystemAppearance()
            }
        }
    }

    func setBrightness(_ value: Double) {
        let clamped = min(max(value, 0.05), 1.0)
        brightness = clamped
        // Uses public CoreGraphics gamma transfer adjustment as a safe, sandbox-friendly dim/brighten fallback,
        // without relying on private DisplayServices symbols that break across macOS SDKs.
        let mainDisplay = CGMainDisplayID()
        let scale = Float(0.35 + clamped * 0.65)
        CGSetDisplayTransferByFormula(
            mainDisplay,
            0, scale, 1.0,
            0, scale, 1.0,
            0, scale, 1.0
        )
    }

    // MARK: - Native macOS Actions

    func takeInteractiveScreenshot() {
        Task.detached {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            proc.arguments = ["-i", "-c"]
            try? proc.run()
        }
    }

    func pickColor(completion: @escaping (SmoothColor) -> Void) {
        let sampler = NSColorSampler()
        sampler.show { selected in
            guard let ns = selected?.usingColorSpace(.sRGB) else { return }
            let col = SmoothColor(
                r: Double(ns.redComponent),
                g: Double(ns.greenComponent),
                b: Double(ns.blueComponent),
                a: 1.0
            )
            completion(col)
        }
    }

    func openSystemSettings(_ pane: String) {
        if let url = URL(string: pane) {
            NSWorkspace.shared.open(url)
        }
    }

    func lockScreen() {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        proc.arguments = ["displaysleepnow"]
        try? proc.run()
    }

    private func runAppleScriptAsync(_ source: String, completion: (() -> Void)? = nil) {
        Task.detached(priority: .userInitiated) {
            var err: NSDictionary?
            if let script = NSAppleScript(source: source) {
                script.executeAndReturnError(&err)
            }
            completion?()
        }
    }
}
