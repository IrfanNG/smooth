import AppKit
import Combine
import SmoothCore

enum ActivePanel: Equatable {
    case home
    case launcher
    case windowSwitcher
    case clipboard
    case quickSettings
    case aiLimits
    case rexAgents
    case cpu
    case memory
    case disk
    case weather
    case settings
}

@MainActor
final class SmoothAppState: ObservableObject {
    @Published var config: SmoothConfig
    @Published var activePanel: ActivePanel? = nil
    @Published var now: Date = Date()

    // Home panel productivity data
    @Published var todos: [TodoItem] = []
    @Published var events: [CalendarEventItem] = []
    @Published var timerState: TimerState = TimerState()
    @Published var isQuietMode: Bool = false

    // Services
    let wallpaper: WallpaperService
    let apps: AppsService
    let monitor: SystemMonitorService
    let clipboard: ClipboardService
    let aiUsage: AIUsageService
    let audio: AudioBrightnessService
    let media: MediaService
    let weather: WeatherService
    let launcher: LauncherService
    let switcher: WindowSwitcherService
    let rex: RexTerminalService
    let updater: UpdateService

    private var cancellables = Set<AnyCancellable>()
    private var clockTimer: Timer?
    private var countdownTimer: Timer?

    private static var todosURL: URL { SmoothConfig.appSupportDirectory.appendingPathComponent("todos.json") }
    private static var eventsURL: URL { SmoothConfig.appSupportDirectory.appendingPathComponent("events.json") }

    init() {
        let cfg = SmoothConfig.load()
        self.config = cfg

        self.wallpaper = WallpaperService()
        self.apps = AppsService(pinnedBundleIDs: cfg.pinnedBundleIDs)
        self.monitor = SystemMonitorService()
        self.clipboard = ClipboardService()
        self.aiUsage = AIUsageService(config: cfg.ai)
        self.audio = AudioBrightnessService()
        self.media = MediaService()
        self.weather = WeatherService(config: cfg.weather)
        self.launcher = LauncherService()
        self.switcher = WindowSwitcherService()
        self.rex = RexTerminalService(mode: cfg.ai.rexAgents)
        self.updater = UpdateService(enabled: cfg.checkForUpdates)

        self.clipboard.isEnabled = cfg.clipboardHistoryEnabled
        self.clipboard.detectScreenshots = cfg.detectScreenshots

        loadTodosAndEvents()
        bindServiceUpdates()
        scheduleMinuteClock()
    }

    deinit {
        clockTimer?.invalidate()
        countdownTimer?.invalidate()
    }

    private func bindServiceUpdates() {
        let publishers: [ObservableObjectPublisher] = [
            wallpaper.objectWillChange,
            apps.objectWillChange,
            monitor.objectWillChange,
            clipboard.objectWillChange,
            aiUsage.objectWillChange,
            audio.objectWillChange,
            media.objectWillChange,
            weather.objectWillChange,
            launcher.objectWillChange,
            switcher.objectWillChange,
            rex.objectWillChange,
            updater.objectWillChange
        ]
        for pub in publishers {
            pub.sink { [weak self] _ in
                self?.objectWillChange.send()
            }.store(in: &cancellables)
        }
    }

    /// Fires once per minute aligned to `:00` when idle — avoids waking SwiftUI 60×/min.
    private func scheduleMinuteClock() {
        clockTimer?.invalidate()
        let secs = Calendar.current.component(.second, from: Date())
        let delay = max(1.0, Double(60 - secs) + 0.05)
        let timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.now = Date()
                self?.scheduleMinuteClock()
            }
        }
        timer.tolerance = 0.5
        clockTimer = timer
    }

    private func syncCountdownTimer() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        guard timerState.isRunning else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickCountdown()
            }
        }
        timer.tolerance = 0.1
        countdownTimer = timer
    }

    private func tickCountdown() {
        if timerState.isRunning {
            if timerState.remainingSeconds > 0 {
                timerState.remainingSeconds -= 1
            } else {
                timerState.isRunning = false
                timerState.isFocusMode = false
                syncCountdownTimer()
                NSSound.beep()
            }
        }
    }

    // MARK: - Computed Visual Tokens

    var isDarkPalette: Bool {
        switch config.theme {
        case .dark: return true
        case .light: return false
        case .auto: return audio.isDarkMode
        }
    }

    var palette: SmoothPalette {
        let accent: SmoothColor
        if config.followWallpaperAccent, let extracted = wallpaper.extractedAccent {
            accent = extracted
        } else if let custom = SmoothColor.parseHex(config.customAccentHex) {
            accent = SmoothColor.vivid(custom)
        } else {
            accent = .defaultAccent
        }
        return SmoothPalette(dark: isDarkPalette, accent: accent, strength: config.glassStrength)
    }

    var motion: MotionTokens {
        MotionTokens(
            style: config.motionStyle,
            speed: config.motionSpeed,
            reduced: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        )
    }

    // MARK: - Panel Navigation

    var onPanelVisibilityChanged: ((ActivePanel?) -> Void)?
    var onBarLayoutChanged: (() -> Void)?

    func togglePanel(_ panel: ActivePanel) {
        if activePanel == panel {
            activePanel = nil
        } else {
            activePanel = panel
            if panel == .quickSettings {
                audio.refreshAll()
            }
        }
        onPanelVisibilityChanged?(activePanel)
    }

    func closePanel() {
        guard activePanel != nil else { return }
        activePanel = nil
        onPanelVisibilityChanged?(nil)
    }

    // MARK: - Config Persistence

    func updateConfig(_ mutate: (inout SmoothConfig) -> Void) {
        let oldDock = config.autoHideMacDock
        let oldEdge = config.barEdge
        let oldHide = config.hideMode
        let oldMultiScreen = config.showBarOnAllScreens
        let oldPins = config.pinnedBundleIDs
        let oldAI = config.ai
        let oldWeather = config.weather
        let oldUpdates = config.checkForUpdates

        mutate(&config)
        config.save()

        clipboard.isEnabled = config.clipboardHistoryEnabled
        clipboard.detectScreenshots = config.detectScreenshots

        if oldPins != config.pinnedBundleIDs {
            apps.updatePinned(config.pinnedBundleIDs)
        }
        if oldAI != config.ai {
            aiUsage.updateConfig(config.ai)
            rex.updateMode(config.ai.rexAgents)
        }
        if oldWeather != config.weather {
            weather.updateConfig(config.weather)
        }
        if oldUpdates != config.checkForUpdates {
            updater.updateEnabled(config.checkForUpdates)
        }
        if oldDock != config.autoHideMacDock || (config.autoHideMacDock && oldEdge != config.barEdge) {
            AppsService.setDockAutoHideEnabled(config.autoHideMacDock, barEdge: config.barEdge)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
                self?.onBarLayoutChanged?()
            }
        }
        if oldEdge != config.barEdge || oldMultiScreen != config.showBarOnAllScreens || oldHide != config.hideMode {
            onBarLayoutChanged?()
        }
    }

    func moveIsland(_ dragging: IslandKind, before target: IslandKind) {
        guard dragging != target,
              let fromIdx = config.enabledIslands.firstIndex(of: dragging),
              let toIdx = config.enabledIslands.firstIndex(of: target)
        else { return }
        updateConfig { cfg in
            let item = cfg.enabledIslands.remove(at: fromIdx)
            cfg.enabledIslands.insert(item, at: toIdx)
        }
    }

    func togglePinApp(_ bundleID: String) {
        updateConfig { cfg in
            if let idx = cfg.pinnedBundleIDs.firstIndex(of: bundleID) {
                cfg.pinnedBundleIDs.remove(at: idx)
            } else {
                cfg.pinnedBundleIDs.append(bundleID)
            }
        }
    }

    // MARK: - Timer & Focus

    func startTimer(minutes: Int, focus: Bool = false) {
        timerState.totalSeconds = minutes * 60
        timerState.remainingSeconds = minutes * 60
        timerState.isRunning = true
        timerState.isFocusMode = focus
        syncCountdownTimer()
    }

    func toggleTimerPause() {
        guard timerState.totalSeconds > 0 else { return }
        timerState.isRunning.toggle()
        syncCountdownTimer()
    }

    func stopTimer() {
        timerState = TimerState()
        syncCountdownTimer()
    }

    // MARK: - Todos & Events

    func addTodo(_ title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        todos.insert(TodoItem(title: clean), at: 0)
        saveTodos()
    }

    func toggleTodo(_ item: TodoItem) {
        guard let idx = todos.firstIndex(where: { $0.id == item.id }) else { return }
        todos[idx].isDone.toggle()
        saveTodos()
    }

    func deleteTodo(_ item: TodoItem) {
        todos.removeAll { $0.id == item.id }
        saveTodos()
    }

    func quickAddEvent(_ input: String) {
        guard let parsed = QuickAddParser.parse(input, referenceDate: now) else { return }
        events.append(parsed)
        events.sort { ($0.dayKey, $0.minutesFromMidnight ?? -1) < ($1.dayKey, $1.minutesFromMidnight ?? -1) }
        saveEvents()
    }

    func deleteEvent(_ event: CalendarEventItem) {
        events.removeAll { $0.id == event.id }
        saveEvents()
    }

    private func loadTodosAndEvents() {
        if let data = try? Data(contentsOf: Self.todosURL),
           let decoded = try? JSONDecoder().decode([TodoItem].self, from: data) {
            todos = decoded
        }
        if let data = try? Data(contentsOf: Self.eventsURL),
           let decoded = try? JSONDecoder().decode([CalendarEventItem].self, from: data) {
            events = decoded
        }
    }

    private func saveTodos() {
        try? FileManager.default.createDirectory(at: SmoothConfig.appSupportDirectory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(todos) {
            try? data.write(to: Self.todosURL, options: .atomic)
        }
    }

    private func saveEvents() {
        try? FileManager.default.createDirectory(at: SmoothConfig.appSupportDirectory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(events) {
            try? data.write(to: Self.eventsURL, options: .atomic)
        }
    }
}
