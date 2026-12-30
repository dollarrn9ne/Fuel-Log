//
//  CarPlayCharging.swift
//  Fuel Log
//
//  The charging half of the CarPlay screens, apart from the templates so it
//  can be tested without a car: chargers around, and the charge being logged.
//

import Foundation
import CoreLocation
import MapKit
import CoreData
import FuelLogShared

/// What the charger database knows about a site, as our server sends it
/// (server/chargers-worker.js).
struct EVCharger: Decodable, Equatable {
    var id: Int
    var name: String
    var lat: Double
    var lon: Double
    var address: String?
    var network: String?
    var pricing: String?
    /// False while the site is temporarily closed. Whether a plug is free
    /// right now isn't known.
    var open = true
    var fast = 0
    var fastKW: Double?
    var level2 = 0
    var level2KW: Double?
    var plugs: [String] = []

    /// The best this vehicle can use here: plug-in hybrids rarely take DC.
    func type(for vehicle: Vehicle) -> ChargerType {
        fast > 0 && (vehicle.fuelType != .plugInHybrid || level2 == 0) ? .dcFast : .publicLevel2
    }

    /// The names drivers know, in the database's order.
    var plugNames: [String] {
        plugs.compactMap { ["J1772": "J1772", "J1772COMBO": "CCS", "TESLA": "NACS", "CHADEMO": "CHAdeMO", "J3271": "MCS"][$0] }
    }

    /// "DC Fast · 4 × 150 kW", for each kind the site has.
    var capacityLines: [String] { [ChargerType.dcFast, .publicLevel2].compactMap { capacity($0) } }

    /// `short` leaves the kind out, for the map's narrow list.
    func capacity(_ type: ChargerType, short: Bool = false) -> String? {
        func line(_ type: ChargerType, _ count: Int, _ power: Double?) -> String? {
            guard count > 0 else { return nil }
            guard let power else { return "\(type.displayName) (\(count.formatted()))" }
            let kilowatts = Measurement(value: power, unit: UnitPower.kilowatts)
                .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...0))))
            let plugs = "\(count.formatted()) × \(kilowatts)"
            return short ? plugs : "\(type.displayName) · \(plugs)"
        }
        return type == .dcFast ? line(type, fast, fastKW) : line(type, level2, level2KW)
    }

    private struct Answer: Decodable { let chargers: [EVCharger] }

    static func decode(_ data: Data) throws -> [EVCharger] { try JSONDecoder().decode(Answer.self, from: data).chargers }

    /// The database covers the US and Canada, so nowhere else is asked about.
    /// The place is rounded to about a mile before it leaves the iPhone.
    static func request(around place: CLLocationCoordinate2D) -> URLRequest? {
        guard (17...84).contains(place.latitude), (-180 ... -52).contains(place.longitude) else { return nil }
        func rounded(_ value: Double) -> String { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), (value / 0.02).rounded() * 0.02) }
        var components = URLComponents(string: "https://chargers.inputfuellog.app/v1/nearby")
        components?.queryItems = [URLQueryItem(name: "lat", value: rounded(place.latitude)), URLQueryItem(name: "lon", value: rounded(place.longitude))]
        return components?.url.map { URLRequest(url: $0, timeoutInterval: 6) }
    }

    static func fetch(around place: CLLocationCoordinate2D) async -> [EVCharger] {
        guard let request = request(around: place), let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return [] }
        return (try? decode(data)) ?? []
    }
}

extension CarPlayStation {
    init(_ charger: EVCharger) {
        self.init(name: charger.name, latitude: charger.lat, longitude: charger.lon, address: charger.address, charger: charger)
    }

    /// Only ever chargers: they may not share a map with fuel stations. From
    /// the database, or from Apple Maps where it has nothing or can't be reached.
    static func searchChargers(in region: MKCoordinateRegion) async -> [CarPlayStation] {
        let known = await EVCharger.fetch(around: region.center)
        guard known.isEmpty else { return known.map(CarPlayStation.init) }
        let chargersOnly = MKPointOfInterestFilter(including: [.evCharger])
        // Complete, but only within half a mile, whatever region is asked for.
        let near = MKLocalPointsOfInterestRequest(coordinateRegion: region)
        near.pointOfInterestFilter = chargersOnly
        // Reaches for miles, and lets gas stations and parking through.
        let wide = MKLocalSearch.Request()
        wide.naturalLanguageQuery = "EV Charging Station"
        wide.pointOfInterestFilter = chargersOnly
        wide.resultTypes = .pointOfInterest
        wide.region = region
        wide.regionPriority = .required
        async let nearby = MKLocalSearch(request: near).start()
        async let farther = MKLocalSearch(request: wide).start()
        let items = ((try? await nearby)?.mapItems ?? []) + ((try? await farther)?.mapItems ?? [])
        return unique(stations(from: items.filter { $0.pointOfInterestCategory == .evCharger }))
    }

    /// Without the places both searches found.
    static func unique(_ stations: [CarPlayStation]) -> [CarPlayStation] {
        stations.reduce(into: []) { kept, station in
            let here = CLLocation(latitude: station.latitude, longitude: station.longitude)
            if !kept.contains(where: { $0.name == station.name && here.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude)) < 30 }) { kept.append(station) }
        }
    }

    /// The twelve to show out of all that were found, nearest first. Fast
    /// chargers are rarer than the ones in garages, so an electric car keeps
    /// some places for them; a plug-in hybrid mostly can't use them at all.
    static func usable(_ ranked: [CarPlayStation], by vehicle: Vehicle, reservedForFast: Int = 5) -> [CarPlayStation] {
        if vehicle.fuelType == .plugInHybrid {
            return Array(ranked.filter { $0.charger.map { $0.level2 > 0 } ?? true }.prefix(maximumCount))
        }
        let isFast = { (station: CarPlayStation) in (station.charger?.fast ?? 0) > 0 }
        let fast = ranked.indices.filter { isFast(ranked[$0]) }.prefix(reservedForFast)
        let others = ranked.indices.filter { !fast.contains($0) }.prefix(maximumCount - fast.count)
        return (fast + others).sorted().map { ranked[$0] }
    }
}

/// The charge being logged from the car. As with fuel, nothing is guessed:
/// an estimate only decides where the kWh list starts.
struct CarPlayChargeDraft {
    var station: CarPlayStation?
    var type: ChargerType = .home
    var kWh: Double?
    /// Zero is a price too: plenty of chargers are free.
    var pricePerKWh: Double?
    var odometer: Double?
    /// A finished charging session this charge is the record of.
    var session: ChargingSession?

    var canSave: Bool { (kWh ?? 0) > 0 && pricePerKWh != nil }
    var total: Double? { canSave ? (kWh ?? 0) * (pricePerKWh ?? 0) : nil }

    mutating func choose(_ station: CarPlayStation?, for vehicle: Vehicle) {
        self.station = station
        // A price picked for the last charger isn't this one's.
        pricePerKWh = nil
        if let charger = station?.charger { type = charger.type(for: vehicle) } else if station != nil, type == .home { type = .publicLevel2 }
    }

    /// Home, then Level 2, then DC fast. A home charger isn't a station.
    mutating func chooseNextType() {
        let all = ChargerType.allCases
        type = all[((all.firstIndex(of: type) ?? 0) + 1) % all.count]
        if type == .home { station = nil }
        pricePerKWh = nil
    }

    /// For the estimates while charging: what the charger offers, held to
    /// what cars commonly take from it.
    var sessionPowerKW: Double {
        guard type != .home, let charger = station?.charger, let power = type == .dcFast ? charger.fastKW : charger.level2KW else { return type.typicalPowerKW }
        return min(power, type == .dcFast ? 150 : 11.5)
    }

    private func lastCharges(of vehicle: Vehicle) -> [FillUp] {
        (vehicle.fillUps ?? []).filter { $0.unit == .kwh && $0.volume > 0 }.sorted { FillUp.isEarlier($1, $0) }
    }

    func energyPicker(for vehicle: Vehicle) -> CarPlayNumberPicker {
        let capacity = vehicle.batteryCapacity ?? (vehicle.fuelType == .electric ? vehicle.tankCapacity : nil)
        let estimate = session?.estimate().kWh.map { min($0, capacity ?? $0) }
        return CarPlayNumberPicker(suggestion: estimate ?? lastCharges(of: vehicle).first?.volume ?? 0, steps: [10, 1, 0.1])
    }

    /// Around the last price here, else the last one at this kind of charger.
    func pricePicker(for vehicle: Vehicle) -> CarPlayNumberPicker {
        let charges = lastCharges(of: vehicle)
        let suggestion = station?.lastPrice ?? (charges.first { $0.chargerType == type } ?? charges.first)?.pricePerUnit ?? 0
        var steps = CarPlayFuelDraft.priceSteps(currencyCode: vehicle.currencyRaw, unit: .kwh)
        // A home rate has tenths of a cent, a public charger's price doesn't.
        if type == .home, steps.last == 0.01 { steps.append(0.001) }
        return CarPlayNumberPicker(suggestion: suggestion, steps: steps)
    }

    /// The iPhone may have logged the same finished session meanwhile.
    func isAlreadyLogged(for vehicle: Vehicle) -> Bool {
        guard let session else { return false }
        return (vehicle.fillUps ?? []).contains { $0.unit == .kwh && abs($0.date.timeIntervalSince(session.startDate)) < 1 }
    }

    /// Creates the charge; the caller saves the context.
    @MainActor
    func insert(for vehicle: Vehicle, in context: NSManagedObjectContext, now: Date = .now) throws -> FillUp? {
        guard canSave, let kWh, let pricePerKWh else { return nil }
        let date = session?.startDate ?? now
        let location = try station?.location(for: vehicle, in: context)
        let charge = FillUp(date: date, odometer: vehicle.totalOdometer(odometer, on: date), volume: kWh, pricePerUnit: pricePerKWh, isFullTank: true, unit: .kwh,
                            vehicle: vehicle, location: location, chargerType: type, startSoC: session?.startSoC, durationMinutes: session.map { $0.estimate().elapsedMinutes })
        context.insert(charge, alongside: vehicle)
        return charge
    }
}
