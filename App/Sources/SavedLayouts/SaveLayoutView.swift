import SwiftUI

/// The Save Layout window's content: a name and a checklist of windows, grouped by app, and for
/// a save from all desktops first by screen and desktop.
struct SaveLayoutView: View {
    struct Row: Identifiable {
        let id: Int
        let label: String
    }

    struct AppGroup: Identifiable {
        let id: String
        let appName: String
        /// Windows parked in Stage Manager's strip: listed separately and not ticked at first.
        let inStrip: Bool
        var rows: [Row]
    }

    /// One desktop's windows ("DELL U4323QE · Desktop 2"); a single untitled section for one desktop.
    struct Section: Identifiable {
        let id: String
        let title: String?
        var groups: [AppGroup]
    }

    let sections: [Section]
    let unreadableApps: [String]
    let stageManagerOn: Bool
    let allDesktops: Bool
    /// Footnotes, such as desktops a stopped sweep didn't reach.
    let notes: [String]
    let onCancel: () -> Void
    let onSave: (String, Set<Int>) -> Void

    @State private var name = ""
    @State private var selected: Set<Int>
    @FocusState private var nameFocused: Bool

    init(sections: [Section], unreadableApps: [String], stageManagerOn: Bool, allDesktops: Bool = false, notes: [String] = [],
         onCancel: @escaping () -> Void, onSave: @escaping (String, Set<Int>) -> Void) {
        self.sections = sections
        self.unreadableApps = unreadableApps
        self.stageManagerOn = stageManagerOn
        self.allDesktops = allDesktops
        self.notes = notes
        self.onCancel = onCancel
        self.onSave = onSave
        _selected = State(initialValue: Set(sections.flatMap(\.groups).filter { !$0.inStrip }.flatMap { $0.rows.map(\.id) }))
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

            if sections.allSatisfy({ $0.groups.isEmpty }) {
                Text(allDesktops ? "There are no windows on any desktop to save." : "There are no windows on this desktop to save.")
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(sections) { section in
                            sectionView(section)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 120, maxHeight: allDesktops ? 420 : 320)
            }

            if stageManagerOn {
                Text(allDesktops
                     ? "Stage Manager is on. Windows on the stage are ticked; tick any from the strip to add them. Restoring brings each desktop's ticked windows onto its stage, briefly using the pointer to click the strip."
                     : "Stage Manager is on. Windows on the stage are ticked; tick any from the strip to add them. Restoring brings the ticked windows onto one stage, briefly using the pointer to click the strip.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            ForEach(notes, id: \.self) { note in
                Text(note)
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

    private func sectionView(_ section: Section) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title = section.title {
                Text(title)
                    .font(.title3.bold())
                    .padding(.top, 6)
            }
            ForEach(section.groups.filter { !$0.inStrip }) { group in
                groupView(group)
            }
            if section.groups.contains(where: \.inStrip) {
                Text("In Stage Manager's strip")
                    .font(.headline)
                    .padding(.top, 6)
                ForEach(section.groups.filter(\.inStrip)) { group in
                    groupView(group)
                }
            }
        }
    }

    private func groupView(_ group: AppGroup) -> some View {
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

    private func binding(for id: Int) -> Binding<Bool> {
        Binding(
            get: { selected.contains(id) },
            set: { isOn in
                if isOn { selected.insert(id) } else { selected.remove(id) }
            }
        )
    }
}
