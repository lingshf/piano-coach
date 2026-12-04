import Practice
import SwiftUI

/// The shared palette and sizes (docs/ux.md): one accent, light and dark.
enum Style {
    static let accent = Color.indigo
    static let star = Color.yellow
    static let tryAgain = Color.orange
    static let good = Color.green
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

/// "Who is playing?": large pictures with nicknames.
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
                    Button("Profiles", systemImage: "person.2") { profiles.showProfiles = true }
                        .accessibilityIdentifier("manageProfiles")
                }
            }
        }
    }
}

/// The users on this device: add, rename or delete. Each has their own history and stars.
struct ProfilesView: View {
    @Environment(ProfileModel.self) private var profiles
    @Environment(\.dismiss) private var dismiss
    @State private var editing: ProfileEditTarget?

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
                                Text(profile.nickname).foregroundStyle(.primary)
                            }
                        }
                        .accessibilityIdentifier("editProfile-\(profile.nickname)")
                    }
                    Button("Add profile", systemImage: "person.badge.plus") { editing = .new }
                        .disabled(profiles.profiles.count >= Profiles.maxProfiles)
                        .accessibilityIdentifier("addProfile")
                }
            }
            .navigationTitle("Profiles")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("profilesDone")
                }
            }
            .sheet(item: $editing) { target in
                ProfileEditor(target: target)
            }
        }
    }
}

/// A new profile, or one to rename or delete.
enum ProfileEditTarget: Identifiable {
    case new
    case existing(Profile)

    var id: String {
        if case .existing(let p) = self { return p.id }
        return "new"
    }
}

/// Add or change a profile: nickname and picture. Deleting asks again and names what goes.
struct ProfileEditor: View {
    let target: ProfileEditTarget
    @Environment(ProfileModel.self) private var profiles
    @Environment(\.dismiss) private var dismiss
    @State private var nickname = ""
    @State private var picture = Profiles.pictures[0]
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
                if let error {
                    Text(error).foregroundStyle(Style.tryAgain)
                }
                if case .existing(let profile) = target, profiles.profiles.count > 1 {
                    SwiftUI.Section {
                        Button("Delete profile", role: .destructive) { confirmDelete = true }
                            .accessibilityIdentifier("deleteProfile")
                            .confirmationDialog(
                                "Delete \(profile.nickname)?", isPresented: $confirmDelete, titleVisibility: .visible
                            ) {
                                Button("Delete \(profile.nickname) and their history", role: .destructive) {
                                    run { try await profiles.delete(id: profile.id) }
                                }
                            } message: {
                                Text(
                                    "\(profile.nickname)'s practice history, practice days and stars are deleted from this device. This cannot be undone."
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
                        let (name, pic) = (nickname, picture)
                        switch target {
                        case .new: run { try await profiles.add(nickname: name, picture: pic) }
                        case .existing(let p):
                            run { try await profiles.change(id: p.id, nickname: name, picture: pic) }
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
