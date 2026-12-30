//
//  MapItemPlace.swift
//  Fuel Log
//
//  Where a Maps result is and how its address reads. The Mac version needs
//  macOS 27.3, where MapKit's placemarks are outdated; iOS 18 has nothing else.
//

import MapKit

extension MKMapItem {
    convenience init(at coordinate: CLLocationCoordinate2D) {
        #if targetEnvironment(macCatalyst)
        self.init(location: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude), address: nil)
        #else
        self.init(placemark: MKPlacemark(coordinate: coordinate))
        #endif
    }

    var placeCoordinate: CLLocationCoordinate2D {
        #if targetEnvironment(macCatalyst)
        location.coordinate
        #else
        placemark.coordinate
        #endif
    }

    /// The whole address on one line.
    var addressLine: String? {
        #if targetEnvironment(macCatalyst)
        address?.fullAddress.split(whereSeparator: \.isNewline).joined(separator: ", ")
        #else
        placemark.title
        #endif
    }

    /// Without the country, which only takes up a line in the car.
    var addressLineWithoutCountry: String? {
        #if targetEnvironment(macCatalyst)
        let country = addressRepresentations?.regionName
        #else
        let country = placemark.country
        #endif
        guard let line = addressLine, let country, line.hasSuffix(", \(country)") else { return addressLine }
        return String(line.dropLast(country.count + 2))
    }

    /// Everything that can name the town, for matching.
    var addressParts: [String] {
        #if targetEnvironment(macCatalyst)
        [addressLine, addressRepresentations?.cityName, addressRepresentations?.cityWithContext].compactMap { $0 }
        #else
        [placemark.title, placemark.locality, placemark.subLocality, placemark.administrativeArea].compactMap { $0 }
        #endif
    }
}
