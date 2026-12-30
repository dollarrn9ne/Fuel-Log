//
//  NearbyPlaces.swift
//  Fuel Log
//
//  Searches Apple Maps around one place. For a search by words the region is
//  only a hint, and the answer can be about places around the phone or tens
//  of miles away; here it is a requirement.
//

import Foundation
import CoreLocation
import MapKit

enum NearbyPlaces {
    /// With fewer than this, it is worth looking farther out.
    static let enough = 3

    /// What all the queries find in the region, or around it where such places
    /// are rare, nearest to its center first.
    static func find(_ queries: [String], in region: MKCoordinateRegion, filter: MKPointOfInterestFilter? = nil) async -> [MKMapItem] {
        var found: [MKMapItem] = []
        for area in widening(region) {
            guard !Task.isCancelled else { break }
            let more = await withTaskGroup(of: [MKMapItem].self) { group in
                for query in queries {
                    group.addTask {
                        let request = MKLocalSearch.Request()
                        request.naturalLanguageQuery = query
                        request.pointOfInterestFilter = filter
                        request.resultTypes = .pointOfInterest
                        request.region = area
                        request.regionPriority = .required
                        return (try? await MKLocalSearch(request: request).start())?.mapItems ?? []
                    }
                }
                return await group.reduce(into: []) { $0 += $1 }
            }
            // The wider search may fail, out of coverage: keep what there is.
            if more.count > found.count { found = more }
            if found.count >= enough { break }
        }
        let center = CLLocation(latitude: region.center.latitude, longitude: region.center.longitude)
        return found
            .map { ($0, center.distance(from: CLLocation(latitude: $0.placeCoordinate.latitude, longitude: $0.placeCoordinate.longitude))) }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
    }

    /// Suggestions around the phone for a form's Location field, each name once.
    static func suggestions(for queries: [String], around center: CLLocationCoordinate2D, filter: MKPointOfInterestFilter? = nil) async -> [LocationSuggestion] {
        let region = MKCoordinateRegion(center: center, latitudinalMeters: 5_000, longitudinalMeters: 5_000)
        var seen = Set<String>()
        return await find(queries, in: region, filter: filter).compactMap { item in
            guard let name = item.name, seen.insert(name.localizedLowercase).inserted else { return nil }
            return LocationSuggestion(name: name, latitude: item.placeCoordinate.latitude, longitude: item.placeCoordinate.longitude, isNearby: true)
        }
    }

    /// The region, then the same place with four and sixteen times the reach,
    /// up to about a hundred miles across.
    static func widening(_ region: MKCoordinateRegion) -> [MKCoordinateRegion] {
        let widest = 1.5
        var areas = [region]
        for factor in [4.0, 16.0] {
            guard let last = areas.last, max(last.span.latitudeDelta, last.span.longitudeDelta) < widest else { break }
            areas.append(MKCoordinateRegion(center: region.center, span: MKCoordinateSpan(
                latitudeDelta: max(region.span.latitudeDelta, min(region.span.latitudeDelta * factor, widest)),
                longitudeDelta: max(region.span.longitudeDelta, min(region.span.longitudeDelta * factor, widest)))))
        }
        return areas
    }
}
