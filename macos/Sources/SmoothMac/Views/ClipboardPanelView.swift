import AppKit
import SmoothCore
import SwiftUI

struct ClipboardPanelView: View {
    @ObservedObject var state: SmoothAppState
    @State private var searchQuery: String = ""
    @State private var selectedFilter: StashFilter = .all
    @State private var selectedID: UUID? = nil

    private var pal: SmoothPalette { state.palette }

    private var filteredItems: [StashItem] {
        state.clipboard.items.filter { $0.matches(filter: selectedFilter, query: searchQuery) }
    }

    private var pinnedItems: [StashItem] {
        filteredItems.filter(\.isPinned)
    }

    private var recentItems: [StashItem] {
        filteredItems.filter { !$0.isPinned }
    }

    private var selectedItem: StashItem? {
        if let id = selectedID, let found = filteredItems.first(where: { $0.id == id }) {
            return found
        }
        return filteredItems.first
    }

    var body: some View {
        VStack(spacing: 12) {
            topSearchAndFilters
            HStack(spacing: 12) {
                leftListPane
                    .frame(width: 280)
                rightPreviewPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            footerHints
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            selectedID = filteredItems.first?.id
        }
    }

    // MARK: - Top Bar

    private var topSearchAndFilters: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13))
                    .foregroundStyle(pal.dim.swiftUI)
                TextField("Search what you copied", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(pal.text.swiftUI)
                if !searchQuery.isEmpty {
                    Button { searchQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(pal.faint.swiftUI)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(pal.well.swiftUI))

            HStack(spacing: 3) {
                ForEach(StashFilter.allCases) { filter in
                    let active = selectedFilter == filter
                    Button {
                        selectedFilter = filter
                    } label: {
                        Text(filter.rawValue)
                            .font(.system(size: 12, weight: active ? .semibold : .medium))
                            .foregroundStyle(active ? pal.text.swiftUI : pal.dim.swiftUI)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(active ? pal.raised.swiftUI : Color.clear)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(pal.well.swiftUI))
        }
    }

    // MARK: - Left List

    private var leftListPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if !pinnedItems.isEmpty {
                    sectionHeader("Kept")
                    ForEach(pinnedItems) { item in
                        itemRow(item)
                    }
                }
                if !recentItems.isEmpty {
                    sectionHeader("Recent")
                    ForEach(recentItems) { item in
                        itemRow(item)
                    }
                }
                if filteredItems.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 24))
                            .foregroundStyle(pal.faint.swiftUI)
                        Text("No clipboard items")
                            .font(.system(size: 12.5))
                            .foregroundStyle(pal.dim.swiftUI)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
                }
            }
            .padding(.trailing, 4)
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(pal.dim.swiftUI)
            .padding(.leading, 4)
    }

    private func itemRow(_ item: StashItem) -> some View {
        let isSelected = selectedItem?.id == item.id
        return HStack(spacing: 10) {
            rowThumbnail(item)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(pal.text.swiftUI)
                    .lineLimit(1)
                Text(relativeTime(item.createdAt) + metadataSuffix(item))
                    .font(.system(size: 10.5))
                    .foregroundStyle(pal.dim.swiftUI)
                    .lineLimit(1)
            }
            Spacer()
            if item.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(pal.accent.swiftUI)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isSelected ? pal.card.swiftUI : Color.clear)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(isSelected ? pal.accent.swiftUI : Color.clear, lineWidth: 1.4)
                )
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            state.clipboard.pasteItem(item) { state.closePanel() }
        }
        .onTapGesture {
            selectedID = item.id
        }
    }

    @ViewBuilder
    private func rowThumbnail(_ item: StashItem) -> some View {
        switch item.kind {
        case .color:
            let col = item.hexColor.flatMap(SmoothColor.parseHex) ?? .defaultAccent
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(col.swiftUI)
                .frame(width: 34, height: 34)
        case .image:
            if let path = item.imagePath, let img = NSImage(contentsOfFile: path) {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                iconBox("photo.fill")
            }
        case .link:
            iconBox("link")
        case .file:
            iconBox("doc.fill")
        case .text:
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(pal.well.swiftUI)
                Text("AA")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(pal.dim.swiftUI)
            }
            .frame(width: 34, height: 34)
        }
    }

    private func iconBox(_ symbol: String) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(pal.well.swiftUI)
            Image(systemName: symbol)
                .font(.system(size: 14))
                .foregroundStyle(pal.dim.swiftUI)
        }
        .frame(width: 34, height: 34)
    }

    // MARK: - Right Preview Pane

    private var rightPreviewPane: some View {
        VStack(spacing: 12) {
            if let item = selectedItem {
                Spacer(minLength: 4)
                previewContent(for: item)
                Spacer(minLength: 4)

                Text(relativeTime(item.createdAt))
                    .font(.system(size: 11))
                    .foregroundStyle(pal.dim.swiftUI)

                HStack(spacing: 8) {
                    Button {
                        state.clipboard.pasteItem(item) { state.closePanel() }
                    } label: {
                        Text("Paste")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(pal.onAccent.swiftUI)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(pal.accent.swiftUI))
                    }
                    .buttonStyle(.plain)

                    actionIconButton("doc.on.doc", help: "Copy only") {
                        state.clipboard.copyToPasteboard(item)
                    }

                    if item.kind == .link, let url = URL(string: item.text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                        actionIconButton("globe", help: "Open link") {
                            NSWorkspace.shared.open(url)
                        }
                    }

                    actionIconButton(item.isPinned ? "pin.slash.fill" : "pin", help: item.isPinned ? "Unpin" : "Keep") {
                        state.clipboard.togglePin(item)
                    }

                    actionIconButton("trash", help: "Delete") {
                        state.clipboard.delete(item)
                    }
                }
            } else {
                Spacer()
                Text("Select an item to preview")
                    .font(.system(size: 13))
                    .foregroundStyle(pal.dim.swiftUI)
                Spacer()
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(pal.card.swiftUI))
    }

    @ViewBuilder
    private func previewContent(for item: StashItem) -> some View {
        switch item.kind {
        case .image:
            if let path = item.imagePath, let img = NSImage(contentsOfFile: path) {
                VStack(spacing: 8) {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxHeight: 210)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    if let w = item.imageWidth, let h = item.imageHeight {
                        Text("\(w) × \(h)")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(pal.dim.swiftUI)
                    }
                }
            }
        case .color:
            let col = item.hexColor.flatMap(SmoothColor.parseHex) ?? .defaultAccent
            VStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(col.swiftUI)
                    .frame(width: 88, height: 88)
                    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(pal.rim.swiftUI, lineWidth: 1))
                Text(col.hexString.uppercased())
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .foregroundStyle(pal.text.swiftUI)
            }
        case .link:
            VStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(pal.well.swiftUI)
                        .frame(width: 54, height: 54)
                    Image(systemName: "link")
                        .font(.system(size: 22))
                        .foregroundStyle(pal.dim.swiftUI)
                }
                Text(item.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(pal.text.swiftUI)
                    .multilineTextAlignment(.center)
                Text(item.text)
                    .font(.system(size: 12))
                    .foregroundStyle(pal.accent.swiftUI)
                    .lineLimit(3)
                    .multilineTextAlignment(.center)
            }
        case .file:
            VStack(alignment: .leading, spacing: 6) {
                ForEach(item.filePaths.prefix(6), id: \.self) { path in
                    HStack(spacing: 8) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                            .resizable()
                            .frame(width: 22, height: 22)
                        Text(URL(fileURLWithPath: path).lastPathComponent)
                            .font(.system(size: 12.5))
                            .foregroundStyle(pal.text.swiftUI)
                            .lineLimit(1)
                    }
                }
            }
        case .text:
            ScrollView {
                Text(item.text)
                    .font(.system(size: 13))
                    .foregroundStyle(pal.text.swiftUI)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(maxHeight: 220)
        }
    }

    private func actionIconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundStyle(pal.text.swiftUI)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(pal.well.swiftUI))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: - Footer

    private var footerHints: some View {
        HStack(spacing: 12) {
            keyHint("Double-click", "Paste")
            keyHint("Esc", "Close")
            Spacer()
            Text("\(filteredItems.count) items")
                .font(.system(size: 11.5))
                .foregroundStyle(pal.dim.swiftUI)
        }
    }

    private func keyHint(_ key: String, _ label: String) -> some View {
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

    private func metadataSuffix(_ item: StashItem) -> String {
        if let w = item.imageWidth, let h = item.imageHeight {
            return " · \(w) × \(h)"
        }
        if item.kind == .text {
            return " · \(item.text.count) chars"
        }
        return ""
    }

    private func relativeTime(_ date: Date) -> String {
        let secs = Int(state.now.timeIntervalSince(date))
        if secs < 60 { return "now" }
        let mins = secs / 60
        if mins < 60 { return "\(mins) min" }
        let hrs = mins / 60
        if hrs < 24 { return "\(hrs)h" }
        return "\(hrs / 24)d"
    }
}
