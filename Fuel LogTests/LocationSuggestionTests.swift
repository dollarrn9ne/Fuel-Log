//
//  LocationSuggestionTests.swift
//  Fuel LogTests
//
//  The suggestion list under the Location field: nearest saved places
//  first, duplicates merged by name, typed text used as a filter.
//

import Testing
import Foundation
import CoreLocation
import FuelLogShared
@testable import Fuel_Log

struct LocationSuggestionTests {
    // Roseville, CA and points progressively further away.
    static let user = CLLocation(latitude: 38.7521, longitude: -121.2880)

    static func place(_ name: String, _ lat: Double, _ lon: Double) -> GasLocation {
        GasLocation(name: name, latitude: lat, longitude: lon)
    }

    @Test("Saved places come nearest first")
    func nearestFirst() {
        let saved = [
            Self.place("Chevron (Sacramento)", 38.5816, -121.4944),
            Self.place("Costco (Roseville)", 38.7640, -121.2990),
            Self.place("Love's (Santa Rosa, NM)", 35.0, -104.7),
        ]
        let ranked = LocationSuggestion.ranked(saved: saved, nearby: [], query: "", userLocation: Self.user)
        #expect(ranked.map(\.name) == ["Costco (Roseville)", "Chevron (Sacramento)", "Love's (Santa Rosa, NM)"])
    }

    @Test("Duplicate names collapse into one suggestion")
    func duplicatesMerged() {
        let saved = [
            Self.place("Costco (Roseville)", 38.7640, -121.2990),
            Self.place("costco  (roseville)", 38.7641, -121.2991),
            Self.place("Costco (Roseville)", 0, 0),
        ]
        let ranked = LocationSuggestion.ranked(saved: saved, nearby: [], query: "", userLocation: Self.user)
        #expect(ranked.count == 1)
    }

    @Test("Typed text filters the list")
    func queryFilters() {
        let saved = [
            Self.place("Costco (Roseville)", 38.7640, -121.2990),
            Self.place("Chevron (Rocklin)", 38.7907, -121.2358),
        ]
        let ranked = LocationSuggestion.ranked(saved: saved, nearby: [], query: "chev", userLocation: Self.user)
        #expect(ranked.map(\.name) == ["Chevron (Rocklin)"])
    }

    @Test("Nearby search results fill in after saved places, without repeating them")
    func nearbyAppended() {
        let saved = [Self.place("Costco (Roseville)", 38.7640, -121.2990)]
        let nearby = [
            LocationSuggestion(name: "Costco (Roseville)", latitude: 38.7640, longitude: -121.2990, isNearby: true),
            LocationSuggestion(name: "Shell", latitude: 38.75, longitude: -121.29, isNearby: true),
        ]
        let ranked = LocationSuggestion.ranked(saved: saved, nearby: nearby, query: "", userLocation: Self.user)
        #expect(ranked.map(\.name) == ["Costco (Roseville)", "Shell"])
    }

    @Test("Result count is capped")
    func limit() {
        let saved = (0..<30).map { Self.place("Station \($0)", 38.75 + Double($0) * 0.01, -121.29) }
        let ranked = LocationSuggestion.ranked(saved: saved, nearby: [], query: "", userLocation: Self.user, limit: 15)
        #expect(ranked.count == 15)
    }
}
