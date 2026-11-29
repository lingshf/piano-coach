import CoreMIDI
import InputCore
import PlaybackCore
import Practice
import ScoreCore
import SwiftUI

/// One piece: notation with the cursor, practice (wait mode) or demo, and the on-screen keyboard.
/// For a kid profile (`kid`) it is wait mode with goal one, big buttons and a star result (docs/ux.md).
struct ScoreScreen: View {
    enum Mode: String, CaseIterable, Identifiable {
        case practice, demo
        var id: Self { self }
        var title: LocalizedStringKey { self == .practice ? "Practice" : "Demo" }
    }

    let file: ScoreFile
    @Binding var showDevices: Bool
    var kid = false

    @Environment(MIDIManager.self) private var midi
    @Environment(AppSettings.self) private var settings
    @Environment(FakePiano.self) private var fakePiano
    @Environment(HistoryModel.self) private var history
    @Environment(ProfileModel.self) private var profiles
    @Environment(\.scenePhase) private var scenePhase

    @State private var score: LoadedScore?
    @State private var loadError: String?
    @State private var mode: Mode = .practice
    @State private var practice = PracticeController()
    @State private var tempo = TempoController()
    @State private var showTempoReport = false
    @State private var demo = DemoPlayer()
    @State private var sampler = SamplerOutput()
    @State private var showKeyboard = true
    @State private var showReport = false
    @State private var showSection = false
    @State private var layoutWidth = 0
    /// Score zoom in percent, remembered per profile (`ScoreZoomPreference`).
    @State private var zoom = ScoreZoom.standard
    /// The last layout (zoom, rotation) could not be drawn; the previous one stays on screen.
    @State private var renderError: String?
    /// The score follows the music until the player scrolls it by hand.
    @State private var following = true
    @State private var followRequest = 0
    @State private var demoError: String?
    /// The piano output of the current demo run, whose send failures pause the demo.
    @State private var pianoOutput: MIDIDeviceOutput?
    /// The piano stopped taking the demo (e.g. unplugged) and it paused before the connection changed.
    @State private var demoPausedByPiano = false
    @State private var fakeScripts: [FakePianoScript] = []
    /// What the running session practises, for its history entry.
    @State private var started: (context: PracticeHistory.Context, goal: Int, tempoPercent: Int)?
    /// The saved session's stars and whether they beat this piece's best (R9).
    @State private var result: (stars: Int, newBest: Bool)?

    var body: some View {
        VStack(spacing: 0) {
            controls
                .padding(.horizontal)
                .padding(.vertical, 8)
            // Piano warnings are about the connection, not the mode, so they show in both (R7).
            if !midi.health.unreleased.isEmpty || !midi.health.cleanupFailures.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    PianoWarnings(health: midi.health)
                }
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
            if settings.fakePianoEnabled {
                fakePianoBar
            }
            Divider()
            GeometryReader { geometry in
                Group {
                    if let score {
                        ScoreView(
                            score: score,
                            highlighted: mode == .practice ? practiceHighlight : demo.highlighted,
                            matched: mode == .practice && !tempo.isActive ? practice.matchedNoteIDs : [],
                            currentMeasureID: mode == .practice ? nil : demo.currentMeasureID,
                            restingMeasure: practice.section?.from,
                            following: $following,
                            onPinch: { setZoom(ScoreZoom.clamp(Double(zoom) * $0)) },
                            followRequest: followRequest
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
                .task(id: ScoreZoom.layoutWidth(forViewWidth: geometry.size.width, percent: zoom)) {
                    await load(viewWidth: geometry.size.width)
                }
            }
            if let renderError {
                Label(renderError, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .accessibilityIdentifier("renderError")
            }
            HStack(spacing: 8) {
                if let attribution = file.attribution {
                    Text(attribution)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("attribution")
                }
                Spacer(minLength: 0)
                zoomControls
            }
            .padding(.horizontal)
            .padding(.vertical, 4)
            if showKeyboard {
                Divider()
                KeyboardView(
                    expected: mode == .practice
                        ? (tempo.isActive ? tempo.expectedPitches : practice.expectedPitches) : [],
                    kid: kid,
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
            if !kid {
                ToolbarItem(placement: .principal) {
                    Picker("Mode", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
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
                tempo.pause()
            }
        }
        .onChange(of: practice.hands) { _, _ in
            if let score {
                demo.load(
                    PlaybackSchedule(
                        timemap: score.timemap, mei: score.mei, pitches: score.pitches, hands: practice.hands))
            }
        }
        .onChange(of: practice.section) { _, _ in
            // A new section jumps to its start.
            following = true
        }
        .onChange(of: showSection) { _, showing in
            // The section popover covered the score while the start moved: jump there now.
            if !showing { followRequest += 1 }
        }
        .onChange(of: practice.lastResult) { _, result in
            if result == .goalReached || result == .passLimitReached {
                saveWaitHistory()
                showReport = true
            }
        }
        .onChange(of: pianoOutput?.failure) { _, error in
            // The piano's output failed mid-demo (not because it went away, handled below): that demo
            // stops, releasing its notes best effort, and the next one plays on this device (R7.1).
            guard let error, demo.state == .playing, let run = pianoOutput,
                midi.demoDestination?.id == run.destination.id
            else { return }
            demo.stop()
            demoError = String(
                localized:
                    "\(run.destination.name) stopped responding (\(error)). Demo stopped; the next demo plays on this device."
            )
        }
        .onChange(of: sampler.lastError) { _, error in
            if error != nil, midi.demoDestination == nil {
                demo.pause()
            }
        }
        .onChange(of: midi.demoDestination) { _, piano in
            // The demo plays where the piano is: a change mid-demo pauses it (releasing its notes,
            // CC123 on a piano) rather than moving the sound somewhere the player didn't expect.
            guard demo.state == .playing || demoPausedByPiano else { return }
            demoPausedByPiano = false
            demo.pause()
            demoError =
                piano.map { String(localized: "Demo paused. Play continues on \($0.name).") }
                ?? String(localized: "The piano disconnected. Demo paused; Play continues on this device.")
        }
        .onChange(of: tempo.session?.isFinished) { _, finished in
            if finished == true {
                saveTempoHistory()
                showTempoReport = true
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
        .onChange(of: profiles.current?.id, initial: true) { _, id in
            zoom = ScoreZoomPreference.zoom(for: id)
        }
        .onDisappear {
            fakePiano.stop()
            demo.stop()
            tempo.stop()
            midi.onNotes = nil
            midi.onDelivered = nil
            midi.onConnectionLost = nil
            fakePiano.onControl = nil
        }
        .sheet(isPresented: $showReport, onDismiss: practice.clearEndedReport) {
            if kid, let profile = profiles.current {
                KidResultView(
                    profile: profile, stars: result?.stars ?? 0, newBest: result?.newBest ?? false,
                    onAgain: practiseAgain)
            } else if let report = practice.endedReport ?? practice.report {
                ReportView(report: report, onRestart: practiseAgain)
            }
        }
        .sheet(isPresented: $showTempoReport, onDismiss: tempo.clearEndedReport) {
            if let report = tempo.endedReport ?? tempo.liveReport {
                TempoReportView(report: report, onRestart: practiseAgain)
            }
        }
    }

    // MARK: - Zoom

    private var zoomControls: some View {
        let size: CGFloat = kid ? 56 : 32
        return HStack(spacing: 4) {
            Button {
                setZoom(ScoreZoom.zoomOut(zoom))
            } label: {
                Image(systemName: "minus.magnifyingglass").frame(minWidth: size, minHeight: size)
            }
            .keyboardShortcut("-", modifiers: .command)
            .disabled(zoom <= ScoreZoom.min)
            .accessibilityLabel("Zoom out")
            .accessibilityIdentifier("zoomOut")
            Button {
                setZoom(ScoreZoom.standard)
            } label: {
                Text("\(zoom)%").monospacedDigit().frame(minWidth: size * 1.5, minHeight: size)
            }
            .keyboardShortcut("0", modifiers: .command)
            .accessibilityLabel("Zoom \(zoom) percent, reset")
            .accessibilityIdentifier("zoomReset")
            Button {
                setZoom(ScoreZoom.zoomIn(zoom))
            } label: {
                Image(systemName: "plus.magnifyingglass").frame(minWidth: size, minHeight: size)
            }
            .keyboardShortcut("+", modifiers: .command)
            .disabled(zoom >= ScoreZoom.max)
            .accessibilityLabel("Zoom in")
            .accessibilityIdentifier("zoomIn")
        }
        .buttonStyle(.bordered)
        .font(kid ? .title2 : .body)
    }

    private func setZoom(_ percent: Int) {
        zoom = ScoreZoom.clamp(Double(percent))
        if let id = profiles.current?.id {
            ScoreZoomPreference.remember(zoom, for: id)
        }
    }

    // MARK: - Controls

    @ViewBuilder
    private var controls: some View {
        switch (kid, mode) {
        case (true, .practice): kidPracticeControls
        case (true, .demo): kidDemoControls
        case (false, .practice): practiceControls
        case (false, .demo): demoControls
        }
    }

    @ViewBuilder
    private var practiceControls: some View {
        if let session = tempo.session {
            tempoControls(session)
        } else if let session = practice.session {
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
                Button("End", systemImage: "xmark", action: endPractice)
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
        Toggle("In tempo", isOn: $tempo.enabled)
            .fixedSize()
            .accessibilityIdentifier("tempoToggle")
        if tempo.enabled {
            Stepper(tempoTitle, value: $tempo.tempoPercent, in: TempoSession.tempoPercentRange, step: 5)
                .fixedSize()
            Toggle("Metronome", isOn: $tempo.metronome)
                .fixedSize()
        } else {
            Stepper("Goal: \(practice.goal) clean in a row", value: $practice.goal, in: 1...10)
                .fixedSize()
        }
        Spacer(minLength: 0)
        Button("Start", systemImage: "play.fill", action: startPractice)
            .buttonStyle(.borderedProminent)
            .disabled(score == nil)
        if let error = tempo.enabled ? tempo.setupError : practice.setupError {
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
    }

    private var sectionTitle: String {
        guard let section = practice.section else { return String(localized: "Whole piece") }
        return section.title
    }

    /// How often the performance order plays a written measure (R8.10): more than once inside repeats.
    private func timesPlayed(_ measure: Int) -> Int {
        max(1, score?.performance?.measures.filter { $0.measure == measure }.count ?? 1)
    }

    private var sectionEditor: some View {
        let range = score?.measureRange ?? 1...1
        let section = { practice.section ?? Practice.Section(from: range.lowerBound, to: range.upperBound) }
        // With repeats a section may end on an earlier written measure played later (R8.10), so the ends
        // move independently; otherwise they stay in ascending order.
        let repeats = score?.performance?.hasRepeats ?? false
        let from = Binding(
            get: { section().from },
            set: { value in
                practice.section = Practice.Section(
                    from: value, to: repeats ? section().to : max(value, section().to),
                    fromOccurrence: min(section().fromOccurrence, timesPlayed(value)))
            }
        )
        let to = Binding(
            get: { section().to },
            set: { value in
                let from = repeats ? section().from : min(value, section().from)
                practice.section = Practice.Section(
                    from: from, to: value, fromOccurrence: min(section().fromOccurrence, timesPlayed(from)))
            }
        )
        let occurrence = Binding(
            get: { section().fromOccurrence },
            set: { practice.section = Practice.Section(from: section().from, to: section().to, fromOccurrence: $0) }
        )
        let times = timesPlayed(from.wrappedValue)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Practise a section").font(.headline)
            Stepper("From measure \(from.wrappedValue)", value: from, in: range)
            if times > 1 {
                Stepper("Starting time \(occurrence.wrappedValue) of \(times)", value: occurrence, in: 1...times)
                    .accessibilityIdentifier("sectionOccurrence")
            }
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

    private var tempoTitle: String {
        let bpm = score.map { TempoController.markedBpm($0) * Double(tempo.tempoPercent) / 100 }
        // Parsed tempos are bounded (R8); still never convert a non-finite or huge value.
        let beat = bpm.flatMap { Int(exactly: $0.rounded()) }.map { " · ♩=\($0)" } ?? ""
        return String(localized: "Tempo \(tempo.tempoPercent)%\(beat)")
    }

    private var practiceHighlight: Set<String> {
        tempo.isActive ? tempo.currentNoteIDs : practice.currentNoteIDs
    }

    private func tempoControls(_ session: TempoSession) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tempoHeadline(session))
                    .font(.headline)
                    .monospacedDigit()
                    .accessibilityIdentifier("tempoStatus")
                tempoResultText
            }
            Spacer()
            if session.isFinished {
                Button("Report") { showTempoReport = true }
                    .buttonStyle(.borderedProminent)
            } else if session.isPaused {
                Button("Resume", systemImage: "play.fill", action: tempo.resume)
                    .buttonStyle(.borderedProminent)
            } else {
                Button("Pause", systemImage: "pause.fill", action: tempo.pause)
            }
            if tempo.pausedForDeviceLoss {
                Button("Reconnect", systemImage: "cable.connector") { showDevices = true }
            }
            Button("Restart", systemImage: "arrow.counterclockwise", action: tempo.restart)
            Button("End", systemImage: "xmark") {
                showTempoReport = tempo.end()
            }
        }
        .labelStyle(.iconOnly)
        .controlSize(.large)
    }

    private func tempoHeadline(_ session: TempoSession) -> String {
        let graded = session.grades.compactMap { $0 }
        let count = { (grade: TempoSession.Grade) in graded.count { $0.grade == grade } }
        return String(
            localized:
                "♩=\(Int(session.bpm.rounded())) · On time \(count(.onTime)) · Early \(count(.early)) · Late \(count(.late)) · Missed \(count(.missed))"
        )
    }

    @ViewBuilder
    private var tempoResultText: some View {
        if tempo.pausedForDeviceLoss {
            Label("Piano disconnected – practice paused", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
        } else if tempo.session?.isPaused == true {
            Text("Paused").foregroundStyle(.secondary)
        } else if let beat = tempo.countInBeat {
            Text("Count-in \(beat)…").foregroundStyle(.blue)
        } else if tempo.session?.isFinished == true {
            Label("Finished", systemImage: "flag.checkered")
        } else {
            switch tempo.lastResult {
            case .wrong: Label("Wrong note", systemImage: "xmark.circle.fill").foregroundStyle(.red)
            case .match: Label("Good – keep going", systemImage: "checkmark.circle").foregroundStyle(.green)
            case .onTime: Label("On time", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .early: Label("Early", systemImage: "arrow.left.circle.fill").foregroundStyle(.orange)
            case .late: Label("Late", systemImage: "arrow.right.circle.fill").foregroundStyle(.orange)
            case .ignored, .none: Text("Play the highlighted notes in time").foregroundStyle(.secondary)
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
        let piano = midi.demoPiano
        // Where the demo plays follows the piano connection, so this opens it.
        Button {
            showDevices = true
        } label: {
            Label(
                piano.map { String(localized: "Plays on \($0.name)") } ?? String(localized: "Plays on this device"),
                systemImage: piano == nil ? "speaker.wave.2" : "pianokeys"
            )
            .labelStyle(.titleAndIcon)
            .font(.callout)
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("demoRoute")
        if let error = demoError ?? (piano == nil ? sampler.lastError : pianoOutput?.failure) {
            Label(error, systemImage: "speaker.slash")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.red)
                .font(.callout)
        } else if piano == nil, let warning = sampler.soundWarning {
            Label(warning, systemImage: "exclamationmark.triangle")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.orange)
                .font(.callout)
        }
    }

    // MARK: - Kid mode

    /// At most three main actions: Start (or Pause/Resume) and End, Listen; hands and speed as icons.
    @ViewBuilder
    private var kidPracticeControls: some View {
        if let session = practice.session {
            HStack(spacing: 16) {
                kidResultText
                    .font(.title3.bold())
                    .frame(maxWidth: .infinity, alignment: .leading)
                if session.isFinished {
                    kidButton("Stars", systemImage: "star.fill", prominent: true) { showReport = true }
                } else if session.isPaused {
                    kidButton("Go on", systemImage: "play.fill", prominent: true, action: practice.resume)
                } else {
                    kidButton("Pause", systemImage: "pause.fill", action: practice.pause)
                }
                if practice.pausedForDeviceLoss {
                    kidButton("Piano", systemImage: "cable.connector") { showDevices = true }
                }
                kidButton("Stop", systemImage: "stop.fill", action: endPractice)
                    .accessibilityIdentifier("kidEnd")
            }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { kidSetup }
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 16) { kidHands }
                    HStack(spacing: 16) { kidStartAndListen }
                }
            }
        }
    }

    @ViewBuilder private var kidSetup: some View {
        kidHands
        Spacer(minLength: 0)
        kidStartAndListen
    }

    @ViewBuilder private var kidHands: some View {
        kidChoice("Left", image: "hand.raised.fill", mirrored: true, selected: practice.hands == .left) {
            practice.hands = .left
        }
        kidChoice("Right", image: "hand.raised.fill", selected: practice.hands == .right) {
            practice.hands = .right
        }
        kidChoice("Both", image: "hands.clap.fill", selected: practice.hands == .both) {
            practice.hands = .both
        }
    }

    @ViewBuilder private var kidStartAndListen: some View {
        kidButton("Listen", systemImage: "ear.fill") {
            mode = .demo
            playDemo()
        }
        .disabled(score == nil)
        kidButton("Start", systemImage: "play.fill", prominent: true, action: startPractice)
            .disabled(score == nil)
            .accessibilityIdentifier("kidStart")
    }

    /// Listening: pause or play, back to practice, and the tortoise/rabbit/normal speed.
    private var kidDemoControls: some View {
        HStack(spacing: 16) {
            if demo.state == .playing {
                kidButton("Pause", systemImage: "pause.fill", action: demo.pause)
            } else {
                kidButton("Play", systemImage: "play.fill", prominent: true, action: playDemo)
            }
            kidChoice("Slow", image: "tortoise.fill", selected: demo.speed == 0.5) { demo.speed = 0.5 }
            kidChoice("Faster", image: "hare.fill", selected: demo.speed == 0.75) { demo.speed = 0.75 }
            kidChoice("Normal", image: "figure.walk", selected: demo.speed == 1) { demo.speed = 1 }
            Spacer(minLength: 0)
            kidButton("Back", systemImage: "arrow.uturn.backward") { mode = .practice }
        }
    }

    /// Never a red cross or "wrong" for a kid: an orange "Try again" and a green "Great!".
    @ViewBuilder
    private var kidResultText: some View {
        if practice.pausedForDeviceLoss {
            Label("Ask a grown-up to connect the piano", systemImage: "pianokeys").foregroundStyle(Style.tryAgain)
        } else if practice.session?.isPaused == true {
            Label("Paused", systemImage: "pause.circle").foregroundStyle(.secondary)
        } else {
            switch practice.lastResult {
            case .wrong:
                Label("Try again", systemImage: "arrow.uturn.backward.circle.fill").foregroundStyle(Style.tryAgain)
            case .match, .eventCompleted:
                Label("Great!", systemImage: "hand.thumbsup.fill").foregroundStyle(Style.good)
            case .passCompleted: Label("Once more!", systemImage: "repeat").foregroundStyle(Style.accent)
            case .goalReached, .passLimitReached:
                Label("You did it!", systemImage: "star.fill").foregroundStyle(Style.star)
            case .ignored, .none: Label("Play the glowing notes", systemImage: "music.note").foregroundStyle(.secondary)
            }
        }
    }

    private func kidButton(
        _ title: LocalizedStringKey, systemImage: String, prominent: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.title3.bold())
                .padding(.horizontal, 8)
                .frame(minWidth: Style.kidTarget, minHeight: Style.kidTarget)
        }
        .buttonStyle(KidButtonStyle(prominent: prominent))
    }

    private func kidChoice(
        _ title: LocalizedStringKey, image: String, mirrored: Bool = false, selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: image)
                    .font(.title2)
                    .scaleEffect(x: mirrored ? -1 : 1)
                Text(title).font(.caption.bold())
            }
            .frame(minWidth: Style.kidTarget, minHeight: Style.kidTarget)
        }
        .buttonStyle(KidButtonStyle(prominent: selected))
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - Fake piano (testing)

    private var fakePianoBar: some View {
        HStack(spacing: 12) {
            Menu {
                Button("Play this piece (1 wrong note)") { playFakePiece(wrongNote: true) }
                Button("Play this piece") { playFakePiece(wrongNote: false) }
                if tempo.enabled {
                    Button("Play this piece in time (1 wrong note)") { playFakePieceInTime() }
                }
                // Repeated, so it is still playing however long the next steps take (A14b).
                Button("Play this piece slowly") { playFakePiece(wrongNote: false, gapMs: 1500, repeats: 8) }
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
            } label: {
                Label("Fake piano", systemImage: "testtube.2")
            }
            .accessibilityIdentifier("fakePianoMenu")
            // A plain button, not a menu item: opening the menu while a demo plays can hold the UI test
            // for 60 s waiting for idle, long enough for the demo to end (A17 run 46276597260).
            Group {
                if fakePiano.isPlugged {
                    Button("Unplug", systemImage: "powerplug", action: fakePiano.unplug)
                        .accessibilityIdentifier("fakePianoUnplug")
                } else {
                    Button("Plug in", systemImage: "powerplug.fill", action: fakePiano.plugIn)
                        .accessibilityIdentifier("fakePianoPlugIn")
                }
            }
            .labelStyle(.iconOnly)
            Button {
                fakePiano.failsOutput.toggle()
            } label: {
                Label(
                    fakePiano.failsOutput ? "Output fails" : "Output works",
                    systemImage: fakePiano.failsOutput ? "speaker.slash" : "speaker.wave.1")
            }
            .labelStyle(.iconOnly)
            .accessibilityIdentifier("fakePianoFailOutput")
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

    /// Plays the rest of the current pass (or the whole piece for the chosen hands) on the fake piano,
    /// then `repeats - 1` more whole passes.
    private func playFakePiece(wrongNote: Bool, gapMs: Int64 = 350, repeats: Int = 1) {
        let events: [ExpectedEvent]
        let pass: [ExpectedEvent]
        if let session = practice.session {
            pass = session.events
            events = Array(session.events[min(session.currentIndex, session.events.count)...])
        } else if let score {
            pass = score.events(for: practice.hands)
            events = pass
        } else {
            return
        }
        let chords = (events + Array(repeating: pass, count: max(0, repeats - 1)).joined()).map(\.pitches)
        fakePiano.play(
            .playAlong(
                name: "this piece", chords: chords, gapMs: gapMs,
                wrongBefore: wrongNote ? min(1, chords.count - 1) : nil))
    }

    /// Starts tempo practice from the script's `start` step and plays every event at its due time.
    private func playFakePieceInTime() {
        guard let score,
            let plan = try? TempoController.plan(
                score: score, hands: practice.hands, section: practice.section, tempoPercent: tempo.tempoPercent)
        else { return }
        let chords = plan.events.map(\.pitches)
        fakePiano.play(
            .inTime(name: "this piece in time", chords: chords, dueMs: plan.due, wrongBefore: min(1, chords.count - 1)))
    }

    private func handleFakeControl(_ action: FakePianoScript.Action) {
        switch action {
        case .start:
            if tempo.enabled || practice.session == nil {
                startPractice()
            }
        case .pause:
            tempo.pause()
            practice.pause()
        case .resume:
            if tempo.isActive { tempo.resume() } else { practice.resume() }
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
        tempo.pause()
        sampler.suspend()
    }

    /// A connected piano plays the demo itself (no sound here); with no piano it plays on this device.
    private func playDemo() {
        following = true
        demoPausedByPiano = false
        // The piano's output is checked first; if it can't be used the demo plays here, saying why (R7.1).
        var notice: String?
        var pianoRun: MIDIDeviceOutput?
        switch midi.demoOutput() {
        case .piano(let endpoint):
            if let piano = midi.destinations.first(where: { $0.id == endpoint.id }) {
                let run = MIDIDeviceOutput(midi: midi, destination: piano)
                if run.prepare() {
                    pianoRun = run
                } else {
                    notice = Self.describe(
                        .notUsable(piano: piano.name, cause: String(localized: "its MIDI output is unavailable")))
                }
            }
        case .device(let reason):
            notice = reason.map(Self.describe)
        }
        let output: NoteOutput = pianoRun ?? sampler
        guard output.prepare() else {
            demo.pause()
            demoError = sampler.lastError ?? String(localized: "Sound is unavailable.")
            return
        }
        demoError = notice
        // The previous run's failure was shown when it paused; its unreleased notes stay in `midi.health`.
        pianoOutput = pianoRun
        demo.play(through: output)
    }

    static func describe(_ notice: DemoNotice) -> String {
        switch notice {
        case .notUsable(let piano, let cause):
            String(localized: "\(piano)'s output can't be used (\(cause)). The demo plays on this device.")
        case .faulted(let piano, let cause):
            String(
                localized:
                    "\(piano) stopped responding (\(cause)). Demos play on this device until you reconnect it.")
        }
    }

    private func startPractice() {
        guard let score else { return }
        following = true
        if kid {
            // Kid practice is wait mode with goal one clean pass (docs/ux.md).
            tempo.enabled = false
            practice.goal = 1
        }
        started = (
            PracticeHistory.Context(
                scoreId: file.id, scoreTitle: score.title, hands: practice.hands, section: practice.section),
            practice.goal, tempo.tempoPercent
        )
        if tempo.enabled {
            practice.stop()
            tempo.clickOutput = sampler
            tempo.start(score: score, hands: practice.hands, section: practice.section)
        } else {
            practice.start(score: score)
        }
    }

    private func practiseAgain() {
        if tempo.enabled {
            if tempo.isActive { tempo.restart() } else { startPractice() }
        } else if practice.session == nil {
            startPractice()
        } else {
            practice.restart()
        }
    }

    /// Ends a running session; one ended after at least one pass is saved (R9.1) and shows its report.
    private func endPractice() {
        let running = practice.session.map { !$0.isFinished } ?? false
        showReport = practice.end()
        if running, showReport {
            saveWaitHistory()
        }
    }

    private func saveWaitHistory() {
        result = nil
        guard let started, let report = practice.endedReport ?? practice.report,
            let entry = PracticeHistory.entry(
                id: UUID().uuidString, context: started.context, goal: started.goal, report: report,
                finishedAtMs: Self.nowMs())
        else { return }
        save(entry)
    }

    private func saveTempoHistory() {
        result = nil
        guard let started, let report = tempo.liveReport,
            let entry = PracticeHistory.entry(
                id: UUID().uuidString, context: started.context, tempoPercent: started.tempoPercent, report: report,
                finishedAtMs: Self.nowMs())
        else { return }
        save(entry)
    }

    private func save(_ entry: HistoryEntry) {
        let best = Stars.best(in: history.entries, scoreId: entry.scoreId)
        let stars = Stars.of(entry)
        result = (stars, stars > best)
        history.add(entry)
    }

    private static func nowMs() -> Int64 { Int64((Date().timeIntervalSince1970 * 1000).rounded()) }

    private func keyboardPressed(_ pitch: UInt8) {
        sampler.noteOn(pitch: pitch, velocity: 90)
        if mode == .practice {
            routeNote(.on(pitch: pitch, velocity: 90), arrival: inputTimeline.arrive())
        }
    }

    private func routeNote(_ message: NoteMessage, arrival: InputTimeline.Receipt) {
        if tempo.isActive {
            tempo.handle(message, arrival: arrival)
        } else {
            practice.handle(message)
        }
    }

    private func attachMIDI() {
        midi.onNotes = { messages, arrival in
            guard mode == .practice else { return }
            for message in messages {
                if tempo.isActive { tempo.enqueue(message, arrival: arrival) } else { practice.handle(message) }
            }
        }
        midi.onDelivered = { tempo.inputDelivered() }
        midi.onConnectionLost = {
            practice.deviceLost()
            tempo.deviceLost()
        }
        fakePiano.onControl = handleFakeControl
    }

    private func load(viewWidth: Double) async {
        let width = ScoreZoom.layoutWidth(forViewWidth: viewWidth, percent: zoom)
        guard viewWidth > 0, width != layoutWidth else { return }
        do {
            let loaded = try await ScoreEngine.shared.load(file, width: width)
            // A newer layout (zoom, rotation) replaced this one while it was drawn.
            guard !Task.isCancelled else { return }
            // A relayout keeps every note id (same seed, same file), so a running demo or session
            // keeps going on the new layout.
            let firstLayout = score == nil
            let sessionRunning = practice.session != nil
            score = loaded
            layoutWidth = width
            loadError = nil
            renderError = nil
            practice.noteIDPitch = loaded.pitches
            if firstLayout, !sessionRunning {
                demo.load(
                    PlaybackSchedule(
                        timemap: loaded.timemap, mei: loaded.mei, pitches: loaded.pitches, hands: practice.hands))
            }
        } catch  where score != nil {
            // A new layout failed: keep the one on screen and say why.
            renderError = String(localized: "The score could not be drawn at \(zoom)%: \(error.localizedDescription)")
        } catch {
            loadError = error.localizedDescription
        }
    }
}

/// Each profile's score zoom, under its own key: saving one profile's zoom never reads or rewrites
/// another's, so nothing read badly can overwrite them.
enum ScoreZoomPreference {
    static func key(for profileId: String) -> String { "scoreZoom.\(profileId)" }

    static func zoom(for profileId: String?) -> Int {
        guard let profileId, let saved = UserDefaults.standard.object(forKey: key(for: profileId)) as? Int else {
            return ScoreZoom.standard
        }
        return ScoreZoom.clamp(Double(saved))
    }

    static func remember(_ percent: Int, for profileId: String) {
        UserDefaults.standard.set(ScoreZoom.clamp(Double(percent)), forKey: key(for: profileId))
    }
}

extension Practice.Section {
    /// "Measures 1–4", or "Measures 1 (2nd time)–4" when the section starts at a repeated pass (R8.10).
    var title: String {
        guard fromOccurrence > 1 else { return String(localized: "Measures \(from)–\(to)") }
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        let ordinal = formatter.string(from: NSNumber(value: fromOccurrence)) ?? "\(fromOccurrence)"
        return String(localized: "Measures \(from) (\(ordinal) time)–\(to)")
    }
}

/// Big rounded kid buttons: filled with the accent when prominent or selected, tinted otherwise.
struct KidButtonStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(prominent ? Color.white : Style.accent)
            .background(
                prominent ? AnyShapeStyle(Style.accent) : AnyShapeStyle(Style.accent.opacity(0.12)),
                in: RoundedRectangle(cornerRadius: 16)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
    }
}
