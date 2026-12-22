import SwiftUI
import UIKit

struct PairSheetView: View {
    @ObservedObject var manager: ThreadDeckManager
    @Environment(\.dismiss) private var dismiss
    @State private var inputText: String = ""
    @State private var showScanner = false
    @State private var localNotice: String? = nil

    private var trimmedInput: String {
        inputText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        TextField("123 456 or pairing link", text: $inputText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(size: 18, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.white.opacity(0.08))
                            )

                        Button {
                            let val = trimmedInput
                            Task {
                                if await manager.parseAndClaimInput(val) {
                                    dismiss()
                                }
                            }
                        } label: {
                            HStack(spacing: 8) {
                                if manager.pendingAction == .pair {
                                    ProgressView()
                                        .tint(.white)
                                } else {
                                    Image(systemName: "link")
                                        .font(.system(size: 15, weight: .semibold))
                                }
                                Text("Connect Machine")
                                    .font(.system(size: 16, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .fill(trimmedInput.isEmpty ? Color(tdHex: 0x0A84FF, opacity: 0.4) : Color(tdHex: 0x0A84FF))
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(trimmedInput.isEmpty || manager.isBusy)

                        Button {
                            if let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                               !clip.isEmpty {
                                inputText = clip
                                localNotice = nil
                                Task {
                                    if await manager.parseAndClaimInput(clip) {
                                        dismiss()
                                    }
                                }
                            } else {
                                localNotice = "Clipboard is empty — copy the 6-digit code or link from `bb threaddeck pair` or `threaddeck-claude pair`."
                                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "doc.on.clipboard")
                                    .font(.system(size: 15, weight: .semibold))
                                Text("Paste & Connect")
                                    .font(.system(size: 15, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(Color.white.opacity(0.92))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .fill(Color.white.opacity(0.11))
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(manager.isBusy)
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Connect from This iPhone (No Camera)")
                } footer: {
                    Text("Run `bb threaddeck pair` (for BB) or `threaddeck-claude pair` (for Claude Code). On this iPhone you can tap the https://relay.vladisdoing.uk/pair link directly, or paste the 6-digit code above.")
                }

                if let note = localNotice ?? manager.errorMessage {
                    Section {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(AgentBoardAttributes.Tone.alert.color)
                            Text(note)
                                .foregroundStyle(AgentBoardAttributes.Tone.alert.color)
                                .font(.footnote)
                        }
                    }
                }

                Section {
                    Button {
                        showScanner = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "qrcode.viewfinder")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(Color(tdHex: 0x0A84FF))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Scan QR Code")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text("When BB is open on another screen")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.plain)
                } header: {
                    Text("From Another Device")
                }
            }
            .navigationTitle("Pair Machine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .sheet(isPresented: $showScanner) {
                QRScannerSheet { scanned in
                    Task {
                        if await manager.parseAndClaimInput(scanned) {
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}
