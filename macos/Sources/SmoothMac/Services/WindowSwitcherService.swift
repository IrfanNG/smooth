import AppKit
import ApplicationServices
import ScreenCaptureKit
import SmoothCore

struct LiveWindowItem: Identifiable, Equatable {
    let id: CGWindowID
    let pid: pid_t
    let ownerName: String
    let bundleID: String
    let title: String
    let bounds: CGRect
    let isOnScreen: Bool

    var displayTitle: String {
        title.isEmpty ? ownerName : title
    }
}

@MainActor
final class WindowSwitcherService: ObservableObject {
    @Published var windows: [LiveWindowItem] = []
    @Published var thumbnails: [CGWindowID: NSImage] = [:]
    @Published var hasScreenRecordingPermission: Bool = false

    private var thumbTask: Task<Void, Never>?

    func refreshWindows() {
        hasScreenRecordingPermission = CGPreflightScreenCaptureAccess()
        let myPID = ProcessInfo.processInfo.processIdentifier

        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let rawList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            windows = []
            return
        }

        var list: [LiveWindowItem] = []
        for info in rawList {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != myPID,
                  let wid = info[kCGWindowNumber as String] as? CGWindowID,
                  let owner = info[kCGWindowOwnerName as String] as? String
            else { continue }

            let boundsDict = info[kCGWindowBounds as String] as? [String: CGFloat] ?? [:]
            let bounds = CGRect(
                x: boundsDict["X"] ?? 0,
                y: boundsDict["Y"] ?? 0,
                width: boundsDict["Width"] ?? 0,
                height: boundsDict["Height"] ?? 0
            )
            // Skip tiny helper / status windows
            guard bounds.width >= 140, bounds.height >= 100 else { continue }

            let title = (info[kCGWindowName as String] as? String) ?? ""
            let app = NSRunningApplication(processIdentifier: pid)
            guard app?.activationPolicy == .regular else { continue }
            let bundleID = app?.bundleIdentifier ?? owner

            list.append(LiveWindowItem(
                id: wid,
                pid: pid,
                ownerName: owner,
                bundleID: bundleID,
                title: title,
                bounds: bounds,
                isOnScreen: true
            ))
        }

        windows = list

        if hasScreenRecordingPermission {
            captureThumbnails(for: list)
        }
    }

    func requestScreenRecordingPermission() {
        CGRequestScreenCaptureAccess()
        hasScreenRecordingPermission = CGPreflightScreenCaptureAccess()
    }

    func appIcon(for item: LiveWindowItem) -> NSImage {
        if let run = NSRunningApplication(processIdentifier: item.pid), let icon = run.icon {
            return icon
        }
        return NSImage(systemSymbolName: "macwindow", accessibilityDescription: item.ownerName) ?? NSImage()
    }

    func focus(_ item: LiveWindowItem) {
        if let app = NSRunningApplication(processIdentifier: item.pid) {
            app.unhide()
            app.activate()
        }

        // Raise the specific window via Accessibility if permission is granted
        let axApp = AXUIElementCreateApplication(item.pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &value) == .success,
              let axWindows = value as? [AXUIElement]
        else { return }

        for win in axWindows {
            var titleVal: CFTypeRef?
            let title = (AXUIElementCopyAttributeValue(win, kAXTitleAttribute as CFString, &titleVal) == .success)
                ? (titleVal as? String ?? "")
                : ""
            if !item.title.isEmpty && title == item.title {
                AXUIElementPerformAction(win, kAXRaiseAction as CFString)
                AXUIElementSetAttributeValue(win, kAXMainAttribute as CFString, kCFBooleanTrue)
                return
            }
        }
        if let first = axWindows.first {
            AXUIElementPerformAction(first, kAXRaiseAction as CFString)
        }
    }

    func closeWindow(_ item: LiveWindowItem) {
        let axApp = AXUIElementCreateApplication(item.pid)
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &value) == .success,
           let axWindows = value as? [AXUIElement] {
            for win in axWindows {
                var titleVal: CFTypeRef?
                let title = (AXUIElementCopyAttributeValue(win, kAXTitleAttribute as CFString, &titleVal) == .success)
                    ? (titleVal as? String ?? "")
                    : ""
                if item.title.isEmpty || title == item.title {
                    var closeBtnVal: CFTypeRef?
                    if AXUIElementCopyAttributeValue(win, kAXCloseButtonAttribute as CFString, &closeBtnVal) == .success,
                       let closeBtn = closeBtnVal {
                        AXUIElementPerformAction(closeBtn as! AXUIElement, kAXPressAction as CFString)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                            self?.refreshWindows()
                        }
                        return
                    }
                }
            }
        }
        // Fallback: terminate app if Accessibility close button unavailable
        NSRunningApplication(processIdentifier: item.pid)?.terminate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.refreshWindows()
        }
    }

    private func captureThumbnails(for list: [LiveWindowItem]) {
        thumbTask?.cancel()
        let targetIDs = Set(list.prefix(12).map(\.id))
        guard !targetIDs.isEmpty else { return }

        thumbTask = Task.detached(priority: .userInitiated) {
            guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else {
                return
            }
            for scWin in content.windows where targetIDs.contains(scWin.windowID) {
                guard !Task.isCancelled else { return }
                let filter = SCContentFilter(desktopIndependentWindow: scWin)
                let cfg = SCStreamConfiguration()
                cfg.width = 480
                cfg.height = 300
                cfg.showsCursor = false
                if let cgImg = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg) {
                    let wid = scWin.windowID
                    await MainActor.run { [weak self] in
                        self?.thumbnails[wid] = NSImage(cgImage: cgImg, size: NSSize(width: 240, height: 150))
                    }
                }
            }
        }
    }
}
