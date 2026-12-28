import AppKit
import SmoothCore
import SwiftUI

struct WindowSwitcherView: View {
    @ObservedObject var state: SmoothAppState
    @State private var filterText: String = ""
    @State private var selectedIndex: Int = 0
    @FocusState private var filterFocused: Bool

    private var pal: SmoothPalette { state.palette }

    private var filteredWindows: [LiveWindowItem] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return state.switcher.windows }
        return state.switcher.windows
            .compactMap { win -> (Int, LiveWindowItem)? in
                let best = max(
                    SmoothSearch.score(query: q, name: win.displayTitle) ?? Int.min,
                    SmoothSearch.score(query: q, name: win.ownerName) ?? Int.min
                )
                return best > Int.min ? (best, win) : nil
            }
            .sorted { $0.0 > $1.0 }
            .map(\.1)
    }

    private var columnsCount: Int {
        let n = max(filteredWindows.count, 1)
        switch n {
        case 1: return 1
        case 2: return 2
        case 3, 5, 6: return 3
        default: return 4
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            topFilterBar

            if !state.switcher.hasScreenRecordingPermission && !filteredWindows.isEmpty {
                permissionBanner
            }

            if filteredWindows.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "macwindow")
                        .font(.system(size: 32))
                        .foregroundStyle(pal.faint.swiftUI)
                    Text(filterText.isEmpty ? "No open windows" : "No matching windows")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(pal.dim.swiftUI)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columnsCount),
                        spacing: 12
                    ) {
                        ForEach(Array(filteredWindows.enumerated()), id: \.element.id) { idx, win in
                            windowCard(win, index: idx)
                        }
                    }
                    .padding(4)
                }
            }

            footerHints
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            state.switcher.refreshWindows()
            selectedIndex = filteredWindows.count > 1 ? 1 : 0
            filterFocused = true
        }
        .onChange(of: filterText) { _, _ in
            selectedIndex = 0
        }
        .onKeyPress(.rightArrow) {
            guard !filteredWindows.isEmpty else { return .ignored }
            selectedIndex = (selectedIndex + 1) % filteredWindows.count
            return .handled
        }
        .onKeyPress(.leftArrow) {
            guard !filteredWindows.isEmpty else { return .ignored }
            selectedIndex = (selectedIndex - 1 + filteredWindows.count) % filteredWindows.count
            return .handled
        }
        .onKeyPress(.tab) {
            guard !filteredWindows.isEmpty else { return .ignored }
            selectedIndex = (selectedIndex + 1) % filteredWindows.count
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "123456789")) { press in
            guard filterText.isEmpty,
                  let digit = Int(press.characters),
                  let win = filteredWindows[safe: digit - 1]
            else { return .ignored }
            focusAndClose(win)
            return .handled
        }
    }

    // MARK: - Filter Header

    private var topFilterBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13))
                    .foregroundStyle(pal.dim.swiftUI)
                TextField("Type to filter open windows, or press 1–9…", text: $filterText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(pal.text.swiftUI)
                    .focused($filterFocused)
                    .onSubmit {
                        if let win = filteredWindows[safe: selectedIndex] {
                            focusAndClose(win)
                        }
                    }
                if !filterText.isEmpty {
                    Button { filterText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(pal.faint.swiftUI)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(pal.well.swiftUI))

            Button {
                state.switcher.refreshWindows()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(pal.dim.swiftUI)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(pal.card.swiftUI))
            }
            .buttonStyle(.plain)
            .help("Refresh windows")
        }
    }

    private var permissionBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "eye.fill")
                .font(.system(size: 12))
                .foregroundStyle(pal.accent.swiftUI)
            Text("Enable Screen Recording in macOS Privacy settings to show live window thumbnails.")
                .font(.system(size: 11.5))
                .foregroundStyle(pal.dim.swiftUI)
            Spacer()
            Button("Enable") {
                state.switcher.requestScreenRecordingPermission()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(pal.onAccent.swiftUI)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(pal.accent.swiftUI))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(pal.card.swiftUI))
    }

    // MARK: - Window Card

    private func windowCard(_ win: LiveWindowItem, index: Int) -> some View {
        let isSelected = index == selectedIndex
        let thumb = state.switcher.thumbnails[win.id]

        return VStack(spacing: 7) {
            HStack(spacing: 7) {
                Image(nsImage: state.switcher.appIcon(for: win))
                    .resizable()
                    .frame(width: 17, height: 17)

                Text(win.displayTitle)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? pal.text.swiftUI : pal.dim.swiftUI)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if index < 9 {
                    Text("\(index + 1)")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(pal.faint.swiftUI)
                        .frame(width: 18, height: 18)
                        .background(RoundedRectangle(cornerRadius: 5).fill(pal.well.swiftUI))
                }

                Button {
                    state.switcher.closeWindow(win)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(pal.faint.swiftUI)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .help("Close window")
            }

            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(pal.card.swiftUI)

                if let thumb {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(height: 132)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                } else {
                    VStack(spacing: 8) {
                        Image(nsImage: state.switcher.appIcon(for: win))
                            .resizable()
                            .frame(width: 44, height: 44)
                        Text(win.ownerName)
                            .font(.system(size: 11))
                            .foregroundStyle(pal.dim.swiftUI)
                    }
                }
            }
            .frame(height: 132)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(isSelected ? pal.card.swiftUI : pal.well.swiftUI.opacity(0.6))
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(isSelected ? pal.accent.swiftUI : Color.clear, lineWidth: 1.8)
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            focusAndClose(win)
        }
    }

    private func focusAndClose(_ win: LiveWindowItem) {
        state.closePanel()
        state.switcher.focus(win)
    }

    private var footerHints: some View {
        HStack(spacing: 12) {
            hintChip("Enter / Click", "Switch")
            hintChip("Tab / ← →", "Cycle")
            hintChip("Esc", "Close")
            Spacer()
            Text("\(filteredWindows.count) windows")
                .font(.system(size: 11))
                .foregroundStyle(pal.dim.swiftUI)
        }
    }

    private func hintChip(_ key: String, _ label: String) -> some View {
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
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
