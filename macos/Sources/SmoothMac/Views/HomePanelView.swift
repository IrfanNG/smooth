import AppKit
import SmoothCore
import SwiftUI

struct HomePanelView: View {
    @ObservedObject var state: SmoothAppState
    @State private var selectedTab: HomeTab = .stash
    @State private var newTodoText: String = ""
    @State private var quickEventText: String = ""
    @State private var selectedDayKey: String = CalendarEventItem.dayKey(for: Date())

    enum HomeTab: String, CaseIterable, Identifiable {
        case stash = "Stash"
        case todo = "To do"
        case events = "Schedule"
        var id: String { rawValue }
    }

    private var pal: SmoothPalette { state.palette }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerRow
            nowPlayingCard
            timerRow
            segmentedTabs
            tabContent
            Divider().overlay(pal.line.swiftUI)
            weekCalendarSection
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Header

    private var headerRow: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(greetingPhrase), \(state.config.userName)")
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(pal.text.swiftUI)
                Text(formattedFullDate)
                    .font(.system(size: 12))
                    .foregroundStyle(pal.dim.swiftUI)
            }
            Spacer()
            HStack(spacing: 10) {
                Text(formattedClock)
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(pal.text.swiftUI)
                    .monospacedDigit()
                Button {
                    state.togglePanel(.settings)
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 13.5))
                        .foregroundStyle(pal.dim.swiftUI)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(pal.card.swiftUI))
                }
                .buttonStyle(.plain)
                .help("Settings")
            }
        }
    }

    // MARK: - Now Playing

    private var nowPlayingCard: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [pal.accent.alpha(0.55).swiftUI, pal.card.swiftUI],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: state.media.nowPlaying?.isPlaying == true ? "waveform" : "music.note")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(pal.text.swiftUI)
            }
            .frame(width: 56, height: 56)

            VStack(alignment: .leading, spacing: 6) {
                if let track = state.media.nowPlaying {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(pal.text.swiftUI)
                            .lineLimit(1)
                        Text(track.artist.isEmpty ? track.appName : track.artist)
                            .font(.system(size: 11.5))
                            .foregroundStyle(pal.dim.swiftUI)
                            .lineLimit(1)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(pal.track.swiftUI).frame(height: 3.5)
                            Capsule().fill(pal.accent.swiftUI)
                                .frame(width: geo.size.width * CGFloat(track.progress), height: 3.5)
                        }
                    }
                    .frame(height: 4)
                } else {
                    Text("Nothing playing")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(pal.text.swiftUI)
                    Text("Open Spotify or Apple Music to control playback")
                        .font(.system(size: 11))
                        .foregroundStyle(pal.dim.swiftUI)
                        .lineLimit(1)
                }

                HStack(spacing: 18) {
                    Spacer()
                    Button { state.media.previousTrack() } label: {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(pal.dim.swiftUI)
                    }
                    .buttonStyle(.plain)

                    Button { state.media.playPause() } label: {
                        Image(systemName: state.media.nowPlaying?.isPlaying == true ? "pause.fill" : "play.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(pal.onAccent.swiftUI)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(pal.text.swiftUI))
                    }
                    .buttonStyle(.plain)

                    Button { state.media.nextTrack() } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(pal.dim.swiftUI)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(pal.card.swiftUI))
    }

    // MARK: - Timer & Focus 25

    private var timerRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "timer")
                    .font(.system(size: 12.5))
                    .foregroundStyle(pal.dim.swiftUI)
                if state.timerState.remainingSeconds > 0 {
                    Text(state.timerState.formattedRemaining)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(pal.text.swiftUI)
                        .monospacedDigit()
                } else {
                    Text("Timer")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(pal.dim.swiftUI)
                }
            }

            Spacer()

            if state.timerState.remainingSeconds > 0 {
                Button {
                    state.toggleTimerPause()
                } label: {
                    Text(state.timerState.isRunning ? "Pause" : "Resume")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(pal.text.swiftUI)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(pal.raised.swiftUI))
                }
                .buttonStyle(.plain)

                Button {
                    state.stopTimer()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(pal.dim.swiftUI)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(pal.card.swiftUI))
                }
                .buttonStyle(.plain)
            } else {
                timerChip("5 min") { state.startTimer(minutes: 5) }
                timerChip("15 min") { state.startTimer(minutes: 15) }
                Button {
                    state.startTimer(minutes: 25, focus: true)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "scope")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Focus 25")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(pal.onAccent.swiftUI)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(pal.accent.swiftUI))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(pal.card.swiftUI))
    }

    private func timerChip(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(pal.text.swiftUI)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(pal.well.swiftUI))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Segmented Tabs

    private var segmentedTabs: some View {
        HStack(spacing: 4) {
            ForEach(HomeTab.allCases) { tab in
                let active = selectedTab == tab
                Button {
                    withAnimation(state.motion.feedbackAnimation) {
                        selectedTab = tab
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(tab.rawValue)
                            .font(.system(size: 12, weight: active ? .semibold : .medium))
                        if tab == .todo {
                            let openCount = state.todos.filter { !$0.isDone }.count
                            if openCount > 0 {
                                Text("\(openCount)")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(pal.dim.swiftUI)
                            }
                        }
                    }
                    .foregroundStyle(active ? pal.text.swiftUI : pal.dim.swiftUI)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(active ? pal.raised.swiftUI : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(pal.well.swiftUI))
    }

    // MARK: - Tab Content

    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .stash:
            stashListView
        case .todo:
            todoListView
        case .events:
            allEventsListView
        }
    }

    private var stashListView: some View {
        VStack(alignment: .leading, spacing: 6) {
            if state.clipboard.items.isEmpty {
                Text("Nothing copied yet. Copy text, links, colours, files, or screenshots and they appear here.")
                    .font(.system(size: 12))
                    .foregroundStyle(pal.dim.swiftUI)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .center)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(state.clipboard.items.prefix(6)) { item in
                            HStack(spacing: 10) {
                                stashLeadingIcon(item)
                                Text(item.title)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(pal.text.swiftUI)
                                    .lineLimit(1)
                                Spacer()
                                if item.isPinned {
                                    Image(systemName: "pin.fill")
                                        .font(.system(size: 10))
                                        .foregroundStyle(pal.accent.swiftUI)
                                }
                                Button {
                                    state.clipboard.delete(item)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 10))
                                        .foregroundStyle(pal.faint.swiftUI)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(pal.card.swiftUI))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                state.clipboard.copyToPasteboard(item)
                            }
                        }
                    }
                }
                .frame(height: 138)
            }

            HStack {
                Spacer()
                Button {
                    state.togglePanel(.clipboard)
                } label: {
                    Text("Open full Clipboard (⌥V) →")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(pal.accent.swiftUI)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func stashLeadingIcon(_ item: StashItem) -> some View {
        switch item.kind {
        case .color:
            let col = item.hexColor.flatMap(SmoothColor.parseHex) ?? .defaultAccent
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(col.swiftUI)
                .frame(width: 20, height: 20)
        case .link:
            Image(systemName: "link")
                .font(.system(size: 12))
                .foregroundStyle(pal.accent.swiftUI)
                .frame(width: 20)
        case .file:
            Image(systemName: "doc.fill")
                .font(.system(size: 12))
                .foregroundStyle(pal.dim.swiftUI)
                .frame(width: 20)
        case .image:
            Image(systemName: "photo.fill")
                .font(.system(size: 12))
                .foregroundStyle(pal.accent.swiftUI)
                .frame(width: 20)
        case .text:
            Text("Aa")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(pal.dim.swiftUI)
                .frame(width: 20)
        }
    }

    private var todoListView: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                TextField("Add a to-do…", text: $newTodoText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(pal.text.swiftUI)
                    .onSubmit {
                        state.addTodo(newTodoText)
                        newTodoText = ""
                    }
                if !newTodoText.isEmpty {
                    Button("Add") {
                        state.addTodo(newTodoText)
                        newTodoText = ""
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(pal.accent.swiftUI)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(pal.well.swiftUI))

            ScrollView {
                VStack(spacing: 5) {
                    ForEach(state.todos) { item in
                        HStack(spacing: 9) {
                            Button {
                                state.toggleTodo(item)
                            } label: {
                                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 14))
                                    .foregroundStyle(item.isDone ? pal.good.swiftUI : pal.dim.swiftUI)
                            }
                            .buttonStyle(.plain)

                            Text(item.title)
                                .font(.system(size: 12.5))
                                .strikethrough(item.isDone)
                                .foregroundStyle(item.isDone ? pal.faint.swiftUI : pal.text.swiftUI)
                                .lineLimit(1)
                            Spacer()
                            Button {
                                state.deleteTodo(item)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10))
                                    .foregroundStyle(pal.faint.swiftUI)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(pal.card.swiftUI))
                    }
                }
            }
            .frame(height: 118)
        }
    }

    private var allEventsListView: some View {
        ScrollView {
            VStack(spacing: 5) {
                if state.events.isEmpty {
                    Text("No upcoming events. Add one below like “Dentist tomorrow 3pm”.")
                        .font(.system(size: 12))
                        .foregroundStyle(pal.dim.swiftUI)
                        .padding(.vertical, 24)
                } else {
                    ForEach(state.events) { ev in
                        HStack(spacing: 10) {
                            Text(ev.dayKey)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(pal.dim.swiftUI)
                            Text(ev.formattedTime)
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(pal.accent.swiftUI)
                            Text(ev.title)
                                .font(.system(size: 12.5))
                                .foregroundStyle(pal.text.swiftUI)
                                .lineLimit(1)
                            Spacer()
                            Button {
                                state.deleteEvent(ev)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10))
                                    .foregroundStyle(pal.faint.swiftUI)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(pal.card.swiftUI))
                    }
                }
            }
        }
        .frame(height: 156)
    }

    // MARK: - Week Calendar + Quick Add

    private var weekCalendarSection: some View {
        let weekDates = currentWeekDates()
        let dayEvents = state.events.filter { $0.dayKey == selectedDayKey }

        return VStack(alignment: .leading, spacing: 10) {
            Text(monthYearLabel)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(pal.text.swiftUI)

            HStack(spacing: 6) {
                ForEach(weekDates, id: \.self) { date in
                    let key = CalendarEventItem.dayKey(for: date)
                    let isSelected = key == selectedDayKey
                    let hasEvents = state.events.contains { $0.dayKey == key }

                    Button {
                        selectedDayKey = key
                    } label: {
                        VStack(spacing: 4) {
                            Text(shortWeekday(date))
                                .font(.system(size: 10.5))
                                .foregroundStyle(isSelected ? pal.onAccent.swiftUI : pal.dim.swiftUI)
                            Text("\(Calendar.current.component(.day, from: date))")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(isSelected ? pal.onAccent.swiftUI : pal.text.swiftUI)
                            Circle()
                                .fill(hasEvents ? (isSelected ? pal.onAccent.swiftUI : pal.accent.swiftUI) : Color.clear)
                                .frame(width: 4, height: 4)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(isSelected ? pal.accent.swiftUI : Color.clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            if !dayEvents.isEmpty {
                VStack(spacing: 4) {
                    ForEach(dayEvents.prefix(3)) { ev in
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(pal.accent.swiftUI)
                                .frame(width: 3, height: 18)
                            Text(ev.formattedTime)
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(pal.dim.swiftUI)
                            Text(ev.title)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(pal.text.swiftUI)
                                .lineLimit(1)
                            Spacer()
                            Button { state.deleteEvent(ev) } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10))
                                    .foregroundStyle(pal.faint.swiftUI)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(pal.card.swiftUI))
                    }
                }
            }

            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(pal.dim.swiftUI)
                TextField("Add to today: lunch 13:00", text: $quickEventText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(pal.text.swiftUI)
                    .onSubmit {
                        state.quickAddEvent(quickEventText)
                        quickEventText = ""
                    }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(pal.well.swiftUI))
        }
    }

    // MARK: - Helpers

    private var greetingPhrase: String {
        let hour = Calendar.current.component(.hour, from: state.now)
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<18: return "Good afternoon"
        default: return "Good evening"
        }
    }

    private var formattedFullDate: String {
        let df = DateFormatter()
        df.dateFormat = "EEEE, MMM d"
        return df.string(from: state.now)
    }

    private var formattedClock: String {
        let df = DateFormatter()
        df.dateFormat = state.config.show24HourClock ? "HH:mm" : "h:mm"
        return df.string(from: state.now)
    }

    private var monthYearLabel: String {
        let df = DateFormatter()
        df.dateFormat = "MMMM yyyy"
        return df.string(from: state.now)
    }

    private func shortWeekday(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "EEE"
        return df.string(from: date)
    }

    private func currentWeekDates() -> [Date] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: state.now)
        let weekday = cal.component(.weekday, from: today)
        let offsetFromMonday = (weekday + 5) % 7
        guard let monday = cal.date(byAdding: .day, value: -offsetFromMonday, to: today) else {
            return [today]
        }
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: monday) }
    }
}
