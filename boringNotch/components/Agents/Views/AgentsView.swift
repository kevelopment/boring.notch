//
//  AgentsView.swift
//  boringNotch
//
//  Flavor-agnostic Agents tab shell + closed-notch live activity router.
//  Designed for fast at-a-glance status triage and effortless mouse + trackpad navigation.
//

import AppKit
import Defaults
import SwiftUI

struct AgentsView: View {
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject var store = AgentStore.shared
    @Default(.agentFlavor) var flavor
    @Default(.agentNamingMode) var namingMode

    @State private var selectedFilter: AgentStatus? = nil
    @State private var selectedAgentID: String? = nil
    @State private var hoveredAgentID: String? = nil
    @State private var visibleIndex: Int = 0

    private var filteredAgents: [AgentSession] {
        let all = store.sortedAgents
        guard let selectedFilter else { return all }
        return all.filter { $0.status == selectedFilter }
    }

    private var selectedAgent: AgentSession? {
        guard let selectedAgentID else { return nil }
        return store.agents.first { $0.id == selectedAgentID }
    }

    private var hoveredAgent: AgentSession? {
        guard let hoveredAgentID else { return nil }
        return filteredAgents.first { $0.id == hoveredAgentID }
    }

    var body: some View {
        VStack(spacing: 8) {
            if let agent = selectedAgent {
                selectedAgentBar(agent)
            } else {
                headerBar
            }

            if store.agents.isEmpty {
                emptyState
            } else if filteredAgents.isEmpty {
                VStack(spacing: 6) {
                    Text("No \(selectedFilter?.label.lowercased() ?? "") agents")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                    Button("Show all") {
                        withAnimation(.smooth(duration: 0.2)) { selectedFilter = nil }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                agentStrip
            }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: filteredAgents.map(\.id)) { _, ids in
            if visibleIndex >= ids.count {
                visibleIndex = max(0, ids.count - 1)
            }
        }
    }

    // MARK: - Horizontal Menagerie Strip (Trackpad + Mouse Friendly)

    private var agentStrip: some View {
        ScrollViewReader { proxy in
            ZStack {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(filteredAgents) { agent in
                            AgentFlavorCard(
                                flavor: flavor,
                                agent: agent,
                                isSelected: selectedAgentID == agent.id,
                                isHovered: hoveredAgentID == agent.id
                            )
                            .id(agent.id)
                            .onTapGesture { handleTap(agent) }
                            .contextMenu {
                                if agent.status == .unread || agent.status == .asking {
                                    Button("Acknowledge") { store.setStatus(id: agent.id, status: .sleeping) }
                                }
                                Button(agent.status == .parked ? "Unpark" : "Park") {
                                    store.setStatus(id: agent.id, status: agent.status == .parked ? .sleeping : .parked)
                                }
                                if let cwd = agent.cwd, FileManager.default.fileExists(atPath: cwd) {
                                    Button("Open folder") { store.openFolder(agent) }
                                }
                                Divider()
                                Button("Dismiss", role: .destructive) {
                                    if selectedAgentID == agent.id { selectedAgentID = nil }
                                    store.remove(id: agent.id)
                                }
                            }
                            .onHover { hovering in
                                withAnimation(.easeOut(duration: 0.14)) {
                                    hoveredAgentID = hovering ? agent.id : (hoveredAgentID == agent.id ? nil : hoveredAgentID)
                                }
                                if hovering {
                                    NSCursor.pointingHand.push()
                                } else {
                                    NSCursor.pop()
                                }
                            }
                        }
                    }
                    .padding(.horizontal, filteredAgents.count > 4 ? 22 : 2)
                    .padding(.vertical, 2)
                    .animation(.spring(response: 0.32, dampingFraction: 0.85), value: filteredAgents.map(\.id))
                }
                .mask(edgeFadeMask(enabled: filteredAgents.count > 4))

                // Subtle left/right nudge controls for mouse users when list overflows
                if filteredAgents.count > 4 {
                    HStack {
                        scrollButton(systemImage: "chevron.left") {
                            let target = max(0, visibleIndex - 2)
                            visibleIndex = target
                            withAnimation(.smooth(duration: 0.25)) {
                                proxy.scrollTo(filteredAgents[target].id, anchor: .leading)
                            }
                        }
                        Spacer()
                        scrollButton(systemImage: "chevron.right") {
                            let target = min(filteredAgents.count - 1, visibleIndex + 2)
                            visibleIndex = target
                            withAnimation(.smooth(duration: 0.25)) {
                                proxy.scrollTo(filteredAgents[target].id, anchor: .trailing)
                            }
                        }
                    }
                }
            }
        }
    }

    private func scrollButton(systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 20, height: 42)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.black.opacity(0.75))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7)
                        )
                )
        }
        .buttonStyle(.plain)
    }

    private func edgeFadeMask(enabled: Bool) -> some View {
        LinearGradient(
            stops: enabled
                ? [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black, location: 0.045),
                    .init(color: .black, location: 0.955),
                    .init(color: .clear, location: 1.0),
                ]
                : [.init(color: .black, location: 0.0), .init(color: .black, location: 1.0)],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private func handleTap(_ agent: AgentSession) {
        if store.focus(agent) {
            vm.close()
            return
        }
        withAnimation(.smooth(duration: 0.18)) {
            selectedAgentID = (selectedAgentID == agent.id) ? nil : agent.id
        }
    }

    // MARK: - Selected Agent Action Bar

    private func selectedAgentBar(_ agent: AgentSession) -> some View {
        HStack(spacing: 6) {
            Button {
                withAnimation(.smooth(duration: 0.18)) { selectedAgentID = nil }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Color.white.opacity(0.1)))
            }
            .buttonStyle(.plain)

            Text(agent.resolvedTitle(mode: namingMode))
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white)

            Text("·")
                .foregroundStyle(.gray)

            Text(agent.displaySubtitle)
                .font(.system(size: 10.5, weight: .regular, design: .rounded))
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 4)

            if agent.status == .asking || agent.status == .unread {
                actionChip(title: "Ack", icon: "checkmark", tint: agent.status.accentColor) {
                    store.setStatus(id: agent.id, status: .sleeping)
                }
            }

            if let cwd = agent.cwd, FileManager.default.fileExists(atPath: cwd) {
                actionChip(title: "Folder", icon: "folder") {
                    store.openFolder(agent)
                }
            }

            actionChip(
                title: agent.status == .parked ? "Wake" : "Park",
                icon: agent.status == .parked ? "play.fill" : "pause.fill"
            ) {
                store.setStatus(id: agent.id, status: agent.status == .parked ? .sleeping : .parked)
            }

            actionChip(title: "Dismiss", icon: "xmark", tint: .red.opacity(0.85)) {
                withAnimation(.smooth(duration: 0.18)) {
                    selectedAgentID = nil
                    store.remove(id: agent.id)
                }
            }
        }
    }

    private func actionChip(title: String, icon: String, tint: Color = .white.opacity(0.85), action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 9, weight: .bold))
                Text(title)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.white.opacity(0.1)))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Header Bar (Filters + Hover Context + Flavor Toggle)

    private var headerBar: some View {
        HStack(spacing: 6) {
            if !store.agents.isEmpty {
                filterPill(title: "All", count: store.agents.count, color: .white, status: nil)

                ForEach(AgentStatus.allCases) { status in
                    let count = store.count(for: status)
                    if count > 0 {
                        filterPill(
                            title: status.shortBadge ?? "●",
                            count: count,
                            color: status.accentColor,
                            status: status
                        )
                    }
                }
            } else {
                HStack(spacing: 5) {
                    Circle()
                        .fill(AgentHTTPServer.shared.isRunning ? Color.green.opacity(0.85) : Color.gray.opacity(0.6))
                        .frame(width: 6, height: 6)
                    Text("127.0.0.1:\(AgentHTTPServer.shared.port)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.gray)
                }
            }

            Spacer(minLength: 8)

            // Contextual hover detail on the right — zero layout shift
            if let hovered = hoveredAgent {
                Text(hovered.displaySubtitle)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .transition(.opacity)
            }
        }
    }

    private func filterPill(title: String, count: Int, color: Color, status: AgentStatus?) -> some View {
        let isSelected = selectedFilter == status
        return Button {
            withAnimation(.smooth(duration: 0.18)) {
                selectedFilter = (selectedFilter == status) ? nil : status
            }
        } label: {
            HStack(spacing: 3) {
                Text(title)
                    .foregroundStyle(status == nil ? (isSelected ? .black : .white.opacity(0.8)) : color)
                Text("\(count)")
                    .foregroundStyle(isSelected ? .black.opacity(0.85) : .white.opacity(0.8))
            }
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(isSelected ? Color.white.opacity(0.9) : Color.white.opacity(0.08))
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Empty State

    private var emptyState: some View {
        HStack(spacing: 14) {
            PetSpriteView(pet: nil, pose: .idle, frame: 0, size: 52)
                .opacity(0.9)

            VStack(alignment: .leading, spacing: 4) {
                Text("No active agents")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)

                Text("POST status events to http://127.0.0.1:\(AgentHTTPServer.shared.port)/agents/<id>")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.gray)
                    .lineLimit(1)

                Button {
                    let cmd = """
                    curl -s -X POST http://127.0.0.1:\(AgentHTTPServer.shared.port)/agents/test \\
                      -H 'Content-Type: application/json' \\
                      -d '{"name":"my-repo","status":"asking","summary":"Need approval"}'
                    """
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(cmd, forType: .string)
                } label: {
                    Label("Copy curl", systemImage: "doc.on.doc")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(0.1)))
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Closed-Notch Live Activity

struct AgentsLiveActivityView: View {
    @ObservedObject var store = AgentStore.shared
    @Default(.agentFlavor) var flavor
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    let screenUUID: String?

    var body: some View {
        if let agent = store.closedNotchAttentionAgent {
            AgentFlavorClosedNotch(
                flavor: flavor,
                agent: agent,
                attentionCount: store.closedNotchAttentionCount,
                notchWidth: notchWidth,
                notchHeight: notchHeight,
                screenUUID: screenUUID
            )
        }
    }
}
