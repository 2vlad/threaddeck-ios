import SwiftUI

struct SettingsSheet: View {
    @ObservedObject var manager: ThreadDeckManager
    @Environment(\.dismiss) private var dismiss
    @State private var showResetConfirm = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Live Activity Status") {
                    LabeledContent("Live Activities", value: manager.areActivitiesEnabled ? "On" : "Off")
                    LabeledContent("Frequent Updates", value: manager.frequentPushesEnabled ? "On" : "Off")
                    LabeledContent("APNs Environment", value: manager.apnsEnvironment)
                    LabeledContent("Push-to-Start Token", value: tokenTail(manager.pushToStartToken))
                    LabeledContent("Activity Push Token", value: tokenTail(manager.activePushToken))
                }

                Section("Relay & Diagnostics") {
                    TextField("Relay URL", text: $manager.relayBaseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .font(.footnote.monospaced())

                    Button {
                        Task {
                            await manager.pushTokenSnapshotToRelay()
                            manager.showToast(.info, title: "Tokens synced to relay")
                        }
                    } label: {
                        HStack {
                            Label("Sync Tokens Now", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                        }
                    }

                    if manager.channels.isEmpty {
                        Button {
                            Task { await manager.triggerRemoteDemoPush() }
                        } label: {
                            HStack {
                                Label("Test Remote Push (APNs)", systemImage: "paperplane")
                                Spacer()
                                if manager.pendingAction == .remotePush {
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(manager.isBusy)
                    }
                }

                Section {
                    Button("Reset Device & Disconnect All", role: .destructive) {
                        showResetConfirm = true
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog(
                "Disconnect all paired machines and wipe this device from the relay?",
                isPresented: $showResetConfirm,
                titleVisibility: .visible
            ) {
                Button("Reset Device", role: .destructive) {
                    Task {
                        await manager.resetDevice()
                        dismiss()
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = manager.toast {
                FloatingToastView(toast: toast) {
                    manager.dismissToast()
                }
                .frame(maxWidth: 420)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .presentationSizing(.form)
    }

    private func tokenTail(_ token: String?) -> String {
        guard let token, !token.isEmpty else { return "pending" }
        return "…\(token.suffix(8))"
    }
}
