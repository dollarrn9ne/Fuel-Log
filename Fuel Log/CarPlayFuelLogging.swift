//
//  CarPlayFuelLogging.swift
//  Fuel Log
//
//  What the CarPlay screens work with, kept apart from the templates so it
//  can be tested without a car: picking a number with a few taps, the
//  fill-up being put together, and the stations around.
//

import Foundation
import CoreLocation
import MapKit
import CoreData
import FuelLogShared

/// Picks a number by narrowing it down, since there is no typing in a car:
/// first whole gallons, then tenths. Never more than ten numbers at a time,
/// which with the two paging rows fits the twelve rows some cars allow.
struct CarPlayNumberPicker {
    /// Coarsest first, such as [1, 0.1].
    let steps: [Double]
    let minimum: Double
    /// What every number ends on besides the steps: 0.009 for a US pump price.
    let ending: Double
    private(set) var base: Double
    private(set) var stepIndex = 0

    /// Starts so that `suggestion` is among the first ten, with smaller ones
    /// above it unless they are ruled out by `minimum`.
    init(suggestion: Double, steps: [Double], minimum: Double = 0, ending: Double = 0) {
        self.steps = steps
        self.ending = ending
        self.minimum = max(0, minimum)
        let coarse = steps[0]
        let start = Self.floored(suggestion, to: coarse) - 4 * coarse
        base = max(start, Self.floored(self.minimum, to: coarse))
    }

    private static func floored(_ value: Double, to step: Double) -> Double {
        // A hair above, so 4.30 isn't read as 4.2 + 0.0999.
        ((value / step) + 1e-6).rounded(.down) * step
    }

    private var step: Double { steps[stepIndex] }
    var isLastStep: Bool { stepIndex == steps.count - 1 }
    /// Only the first step pages; after it the ten options are all there are.
    var canPageUp: Bool { stepIndex == 0 }
    var canPageDown: Bool { stepIndex == 0 && base > Self.floored(minimum, to: step) + 1e-9 }

    var options: [Double] {
        (0..<10).map { base + Double($0) * step }.filter { $0 + step > minimum + 1e-9 && (!isLastStep || $0 >= minimum - 1e-9) }
    }

    /// The first number an option stands for, and the last: 9 covers 9.0 to 9.9.
    func lowerEnd(of option: Double) -> Double { option + ending }
    func upperEnd(of option: Double) -> Double { (isLastStep ? option : option + step - (steps.last ?? step)) + ending }

    mutating func page(up: Bool) {
        guard stepIndex == 0 else { return }
        base = max(base + (up ? 10 : -10) * step, Self.floored(minimum, to: step))
    }

    /// The finished number, or nil when there is another digit to pick.
    mutating func choose(_ option: Double) -> Double? {
        guard !isLastStep else {
            let scale = 1 / (steps.last ?? 1)
            let picked = (option * scale).rounded() / scale
            return ending == 0 ? picked : ((picked + ending) * 1_000).rounded() / 1_000
        }
        base = option
        stepIndex += 1
        return nil
    }
}

/// The fill-up being logged from the car. Nothing is guessed: the volume and
/// price start empty and only what the driver picked is saved.
struct CarPlayFuelDraft {
    var station: CarPlayStation?
    var volume: Double?
    var pricePerUnit: Double?
    /// As the car's own dashboard shows it. Optional: economy carries the
    /// fuel over to the next fill-up that has a reading.
    var odometer: Double?
    var isFullTank = true
    var usesSecondFuel = false

    var canSave: Bool { (volume ?? 0) > 0 && (pricePerUnit ?? 0) > 0 }
    var total: Double? { canSave ? (volume ?? 0) * (pricePerUnit ?? 0) : nil }

    func unit(for vehicle: Vehicle) -> FuelUnit { usesSecondFuel ? vehicle.secondFuelUnit : vehicle.fuelUnit }

    private func lastFill(of vehicle: Vehicle) -> FillUp? {
        (vehicle.fillUps ?? []).filter { $0.unit != .kwh && $0.isSecondFuel == usesSecondFuel && $0.volume > 0 }.max(by: FillUp.isEarlier)
    }

    func volumePicker(for vehicle: Vehicle) -> CarPlayNumberPicker {
        let usual = vehicle.usualFullTankVolume(secondFuel: usesSecondFuel) ?? lastFill(of: vehicle)?.volume(in: unit(for: vehicle))
        return CarPlayNumberPicker(suggestion: usual ?? (unit(for: vehicle) == .liters ? 40 : 10), steps: [1, 0.1])
    }

    /// Around what was last paid here, else what was last paid anywhere.
    func pricePicker(for vehicle: Vehicle) -> CarPlayNumberPicker {
        let unit = unit(for: vehicle)
        let suggestion = station?.lastPrice ?? lastFill(of: vehicle)?.pricePerUnit(in: unit) ?? 1
        return CarPlayNumberPicker(suggestion: suggestion, steps: Self.priceSteps(currencyCode: vehicle.currencyRaw, unit: unit),
                                   ending: endsInNineTenths(for: vehicle) ? 0.009 : 0)
    }

    /// American pumps price a gallon to nine tenths of a cent: $4.419. Not
    /// LPG, which is sold in whole cents.
    private func endsInNineTenths(for vehicle: Vehicle) -> Bool {
        let isLPG = usesSecondFuel ? vehicle.secondFuel == .lpg : vehicle.fuelType == .lpg
        return vehicle.currencyRaw == "USD" && unit(for: vehicle) == .gallons && !isLPG
    }

    /// Yen has no cents, and a liter of fuel in Europe is priced to the tenth
    /// of a cent.
    static func priceSteps(currencyCode: String, unit: FuelUnit) -> [Double] {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currencyCode
        if formatter.maximumFractionDigits == 0 { return [10, 1] }
        return unit == .liters ? [0.1, 0.01, 0.001] : [0.1, 0.01]
    }

    /// With all of the currency's own digits ($4.10, not $4.1), and up to
    /// three where a pump shows them.
    static func priceText(_ value: Double, currencyCode: String, locale: Locale = .current) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currencyCode
        let digits = formatter.maximumFractionDigits
        return value.formatted(.currency(code: currencyCode).precision(.fractionLength(digits...max(digits, 3))).locale(locale))
    }

    func odometerPicker(for vehicle: Vehicle, now: Date = .now) -> CarPlayNumberPicker {
        let last = vehicle.dashboardOdometer(vehicle.lastOdometer, on: now) ?? 0
        return CarPlayNumberPicker(suggestion: last, steps: [100, 10, 1], minimum: last.rounded(.down))
    }

    /// Creates the fill-up; the caller saves the context.
    @MainActor
    func insert(for vehicle: Vehicle, in context: NSManagedObjectContext, now: Date = .now) throws -> FillUp? {
        guard canSave, let volume, let pricePerUnit else { return nil }
        let location = try station?.location(for: vehicle, in: context)
        let fill = FillUp(date: now, odometer: vehicle.totalOdometer(odometer, on: now), volume: volume, pricePerUnit: pricePerUnit, isFullTank: isFullTank,
                          unit: unit(for: vehicle), grade: usesSecondFuel ? vehicle.secondFuel : vehicle.defaultFuelGrade, vehicle: vehicle, location: location)
        context.insert(fill, alongside: vehicle)
        return fill
    }
}

/// A fuel station or a charger on its CarPlay map or in a list.
struct CarPlayStation: Equatable {
    let name: String
    let latitude: Double
    let longitude: Double
    var address: String?
    var distance: CLLocationDistance?
    /// From this vehicle's own log.
    var lastPrice: Double?
    var lastVisit: Date?
    /// Plugs and power, where the charger database has them.
    var charger: EVCharger?

    /// The place in the log, made if the vehicle hasn't been here before.
    @MainActor
    func location(for vehicle: Vehicle, in context: NSManagedObjectContext) throws -> GasLocation {
        // Only stations in the vehicle's share zone; see FamilySharing.
        let saved = FamilySharing.shared.compatibleLocations(for: vehicle, from: try context.fetch(GasLocation.self))
        if let known = GasLocation.matching(name: name, latitude: latitude, longitude: longitude, in: saved) { return known }
        let created = GasLocation(name: name, latitude: latitude, longitude: longitude)
        context.insert(created, alongside: vehicle)
        return created
    }

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }

    /// The point-of-interest template and some cars' lists stop at twelve.
    static let maximumCount = 12

    /// Close enough to be the same forecourt when the map and the log spell
    /// its name differently ("Costco Gasoline" and "Costco").
    private static let sameForecourtMeters: CLLocationDistance = 80

    /// Nearest to the car first, each with what this vehicle last paid there.
    /// Only so many fit: they are the ones around `center`, which is somewhere
    /// else than the car once the driver moved the map.
    static func ranked(_ stations: [CarPlayStation], for vehicle: Vehicle, from origin: CLLocation?, around center: CLLocation? = nil, charging: Bool = false) -> [CarPlayStation] {
        let fills = (vehicle.fillUps ?? []).filter { ($0.unit == .kwh) == charging && $0.location != nil }.sorted { FillUp.isEarlier($1, $0) }
        // Two stations can face each other across a corner, so a logged place
        // belongs to one of them only: the one with its name, else the nearest.
        var lastFills: [Int: FillUp] = [:]
        var seen = Set<NSManagedObjectID>()
        for fill in fills {
            guard let place = fill.location, place.hasCoordinates, seen.insert(place.objectID).inserted,
                  let index = owner(of: place, among: stations), lastFills[index] == nil else { continue }
            lastFills[index] = fill
        }
        let ranked = stations.enumerated().map { index, station in
            var station = station
            station.distance = origin?.distance(from: CLLocation(latitude: station.latitude, longitude: station.longitude))
            let last = lastFills[index]
            station.lastPrice = last.flatMap { $0.pricePerUnit > 0 ? $0.pricePerUnit(in: charging ? .kwh : vehicle.fuelUnit) : nil }
            station.lastVisit = last?.date
            return station
        }
        func nearestFirst(_ stations: [CarPlayStation], to place: CLLocation?) -> [CarPlayStation] {
            stations.map { ($0, place?.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude)) ?? .infinity) }
                .sorted { ($0.1, $0.0.name) < ($1.1, $1.0.name) }.map(\.0)
        }
        let closest = nearestFirst(ranked, to: center ?? origin)
        return nearestFirst(charging ? usable(closest, by: vehicle) : Array(closest.prefix(maximumCount)), to: origin)
    }

    private static func owner(of place: GasLocation, among stations: [CarPlayStation]) -> Int? {
        let spot = CLLocation(latitude: place.latitude, longitude: place.longitude)
        let close = stations.indices
            .map { (index: $0, distance: spot.distance(from: CLLocation(latitude: stations[$0].latitude, longitude: stations[$0].longitude))) }
            .filter { $0.distance <= sameForecourtMeters }
            .sorted { $0.distance < $1.distance }
        let named = close.first {
            let name = stations[$0.index].name
            return !place.name.isEmpty && (name.localizedStandardContains(place.name) || place.name.localizedStandardContains(name))
        }
        return (named ?? close.first)?.index
    }

    /// Where this vehicle has filled up before: what the map shows when the
    /// app may not use the location, or a search finds nothing. Latest first,
    /// or nearest once it is known where the car is.
    static func logged(for vehicle: Vehicle, charging: Bool = false, near car: CLLocation? = nil) -> [CarPlayStation] {
        var seen = Set<NSManagedObjectID>()
        let all: [CarPlayStation] = (vehicle.fillUps ?? []).filter { ($0.unit == .kwh) == charging }.sorted { FillUp.isEarlier($1, $0) }.compactMap { fill in
            guard let place = fill.location, place.hasCoordinates, seen.insert(place.objectID).inserted else { return nil }
            return CarPlayStation(name: place.name, latitude: place.latitude, longitude: place.longitude,
                                  lastPrice: fill.pricePerUnit > 0 ? fill.pricePerUnit(in: charging ? .kwh : vehicle.fuelUnit) : nil, lastVisit: fill.date)
        }
        guard let car else { return Array(all.prefix(maximumCount)) }
        return all.map { ($0, car.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude))) }
            .sorted { $0.1 < $1.1 }.prefix(maximumCount).map(\.0)
    }

    /// Fuel stations in a region, or around it where they are rare. Only ever
    /// fuel: Apple's rules for a CarPlay fueling app allow nothing else on its map.
    static func search(for vehicle: Vehicle, in region: MKCoordinateRegion) async -> [CarPlayStation] {
        var found: [CarPlayStation] = []
        for area in widening(region) {
            guard !Task.isCancelled else { break }
            let request = MKLocalSearch.Request()
            switch vehicle.fuelType {
            case .hydrogen: request.naturalLanguageQuery = "Hydrogen Station"
            case .lpg: request.naturalLanguageQuery = "LPG Autogas Station"
            case .cng: request.naturalLanguageQuery = "CNG Station"
            default:
                request.naturalLanguageQuery = "Gas Station"
                request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.gasStation])
            }
            request.resultTypes = .pointOfInterest
            request.region = area
            // Otherwise the region is only a hint, and Apple Maps answers with
            // stations around the phone, however far from there it is.
            request.regionPriority = .required
            found = unique(found + stations(from: (try? await MKLocalSearch(request: request).start())?.mapItems ?? []))
            if found.count >= enoughFound { break }
        }
        return found
    }

    /// With fewer than this, it is worth looking farther out.
    private static let enoughFound = 3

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

    static func stations(from items: [MKMapItem]) -> [CarPlayStation] {
        items.compactMap { item in
            guard let name = item.name else { return nil }
            let place = item.placeCoordinate
            return CarPlayStation(name: name, latitude: place.latitude, longitude: place.longitude, address: item.addressLineWithoutCountry)
        }
    }

    /// Opens directions on the car's screen.
    var directionsURL: URL? {
        var components = URLComponents(string: "https://maps.apple.com/")
        components?.queryItems = [URLQueryItem(name: "daddr", value: "\(latitude),\(longitude)"), URLQueryItem(name: "q", value: name)]
        return components?.url
    }
}

/// Which vehicles CarPlay offers, and what it says about them.
@MainActor
enum CarPlayGarage {
    static func vehicles(in context: NSManagedObjectContext) -> [Vehicle] {
        ((try? context.fetch(Vehicle.self)) ?? [])
            .filter { !$0.isArchived }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The one shown on the iPhone's dashboard, else the first.
    static func current(among vehicles: [Vehicle]) -> Vehicle? {
        let selected = UserDefaults.standard.string(forKey: "lastSelectedVehicleID")
        return vehicles.first { $0.id.uuidString == selected } ?? vehicles.first
    }

    /// How far a full tank or battery goes. Not for plug-in hybrids, whose
    /// economy includes the miles driven on the other one.
    static func fullTankRange(of vehicle: Vehicle) -> Double? {
        guard !vehicle.fuelType.logsFuelAndCharging, vehicle.secondFuel == nil,
              let tank = vehicle.usualFullTankVolume(),
              let energy = TripEnergy.options(for: vehicle).first(where: { [.main, .electricity].contains($0.kind) }),
              let efficiency = energy.averageEfficiency(of: vehicle) else { return nil }
        let used = energy.amount(distance: 100, odometerUnit: vehicle.odometerUnit, efficiency: efficiency)
        return used > 0 ? tank / used * 100 : nil
    }

    static func summary(of vehicle: Vehicle) -> String {
        var parts: [String] = []
        if let economy = VehicleFacts.efficiencyText(for: vehicle) { parts.append(economy) }
        if let range = fullTankRange(of: vehicle) {
            // To the nearest ten: it is an estimate and should look like one.
            let distance = vehicle.odometerUnit.text(for: (range / 10).rounded() * 10)
            parts.append(vehicle.fuelType == .electric ? String(localized: "\(distance) on a full charge") : String(localized: "\(distance) on a full tank"))
        }
        return parts.isEmpty ? vehicle.fuelType.displayName : parts.joined(separator: " · ")
    }
}
