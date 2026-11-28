import CoreMIDI
import InputCore
import PlaybackCore
import Practice
import SwiftUI

/// One piece: notation with the cursor, practice (wait mode) or demo, and the on-screen keyboard.
struct ScoreScreen: View {
    enum Mode: String, CaseIterable, Identifiable {
        case practice, demo
        var id: Self { self }
        var title: LocalizedStringKey { self == .practice ? "Practice" : "Demo" }
    }

    let file: ScoreFile
    @Binding var showDevices: Bool

    @Environment(MIDIManager.self) private var midi
    @Environment(AppSettings.self) private var settings
    @Environment(FakePiano.self) private var fakePiano
    @Environment(\.scenePhase) private var scenePhase

    @State private var score: LoadedScore?
    @State private var loadError: String?
    @State private var mode: Mode = .practice
    @State private var practice = PracticeController()
    @State private var demo = DemoPlayer()
    @State private var sampler = SamplerOutput()
    @State private var showKeyboard = true
    @State private var showReport = false
    @State private var showSection = false
    @State private var layoutWidth = 0
    @State private var demoError: String?
    @State private var fakeScripts: [FakePianoScript] = []

    var body: some View {
        VStack(spacing: 0) {
            controls
                .padding(.horizontal)
                .padding(.vertical, 8)
            if settings.fakePianoEnabled {
                fakePianoBar
            }
            Divider()
            GeometryReader { geometry in
                Group {
                    if let score {
                        ScoreView(
                            score: score,
                            highlighted: mode == .practice ? practice.currentNoteIDs : demo.highlighted,
                            matched: mode == .practice ? practice.matchedNoteIDs : []
                        )
                        .padding(.horizontal, 8)
                    } else if let loadError {
                        ContentUnavailableView(
                            "Can't show this score", systemImage: "exclamationmark.triangle",
                            description: Text(loadError))
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .task(id: ScoreEngine.layoutWidth(forViewWidth: geometry.size.width)) {
                    await load(viewWidth: geometry.size.width)
                }
            }
            if showKeyboard {
                Divider()
                KeyboardView(
                    expected: mode == .practice ? practice.expectedPitches : [],
                    onPress: keyboardPressed,
                    onRelease: { sampler.noteOff(pitch: $0) }
                )
                .frame(height: 150)
                .background(.bar)
            }
        }
        .navigationTitle(score?.title ?? file.title)
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Mode", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showKeyboard.toggle()
                } label: {
                    Label(showKeyboard ? "Hide keyboard" : "Show keyboard", systemImage: "pianokeys")
                }
            }
        }
        .onChange(of: mode) { _, newMode in
            if newMode == .practice {
                demo.stop()
            } else {
                practice.pause()
            }
        }
        .onChange(of: practice.lastResult) { _, result in
            if result == .goalReached || result == .passLimitReached {
                showReport = true
            }
        }
        .onChange(of: midi.outputError) { _, error in
            if error != nil, settings.demoDestination != nil {
                demo.pause()
            }
        }
        .onChange(of: sampler.lastError) { _, error in
            if error != nil, settings.demoDestination == nil {
                demo.pause()
            }
        }
        .onChange(of: midi.connection) { _, _ in
            // A script belongs to the input it was started on.
            fakePiano.stop()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { enterBackground() }
        }
        .onAppear(perform: attachMIDI)
        .onDisappear {
            fakePiano.stop()
            demo.stop()
            midi.onNote = nil
            midi.onConnectionLost = nil
            fakePiano.onControl = nil
        }
        .sheet(isPresented: $showReport, onDismiss: practice.clearEndedReport) {
            if let report = practice.endedReport ?? practice.report {
                ReportView(report: report, onRestart: practiseAgain)
            }
        }
    }

    // MARK: - Controls

    @ViewBuilder
    private var controls: some View {
        switch mode {
        case .practice: practiceControls
        case .demo: demoControls
        }
    }

    @ViewBuilder
    private var practiceControls: some View {
        if let session = practice.session {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Pass \(session.passNumber) · Clean in a row \(session.streak)/\(session.goal)")
                        .font(.headline)
                    resultText
                }
                Spacer()
                if session.isFinished {
                    Button("Report") { showReport = true }
                        .buttonStyle(.borderedProminent)
                } else if session.isPaused {
                    Button("Resume", systemImage: "play.fill", action: practice.resume)
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Pause", systemImage: "pause.fill", action: practice.pause)
                }
                if practice.pausedForDeviceLoss {
                    Button("Reconnect", systemImage: "cable.connector") { showDevices = true }
                }
                Button("Restart", systemImage: "arrow.counterclockwise", action: practice.restart)
                Button("End", systemImage: "xmark") {
                    showReport = practice.end()
                }
            }
            .labelStyle(.iconOnly)
            .controlSize(.large)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { practiceSetup }
                VStack(alignment: .leading, spacing: 8) { practiceSetup }
            }
        }
    }

    @ViewBuilder
    private var practiceSetup: some View {
        handsPicker
        Button {
            showSection = true
        } label: {
            Label(sectionTitle, systemImage: "rectangle.split.3x1")
        }
        .popover(isPresented: $showSection) { sectionEditor }
        Stepper("Goal: \(practice.goal) clean in a row", value: $practice.goal, in: 1...10)
            .fixedSize()
        Spacer(minLength: 0)
        Button("Start", systemImage: "play.fill") {
            if let score { practice.start(score: score) }
        }
        .buttonStyle(.borderedProminent)
        .disabled(score == nil)
        if let error = practice.setupError {
            Text(error).foregroundStyle(.red).font(.callout)
        }
        if case .none = midi.connection {
            Button("Connect piano", systemImage: "pianokeys") { showDevices = true }
        }
    }

    private var handsPicker: some View {
        Picker("Hands", selection: $practice.hands) {
            Text("Both").tag(HandSelection.both)
            Text("Right").tag(HandSelection.right)
            Text("Left").tag(HandSelection.left)
        }
        .pickerStyle(.segmented)
        .fixedSize()
        .onChange(of: practice.hands) { _, _ in
            if let score {
                demo.load(
                    PlaybackSchedule(
                        timemap: score.timemap, mei: score.mei, pitches: score.pitches, hands: practice.hands))
            }
        }
    }

    private var sectionTitle: String {
        guard let section = practice.section else { return String(localized: "Whole piece") }
        return String(localized: "Measures \(section.from)–\(section.to)")
    }

    private var sectionEditor: some View {
        let range = score?.measureRange ?? 1...1
        let from = Binding(
            get: { practice.section?.from ?? range.lowerBound },
            set: {
                practice.section = Practice.Section(from: $0, to: max($0, practice.section?.to ?? range.upperBound))
            }
        )
        let to = Binding(
            get: { practice.section?.to ?? range.upperBound },
            set: {
                practice.section = Practice.Section(from: min($0, practice.section?.from ?? range.lowerBound), to: $0)
            }
        )
        return VStack(alignment: .leading, spacing: 12) {
            Text("Practise a section").font(.headline)
            Stepper("From measure \(from.wrappedValue)", value: from, in: range)
            Stepper("To measure \(to.wrappedValue)", value: to, in: range)
            Button("Whole piece") { practice.section = nil }
        }
        .padding()
        .frame(minWidth: 280)
        .presentationCompactAdaptation(.popover)
    }

    @ViewBuilder
    private var resultText: some View {
        if practice.pausedForDeviceLoss {
            Label("Piano disconnected – practice paused", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
        } else if practice.session?.isPaused == true {
            Text("Paused").foregroundStyle(.secondary)
        } else {
            switch practice.lastResult {
            case .wrong: Label("Wrong note", systemImage: "xmark.circle.fill").foregroundStyle(.red)
            case .match: Label("Good – keep going", systemImage: "checkmark.circle").foregroundStyle(.green)
            case .eventCompleted: Label("Right", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .passCompleted:
                Label("Pass complete – again from the start", systemImage: "repeat").foregroundStyle(.blue)
            case .goalReached: Label("Goal reached!", systemImage: "star.fill").foregroundStyle(.yellow)
            case .passLimitReached: Label("Pass limit reached", systemImage: "flag.checkered")
            case .ignored, .none: Text("Play the highlighted notes").foregroundStyle(.secondary)
            }
        }
    }

    /// One row on wide screens; transport and speed on separate rows when they don't fit (iPhone portrait).
    private var demoControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                demoTransport
                demoSpeed
                Spacer(minLength: 0)
                demoStatus
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 16) {
                    demoTransport
                    Spacer(minLength: 0)
                }
                demoSpeed
                demoStatus
            }
        }
        .labelStyle(.iconOnly)
        .controlSize(.large)
    }

    @ViewBuilder private var demoTransport: some View {
        if demo.state == .playing {
            Button("Pause", systemImage: "pause.fill", action: demo.pause)
        } else {
            Button("Play", systemImage: "play.fill", action: playDemo)
                .disabled(score == nil)
        }
        Button("Stop", systemImage: "stop.fill", action: demo.stop)
            .disabled(demo.state == .stopped)
        handsPicker
    }

    private var demoSpeed: some View {
        HStack {
            Image(systemName: "tortoise")
            Slider(value: $demo.speed, in: 0.5...1.25, step: 0.05)
                .frame(minWidth: 100, maxWidth: 240)
            Image(systemName: "hare")
            Text(demo.speed.formatted(.percent.precision(.fractionLength(0))))
                .monospacedDigit()
                .frame(width: 48, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Speed"))
    }

    @ViewBuilder private var demoStatus: some View {
        if let error = demoError ?? sampler.lastError ?? midi.outputError {
            Label(error, systemImage: "speaker.slash")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.red)
                .font(.callout)
        } else if settings.demoDestination == nil, let warning = sampler.soundWarning {
            Label(warning, systemImage: "exclamationmark.triangle")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.orange)
                .font(.callout)
        }
    }

    // MARK: - Fake piano (testing)

    private var fakePianoBar: some View {
        HStack(spacing: 12) {
            Menu {
                Button("Play this piece (1 wrong note)") { playFakePiece(wrongNote: true) }
                Button("Play this piece") { playFakePiece(wrongNote: false) }
                Button("Play this piece slowly") { playFakePiece(wrongNote: false, gapMs: 1500) }
                Menu("Practice fixture MIDI (raw, into this score)") {
                    ForEach(fakeScripts, id: \.name) { script in
                        Button(script.name) { fakePiano.play(script) }
                    }
                }
                Button("Clear demo-out log", action: fakePiano.clearReceived)
                Divider()
                if fakePiano.playing != nil {
                    Button("Stop script", systemImage: "stop", action: fakePiano.stop)
                }
                if fakePiano.isPlugged {
                    Button("Unplug", systemImage: "powerplug", action: fakePiano.unplug)
                } else {
                    Button("Plug in", systemImage: "powerplug.fill", action: fakePiano.plugIn)
                }
            } label: {
                Label("Fake piano", systemImage: "testtube.2")
            }
            .accessibilityIdentifier("fakePianoMenu")
            Text(fakePianoStatus)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(fakePiano.error == nil ? Color.secondary : Color.red)
                .accessibilityIdentifier("fakePianoStatus")
            Text("log")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .accessibilityLabel(Text(verbatim: fakePiano.receivedLog))
                .accessibilityIdentifier("fakePianoLog")
            Spacer(minLength: 0)
        }
        .padding(.horizontal)
        .padding(.vertical, 4)
        .background(.yellow.opacity(0.15))
        .task {
            if fakeScripts.isEmpty { fakeScripts = FakePiano.fixtureScripts(folder: "practice") }
        }
    }

    private var fakePianoStatus: String {
        if let error = fakePiano.error { return error }
        let state = fakePiano.isPlugged ? "plugged in" : "unplugged"
        let playing = fakePiano.playing.map { " · playing \($0)" } ?? ""
        return "\(state) · sent \(fakePiano.sentNotes) · received \(fakePiano.receivedNoteOns)\(playing)"
    }

    /// Plays the rest of the current pass (or the whole piece for the chosen hands) on the fake piano.
    private func playFakePiece(wrongNote: Bool, gapMs: Int64 = 350) {
        let events: [ExpectedEvent]
        if let session = practice.session {
            events = Array(session.events[min(session.currentIndex, session.events.count)...])
        } else if let score {
            events = score.events(for: practice.hands)
        } else {
            return
        }
        let chords = events.map(\.pitches)
        fakePiano.play(
            .playAlong(
                name: "this piece", chords: chords, gapMs: gapMs,
                wrongBefore: wrongNote ? min(1, chords.count - 1) : nil))
    }

    private func handleFakeControl(_ action: FakePianoScript.Action) {
        switch action {
        case .start: if practice.session == nil, let score { practice.start(score: score) }
        case .pause: practice.pause()
        case .resume: practice.resume()
        case .noteOn, .noteOff: break
        }
    }

    // MARK: - Actions

    /// Nothing plays or counts in the background: the audio background mode is only there so CoreMIDI
    /// virtual endpoints (the fake piano) can be created.
    private func enterBackground() {
        fakePiano.stop()
        demo.pause()
        practice.pause()
        sampler.suspend()
    }

    private var demoRoute: DemoRoute {
        DemoRoute(selected: settings.demoDestination, available: midi.destinations.map(\.id))
    }

    private var demoOutput: NoteOutput? {
        switch demoRoute {
        case .speaker:
            return sampler
        case .device(let id):
            return midi.destinations.first { $0.id == id }.map { MIDIDeviceOutput(midi: midi, destination: $0) }
        case .unavailable:
            return nil
        }
    }

    private func playDemo() {
        guard let output = demoOutput, output.prepare() else {
            demo.pause()
            demoError =
                demoRoute == .speaker
                ? (sampler.lastError ?? String(localized: "Sound is unavailable."))
                : String(localized: "The piano is not connected for output. Choose another output in Piano connection.")
            return
        }
        demoError = nil
        demo.play(through: output)
    }

    private func practiseAgain() {
        if practice.session == nil, let score {
            practice.start(score: score)
        } else {
            practice.restart()
        }
    }

    private func keyboardPressed(_ pitch: UInt8) {
        sampler.noteOn(pitch: pitch, velocity: 90)
        if mode == .practice {
            practice.handle(.on(pitch: pitch, velocity: 90))
        }
    }

    private func attachMIDI() {
        midi.onNote = { message in
            if mode == .practice { practice.handle(message) }
        }
        midi.onConnectionLost = { practice.deviceLost() }
        fakePiano.onControl = handleFakeControl
    }

    private func load(viewWidth: Double) async {
        let width = ScoreEngine.layoutWidth(forViewWidth: viewWidth)
        guard viewWidth > 0, width != layoutWidth else { return }
        do {
            let loaded = try await ScoreEngine.shared.load(file, width: width)
            let sessionRunning = practice.session != nil
            score = loaded
            layoutWidth = width
            loadError = nil
            practice.noteIDPitch = loaded.pitches
            if !sessionRunning {
                demo.load(
                    PlaybackSchedule(
                        timemap: loaded.timemap, mei: loaded.mei, pitches: loaded.pitches, hands: practice.hands))
            }
        } catch {
            loadError = error.localizedDescription
        }
    }
}
