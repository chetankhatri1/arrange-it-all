import SwiftUI

/// The Save Layout window's content: a name and a checklist of windows, grouped by app.
struct SaveLayoutView: View {
    struct Row: Identifiable {
        let id: Int
        let label: String
    }

    struct AppGroup: Identifiable {
        let id: String
        let appName: String
        let rows: [Row]
    }

    let groups: [AppGroup]
    let unreadableApps: [String]
    let stageManagerOn: Bool
    let onCancel: () -> Void
    let onSave: (String, Set<Int>) -> Void

    @State private var name = ""
    @State private var selected: Set<Int>
    @FocusState private var nameFocused: Bool

    init(groups: [AppGroup], unreadableApps: [String], stageManagerOn: Bool, onCancel: @escaping () -> Void, onSave: @escaping (String, Set<Int>) -> Void) {
        self.groups = groups
        self.unreadableApps = unreadableApps
        self.stageManagerOn = stageManagerOn
        self.onCancel = onCancel
        self.onSave = onSave
        _selected = State(initialValue: Set(groups.flatMap { $0.rows.map(\.id) }))
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !selected.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Layout name", text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($nameFocused)

            Text("Windows to include")
                .font(.headline)

            if groups.isEmpty {
                Text("There are no windows on this desktop to save.")
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(groups) { group in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(group.appName).font(.subheadline.bold())
                                ForEach(group.rows) { row in
                                    Toggle(row.label, isOn: binding(for: row.id))
                                        .toggleStyle(.checkbox)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 120, maxHeight: 320)
            }

            if stageManagerOn {
                Text("Stage Manager is on, so only the windows on the stage are listed. Restoring brings them back onto one stage.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if !unreadableApps.isEmpty {
                Text("Couldn't read windows of: \(unreadableApps.joined(separator: ", "))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Save") { onSave(name, selected) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear { nameFocused = true }
    }

    private func binding(for id: Int) -> Binding<Bool> {
        Binding(
            get: { selected.contains(id) },
            set: { isOn in
                if isOn { selected.insert(id) } else { selected.remove(id) }
            }
        )
    }
}
