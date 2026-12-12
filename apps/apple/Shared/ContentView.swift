import AppCore
import SwiftUI

/// Main screen shared by iOS and macOS: live session status plus
/// Connect/Disconnect controls.
struct ContentView: View {
    /// Injected by the app shell; `@Observable` needs no property wrapper here.
    let viewModel: AppViewModel

    var body: some View {
        VStack(spacing: 24) {
            Text("MyApp")
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)

            StatusCard(snapshot: viewModel.snapshot)

            if let errorMessage = viewModel.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("errorMessage")
            }

            ControlButtons(viewModel: viewModel)
        }
        .padding(32)
        .frame(maxWidth: 480)
        .task { viewModel.start() }
        .onDisappear { viewModel.stop() }
    }
}

/// Read-only presentation of a `SessionSnapshot`.
private struct StatusCard: View {
    let snapshot: SessionSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Icon *and* text so state never relies on color alone.
            Label(
                snapshot.isConnected ? "Connected" : "Disconnected",
                systemImage: snapshot.isConnected ? "bolt.horizontal.circle.fill" : "bolt.slash.circle"
            )
            .foregroundStyle(snapshot.isConnected ? .green : .secondary)
            .font(.headline)
            .accessibilityIdentifier("connectionState")

            LabeledContent("Status") {
                Text(snapshot.status.localizedLabel)
            }
            .accessibilityIdentifier("statusMessage")

            LabeledContent("Ticks") {
                Text(snapshot.tickCount, format: .number)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .accessibilityIdentifier("tickCount")

            LabeledContent("User", value: snapshot.userId)
                .accessibilityIdentifier("userId")
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
        .accessibilityElement(children: .contain)
    }
}

/// Connect/Disconnect buttons, disabled (with a progress indicator) while an
/// action is in flight.
private struct ControlButtons: View {
    let viewModel: AppViewModel

    var body: some View {
        GlassGroup(spacing: 16) {
            HStack(spacing: 16) {
                Button("Connect") {
                    Task { await viewModel.connect() }
                }
                .primaryButtonStyle()
                .disabled(viewModel.isBusy || viewModel.snapshot.isConnected)
                .accessibilityIdentifier("connectButton")

                Button("Disconnect") {
                    Task { await viewModel.disconnect() }
                }
                .secondaryButtonStyle()
                .disabled(viewModel.isBusy || !viewModel.snapshot.isConnected)
                .accessibilityIdentifier("disconnectButton")

                if viewModel.isBusy {
                    ProgressView()
                        .accessibilityLabel("Working")
                        .accessibilityIdentifier("busyIndicator")
                }
            }
        }
        .controlSize(.large)
    }
}
