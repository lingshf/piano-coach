import Practice
import SwiftUI

/// The shared palette and sizes (docs/ux.md): one accent for both modes, light and dark.
enum Style {
    static let accent = Color.indigo
    static let star = Color.yellow
    static let tryAgain = Color.orange
    static let good = Color.green
    /// Kid-mode touch targets are at least 56 pt.
    static let kidTarget: CGFloat = 56
    static let cardBackground = Color(uiColor: .secondarySystemGroupedBackground)
    static let screenBackground = Color(uiColor: .systemGroupedBackground)
}

/// Stars out of three (R9), with a short pop-in when `animated` and Reduce Motion is off.
struct StarsView: View {
    let count: Int
    var size: CGFloat = 16
    var animated = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0

    var body: some View {
        HStack(spacing: size / 4) {
            ForEach(0..<Stars.max, id: \.self) { index in
                Image(systemName: index < visible ? "star.fill" : "star")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(index < visible ? Style.star : Color.secondary.opacity(0.5))
                    .scaleEffect(animating && index < count && index >= shown ? 0.6 : 1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(count) of \(Stars.max) stars"))
        .task {
            guard animating, count > 0 else { return }
            for step in 1...count {
                try? await Task.sleep(for: .milliseconds(350))
                withAnimation(.spring(duration: 0.35, bounce: 0.5)) { shown = step }
            }
        }
    }

    private var animating: Bool { animated && !reduceMotion }
    private var visible: Int { animating ? shown : count }
}

/// A profile's picture in a circle.
struct ProfileBadge: View {
    let profile: Profile
    var size: CGFloat = 44

    var body: some View {
        Text(profile.picture)
            .font(.system(size: size * 0.6))
            .frame(width: size, height: size)
            .background(Style.accent.opacity(0.15), in: Circle())
            .accessibilityHidden(true)
    }
}

/// "Who is playing?": large pictures with nicknames. No gate: switching is always allowed.
struct ProfilePickerView: View {
    @Environment(ProfileModel.self) private var profiles

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 24)], spacing: 24) {
                    ForEach(profiles.profiles) { profile in
                        Button {
                            profiles.select(profile.id)
                        } label: {
                            VStack(spacing: 12) {
                                ProfileBadge(profile: profile, size: 110)
                                Text(profile.nickname)
                                    .font(.title2.weight(.semibold))
                                    .foregroundStyle(.primary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 170)
                            .padding()
                            .background(Style.cardBackground, in: RoundedRectangle(cornerRadius: 24))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(profile.nickname))
                        .accessibilityIdentifier("profile-\(profile.nickname)")
                    }
                }
                .padding(24)
            }
            .background(Style.screenBackground)
            .navigationTitle("Who is playing?")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Parent area", systemImage: "lock") { profiles.showParentArea = true }
                        .accessibilityIdentifier("parentArea")
                }
            }
        }
    }
}

/// Shows `content` only after the parent gate (D11): the sum of two two-digit numbers.
struct ParentGated<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @Environment(ProfileModel.self) private var profiles
    @Environment(\.dismiss) private var dismiss
    @State private var answer = ""
    @State private var open = false
    @State private var wrong = false

    var body: some View {
        if open {
            content()
        } else {
            NavigationStack {
                VStack(spacing: 20) {
                    Image(systemName: "lock.shield").font(.system(size: 48)).foregroundStyle(Style.accent)
                    Text("For grown-ups").font(.title2.bold())
                    Text("Type the answer to continue.").foregroundStyle(.secondary)
                    Text(profiles.gateQuestion)
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .accessibilityIdentifier("gateQuestion")
                    TextField("Answer", text: $answer)
                        .keyboardType(.numberPad)
                        .textFieldStyle(.roundedBorder)
                        .font(.title2)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 200)
                        .accessibilityIdentifier("gateAnswer")
                        .onSubmit(check)
                    if wrong {
                        Text("Not quite. Here is a new question.").foregroundStyle(Style.tryAgain)
                    }
                    Button("Continue", action: check)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(answer.isEmpty)
                        .accessibilityIdentifier("gateContinue")
                }
                .padding(32)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
            }
            .onAppear { open = profiles.isGateOpen() }
        }
    }

    private func check() {
        open = profiles.answerGate(answer)
        wrong = !open
        answer = ""
    }
}

/// Profiles, piano, import and settings, behind the parent gate.
struct ParentAreaView: View {
    @Environment(ProfileModel.self) private var profiles
    @Environment(\.dismiss) private var dismiss
    @State private var editing: EditTarget?
    @State private var library = ScoreLibrary()
    @State private var showImporter = false
    @State private var message: String?

    enum EditTarget: Identifiable {
        case new
        case existing(Profile)
        var id: String {
            if case .existing(let p) = self { return p.id }
            return "new"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                SwiftUI.Section("Profiles") {
                    ForEach(profiles.profiles) { profile in
                        Button {
                            editing = .existing(profile)
                        } label: {
                            HStack(spacing: 12) {
                                ProfileBadge(profile: profile)
                                VStack(alignment: .leading) {
                                    Text(profile.nickname).foregroundStyle(.primary)
                                    Text(profile.mode == .kid ? "Kid" : "Adult")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityIdentifier("editProfile-\(profile.nickname)")
                    }
                    Button("Add profile", systemImage: "person.badge.plus") { editing = .new }
                        .disabled(profiles.profiles.count >= Profiles.maxProfiles)
                        .accessibilityIdentifier("addProfile")
                }
                SwiftUI.Section("Piano") {
                    NavigationLink {
                        DevicesView()
                    } label: {
                        Label("MIDI devices", systemImage: "pianokeys")
                    }
                }
                SwiftUI.Section {
                    Button("Import from Files…", systemImage: "square.and.arrow.down") { showImporter = true }
                    ForEach(library.imported) { score in
                        Label(score.title, systemImage: "doc.richtext")
                    }
                    .onDelete(perform: deleteImported)
                } header: {
                    Text("My scores")
                } footer: {
                    Text("MusicXML (.musicxml, .xml) or .mxl. Copies stay on this device only.")
                }
                SwiftUI.Section("Settings") {
                    NavigationLink {
                        AboutView()
                    } label: {
                        Label("About", systemImage: "info.circle")
                    }
                }
            }
            .navigationTitle("Parent area")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("parentAreaDone")
                }
            }
            .sheet(item: $editing) { target in
                ProfileEditor(target: target)
            }
            .fileImporter(
                isPresented: $showImporter, allowedContentTypes: LibraryView.importTypes,
                allowsMultipleSelection: true
            ) { result in
                Task { message = await LibraryView.importFiles(result, into: library).failures }
            }
            .alert(
                "Import failed",
                isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
        }
    }

    private func deleteImported(at offsets: IndexSet) {
        let files = offsets.map { library.imported[$0] }
        Task {
            for file in files {
                do {
                    try await library.delete(file)
                    let failures = await profiles.clearEverywhere(scoreId: file.id)
                    if !failures.isEmpty {
                        message = ProfileModel.clearFailed(failures)
                    }
                } catch {
                    message = error.localizedDescription
                }
            }
        }
    }
}

/// Add or change a profile: nickname, picture and mode. Deleting asks again and names what goes.
struct ProfileEditor: View {
    let target: ParentAreaView.EditTarget
    @Environment(ProfileModel.self) private var profiles
    @Environment(\.dismiss) private var dismiss
    @State private var nickname = ""
    @State private var picture = Profiles.pictures[0]
    @State private var mode = Profile.Mode.kid
    @State private var hidden: Set<Int> = []
    @State private var error: String?
    @State private var confirmDelete = false
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section("Nickname") {
                    TextField("Nickname (no real names)", text: $nickname)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("profileNickname")
                }
                SwiftUI.Section("Picture") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                        ForEach(Profiles.pictures, id: \.self) { item in
                            Button {
                                picture = item
                            } label: {
                                Text(item)
                                    .font(.system(size: 32))
                                    .frame(width: 52, height: 52)
                                    .background(
                                        picture == item ? Style.accent.opacity(0.25) : Color.clear, in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(item))
                            .accessibilityAddTraits(picture == item ? .isSelected : [])
                        }
                    }
                }
                SwiftUI.Section {
                    Picker("Mode", selection: $mode) {
                        Text("Kid").tag(Profile.Mode.kid)
                        Text("Adult").tag(Profile.Mode.adult)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("profileMode")
                } footer: {
                    Text("Kid mode: big buttons, stars and wait-mode practice. Adult mode: every practice option.")
                }
                if !isNew {
                    SwiftUI.Section {
                        ForEach(1...6, id: \.self) { level in
                            Toggle(
                                LibraryText.shelf(level),
                                isOn: Binding(
                                    get: { !hidden.contains(level) },
                                    set: { shown in
                                        if shown { hidden.remove(level) } else { hidden.insert(level) }
                                    })
                            )
                            .accessibilityIdentifier("showLevel-\(level)")
                        }
                    } header: {
                        Text("Kid shelves")
                    } footer: {
                        Text(
                            "Levels switched off are left off this profile's kid home. Unrated pieces are always shown."
                        )
                    }
                }
                if let error {
                    Text(error).foregroundStyle(Style.tryAgain)
                }
                if case .existing(let profile) = target, profiles.profiles.count > 1 {
                    SwiftUI.Section {
                        Button("Delete profile", role: .destructive) { confirmDelete = true }
                            .confirmationDialog(
                                "Delete \(profile.nickname)?", isPresented: $confirmDelete, titleVisibility: .visible
                            ) {
                                Button("Delete \(profile.nickname) and their history", role: .destructive) {
                                    run { try await profiles.delete(id: profile.id) }
                                }
                            } message: {
                                Text(
                                    "\(profile.nickname)'s practice history, stars and practice days are deleted from this device."
                                )
                            }
                    }
                }
            }
            .navigationTitle(isNew ? "New profile" : "Edit profile")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let (name, pic, mode) = (nickname, picture, mode)
                        switch target {
                        case .new: run { try await profiles.add(nickname: name, picture: pic, mode: mode) }
                        case .existing(let p):
                            let levels = hidden.sorted()
                            run {
                                try await profiles.change(
                                    id: p.id, nickname: name, picture: pic, mode: mode, hiddenLevels: levels)
                            }
                        }
                    }
                    .disabled(busy || nickname.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("saveProfile")
                }
            }
            .onAppear {
                if case .existing(let p) = target {
                    nickname = p.nickname
                    picture = p.picture
                    mode = p.mode
                    hidden = Set(p.hiddenLevels)
                }
            }
        }
    }

    private var isNew: Bool {
        if case .new = target { return true }
        return false
    }

    private func run(_ action: @escaping () async throws -> Void) {
        busy = true
        Task {
            do {
                try await action()
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}
