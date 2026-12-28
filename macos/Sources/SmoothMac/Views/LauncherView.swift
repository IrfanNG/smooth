import AppKit
import SmoothCore
import SwiftUI

struct LauncherView: View {
    @ObservedObject var state: SmoothAppState
    @State private var query: String = ""
    @State private var selectedIndex: Int = 0
    @FocusState private var searchFocused: Bool

    private var pal: SmoothPalette { state.palette }

    private var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var results: [LauncherHit] {
        state.launcher.buildResults(query: query, engine: state.config.searchEngine)
    }

    private var selectedHit: LauncherHit? {
        guard !results.isEmpty else { return nil }
        return results[min(max(selectedIndex, 0), results.count - 1)]
    }

    var body: some View {
        VStack(spacing: 14) {
            searchBar
            if isSearching {
                searchResultsPane
            } else {
                startHomeGrid
                Divider().overlay(pal.line.swiftUI)
                footerBar
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            searchFocused = true
            state.launcher.refreshIndex()
        }
        .onChange(of: query) { _, newValue in
            selectedIndex = 0
            state.launcher.queryFiles(for: newValue)
        }
        .onKeyPress(.downArrow) {
            guard isSearching, !results.isEmpty else { return .ignored }
            selectedIndex = (selectedIndex + 1) % results.count
            return .handled
        }
        .onKeyPress(.upArrow) {
            guard isSearching, !results.isEmpty else { return .ignored }
            selectedIndex = (selectedIndex - 1 + results.count) % results.count
            return .handled
        }
    }

    // MARK: - Search Input

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(pal.dim.swiftUI)

            TextField("Search apps, files, math, commands (timer 10, yt …)", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 14.5))
                .foregroundStyle(pal.text.swiftUI)
                .focused($searchFocused)
                .onSubmit {
                    if let hit = selectedHit {
                        execute(hit)
                    }
                }

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(pal.faint.swiftUI)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(pal.well.swiftUI))
    }

    // MARK: - Idle Start Grid (Pinned + Recent + All Apps)

    private var startHomeGrid: some View {
        let pinnedApps: [InstalledApp] = state.config.pinnedBundleIDs.compactMap { bid in
            state.launcher.installedApps.first(where: { $0.bundleID == bid || $0.id == bid })
        }

        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !pinnedApps.isEmpty {
                    sectionLabel("Pinned")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 10) {
                        ForEach(pinnedApps) { app in
                            appTile(app)
                        }
                    }
                }

                if !state.launcher.recentFiles.isEmpty {
                    sectionLabel("Recent")
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 6) {
                        ForEach(state.launcher.recentFiles.prefix(6)) { file in
                            Button {
                                state.launcher.openFile(file.path)
                                state.closePanel()
                            } label: {
                                HStack(spacing: 9) {
                                    Image(nsImage: state.launcher.icon(forPath: file.path))
                                        .resizable()
                                        .frame(width: 24, height: 24)
                                    Text(file.name)
                                        .font(.system(size: 12))
                                        .foregroundStyle(pal.text.swiftUI)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(pal.card.swiftUI))
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Open") { state.launcher.openFile(file.path); state.closePanel() }
                                Button("Show in Finder") { state.launcher.reveal(file.path); state.closePanel() }
                            }
                        }
                    }
                }

                sectionLabel("All apps")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 10) {
                    ForEach(state.launcher.installedApps) { app in
                        appTile(app)
                    }
                }
            }
            .padding(.trailing, 4)
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(pal.dim.swiftUI)
            .padding(.leading, 4)
    }

    private func appTile(_ app: InstalledApp) -> some View {
        let isPinned = app.bundleID.map { state.config.pinnedBundleIDs.contains($0) } ?? false
        return Button {
            state.launcher.openApp(app)
            state.closePanel()
        } label: {
            VStack(spacing: 6) {
                Image(nsImage: state.launcher.icon(forPath: app.path))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 38, height: 38)
                Text(app.name)
                    .font(.system(size: 11))
                    .foregroundStyle(pal.text.swiftUI)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 4)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(pal.card.swiftUI.opacity(0.65)))
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Open") { state.launcher.openApp(app); state.closePanel() }
            if let bid = app.bundleID {
                Button(isPinned ? "Unpin from Bar & Start" : "Pin to Bar & Start") {
                    state.togglePinApp(bid)
                }
            }
            Button("Show in Finder") { state.launcher.reveal(app.path); state.closePanel() }
        }
    }

    // MARK: - Search Results Split Pane

    private var searchResultsPane: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(Array(results.enumerated()), id: \.element.id) { idx, hit in
                            let isSel = idx == selectedIndex
                            HStack(spacing: 10) {
                                hitIcon(hit, size: 26)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(hit.title)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(pal.text.swiftUI)
                                        .lineLimit(1)
                                    if !hit.subtitle.isEmpty {
                                        Text(hit.subtitle)
                                            .font(.system(size: 11))
                                            .foregroundStyle(pal.dim.swiftUI)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                Text(hit.category)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(pal.faint.swiftUI)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(isSel ? pal.card.swiftUI : Color.clear)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(isSel ? pal.accent.swiftUI : Color.clear, lineWidth: 1.4)
                                    )
                            )
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { execute(hit) }
                            .onTapGesture { selectedIndex = idx }
                        }
                    }
                }
                .frame(maxWidth: .infinity)

                if let hit = selectedHit {
                    detailCard(for: hit)
                        .frame(width: 245)
                }
            }

            HStack(spacing: 12) {
                keyChip("Enter", "Open")
                keyChip("↑ ↓", "Choose")
                keyChip("Esc", "Close")
                Spacer()
                Text("\(results.count) results")
                    .font(.system(size: 11))
                    .foregroundStyle(pal.dim.swiftUI)
            }
        }
    }

    private func detailCard(for hit: LauncherHit) -> some View {
        VStack(spacing: 12) {
            Spacer(minLength: 8)
            hitIcon(hit, size: 52)
            VStack(spacing: 4) {
                Text(hit.title)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(pal.text.swiftUI)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                Text(hit.category)
                    .font(.system(size: 11.5))
                    .foregroundStyle(pal.dim.swiftUI)
            }
            Spacer(minLength: 8)

            Button {
                execute(hit)
            } label: {
                Text(primaryActionLabel(for: hit))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(pal.onAccent.swiftUI)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(pal.accent.swiftUI))
                    .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(.plain)

            switch hit.kind {
            case .app(let app):
                secondaryButton("Show in Finder", icon: "folder") {
                    state.launcher.reveal(app.path)
                    state.closePanel()
                }
                if let bid = app.bundleID {
                    let pinned = state.config.pinnedBundleIDs.contains(bid)
                    secondaryButton(pinned ? "Unpin from Bar" : "Pin to Bar", icon: pinned ? "pin.slash" : "pin") {
                        state.togglePinApp(bid)
                    }
                }
            case .file(let file):
                secondaryButton("Show in Finder", icon: "folder") {
                    state.launcher.reveal(file.path)
                    state.closePanel()
                }
                secondaryButton("Copy Path", icon: "doc.on.doc") {
                    state.clipboard.copyTextToPasteboard(file.path)
                }
            default:
                EmptyView()
            }
        }
        .padding(14)
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(pal.card.swiftUI))
    }

    private func secondaryButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 11.5))
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                Spacer()
            }
            .foregroundStyle(pal.text.swiftUI)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(pal.well.swiftUI))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func hitIcon(_ hit: LauncherHit, size: CGFloat) -> some View {
        switch hit.kind {
        case .app(let app):
            Image(nsImage: state.launcher.icon(forPath: app.path))
                .resizable()
                .frame(width: size, height: size)
        case .file(let file):
            Image(nsImage: state.launcher.icon(forPath: file.path))
                .resizable()
                .frame(width: size, height: size)
        case .calculation:
            symbolBadge("equal.circle.fill", size: size, tint: pal.accent.swiftUI)
        case .command(let cmd):
            symbolBadge(cmd.symbolName, size: size, tint: pal.accent.swiftUI)
        case .setting(let pane):
            symbolBadge(pane.symbol, size: size, tint: pal.dim.swiftUI)
        case .url, .webShortcut, .webSearch:
            symbolBadge("globe", size: size, tint: pal.accent.swiftUI)
        }
    }

    private func symbolBadge(_ symbol: String, size: CGFloat, tint: Color) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(pal.well.swiftUI)
            Image(systemName: symbol)
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(tint)
        }
        .frame(width: size, height: size)
    }

    private func primaryActionLabel(for hit: LauncherHit) -> String {
        switch hit.kind {
        case .calculation: return "Copy Result"
        case .command: return "Run"
        case .webShortcut, .webSearch, .url: return "Open in Browser"
        default: return "Open"
        }
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(pal.accent.swiftUI).frame(width: 28, height: 28)
                    Text(String(state.config.userName.prefix(1)).uppercased())
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(pal.onAccent.swiftUI)
                }
                Text(state.config.userName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(pal.text.swiftUI)
            }

            Spacer()

            HStack(spacing: 8) {
                footerIcon("rectangle.on.rectangle", help: "Window Switcher (⌥Tab)") {
                    state.togglePanel(.windowSwitcher)
                }
                footerIcon("gearshape.fill", help: "Smooth Settings") {
                    state.togglePanel(.settings)
                }
                footerIcon("lock.fill", help: "Sleep Display") {
                    state.closePanel()
                    state.audio.lockScreen()
                }
            }
        }
    }

    private func footerIcon(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundStyle(pal.dim.swiftUI)
                .frame(width: 30, height: 30)
                .background(Circle().fill(pal.card.swiftUI))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func keyChip(_ key: String, _ label: String) -> some View {
        HStack(spacing: 5) {
            Text(key)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(pal.text.swiftUI)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 5).fill(pal.well.swiftUI))
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(pal.dim.swiftUI)
        }
    }

    // MARK: - Action Execution

    private func execute(_ hit: LauncherHit) {
        switch hit.kind {
        case .calculation(_, let answer):
            state.clipboard.copyTextToPasteboard(answer)
            state.closePanel()
        case .command(let cmd):
            runCommand(cmd)
        case .app(let app):
            state.launcher.openApp(app)
            state.closePanel()
        case .setting(let pane):
            state.audio.openSystemSettings(pane.url)
            state.closePanel()
        case .file(let file):
            state.launcher.openFile(file.path)
            state.closePanel()
        case .url(let urlStr), .webShortcut(_, let urlStr), .webSearch(_, let urlStr):
            if let url = URL(string: urlStr) {
                NSWorkspace.shared.open(url)
            }
            state.closePanel()
        }
    }

    private func runCommand(_ cmd: SmoothCommand) {
        switch cmd {
        case .startTimer(let mins, let focus):
            state.startTimer(minutes: mins, focus: focus)
            state.closePanel()
        case .setDarkMode(let wantDark):
            if state.isDarkPalette != wantDark {
                state.audio.toggleSystemDarkMode()
            }
            state.closePanel()
        case .takeScreenshot:
            state.closePanel()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                state.audio.takeInteractiveScreenshot()
            }
        case .pickColor:
            state.closePanel()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                state.audio.pickColor { picked in
                    Task { @MainActor in
                        state.clipboard.addColorFromPicker(picked)
                    }
                }
            }
        case .lockScreen:
            state.closePanel()
            state.audio.lockScreen()
        case .openClipboard:
            state.togglePanel(.clipboard)
        case .openQuickSettings:
            state.togglePanel(.quickSettings)
        case .openAILimits:
            state.togglePanel(.aiLimits)
        case .openSettings:
            state.togglePanel(.settings)
        }
    }
}
