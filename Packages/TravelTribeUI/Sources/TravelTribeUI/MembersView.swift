import SwiftUI
import TTApplication
import TTDesignSystem
import TTDomain
import TTPermissions

/// Manage a trip's tribe: see everyone, add a new member (name, role, phone), message a
/// member on WhatsApp, or remove one. Backed by the shared `TribeModel`, so changes here
/// ripple through the rest of the trip immediately.
struct MembersView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(TribeModel.self) private var tribe
    @Environment(\.openURL) private var openURL
    let tripID: TripID
    let tripName: String
    /// Closes the whole trip screen once the trip itself has been deleted.
    let onTripDeleted: () -> Void

    @State private var showingAdd = false
    @State private var showingInvite = false
    @State private var showingDeleteConfirm = false
    @State private var isDeleting = false

    var body: some View {
        List {
            if let message = tribe.errorMessage {
                Section {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(TTTheme.warning)
                }
            }
            Section {
                Button {
                    showingInvite = true
                } label: {
                    Label("Invite friends", systemImage: "person.crop.circle.badge.plus")
                        .font(.body.weight(.medium))
                }
            } footer: {
                Text("Share a link or QR code, or invite by email or message.")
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
                        .swipeActions(edge: .leading) {
                            if let url = whatsAppURL(for: member) {
                                Button {
                                    openURL(url)
                                } label: {
                                    Label("WhatsApp", systemImage: "message.fill")
                                }
                                .tint(TTTheme.success)
                            }
                        }
                }
            }

            if tribe.currentUserHas(.tripDelete) {
                Section {
                    Button(role: .destructive) {
                        showingDeleteConfirm = true
                    } label: {
                        Label("Delete Trip", systemImage: "trash")
                    }
                    .disabled(isDeleting)
                } header: {
                    Text("Danger Zone")
                } footer: {
                    Text("Permanently deletes \(tripName) for everyone. This can't be undone.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(TTTheme.background)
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
            AddMemberView { name, role, phone in
                Task { await tribe.addMember(name: name, role: role, phoneNumber: phone) }
            }
        }
        .sheet(isPresented: $showingInvite) {
            InviteView(tripID: tripID, tripName: tripName)
        }
        .confirmationDialog(
            "Delete \(tripName)?",
            isPresented: $showingDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete Trip", role: .destructive) {
                Task { await deleteTrip() }
            }
        } message: {
            Text("This removes the trip, its itinerary, expenses, and chat for everyone. This can't be undone.")
        }
    }

    private func whatsAppURL(for member: TribeMember) -> URL? {
        guard !member.isCurrentUser, let link = member.whatsAppURLString else { return nil }
        return URL(string: link)
    }

    private func deleteTrip() async {
        isDeleting = true
        do {
            try await environment.tripRepository.softDelete(
                id: tripID, by: environment.currentUser.id, at: environment.clock.now
            )
            onTripDeleted()
        } catch {
            isDeleting = false
        }
    }
}

private struct MemberRowView: View {
    @Environment(\.openURL) private var openURL
    let member: TribeMember

    var body: some View {
        HStack(spacing: TTTheme.Spacing.md) {
            TTAvatar(emoji: member.emoji, initials: member.initials, size: 44, isCurrentUser: member.isCurrentUser)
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
                if let phone = member.phoneNumber {
                    Label(phone, systemImage: "phone")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if !member.isCurrentUser, let link = member.whatsAppURLString, let url = URL(string: link) {
                Button {
                    openURL(url)
                } label: {
                    Image(systemName: "message.fill")
                        .foregroundStyle(TTTheme.success)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Message \(member.name) on WhatsApp")
            }
            if member.role == .owner {
                Image(systemName: "crown.fill")
                    .font(.caption)
                    .foregroundStyle(TTTheme.warning)
            }
        }
        .padding(.vertical, 2)
    }
}

/// A small form to add a tribe member: name, role, and an optional phone number used to
/// message them on WhatsApp.
private struct AddMemberView: View {
    @Environment(\.dismiss) private var dismiss
    let onAdd: (String, TripRole, String?) -> Void

    @State private var name = ""
    @State private var role: TripRole = .traveler
    @State private var phone = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Member") {
                    TextField("Name", text: $name)
                    TextField("Phone (e.g. +39 320 111 2233)", text: $phone)
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                }
                Section {
                    Picker("Role", selection: $role) {
                        ForEach(selectableRoles, id: \.self) { role in
                            Text(role.rawValue.capitalized).tag(role)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("Role")
                } footer: {
                    Text("Add a phone number with its country code to message this traveler on WhatsApp from their profile.")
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
                        onAdd(name, role, phone)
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
