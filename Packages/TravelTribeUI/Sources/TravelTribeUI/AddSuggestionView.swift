import PhotosUI
import SwiftUI
import TTApplication
import TTDesignSystem
import TTDomain
import TTFoundation

/// A form to propose a new place, restaurant, activity, or other idea to the group:
/// kind, title, description, cost, estimated duration, a location to search on a map, and
/// photos.
struct AddSuggestionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let baseCurrency: Currency
    let onAdd: (SuggestionDraft) -> Void

    @State private var kind: SuggestionKind = .destination
    @State private var title = ""
    @State private var details = ""
    @State private var hasCost = false
    @State private var costText = ""
    @State private var durationMinutes = 0
    @State private var locationText = ""
    @State private var photoSelections: [PhotosPickerItem] = []
    @State private var photos: [MediaRef] = []

    var body: some View {
        NavigationStack {
            Form {
                Section("Suggestion") {
                    Picker("Type", selection: $kind) {
                        ForEach(SuggestionKind.allCases, id: \.self) { kind in
                            Text("\(kind.emoji)  \(kind.label)").tag(kind)
                        }
                    }
                    TextField("Title", text: $title)
                    TextField("Description", text: $details, axis: .vertical)
                        .lineLimit(2...5)
                }

                Section("Location") {
                    TextField("Place name", text: $locationText)
                    if !locationText.trimmingCharacters(in: .whitespaces).isEmpty {
                        HStack {
                            Button {
                                if let url = mapsSearchURL(scheme: .apple) { openURL(url) }
                            } label: {
                                Label("Apple Maps", systemImage: "map")
                            }
                            Spacer()
                            Button {
                                if let url = mapsSearchURL(scheme: .google) { openURL(url) }
                            } label: {
                                Label("Google Maps", systemImage: "map.fill")
                            }
                        }
                        .font(.subheadline)
                    }
                }

                Section("Cost & duration") {
                    Toggle("Estimated cost", isOn: $hasCost)
                    if hasCost {
                        HStack {
                            Text(baseCurrency.code.rawValue).foregroundStyle(.secondary)
                            TextField("0.00", text: $costText).keyboardType(.decimalPad)
                        }
                    }
                    Stepper(
                        durationMinutes == 0 ? "No estimated duration" : "About \(durationLabel)",
                        value: $durationMinutes, in: 0...480, step: 15
                    )
                }

                Section("Photos") {
                    PhotosPicker(
                        selection: $photoSelections,
                        maxSelectionCount: 5,
                        matching: .images
                    ) {
                        Label("Add photos", systemImage: "photo.badge.plus")
                    }
                    if !photos.isEmpty {
                        ScrollView(.horizontal) {
                            HStack(spacing: TTTheme.Spacing.sm) {
                                ForEach(photos, id: \.id) { ref in
                                    photoThumbnail(ref)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("New Suggestion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { add() }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onChange(of: photoSelections) { _, newItems in
                Task { await loadPhotos(newItems) }
            }
        }
    }

    private var durationLabel: String {
        let hours = durationMinutes / 60
        let minutes = durationMinutes % 60
        if hours == 0 { return "\(minutes) min" }
        if minutes == 0 { return "\(hours)h" }
        return "\(hours)h \(minutes)m"
    }

    @ViewBuilder
    private func photoThumbnail(_ ref: MediaRef) -> some View {
        ZStack(alignment: .topTrailing) {
            if let image = LocalMediaStore.image(for: ref) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: TTTheme.Radius.small))
            }
            Button {
                LocalMediaStore.delete(ref)
                photos.removeAll { $0.id == ref.id }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.white, .black.opacity(0.6))
            }
            .offset(x: 6, y: -6)
        }
    }

    private func loadPhotos(_ items: [PhotosPickerItem]) async {
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
            if let ref = try? LocalMediaStore.save(data) {
                photos.append(ref)
            }
        }
        photoSelections = []
    }

    private enum MapsScheme { case apple, google }

    private func mapsSearchURL(scheme: MapsScheme) -> URL? {
        let query = locationText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return nil }
        switch scheme {
        case .apple:
            var components = URLComponents(string: "https://maps.apple.com/")
            components?.queryItems = [URLQueryItem(name: "q", value: query)]
            return components?.url
        case .google:
            var components = URLComponents(string: "https://www.google.com/maps/search/")
            components?.queryItems = [URLQueryItem(name: "api", value: "1"), URLQueryItem(name: "query", value: query)]
            return components?.url
        }
    }

    private func add() {
        var draft = SuggestionDraft(kind: kind, title: title, details: details)
        if hasCost, let cost = try? Money(decimalString: costText, currency: baseCurrency) {
            draft.estimatedCost = cost
        }
        draft.estimatedDurationMinutes = durationMinutes > 0 ? durationMinutes : nil
        let place = locationText.trimmingCharacters(in: .whitespaces)
        if !place.isEmpty {
            draft.place = PlaceRef(name: place, latitude: 0, longitude: 0)
        }
        draft.photos = photos
        onAdd(draft)
        dismiss()
    }
}
