import SwiftUI
import TTApplication
import TTDesignSystem
import TTDomain

/// Manage a trip's tribe: see everyone, add a new member, or remove one. Backed by the
/// shared `TribeModel`, so changes here ripple through the rest of the trip immediately.
struct MembersView: View {
    @Environment(TribeModel.self) private var tribe
    let tripID: TripID

    @State private var showingAdd = false

    var body: some View {
        List {
            if let message = tribe.errorMessage {
                Section {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(TTTheme.warning)
                }
            }
            Section("Tribe (\(tribe.members.count))") {
                ForEach(tribe.members) { member in
                    MemberRowView(member: member)
                        .swipeActions(edge: .trailing) {
                            if tribe.canRemove(member) {
                                Button(role: .destructive) {
                                    Task { await tribe.removeMember(member) }
                                } label: {
                                    Label("Remove", systemImage: "person.badge.minus")
                                }
                            }
                        }
                }
            }
        }
        .navigationTitle("Travel Tribe")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingAdd = true
                } label: {
                    Image(systemName: "person.badge.plus")
                }
                .accessibilityLabel("Add member")
            }
        }
        .sheet(isPresented: $showingAdd) {
            AddMemberView { name, role in
                Task { await tribe.addMember(name: name, role: role) }
            }
        }
    }
}

private struct MemberRowView: View {
    let member: TribeMember

    var body: some View {
        HStack(spacing: TTTheme.Spacing.md) {
            TTAvatar(emoji: member.emoji, initials: member.initials, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: TTTheme.Spacing.xs) {
                    Text(member.name).font(.body.weight(.medium))
                    if member.isCurrentUser {
                        Text("you").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Text(member.role.rawValue.capitalized)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if member.role == .owner {
                Image(systemName: "crown.fill")
                    .font(.caption)
                    .foregroundStyle(TTTheme.warning)
            }
        }
        .padding(.vertical, 2)
    }
}

/// A small form to add a tribe member: a name and a role.
private struct AddMemberView: View {
    @Environment(\.dismiss) private var dismiss
    let onAdd: (String, TripRole) -> Void

    @State private var name = ""
    @State private var role: TripRole = .traveler

    var body: some View {
        NavigationStack {
            Form {
                Section("Member") {
                    TextField("Name", text: $name)
                }
                Section("Role") {
                    Picker("Role", selection: $role) {
                        ForEach(selectableRoles, id: \.self) { role in
                            Text(role.rawValue.capitalized).tag(role)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }
            .navigationTitle("Add Member")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        onAdd(name, role)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    // Owner is assigned at trip creation and via transfer, not when inviting someone.
    private var selectableRoles: [TripRole] { [.organizer, .traveler, .guest] }
}
