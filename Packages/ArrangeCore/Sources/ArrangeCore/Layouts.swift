/// One box of a layout, in grid cells.
public struct Zone: Equatable, Codable, Sendable {
    public let column: Int
    public let row: Int
    public let columnSpan: Int
    public let rowSpan: Int

    public init(column: Int, row: Int, columnSpan: Int = 1, rowSpan: Int = 1) {
        self.column = column
        self.row = row
        self.columnSpan = columnSpan
        self.rowSpan = rowSpan
    }
}

/// A named grid of boxes. `zones` are ordered row-major; that order is the
/// box numbering used everywhere (strip, keyboard, saved layouts).
public struct Layout: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let name: String
    public let columns: Int
    public let rows: Int
    public let zones: [Zone]

    public init(id: String, name: String, columns: Int, rows: Int, zones: [Zone]) {
        self.id = id
        self.name = name
        self.columns = columns
        self.rows = rows
        self.zones = zones
    }
}

public enum BuiltInLayouts {
    public static let halves = grid(id: "halves", name: "Halves", columns: 2, rows: 1)
    public static let thirds = grid(id: "thirds", name: "Thirds", columns: 3, rows: 1)
    public static let sixGrid = grid(id: "six-grid", name: "6-grid", columns: 3, rows: 2)
    public static let mainSide = Layout(
        id: "main-side", name: "Main + side", columns: 3, rows: 1,
        zones: [Zone(column: 0, row: 0, columnSpan: 2), Zone(column: 2, row: 0)]
    )
    public static let quarters = grid(id: "quarters", name: "Quarters", columns: 2, rows: 2)
    public static let fullScreen = grid(id: "full-screen", name: "Full screen", columns: 1, rows: 1)

    /// Strip order.
    public static let all: [Layout] = [halves, thirds, sixGrid, mainSide, quarters, fullScreen]

    public static func layout(id: String) -> Layout? {
        all.first { $0.id == id }
    }

    /// An equal grid with one box per cell, row-major.
    private static func grid(id: String, name: String, columns: Int, rows: Int) -> Layout {
        let zones = (0..<rows).flatMap { row in
            (0..<columns).map { column in Zone(column: column, row: row) }
        }
        return Layout(id: id, name: name, columns: columns, rows: rows, zones: zones)
    }
}
