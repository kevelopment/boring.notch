//
//  AgentFlavor.swift
//  boringNotch
//
//  Pluggable visual flavors for the Agents tab (open cards + closed-notch live activity).
//

import Defaults
import SwiftUI

enum AgentFlavorID: String, CaseIterable, Identifiable, Defaults.Serializable {
    case menagerie

    var id: String { rawValue }

    var label: String {
        switch self {
        case .menagerie: return "Menagerie"
        }
    }

    var icon: String {
        switch self {
        case .menagerie: return "pawprint.fill"
        }
    }
}

enum AgentNamingMode: String, CaseIterable, Identifiable, Defaults.Serializable {
    case smart
    case petOnly
    case sessionOnly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .smart: return "Smart (pet name, then session title)"
        case .petOnly: return "Always pet name"
        case .sessionOnly: return "Session / folder name"
        }
    }

    var description: String {
        switch self {
        case .smart: return "Assigns a random pet name to new/generic sessions (like ~/Developer) and updates once the session has a real title."
        case .petOnly: return "Always displays the pet's rolled name (e.g. Mochi, Noodle) with task context in the subtitle."
        case .sessionOnly: return "Always displays the incoming session or directory name."
        }
    }
}

extension Defaults.Keys {
    static let agentFlavor = Key<AgentFlavorID>("agentFlavor", default: .menagerie)
    static let agentNamingMode = Key<AgentNamingMode>("agentNamingMode", default: .smart)
    static let showAgentOrigin = Key<Bool>("showAgentOrigin", default: true)
    static let showAgentsClosedNotch = Key<Bool>("showAgentsClosedNotch", default: true)
}

// MARK: - Flavor Router Views

struct AgentFlavorCard: View {
    let flavor: AgentFlavorID
    let agent: AgentSession
    let isSelected: Bool
    let isHovered: Bool

    var body: some View {
        switch flavor {
        case .menagerie:
            MenagerieCardView(agent: agent, isSelected: isSelected, isHovered: isHovered)
        }
    }
}

struct AgentFlavorClosedNotch: View {
    let flavor: AgentFlavorID
    let agent: AgentSession
    let attentionCount: Int
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    let screenUUID: String?

    var body: some View {
        switch flavor {
        case .menagerie:
            MenagerieClosedNotchView(
                agent: agent,
                attentionCount: attentionCount,
                notchWidth: notchWidth,
                notchHeight: notchHeight,
                screenUUID: screenUUID
            )
        }
    }
}

// MARK: - Flavor 1: Menagerie (24x24 pixel pets)

private struct AnimatedPetSprite: View {
    let pet: PetDescriptor
    let status: AgentStatus
    let size: CGFloat

    private var shouldAnimate: Bool {
        status == .working || status == .asking || status == .unread
    }

    var body: some View {
        if shouldAnimate {
            TimelineView(.periodic(from: .now, by: 0.45)) { context in
                let frame = Int(context.date.timeIntervalSinceReferenceDate / 0.45) % 2
                PetSpriteView(pet: pet, pose: status.pose, frame: frame, size: size)
            }
        } else {
            PetSpriteView(pet: pet, pose: status.pose, frame: 0, size: size)
        }
    }
}

private struct MenagerieCardView: View {
    let agent: AgentSession
    let isSelected: Bool
    let isHovered: Bool
    @Default(.agentNamingMode) var namingMode
    @Default(.showAgentOrigin) var showOrigin

    private var isParked: Bool { agent.status == .parked }

    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .topTrailing) {
                AnimatedPetSprite(pet: agent.pet, status: agent.status, size: 46)
                    .opacity(isParked ? 0.55 : 1.0)
                    .saturation(isParked ? 0.5 : 1.0)
                    .padding(.top, 2)

                AgentStatusBubble(status: agent.status)
                    .offset(x: 8, y: -2)
            }
            .frame(width: 60, height: 48)

            Text(agent.resolvedTitle(mode: namingMode))
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(isParked ? .white.opacity(0.55) : .white)
                .lineLimit(1)
                .truncationMode(.tail)

            if showOrigin {
                Text(agent.originLabel)
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(isParked ? 0.35 : 0.6))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .frame(width: 116, height: 98)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(cardBackground(agent: agent, isSelected: isSelected, isHovered: isHovered))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    cardBorder(agent: agent, isSelected: isSelected, isHovered: isHovered),
                    lineWidth: (isSelected || agent.status.needsAttention) ? 1.4 : 0.8
                )
        )
        .scaleEffect(isHovered ? 1.03 : 1.0)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

func agentsRightWingWidth(for attentionCount: Int) -> CGFloat {
    attentionCount > 1 ? 56 : 44
}

struct AgentsClosedWingPill: View {
    let agent: AgentSession
    let attentionCount: Int
    let notchHeight: CGFloat

    var body: some View {
        let iconSize = max(16, notchHeight - 10)
        HStack(spacing: 3) {
            PetSpriteView(pet: agent.pet, pose: agent.status.pose, frame: 0, size: iconSize)
                .frame(width: iconSize, height: iconSize)

            Image(systemName: agent.status == .asking ? "questionmark.bubble" : "exclamationmark.bubble")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(agent.status.accentColor)

            if attentionCount > 1 {
                Text("\(attentionCount)")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
        .padding(.leading, 2)
        .padding(.trailing, 4)
        .frame(width: agentsRightWingWidth(for: attentionCount), height: notchHeight, alignment: .center)
        .contentShape(Rectangle())
        .onTapGesture {
            _ = AgentStore.shared.focus(agent)
        }
    }
}

private struct MenagerieClosedNotchView: View {
    let agent: AgentSession
    let attentionCount: Int
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    let screenUUID: String?

    private var hasPhysicalNotch: Bool {
        let uuid = screenUUID ?? BoringViewCoordinator.shared.selectedScreenUUID
        return (NSScreen.screen(withUUID: uuid)?.safeAreaInsets.top ?? 0) > 0
    }

    var body: some View {
        if hasPhysicalNotch {
            HStack(spacing: 0) {
                Rectangle()
                    .fill(.black)
                    .frame(width: notchWidth)

                AgentsClosedWingPill(
                    agent: agent,
                    attentionCount: attentionCount,
                    notchHeight: notchHeight
                )
            }
            .frame(height: notchHeight, alignment: .center)
        } else {
            AgentsClosedWingPill(
                agent: agent,
                attentionCount: attentionCount,
                notchHeight: notchHeight
            )
            .frame(width: notchWidth, height: notchHeight, alignment: .center)
        }
    }
}



// MARK: - Shared Card Styling

private struct AgentStatusBubble: View {
    let status: AgentStatus

    var body: some View {
        switch status {
        case .asking:
            Image(systemName: "questionmark.bubble")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(status.accentColor)
                .shadow(color: status.accentColor.opacity(0.35), radius: 2)
        case .unread:
            Image(systemName: "exclamationmark.bubble")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(status.accentColor)
                .shadow(color: status.accentColor.opacity(0.35), radius: 2)
        case .working:
            Circle()
                .fill(status.accentColor)
                .frame(width: 7, height: 7)
                .shadow(color: status.accentColor.opacity(0.6), radius: 3)
                .padding(3)
        case .sleeping:
            Text("z")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(status.accentColor.opacity(0.85))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Capsule().fill(Color.white.opacity(0.08)))
        case .parked:
            Image(systemName: "pause.fill")
                .font(.system(size: 7, weight: .bold))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 15, height: 15)
                .background(Circle().fill(Color.white.opacity(0.1)))
        }
    }
}

private func cardBackground(agent: AgentSession, isSelected: Bool, isHovered: Bool) -> Color {
    if isSelected { return Color.white.opacity(0.15) }
    if isHovered { return Color.white.opacity(0.11) }
    if agent.status.needsAttention { return agent.status.accentColor.opacity(0.08) }
    return Color.white.opacity(0.055)
}

private func cardBorder(agent: AgentSession, isSelected: Bool, isHovered: Bool) -> Color {
    if isSelected { return Color.white.opacity(0.8) }
    if agent.status.needsAttention { return agent.status.accentColor.opacity(isHovered ? 0.75 : 0.45) }
    if isHovered { return Color.white.opacity(0.26) }
    return Color.white.opacity(0.1)
}
