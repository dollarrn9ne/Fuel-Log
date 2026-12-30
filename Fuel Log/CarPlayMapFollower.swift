//
//  CarPlayMapFollower.swift
//  Fuel Log
//
//  Decides when a CarPlay map looks for stations again: around the car as it
//  drives, or where the driver moved the map. Kept apart from the templates so
//  a drive can be replayed in a test.
//

import CoreLocation

struct CarPlayMapFollower {
    enum Refresh: Equatable {
        case none
        /// Same stations, new distances and order.
        case reorder
        case search
    }

    /// Apple asks for no more than one refresh a minute.
    static let shortestPause: TimeInterval = 60
    /// Past this from the last search, other stations are closer.
    static let searchAfterMeters: CLLocationDistance = 3_000
    static let reorderAfterMeters: CLLocationDistance = 800
    /// A map the driver moved elsewhere is left alone this long.
    static let browsingLasts: TimeInterval = 5 * 60
    /// Coming back to the front, the map still shows the last place, and says
    /// so. Until stations around the car are on it, at most this long, what it
    /// reports isn't the driver's doing.
    static let mapCatchesUp: TimeInterval = 15
    /// With this many of the stations shown still in view, the driver only
    /// zoomed or nudged the map, or it moved by itself to fit them.
    static let enoughInView = 3

    private(set) var searchedAt: CLLocation?
    private var orderedAt: CLLocation?
    private var lastRefresh = Date.distantPast
    private var ignoresMapUntil = Date.distantPast
    private var browsingSince: Date?

    private static func meters(_ a: CLLocation, _ b: CLLocation) -> CLLocationDistance { a.distance(from: b) }

    func isBrowsing(now: Date = .now) -> Bool { browsingSince.map { now.timeIntervalSince($0) < Self.browsingLasts } ?? false }

    /// The app came to the front: the car is what counts again.
    mutating func startFollowing(now: Date = .now) {
        browsingSince = nil
        ignoresMapUntil = now.addingTimeInterval(Self.mapCatchesUp)
    }

    /// - Parameter isReading: a station's details are open. Refreshing would
    ///   close them under the driver's eyes.
    func carMoved(to car: CLLocation, isReading: Bool, now: Date = .now) -> Refresh {
        guard let searchedAt else { return .search }
        guard !isReading, !isBrowsing(now: now), now.timeIntervalSince(lastRefresh) >= Self.shortestPause else { return .none }
        if Self.meters(car, searchedAt) >= Self.searchAfterMeters { return .search }
        return Self.meters(car, orderedAt ?? searchedAt) >= Self.reorderAfterMeters ? .reorder : .none
    }

    /// The map came to rest on an area. True when the driver moved it there and
    /// it is worth searching.
    mutating func mapMoved(to center: CLLocation, visibleMeters: CLLocationDistance, stationsInView: Int, car: CLLocation?, now: Date = .now) -> Bool {
        guard now >= ignoresMapUntil, let searchedAt else { return false }
        // Back at the car, by hand or with the map's own arrow.
        if let car, Self.meters(center, car) < Self.searchAfterMeters {
            browsingSince = nil
            return Self.meters(car, searchedAt) >= Self.searchAfterMeters
        }
        guard stationsInView < Self.enoughInView,
              Self.meters(center, searchedAt) > max(Self.searchAfterMeters, visibleMeters / 2) else { return false }
        browsingSince = now
        return true
    }

    mutating func searching(around center: CLLocation, now: Date = .now) {
        searchedAt = center
        orderedAt = center
        lastRefresh = now
    }

    mutating func reordered(around car: CLLocation, now: Date = .now) {
        orderedAt = car
        lastRefresh = now
    }

    /// Stations are on the map, which moves to fit them: it has caught up.
    mutating func showed(now: Date = .now) { ignoresMapUntil = min(ignoresMapUntil, now.addingTimeInterval(2)) }

    /// Nothing came back, out of coverage perhaps: try again at the next chance.
    mutating func foundNothing() { searchedAt = nil }
}
