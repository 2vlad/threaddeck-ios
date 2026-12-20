import SwiftUI

struct PairSheetView: View {
    @ObservedObject var manager: ThreadDeckManager
    @Environment(\.dismiss) private var dismiss
    @State private var inputText: String = ""
    @State private var showScanner = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        showScanner = true
                    } label: {
                        Label("Scan QR Code", systemImage: "qrcode.viewfinder")
                            .font(.headline)
                    }
                } header: {
                    Text("Quick Pair")
                } footer: {
                    Text("Run `bb threaddeck pair` in your terminal to display a one-time QR code and 6-digit code.")
                }

                Section {
                    TextField("6-digit code or threaddeck://pair link", text: $inputText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.body.monospaced())

                    Button {
                        let value = inputText
                        Task {
                            await manager.parseAndClaimInput(value)
                            if manager.errorMessage == nil {
                                dismiss()
                            }
                        }
                    } label: {
                        Label("Connect Machine", systemImage: "link.badge.plus")
                    }
                    .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || manager.isBusy)
                } header: {
                    Text("Manual Code or Deep Link")
                }

                if let err = manager.errorMessage {
                    Section {
                        Text(err)
                            .foregroundStyle(AgentBoardAttributes.Tone.alert.color)
                            .font(.footnote)
                    }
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
                        await manager.parseAndClaimInput(scanned)
                        if manager.errorMessage == nil {
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}
