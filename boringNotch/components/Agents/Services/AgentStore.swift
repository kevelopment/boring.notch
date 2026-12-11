//
//  AgentStore.swift
//  boringNotch
//
//  In-memory store for active & parked local coding agents.
//

import AppKit
import Combine
import Foundation

@MainActor
final class AgentStore: ObservableObject {
    static let shared = AgentStore()

    @Published private(set) var agents: [AgentSession] = []
    @Published private(set) var activeNotification: AgentSession? = nil
    @Published private(set) var settledAttentionIDs: Set<String> = []
    @Published var isDemoMode: Bool = false

    private var sweepTimer: Timer?
    private var notificationDismissTask: Task<Void, Never>?
    private var settleTasks: [String: Task<Void, Never>] = [:]
    private var expirations: [String: Date] = [:]
    private let defaultTTL: TimeInterval = 45 * 60

    private init() {
        startSweepTimer()
    }

    var sortedAgents: [AgentSession] {
        agents.sorted { lhs, rhs in
            if lhs.status.sortOrder != rhs.status.sortOrder {
                return lhs.status.sortOrder < rhs.status.sortOrder
            }
            return lhs.id < rhs.id
        }
    }

    var needsAttentionCount: Int {
        agents.filter { $0.status.needsAttention }.count
    }

    var askingCount: Int {
        agents.filter { $0.status == .asking }.count
    }

    var unreadCount: Int {
        agents.filter { $0.status == .unread }.count
    }

    var workingCount: Int {
        agents.filter { $0.status == .working }.count
    }

    var topAttentionAgent: AgentSession? {
        sortedAgents.first(where: { $0.status.needsAttention })
    }

    /// Debounced attention agents for the closed notch (1.5s settle for unread; immediate for asking).
    var closedNotchAttentionAgents: [AgentSession] {
        sortedAgents.filter { $0.status.needsAttention && settledAttentionIDs.contains($0.id) }
    }

    var closedNotchAttentionCount: Int {
        closedNotchAttentionAgents.count
    }

    var closedNotchAttentionAgent: AgentSession? {
        closedNotchAttentionAgents.first
    }

    private func syncAttentionSettlement(for session: AgentSession) {
        settleTasks[session.id]?.cancel()
        settleTasks.removeValue(forKey: session.id)

        switch session.status {
        case .asking:
            settledAttentionIDs.insert(session.id)
        case .unread:
            if settledAttentionIDs.contains(session.id) { return }
            let id = session.id
            settleTasks[id] = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(1500))
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self,
                          let current = self.agents.first(where: { $0.id == id }),
                          current.status == .unread else { return }
                    self.settledAttentionIDs.insert(id)
                }
            }
        default:
            settledAttentionIDs.remove(session.id)
        }
    }

    func count(for status: AgentStatus) -> Int {
        agents.filter { $0.status == status }.count
    }

    @discardableResult
    func upsert(id rawID: String?, payload: AgentEventPayload) -> AgentSession? {
        if payload.isSubagent == true {
            return nil
        }
        if isDemoMode && payload.source != "demo" {
            agents.removeAll { $0.source == "demo" }
            isDemoMode = false
        }

        let sessionID = (rawID?.isEmpty == false ? rawID! : nil)
            ?? (payload.id?.isEmpty == false ? payload.id! : nil)
            ?? UUID().uuidString

        let now = Date()
        let status = payload.status.map { AgentStatus(flexible: $0) } ?? .working
        let ttl: TimeInterval? = {
            if let explicit = payload.ttlSeconds {
                return explicit > 0 ? explicit : nil
            }
            return status == .parked ? nil : defaultTTL
        }()
        let expiresAt = ttl.map { now.addingTimeInterval($0) }

        if let index = agents.firstIndex(where: { $0.id == sessionID }) {
            // Silently refresh TTL without triggering SwiftUI re-renders
            if let expiresAt {
                expirations[sessionID] = expiresAt
            } else {
                expirations.removeValue(forKey: sessionID)
            }

            let original = agents[index]
            var updated = original
            if let name = payload.name, !name.isEmpty { updated.name = name }
            if payload.status != nil { updated.status = status }
            if let summary = payload.summary { updated.summary = summary }
            if let cwd = payload.cwd { updated.cwd = cwd }
            if let source = payload.source, !source.isEmpty { updated.source = source }
            if let focusURL = payload.focusURL { updated.focusURL = focusURL }
            if let species = payload.species, PetCatalog.speciesByID[species.lowercased()] != nil {
                updated.pet.species = species.lowercased()
            }
            if let rarity = payload.rarity, PetCatalog.rarityByID[rarity.lowercased()] != nil {
                updated.pet.rarity = rarity.lowercased()
            }
            if let eyes = payload.eyes, PetCatalog.eyes[eyes.lowercased()] != nil {
                updated.pet.eyes = eyes.lowercased()
            }
            if let hat = payload.hat {
                updated.pet.hat = (hat.isEmpty || hat == "none") ? nil : (PetCatalog.hats[hat.lowercased()] != nil ? hat.lowercased() : updated.pet.hat)
            }
            if let shiny = payload.shiny {
                updated.pet.shiny = shiny
            }
            if let petName = payload.petName, !petName.isEmpty {
                updated.pet.name = petName
            }

            // Only publish if a visible field actually changed
            if updated != original {
                updated.updatedAt = now
                agents[index] = updated
                if original.status != updated.status {
                    syncAttentionSettlement(for: updated)
                }
                if updated.status.needsAttention && original.status != updated.status {
                    triggerNotification(for: updated)
                } else if !updated.status.needsAttention && activeNotification?.id == updated.id {
                    dismissNotification()
                }
            }
            return agents[index]
        } else {
            let petSeed = payload.cwd?.isEmpty == false ? "\(sessionID):\(payload.cwd!)" : sessionID
            var pet = PetDescriptor.deterministic(
                seed: petSeed,
                preferredSpecies: payload.species,
                preferredName: payload.petName
            )
            if let rarity = payload.rarity, PetCatalog.rarityByID[rarity.lowercased()] != nil {
                pet.rarity = rarity.lowercased()
            }
            if let eyes = payload.eyes, PetCatalog.eyes[eyes.lowercased()] != nil {
                pet.eyes = eyes.lowercased()
            }
            if let hat = payload.hat {
                pet.hat = (hat.isEmpty || hat == "none") ? nil : (PetCatalog.hats[hat.lowercased()] != nil ? hat.lowercased() : pet.hat)
            }
            if let shiny = payload.shiny {
                pet.shiny = shiny
            }
            let session = AgentSession(
                id: sessionID,
                name: payload.name ?? "",
                status: status,
                summary: payload.summary,
                cwd: payload.cwd,
                source: payload.source ?? "agent",
                focusURL: payload.focusURL,
                pet: pet,
                updatedAt: now,
                expiresAt: expiresAt
            )
            if let expiresAt {
                expirations[sessionID] = expiresAt
            }
            agents.append(session)
            syncAttentionSettlement(for: session)
            if session.status.needsAttention {
                triggerNotification(for: session)
            }
            return session
        }
    }

    func rename(id: String, to newName: String) {
        guard let index = agents.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        agents[index].customName = trimmed.isEmpty ? nil : trimmed
    }

    func setStatus(id: String, status: AgentStatus) {
        guard let index = agents.firstIndex(where: { $0.id == id }) else { return }
        agents[index].status = status
        agents[index].updatedAt = Date()
        if status == .parked {
            agents[index].expiresAt = nil
        }
        syncAttentionSettlement(for: agents[index])
    }

    func triggerNotification(for session: AgentSession) {
        notificationDismissTask?.cancel()
        activeNotification = session
        notificationDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if self?.activeNotification?.id == session.id {
                    self?.activeNotification = nil
                }
            }
        }
    }

    func dismissNotification() {
        notificationDismissTask?.cancel()
        activeNotification = nil
    }

    func markRead(id: String) {
        guard let index = agents.firstIndex(where: { $0.id == id }) else { return }
        if agents[index].status == .unread {
            agents[index].status = .sleeping
            agents[index].updatedAt = Date()
            syncAttentionSettlement(for: agents[index])
        }
        if activeNotification?.id == id {
            dismissNotification()
        }
    }

    func remove(id: String) {
        settleTasks[id]?.cancel()
        settleTasks.removeValue(forKey: id)
        settledAttentionIDs.remove(id)
        expirations.removeValue(forKey: id)
        agents.removeAll { $0.id == id }
        if agents.isEmpty {
            isDemoMode = false
        }
    }

    func removeAll() {
        settleTasks.values.forEach { $0.cancel() }
        settleTasks.removeAll()
        settledAttentionIDs.removeAll()
        expirations.removeAll()
        agents.removeAll()
        isDemoMode = false
    }

    @discardableResult
    func focus(_ agent: AgentSession) -> Bool {
        if agent.status == .unread {
            markRead(id: agent.id)
        }
        guard let raw = agent.focusURL, let url = URL(string: raw) else {
            return false
        }
        if let scheme = url.scheme?.lowercased(),
           (scheme == "http" || scheme == "https"),
           let host = url.host?.lowercased(),
           (host == "127.0.0.1" || host == "localhost")
        {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 3
            URLSession.shared.dataTask(with: req).resume()
            return true
        }
        return NSWorkspace.shared.open(url)
    }

    func openFolder(_ agent: AgentSession) {
        guard let cwd = agent.cwd, !cwd.isEmpty else { return }
        let url = URL(fileURLWithPath: cwd)
        if FileManager.default.fileExists(atPath: cwd) {
            NSWorkspace.shared.open(url)
        }
    }

    func copyPath(_ agent: AgentSession) {
        guard let cwd = agent.cwd, !cwd.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(cwd, forType: .string)
    }

    func toggleDemoData() {
        if isDemoMode {
            agents.removeAll { $0.source == "demo" }
            isDemoMode = false
        } else {
            loadDemoData()
        }
    }

    func loadDemoData() {
        let now = Date()
        let samples: [(String, String, AgentStatus, String, String, String)] = [
            ("demo-1", "boring.notch", .asking, "Allow edit to ContentView.swift?", "claude", "dragon"),
            ("demo-2", "grafana-assistant", .unread, "PR #4821 checks passed", "pi", "cat"),
            ("demo-3", "ha-orbit", .working, "Running swift test…", "claude", "duck"),
            ("demo-4", "2ndbrain", .sleeping, "Waiting for prompt", "pi", "capybara"),
            ("demo-5", "deployment_tools", .parked, "Parked on terraform plan", "codex", "owl"),
        ]
        agents.removeAll { $0.source == "demo" }
        for (idx, item) in samples.enumerated() {
            let (id, name, status, summary, source, species) = item
            let pet = PetDescriptor.deterministic(seed: id, preferredSpecies: species)
            agents.append(
                AgentSession(
                    id: id,
                    name: name,
                    status: status,
                    summary: summary,
                    cwd: "/Users/kevelopment/Developer/\(name)",
                    source: "demo",
                    focusURL: nil,
                    pet: pet,
                    updatedAt: now.addingTimeInterval(Double(-idx * 45)),
                    expiresAt: nil
                )
            )
            // Keep source tag recognizable while showing tool hint in summary if desired
            _ = source
        }
        isDemoMode = true
    }

    private func startSweepTimer() {
        sweepTimer?.invalidate()
        sweepTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.sweepExpired()
            }
        }
    }

    private func sweepExpired() {
        let now = Date()
        let expiredIDs = Set(expirations.filter { $0.value <= now }.map { $0.key })
        guard !expiredIDs.isEmpty else { return }
        for id in expiredIDs { expirations.removeValue(forKey: id) }
        agents.removeAll { expiredIDs.contains($0.id) }
    }
}
