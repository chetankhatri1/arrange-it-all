import CoreGraphics
import Foundation
import Testing
import ArrangeCore

private func tempDir() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
}
private let sample = SavedLayout(
    id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!, name: "Work",
    createdAt: Date(timeIntervalSince1970: 1_800_000_000),
    screens: [SavedScreen(id: "mbp", frame: CGRect(x: 0, y: 0, width: 1800, height: 1169), visibleFrame: CGRect(x: 0, y: 39, width: 1800, height: 1130))],
    windows: [SavedWindow(bundleID: "com.google.Chrome", appName: "Google Chrome", title: "Inbox", indexInApp: 0, screenID: "mbp",
                          relativeFrame: CGRect(x: 0, y: 0, width: 0.5, height: 1), absoluteFrame: CGRect(x: 0, y: 39, width: 900, height: 1130), isMinimized: false)]
)

@Test func storeRoundTrips() throws {
    let store = SavedLayoutStore(directory: tempDir())
    try store.save([sample])
    #expect(try store.load() == .loaded([sample]))
}

@Test func missingFileLoadsEmpty() throws {
    #expect(try SavedLayoutStore(directory: tempDir()).load() == .loaded([]))
}

@Test func fileCarriesSchemaVersion() throws {
    let dir = tempDir()
    try SavedLayoutStore(directory: dir).save([sample])
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("saved-layouts.json"))) as? [String: Any]
    #expect(json?["schemaVersion"] as? Int == 1)
}

@Test func corruptFileIsBackedUpNotLost() throws {
    let dir = tempDir()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let bytes = Data("{ not json".utf8)
    try bytes.write(to: dir.appendingPathComponent("saved-layouts.json"))
    let store = SavedLayoutStore(directory: dir)
    guard case let .recovered(backup) = try store.load() else { Issue.record("expected recovery"); return }
    #expect(try Data(contentsOf: backup) == bytes)
    try store.save([sample])
    #expect(try Data(contentsOf: backup) == bytes)
    #expect(try store.load() == .loaded([sample]))
}

@Test func newerSchemaIsBackedUpNotOverwritten() throws {
    let dir = tempDir()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let bytes = Data(#"{"schemaVersion": 99, "layouts": []}"#.utf8)
    try bytes.write(to: dir.appendingPathComponent("saved-layouts.json"))
    guard case let .recovered(backup) = try SavedLayoutStore(directory: dir).load() else { Issue.record("expected recovery"); return }
    #expect(try Data(contentsOf: backup) == bytes)
}

@Test func layoutSavedBeforeWindowNumbersStillLoads() throws {   // the owner's Test1 file predates windowNumber
    let dir = tempDir()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let json = #"{"schemaVersion":1,"layouts":[{"id":"11111111-1111-1111-1111-111111111111","name":"Old","createdAt":"2026-12-05T13:57:00Z","screens":[],"windows":[{"bundleID":"com.apple.Terminal","appName":"Terminal","title":"zsh","indexInApp":0,"screenID":"mbp","relativeFrame":[[0.5,0],[0.5,1]],"absoluteFrame":[[900,39],[900,1130]],"isMinimized":false}]}]}"#
    try Data(json.utf8).write(to: dir.appendingPathComponent("saved-layouts.json"))
    guard case let .loaded(layouts) = try SavedLayoutStore(directory: dir).load() else { Issue.record("expected load"); return }
    #expect(layouts.first?.windows.first?.windowNumber == nil)
    #expect(layouts.first?.windows.first?.title == "zsh")
}

@Test func windowNumbersFromBeforeAnAppStartedAreDropped() {   // its windows have new numbers now
    let saved = Date(timeIntervalSince1970: 1_000)
    let window = { (bundle: String, number: Int?) in
        SavedWindow(bundleID: bundle, appName: bundle, title: "t", indexInApp: 0, screenID: "s",
                    relativeFrame: .zero, absoluteFrame: .zero, isMinimized: false, windowNumber: number)
    }
    let layout = SavedLayout(id: UUID(), name: "Work", createdAt: saved, screens: [],
                             windows: [window("restarted", 5), window("running", 6), window("unknown", 7)])
    let launched = ["restarted": saved.addingTimeInterval(60), "running": saved.addingTimeInterval(-60)]
    #expect(withStaleWindowNumbersDropped(layout, launchDates: launched).windows.map(\.windowNumber) == [nil, 6, 7])
}

// MARK: - Desktops

private let allDesktops = SavedLayout(
    id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!, name: "All",
    createdAt: Date(timeIntervalSince1970: 1_800_000_000), screens: [],
    windows: [SavedWindow(bundleID: "com.apple.iCal", appName: "Calendar", title: "Calendar", indexInApp: 0, screenID: "dell",
                          relativeFrame: CGRect(x: 0, y: 0, width: 0.5, height: 1), absoluteFrame: .zero, isMinimized: false,
                          windowNumber: 117, desktop: 2)],
    desktops: [SavedScreenDesktops(screenID: "dell", count: 4, reached: [1, 2, 3, 4])]
)

@Test func aFileWithoutDesktopsReadsAsOneDesktopLayout() throws {   // every layout saved before 8 Dec 2026
    let dir = tempDir()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let json = #"{"schemaVersion":1,"layouts":[{"id":"11111111-1111-1111-1111-111111111111","name":"CK1","createdAt":"2026-12-08T10:00:00Z","screens":[],"windows":[{"bundleID":"com.apple.Terminal","appName":"Terminal","title":"zsh","indexInApp":0,"screenID":"mbp","relativeFrame":[[0.5,0],[0.5,1]],"absoluteFrame":[[900,39],[900,1130]],"isMinimized":false,"windowNumber":42}]}]}"#
    try Data(json.utf8).write(to: dir.appendingPathComponent("saved-layouts.json"))
    guard case let .loaded(layouts) = try SavedLayoutStore(directory: dir).load() else { Issue.record("expected load"); return }
    #expect(layouts.first?.desktops == nil)
    #expect(layouts.first?.windows.first?.desktop == nil)
    #expect(layouts.first?.windows.first?.windowNumber == 42)
}

@Test func desktopsRoundTrip() throws {
    let store = SavedLayoutStore(directory: tempDir())
    try store.save([allDesktops])
    guard case let .loaded(layouts) = try store.load() else { Issue.record("expected load"); return }
    #expect(layouts == [allDesktops])
    #expect(layouts.first?.windows.first?.desktopKey == DesktopKey(screenID: "dell", number: 2))
}

@Test func staleNumbersKeepDesktops() {
    let later = ["com.apple.iCal": allDesktops.createdAt.addingTimeInterval(60)]
    let dropped = withStaleWindowNumbersDropped(allDesktops, launchDates: later)
    #expect(dropped.windows.first?.windowNumber == nil)
    #expect(dropped.windows.first?.desktop == 2)
    #expect(dropped.desktops == allDesktops.desktops)
}
