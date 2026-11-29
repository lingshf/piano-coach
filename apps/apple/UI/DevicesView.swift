import SwiftUI

/// Pick the MIDI input (FP-10 over Bluetooth or USB); the demo follows it (see `DemoRoute`).
struct DevicesView: View {
    @Environment(MIDIManager.self) private var midi
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var showPairing = false

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            List {
                SwiftUI.Section {
                    if midi.sources.isEmpty {
                        Text("No MIDI devices. Connect the piano by USB, or pair it over Bluetooth below.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(midi.sources) { source in
                        Button {
                            if isConnected(source) { midi.disconnect() } else { midi.connect(source) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(source.name)
                                    if source.isOffline {
                                        Text("Offline").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if isConnected(source) {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                        .accessibilityLabel(Text("Connected"))
                                }
                            }
                        }
                        .disabled(source.isOffline)
                        .accessibilityIdentifier("source.\(source.name)")
                    }
                } header: {
                    Text("Play from")
                } footer: {
                    Text("Tap a device to connect or disconnect it. The app never connects on its own.")
                }

                if case .lost(let device) = midi.connection {
                    SwiftUI.Section {
                        Label("\(device.name) disconnected", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }

                if !midi.health.unreleased.isEmpty || !midi.health.cleanupFailures.isEmpty {
                    SwiftUI.Section {
                        PianoWarnings(health: midi.health, identified: false)
                    }
                }

                #if os(iOS)
                    SwiftUI.Section {
                        Button {
                            showPairing = true
                        } label: {
                            Label("Pair a Bluetooth MIDI device", systemImage: "dot.radiowaves.left.and.right")
                        }
                    } footer: {
                        Text("Turn on Bluetooth on the piano first. On the FP-10, Bluetooth MIDI is on by default.")
                    }
                #endif

                SwiftUI.Section {
                    if let piano = midi.demoDestination {
                        Label("Plays on \(piano.name)", systemImage: "pianokeys")
                            .accessibilityIdentifier("demoRoute")
                    } else {
                        Label("Plays on this device", systemImage: "speaker.wave.2")
                            .accessibilityIdentifier("demoRoute")
                    }
                } header: {
                    Text("Demo")
                } footer: {
                    Text("A connected piano plays the demo itself. With no piano connected, it plays on this device.")
                }

                SwiftUI.Section {
                    Toggle("Fake piano", isOn: $settings.fakePianoEnabled)
                } header: {
                    Text("Testing")
                } footer: {
                    Text(
                        "A simulated piano that plays scripted notes and records the demo, for trying the app without a real one."
                    )
                }

                if let error = midi.setupError {
                    SwiftUI.Section {
                        Text(error).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Piano connection")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        midi.refresh()
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
            }
            #if os(iOS)
                .sheet(isPresented: $showPairing, onDismiss: midi.refresh) {
                    NavigationStack {
                        BluetoothMIDIPairingView()
                        .navigationTitle("Bluetooth MIDI")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { showPairing = false }
                            }
                        }
                    }
                }
            #endif
        }
    }

    private func isConnected(_ source: MIDIEndpointInfo) -> Bool {
        if case .connected(let device) = midi.connection { return device.id == source.id }
        return false
    }
}
