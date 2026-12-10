//
//  AgentModels.swift
//  boringNotch
//
//  Models for locally running & parked agent sessions and deterministic pet descriptors.
//

import Foundation
import SwiftUI

enum AgentStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case asking    // Needs user input / permission (?)
    case unread    // Finished or errored, awaiting review (!)
    case working   // Actively running tools / thinking
    case sleeping  // Idle at prompt (zz)
    case parked    // Intentionally parked / paused

    var id: String { rawValue }

    /// Lower number = higher urgency in the menagerie strip.
    var sortOrder: Int {
        switch self {
        case .asking: return 0
        case .unread: return 1
        case .working: return 2
        case .sleeping: return 3
        case .parked: return 4
        }
    }

    var label: String {
        switch self {
        case .asking: return "Asking"
        case .unread: return "Unread"
        case .working: return "Working"
        case .sleeping: return "Sleeping"
        case .parked: return "Parked"
        }
    }

    var shortBadge: String? {
        switch self {
        case .asking: return "?"
        case .unread: return "!"
        case .working: return nil
        case .sleeping: return "z"
        case .parked: return "P"
        }
    }

    var accentColor: Color {
        switch self {
        case .asking: return Color(red: 0.98, green: 0.72, blue: 0.22)
        case .unread: return Color.effectiveAccent
        case .working: return Color(red: 0.37, green: 0.84, blue: 0.56)
        case .sleeping: return Color(red: 0.62, green: 0.71, blue: 0.85)
        case .parked: return Color(red: 0.52, green: 0.55, blue: 0.63)
        }
    }

    var needsAttention: Bool {
        self == .asking || self == .unread
    }

    var pose: PetPose {
        switch self {
        case .asking: return .asking
        case .unread: return .done
        case .working: return .work
        case .sleeping: return .idle
        case .parked: return .idle
        }
    }

    /// Accepts friendly aliases from hooks/plugins (e.g. "idle", "blocked", "done", "needs-you").
    init(flexible raw: String) {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "asking", "question", "permission", "needs-you", "needs_input", "waiting_input":
            self = .asking
        case "unread", "blocked", "done", "finished", "attention", "error", "alert":
            self = .unread
        case "working", "running", "active", "busy", "thinking":
            self = .working
        case "parked", "paused", "stashed", "harbor":
            self = .parked
        default:
            self = .sleeping
        }
    }
}

enum PetPose: String, Sendable {
    case work
    case idle
    case blocked
    case asking
    case done
}

struct PetDescriptor: Codable, Equatable, Hashable, Sendable {
    var species: String
    var rarity: String
    var eyes: String
    var hat: String?
    var shiny: Bool
    var name: String

    /// Deterministic roll seeded by session ID (or cwd) so the same session keeps the same pet.
    static func deterministic(seed: String, preferredSpecies: String? = nil, preferredName: String? = nil) -> PetDescriptor {
        var rng = SeededGenerator(seed: seed)

        let speciesID: String
        if let preferred = preferredSpecies?.lowercased(), PetCatalog.speciesByID[preferred] != nil {
            speciesID = preferred
        } else {
            speciesID = PetCatalog.species[rng.nextInt(upperBound: PetCatalog.species.count)].id
        }

        let rarity = PetCatalog.pickRarity(using: &rng)
        let eyeID = PetCatalog.eyeIDs[rng.nextInt(upperBound: PetCatalog.eyeIDs.count)]
        let hatID: String? = rarity.id == "common"
            ? nil
            : PetCatalog.hatIDs[rng.nextInt(upperBound: PetCatalog.hatIDs.count)]
        let shiny = rng.nextUnit() < 0.04
        let rolledName = PetCatalog.names[rng.nextInt(upperBound: PetCatalog.names.count)]

        return PetDescriptor(
            species: speciesID,
            rarity: rarity.id,
            eyes: eyeID,
            hat: hatID,
            shiny: shiny,
            name: (preferredName?.isEmpty == false) ? preferredName! : rolledName
        )
    }
}

struct AgentSession: Identifiable, Codable, Equatable, Sendable {
    let id: String
    var name: String
    var status: AgentStatus
    var summary: String?
    var cwd: String?
    var source: String
    var focusURL: String?
    var pet: PetDescriptor
    var updatedAt: Date
    var expiresAt: Date?

    var customName: String?

    private static let genericNames: Set<String> = [
        "developer", "desktop", "documents", "downloads", "tmp", "home",
        "users", "kevelopment", "workspace", "projects", "code", "src", "agent"
    ]

    func resolvedTitle(mode: AgentNamingMode) -> String {
        if let customName, !customName.trimmingCharacters(in: .whitespaces).isEmpty {
            return customName
        }
        switch mode {
        case .petOnly:
            return pet.name
        case .sessionOnly:
            if !name.isEmpty { return name }
            if let cwd, !cwd.isEmpty {
                return URL(fileURLWithPath: cwd).lastPathComponent
            }
            return pet.name
        case .smart:
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !Self.genericNames.contains(trimmed.lowercased()) {
                return trimmed
            }
            return pet.name
        }
    }

    var displayTitle: String {
        resolvedTitle(mode: .smart)
    }

    var displaySubtitle: String {
        if let summary, !summary.isEmpty { return summary }
        if let cwd, !cwd.isEmpty {
            return URL(fileURLWithPath: cwd).lastPathComponent
        }
        return originLabel
    }

    /// Short origin tag like "Claude · Herdr", "π · Herdr", "Claude · iTerm".
    var originLabel: String {
        let raw = source.lowercased()
        let parts = raw.split(separator: ":").map(String.init)

        let agentPart: String = {
            let candidate = parts.count > 1 ? parts[1] : raw
            if candidate.contains("claude") { return "Claude" }
            if candidate == "pi" || candidate.hasPrefix("pi-") { return "π" }
            if candidate.contains("codex") { return "Codex" }
            if candidate.contains("opencode") { return "OpenCode" }
            return candidate.isEmpty ? "Agent" : candidate.capitalized
        }()

        let hostPart: String? = {
            if parts.count > 1 {
                switch parts[0] {
                case "herdr": return "Herdr"
                case "iterm", "iterm2": return "iTerm"
                case "ghostty": return "Ghostty"
                case "terminal": return "Terminal"
                case "warp": return "Warp"
                case "vscode": return "VS Code"
                case "cursor": return "Cursor"
                default: return parts[0].capitalized
                }
            }
            if let url = focusURL?.lowercased() {
                if url.contains("/focus-iterm/") || url.contains("/focus-app/iterm") { return "iTerm" }
                if url.contains("/focus/") { return "Herdr" }
                if url.contains("/focus-app/ghostty") { return "Ghostty" }
                if url.contains("/focus-app/terminal") { return "Terminal" }
                if url.contains("/focus-app/warp") { return "Warp" }
            }
            return nil
        }()

        if let hostPart {
            return "\(agentPart) · \(hostPart)"
        }
        return agentPart
    }
}

/// Incoming JSON payload for POST /agents or POST /agents/:id.
struct AgentEventPayload: Codable, Sendable {
    var id: String?
    var name: String?
    var status: String?
    var summary: String?
    var cwd: String?
    var source: String?
    var focusURL: String?
    var ttlSeconds: Double?
    var species: String?
    var rarity: String?
    var eyes: String?
    var hat: String?
    var shiny: Bool?
    var petName: String?
    var isSubagent: Bool?

    enum CodingKeys: String, CodingKey {
        case id, name, status, summary, cwd, source, species, rarity, eyes, hat, shiny
        case focusURL = "focus_url"
        case ttlSeconds = "ttl_seconds"
        case petName = "pet_name"
        case isSubagent = "is_subagent"
    }
}

/// Lightweight deterministic PRNG (FNV-1a 64-bit seed + SplitMix64).
struct SeededGenerator {
    private var state: UInt64

    init(seed: String) {
        var hash: UInt64 = 14695981039346656037
        for byte in seed.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        self.state = hash == 0 ? 0x9E3779B97F4A7C15 : hash
    }

    mutating func nextUInt64() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    mutating func nextInt(upperBound: Int) -> Int {
        guard upperBound > 1 else { return 0 }
        return Int(nextUInt64() % UInt64(upperBound))
    }

    mutating func nextUnit() -> Double {
        Double(nextUInt64() >> 11) / Double(1 << 53)
    }
}
