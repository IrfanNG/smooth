import AppKit
import SmoothCore
import SwiftUI

struct RexAgentsView: View {
    @ObservedObject var state: SmoothAppState
    @State private var copiedHook = false

    private var pal: SmoothPalette { state.palette }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "terminal.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(pal.accent.swiftUI)
                    Text("Rex Terminal Agents")
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(pal.text.swiftUI)
                }
                Spacer()
                Button {
                    state.rex.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(pal.dim.swiftUI)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(pal.card.swiftUI))
                }
                .buttonStyle(.plain)
                .help("Refresh Rex panes")
            }

            if state.rex.blocks.isEmpty {
                emptyRexCard
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(state.rex.blocks) { block in
                            blockRow(block)
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                Button {
                    state.rex.focusRex()
                    state.closePanel()
                } label: {
                    Text("Open Rex Terminal")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(pal.onAccent.swiftUI)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(pal.accent.swiftUI))
                }
                .buttonStyle(.plain)

                Button {
                    if state.rex.installLuaHookIfNeeded() {
                        copiedHook = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                            copiedHook = false
                        }
                    }
                } label: {
                    Text(copiedHook ? "Hook Installed!" : "Install Rex Hook")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(pal.text.swiftUI)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(pal.card.swiftUI))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            state.rex.refresh()
        }
    }

    private var emptyRexCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(state.rex.isRexAvailable ? "No active Rex panes reporting status" : "Rex Terminal not running")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(pal.text.swiftUI)
            Text("Smooth tracks AI coding agents inside Rex Terminal automatically via `rex ls --json` (OSC 7501 program status) and instant Lua hook updates.")
                .font(.system(size: 12))
                .foregroundStyle(pal.dim.swiftUI)
            Text("Click “Copy init.lua Hook” below to paste instant agent alerts into ~/.config/rex/init.lua.")
                .font(.system(size: 11.5))
                .foregroundStyle(pal.faint.swiftUI)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(pal.card.swiftUI))
    }

    private func blockRow(_ block: RexAgentBlock) -> some View {
        Button {
            state.rex.focusRex(blockID: block.id, hostLabel: block.hostLabel)
            state.closePanel()
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(phaseColor(block.phase))
                    .frame(width: 9, height: 9)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(block.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(pal.text.swiftUI)
                            .lineLimit(1)
                        if !block.sessionName.isEmpty {
                            Text(block.sessionName)
                                .font(.system(size: 10.5))
                                .foregroundStyle(pal.faint.swiftUI)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(pal.well.swiftUI))
                        }
                    }
                    Text(block.detail.isEmpty ? block.hostLabel : block.detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(pal.dim.swiftUI)
                        .lineLimit(1)
                }

                Spacer()

                Text(block.phase.label)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(phaseColor(block.phase))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(pal.card.swiftUI))
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func phaseColor(_ phase: RexAgentPhase) -> Color {
        switch phase {
        case .working: return pal.accent.swiftUI
        case .needsInput: return pal.warn.swiftUI
        case .done: return pal.good.swiftUI
        case .failed: return pal.bad.swiftUI
        case .idle: return pal.faint.swiftUI
        }
    }
}
