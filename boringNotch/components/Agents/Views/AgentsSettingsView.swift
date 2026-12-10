//
//  AgentsSettingsView.swift
//  boringNotch
//
//  Settings page for managing Agents visual flavor, naming behavior, and active session names.
//

import Defaults
import SwiftUI

struct AgentsSettingsView: View {
    @Default(.agentFlavor) var flavor
    @Default(.agentNamingMode) var namingMode
    @Default(.showAgentOrigin) var showOrigin
    @Default(.showAgentsClosedNotch) var showClosedNotch
    @ObservedObject var store = AgentStore.shared

    private var previewAgent: AgentSession {
        AgentSession(
            id: "preview-agent",
            name: "Developer",
            status: .working,
            summary: "Running swift test…",
            cwd: "/Users/kevelopment/Developer",
            source: "iterm:claude",
            focusURL: nil,
            pet: PetDescriptor.deterministic(seed: "preview-agent", preferredSpecies: "dragon", preferredName: "Mochi"),
            updatedAt: Date(),
            expiresAt: nil
        )
    }

    var body: some View {
        Form {
            Section {
                if AgentFlavorID.allCases.count > 1 {
                    Picker("Visual flavor", selection: $flavor) {
                        ForEach(AgentFlavorID.allCases) { item in
                            Label(item.label, systemImage: item.icon).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                HStack {
                    Spacer()
                    AgentFlavorCard(
                        flavor: flavor,
                        agent: previewAgent,
                        isSelected: false,
                        isHovered: false
                    )
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.black)
                    )
                    Spacer()
                }
                .padding(.vertical, 4)

                Toggle("Show origin badge (e.g. Claude · iTerm)", isOn: $showOrigin)
                Toggle("Show attention badge on closed notch", isOn: $showClosedNotch)
            } header: {
                Text("Visual Representation")
            }

            Section {
                Picker("Naming mode", selection: $namingMode) {
                    ForEach(AgentNamingMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.radioGroup)

                Text(namingMode.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Agent Naming")
            }

            if !store.agents.isEmpty {
                Section {
                    ForEach(store.sortedAgents) { agent in
                        ActiveAgentRenameRow(agent: agent, namingMode: namingMode)
                    }
                } header: {
                    Text("Active Sessions (\(store.agents.count))")
                }
            }

            Section {
                LabeledContent("Inbox Endpoint") {
                    Text("http://127.0.0.1:\(AgentHTTPServer.shared.port)/agents")
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                }
                LabeledContent("Server Status") {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(AgentHTTPServer.shared.isRunning ? Color.green : Color.red)
                            .frame(width: 8, height: 8)
                        Text(AgentHTTPServer.shared.isRunning ? "Listening" : "Stopped")
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Local Inbox")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Agents")
    }
}

private struct ActiveAgentRenameRow: View {
    let agent: AgentSession
    let namingMode: AgentNamingMode
    @State private var draftName: String

    init(agent: AgentSession, namingMode: AgentNamingMode) {
        self.agent = agent
        self.namingMode = namingMode
        _draftName = State(initialValue: agent.customName ?? "")
    }

    var body: some View {
        HStack(spacing: 10) {
            PetSpriteView(pet: agent.pet, pose: agent.status.pose, frame: 0, size: 26)

            VStack(alignment: .leading, spacing: 1) {
                Text(agent.resolvedTitle(mode: namingMode))
                    .font(.system(size: 12, weight: .semibold))
                Text("\(agent.originLabel) · \(agent.status.label)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            TextField(agent.pet.name, text: $draftName)
                .textFieldStyle(.roundedBorder)
                .frame(width: 140)
                .onSubmit {
                    AgentStore.shared.rename(id: agent.id, to: draftName)
                }

            if agent.customName != nil {
                Button("Reset") {
                    draftName = ""
                    AgentStore.shared.rename(id: agent.id, to: "")
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
        }
    }
}
