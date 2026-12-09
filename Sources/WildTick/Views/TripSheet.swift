import SwiftUI

/// New trip / edit trip: a name, first and last day, notes.
struct TripSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(TripStore.self) private var tripStore
    @State private var trip: Trip
    private let isNew: Bool
    var onSave: ((Trip) -> Void)? = nil

    init(trip: Trip? = nil, start: Date? = nil, end: Date? = nil, onSave: ((Trip) -> Void)? = nil) {
        isNew = trip == nil
        _trip = State(initialValue: trip ?? Trip(name: "", start: start ?? Date(), end: end ?? start ?? Date()))
        self.onSave = onSave
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(isNew ? "New trip" : "Edit trip").font(.title2.bold()).padding(.top, 16)
            Form {
                TextField("Name", text: $trip.name, prompt: Text("e.g. South America 2025"))
                DatePicker("First day", selection: $trip.start, displayedComponents: .date)
                DatePicker("Last day", selection: $trip.end, in: trip.start..., displayedComponents: .date)
                Section("Notes") {
                    TextEditor(text: $trip.notes).frame(minHeight: 60)
                }
                Text("Everything you logged between these dates is part of the trip — no need to add sightings to it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(isNew ? "Create Trip" : "Save Changes") {
                    if trip.end < trip.start { trip.end = trip.start }
                    trip.name = trip.name.trimmingCharacters(in: .whitespaces)
                    tripStore.save(trip)
                    onSave?(trip)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(trip.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(16)
        }
        .fitAboveDock(width: 460, idealHeight: 440)
    }
}
