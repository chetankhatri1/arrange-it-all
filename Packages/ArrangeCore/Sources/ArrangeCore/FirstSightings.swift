/// Which windows to keep from a save across desktops: a window shown on every desktop
/// ("Assign to: All Desktops") is seen on each visit and kept only where first seen. Windows
/// without a known number can't be told apart, so all of them are kept. Returns indices into `numbers`.
public func firstSightings(_ numbers: [Int?]) -> [Int] {
    var seen = Set<Int>()
    return numbers.indices.filter { index in
        guard let number = numbers[index] else { return true }
        return seen.insert(number).inserted
    }
}

/// The window numbers seen on more than one desktop: windows shown on every desktop.
public func seenMoreThanOnce(_ numbers: [Int?]) -> Set<Int> {
    var seen = Set<Int>()
    var again = Set<Int>()
    for number in numbers.compactMap({ $0 }) where !seen.insert(number).inserted {
        again.insert(number)
    }
    return again
}
