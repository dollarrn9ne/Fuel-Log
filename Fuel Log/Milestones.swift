//
//  Milestones.swift
//  Fuel Log
//
//  What a vehicle has reached, worked out from its logs every time. Nothing is
//  stored about a milestone except which ones this device has already shown
//  (see MilestoneSeen), so editing or importing logs just changes the answer.
//
//  None of them reward buying more fuel, driving fast or driving for long.
//

import Foundation
import CoreLocation
import FuelLogShared

struct Milestone: Identifiable {
    enum Kind: String, CaseIterable {
        case logged, odometer, bestTank, firstChargeAway, fullYear, onTime, aroundTheEarth, manyStations
        case firstStamp, firstTrip, bestPrice, stations, coastToCoast, firstOilChange, birthday
        case longestTank, regular, onBudget, energy, toTheMoon, luckyNumber, onTheDot
    }

    /// When it was reached, and the log that did it.
    struct Reached {
        let date: Date
        var event: VehicleEvent? = nil
        var trip: Trip? = nil
    }

    let kind: Kind
    /// The figure it is about: the odometer goal, the best economy, the years.
    let value: Double
    /// Tells apart milestones that share a kind, and years of a birthday.
    var variant = ""
    var reached: Reached? = nil
    /// How far along, while it isn't reached.
    var current: Double = 0
    var goal: Double = 1
    /// The station of "The Regular". Shown in the app only, never shared.
    var place: String? = nil
    /// Can't start until something is entered elsewhere (a budget, a purchase date).
    var needsSetup = false

    /// Stored by MilestoneSeen: add, never rename.
    var id: String { variant.isEmpty ? kind.rawValue : "\(kind.rawValue).\(variant)" }
    var isReached: Bool { reached != nil }
    /// Kept secret until it happens.
    var isSurprise: Bool { !isReached && (kind == .luckyNumber || kind == .onTheDot) }
    var fraction: Double { isReached ? 1 : goal > 0 ? min(1, max(0, current / goal)) : 0 }
    var remaining: Double { max(0, goal - current) }
}

@MainActor
enum Milestones {
    static let enabledKey = "milestonesEnabled"
    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    static let perPage = 8
    static func pages(_ all: [Milestone]) -> [[Milestone]] {
        stride(from: 0, to: all.count, by: perPage).map { Array(all[$0..<min($0 + perPage, all.count)]) }
    }

    /// The anniversaries of the purchase that get a stamp.
    static let birthdayYears = [25, 20, 15, 10, 5, 1]

    /// Personal bests need a few tanks before "best" means anything.
    static let fillsForABest = 5

    /// Every milestone that suits this vehicle, always in the same order so a
    /// stamp keeps its place.
    static func all(for vehicle: Vehicle, includesServices: Bool? = nil, now: Date = .now, calendar: Calendar = .current) -> [Milestone] {
        Builder(vehicle: vehicle, includesServices: includesServices ?? ServiceLogging.isEnabled, now: now, calendar: calendar).build()
    }

    private struct Builder {
        let vehicle: Vehicle
        let includesServices: Bool
        let now: Date
        let calendar: Calendar
        /// In the order they happened.
        let fills: [FillUp]
        let services: [ServiceRecord]
        let events: [VehicleEvent]
        /// Events with a reading, lowest first.
        let readings: [(event: VehicleEvent, odometer: Double)]

        init(vehicle: Vehicle, includesServices: Bool, now: Date, calendar: Calendar) {
            self.vehicle = vehicle; self.includesServices = includesServices; self.now = now; self.calendar = calendar
            fills = (vehicle.fillUps ?? []).sorted(by: FillUp.isEarlier)
            // Kept even with service logging off: their readings are real.
            let allServices = (vehicle.services ?? []).sorted { ($0.date, $0.odometer) < ($1.date, $1.odometer) }
            services = includesServices ? allServices : []
            events = (fills.map(VehicleEvent.fillUp) + allServices.map(VehicleEvent.service)).sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
            readings = events.compactMap { event in event.odometer.flatMap { $0 > 0 ? (event, $0) : nil } }
                .sorted { ($0.1, $0.0.date) < ($1.1, $1.0.date) }
        }

        private var isMetric: Bool { vehicle.odometerUnit == .kilometers }
        private var canCharge: Bool { vehicle.fuelType.canCharge }

        func build() -> [Milestone] {
            let odometers = odometerGoals()
            let stations = stationVisits()
            var result: [Milestone?] = [
                // Page 1
                logged(.logged, 10_000),
                odometers.count > 1 ? odometer(odometers[1]) : nil,
                bestTank(),
                firstChargeAway(),
                fullYear(),
                onTime(),
                logged(.aroundTheEarth, isMetric ? 40_075 : 24_901),
                stationCount(.manyStations, 50, stations),
                // Page 2
                firstStamp(),
                odometers.first.map(odometer),
                stationCount(.stations, 25, stations),
                bestPrice(),
                firstTrip(),
                firstOilChange(),
                coastToCoast(),
                birthday(),
                // Page 3
                longestTank(),
                regular(stations),
                onBudget(),
                energy(),
                odometers.count > 2 ? odometer(odometers[2]) : nil,
                logged(.toTheMoon, isMetric ? 384_400 : 238_855),
                luckyNumber(),
                onTheDot(),
            ]
            result.removeAll { $0 == nil }
            return result.compactMap { $0 }
        }

        // MARK: Distance

        private func logged(_ kind: Milestone.Kind, _ goal: Double) -> Milestone {
            var milestone = Milestone(kind: kind, value: goal, goal: goal)
            guard let first = readings.first?.odometer else { return milestone }
            milestone.current = (readings.last?.odometer ?? first) - first
            milestone.reached = readings.first { $0.odometer - first >= goal }.map { .init(date: $0.event.date, event: $0.event) }
            return milestone
        }

        /// The next three round readings after the one the log starts at: a car
        /// bought at 120,000 didn't pass 100,000 with this app.
        private func odometerGoals() -> [Double] {
            let start = readings.first?.odometer ?? 0
            let goals = [50_000.0] + stride(from: 100_000.0, through: 2_000_000, by: 100_000)
            return Array(goals.filter { $0 > start }.prefix(3))
        }

        private func odometer(_ goal: Double) -> Milestone {
            var milestone = Milestone(kind: .odometer, value: goal, variant: String(Int(goal)), goal: goal)
            milestone.current = readings.last?.odometer ?? 0
            milestone.reached = readings.first { $0.odometer >= goal }.map { .init(date: $0.event.date, event: $0.event) }
            return milestone
        }

        // MARK: Firsts

        private func firstStamp() -> Milestone {
            var milestone = Milestone(kind: .firstStamp, value: 1)
            milestone.reached = events.first.map { .init(date: $0.date, event: $0) }
            return milestone
        }

        private func firstTrip() -> Milestone {
            var milestone = Milestone(kind: .firstTrip, value: 1)
            milestone.reached = (vehicle.trips ?? []).filter { !$0.isWholeLog && $0.startDate <= now }
                .min { $0.startDate < $1.startDate }.map { .init(date: $0.startDate, trip: $0) }
            return milestone
        }

        private func firstOilChange() -> Milestone? {
            guard includesServices else { return nil }
            var milestone = Milestone(kind: .firstOilChange, value: 1)
            milestone.reached = services.first { !vehicle.fuelType.hasEngineOil || $0.type == .oilChange }
                .map { .init(date: $0.date, event: .service($0)) }
            return milestone
        }

        // MARK: Electric

        private func firstChargeAway() -> Milestone? {
            guard canCharge else { return nil }
            var milestone = Milestone(kind: .firstChargeAway, value: 1)
            milestone.reached = fills.first { $0.unit == .kwh && ($0.chargerType == .publicLevel2 || $0.chargerType == .dcFast) }
                .map { .init(date: $0.date, event: .fillUp($0)) }
            return milestone
        }

        private func energy() -> Milestone? {
            guard canCharge else { return nil }
            var milestone = Milestone(kind: .energy, value: 1_000, goal: 1_000)
            for fill in fills where fill.unit == .kwh {
                milestone.current += fill.volume
                if milestone.reached == nil, milestone.current >= milestone.goal { milestone.reached = .init(date: fill.date, event: .fillUp(fill)) }
            }
            return milestone
        }

        // MARK: Personal bests

        /// Measured stretches without the impossible ones a forgotten log leaves.
        private func believableSegments() -> [Vehicle.TankSegment] {
            let segments = vehicle.tankSegments()
            guard segments.count >= Milestones.fillsForABest else { return segments }
            let usual = segments.map(\.distance).sorted()[segments.count / 2]
            let economy = segments.map(\.efficiency).sorted()[segments.count / 2]
            return segments.filter { $0.efficiency < economy * 2 && $0.efficiency > economy / 2 && $0.distance < usual * 3 }
        }

        private func best(_ kind: Milestone.Kind, count: Int, _ found: (value: Double, fill: FillUp)?) -> Milestone {
            var milestone = Milestone(kind: kind, value: 0, current: Double(count), goal: Double(Milestones.fillsForABest))
            if count >= Milestones.fillsForABest, let found {
                milestone = Milestone(kind: kind, value: found.value)
                milestone.reached = .init(date: found.fill.date, event: .fillUp(found.fill))
            }
            return milestone
        }

        private func bestTank() -> Milestone {
            let segments = believableSegments()
            let best = vehicle.efficiencyUnit.lowerIsBetter ? segments.min { $0.efficiency < $1.efficiency } : segments.max { $0.efficiency < $1.efficiency }
            return self.best(.bestTank, count: segments.count, best.map { ($0.efficiency, $0.fill) })
        }

        private func longestTank() -> Milestone {
            let segments = believableSegments().filter(\.isSingleTank)
            return best(.longestTank, count: segments.count, segments.max { $0.distance < $1.distance }.map { ($0.distance, $0.fill) })
        }

        private func bestPrice() -> Milestone {
            let paid = fills.filter { $0.unit.energyKind == vehicle.fuelUnit.energyKind && $0.pricePerUnit > 0 }
            let cheapest = paid.min { $0.pricePerUnit(in: vehicle.fuelUnit) < $1.pricePerUnit(in: vehicle.fuelUnit) }
            return best(.bestPrice, count: paid.count, cheapest.map { ($0.pricePerUnit(in: vehicle.fuelUnit), $0) })
        }

        // MARK: Places

        private struct Station {
            let name: String
            let latitude, longitude: Double
            var visits: [FillUp]
            var isPlaced: Bool { latitude != 0 || longitude != 0 }
        }

        private func metres(_ a: (Double, Double), _ b: (Double, Double)) -> Double {
            CLLocation(latitude: a.0, longitude: a.1).distance(from: CLLocation(latitude: b.0, longitude: b.1))
        }

        /// Each station once, however many records it has, in the order they
        /// were first visited. The same rule as GasLocation.matching.
        private func stationVisits() -> [Station] {
            var stations: [Station] = []
            var byName: [String: [Int]] = [:]
            for fill in fills {
                guard let place = fill.location, !place.name.isEmpty || place.hasCoordinates else { continue }
                let key = place.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let match = byName[key]?.first { index in
                    let known = stations[index]
                    guard known.isPlaced, place.hasCoordinates else { return known.isPlaced == place.hasCoordinates }
                    // Cheap check first; most stations of a chain are far apart.
                    guard abs(known.latitude - place.latitude) < 0.01 else { return false }
                    return metres((known.latitude, known.longitude), (place.latitude, place.longitude)) <= GasLocation.samePlaceRadiusMetres
                }
                if let match {
                    stations[match].visits.append(fill)
                } else {
                    byName[key, default: []].append(stations.count)
                    stations.append(Station(name: place.name, latitude: place.latitude, longitude: place.longitude, visits: [fill]))
                }
            }
            return stations
        }

        private func stationCount(_ kind: Milestone.Kind, _ goal: Int, _ stations: [Station]) -> Milestone {
            var milestone = Milestone(kind: kind, value: Double(goal), current: Double(stations.count), goal: Double(goal))
            if stations.count >= goal, let fill = stations[goal - 1].visits.first { milestone.reached = .init(date: fill.date, event: .fillUp(fill)) }
            return milestone
        }

        private func regular(_ stations: [Station]) -> Milestone {
            let goal = 25
            var milestone = Milestone(kind: .regular, value: Double(goal), goal: Double(goal))
            milestone.current = Double(stations.map(\.visits.count).max() ?? 0)
            let regulars = stations.filter { $0.visits.count >= goal }.map { ($0, $0.visits[goal - 1]) }
            if let (station, fill) = regulars.min(by: { $0.1.date < $1.1.date }) {
                milestone.reached = .init(date: fill.date, event: .fillUp(fill))
                milestone.place = station.name
            }
            return milestone
        }

        /// Two stops this far apart in a straight line.
        private func coastToCoast() -> Milestone {
            let metresPerUnit = isMetric ? 1_000 : 1_609.344
            let goal: Double = isMetric ? 3_000 : 2_000
            var milestone = Milestone(kind: .coastToCoast, value: goal, goal: goal)
            var seen: [(Double, Double)] = []
            var cells = Set<String>()
            for event in events {
                guard let place = event.coordinate, place.latitude != 0 || place.longitude != 0,
                      // One stop per town is plenty to measure a continent with.
                      cells.insert("\(Int((place.latitude * 5).rounded())),\(Int((place.longitude * 5).rounded()))").inserted else { continue }
                let here = (place.latitude, place.longitude)
                let farthest = seen.map { metres($0, here) }.max() ?? 0
                milestone.current = max(milestone.current, farthest / metresPerUnit)
                if milestone.current >= goal { milestone.reached = .init(date: event.date, event: event); break }
                seen.append(here)
            }
            return milestone
        }

        // MARK: Care and habits

        /// Five of the main service in a row, each within its interval, with a
        /// little grace: nobody drives into the shop on the exact mile.
        private func onTime() -> Milestone? {
            let schedule = vehicle.primaryMaintenanceSchedule
            guard includesServices, schedule.distanceInterval != nil || schedule.monthInterval != nil else { return nil }
            let goal = 5
            var milestone = Milestone(kind: .onTime, value: Double(goal), goal: Double(goal))
            let done = services.filter { !vehicle.fuelType.hasEngineOil || $0.type == .oilChange }
            var streak = 0
            for (last, next) in zip(done, done.dropFirst()) {
                var isOnTime = true
                if let distance = schedule.distanceInterval, last.odometer > 0, next.odometer > 0 { isOnTime = next.odometer - last.odometer <= distance * 1.1 }
                if let months = schedule.monthInterval, let due = calendar.date(byAdding: .month, value: months, to: last.date),
                   let latest = calendar.date(byAdding: .day, value: 14, to: due) { isOnTime = isOnTime && next.date <= latest }
                streak = isOnTime ? streak + 1 : 0
                if streak == goal { milestone.reached = .init(date: next.date, event: .service(next)); break }
            }
            milestone.current = Double(streak)
            return milestone
        }

        private func month(_ date: Date) -> Int {
            let parts = calendar.dateComponents([.era, .year, .month], from: date)
            return (parts.year ?? 0) * 12 + (parts.month ?? 1)
        }

        private func fullYear() -> Milestone {
            let goal = 12
            var milestone = Milestone(kind: .fullYear, value: Double(goal), goal: Double(goal))
            var streak = 0, last: Int?
            for event in events {
                let month = month(event.date)
                if month == last { continue }
                streak = last.map { month == $0 + 1 } == true ? streak + 1 : 1
                last = month
                if streak == goal { milestone.reached = .init(date: event.date, event: event); break }
            }
            milestone.current = Double(streak)
            return milestone
        }

        /// Whole months, judged by the budget as it is set now.
        private func onBudget() -> Milestone {
            let goal = 6
            var milestone = Milestone(kind: .onBudget, value: Double(goal), goal: Double(goal))
            guard !vehicle.budgetProgresses(now: now, calendar: calendar).isEmpty else { milestone.needsSetup = true; return milestone }
            guard let first = fills.first?.date, var month = calendar.dateInterval(of: .month, for: first) else { return milestone }
            var streak = 0
            while month.end <= now {
                let inside = month
                let progresses = vehicle.budgetProgresses(now: inside.end.addingTimeInterval(-1), calendar: calendar)
                let spent = progresses.reduce(0) { $0 + $1.spent }
                streak = spent > 0 && !progresses.contains(where: \.isOver) ? streak + 1 : 0
                if streak == goal { milestone.reached = .init(date: inside.end.addingTimeInterval(-1)); break }
                guard let next = calendar.dateInterval(of: .month, for: month.end), next.end > month.end else { break }
                month = next
            }
            milestone.current = Double(streak)
            return milestone
        }

        /// The largest round anniversary of the purchase, or the first one coming up.
        private func birthday() -> Milestone {
            guard let bought = vehicle.purchaseDate, bought <= now else {
                var milestone = Milestone(kind: .birthday, value: 1, variant: "1")
                milestone.needsSetup = true
                return milestone
            }
            // From the morning of the day, whatever time the purchase was saved with.
            let years = calendar.dateComponents([.year], from: calendar.startOfDay(for: bought), to: now).year ?? 0
            let tier = Milestones.birthdayYears.first { $0 <= years } ?? 1
            var milestone = Milestone(kind: .birthday, value: Double(tier), variant: String(tier), goal: 12)
            milestone.current = Double(calendar.dateComponents([.month], from: bought, to: now).month ?? 0)
            if years >= tier, let day = calendar.date(byAdding: .year, value: tier, to: bought) { milestone.reached = .init(date: day) }
            return milestone
        }

        // MARK: Surprises

        private func luckyNumber() -> Milestone {
            var milestone = Milestone(kind: .luckyNumber, value: 0)
            let lucky = events.first { event in event.odometer.map { Milestones.isLucky(Int($0)) } ?? false }
            if let lucky, let reading = lucky.odometer {
                milestone = Milestone(kind: .luckyNumber, value: reading.rounded(.down))
                milestone.reached = .init(date: lucky.date, event: lucky)
            }
            return milestone
        }

        /// A total of exactly 50.00, or 100.00, and so on.
        private func onTheDot() -> Milestone {
            var milestone = Milestone(kind: .onTheDot, value: 0)
            let formatter = NumberFormatter()
            formatter.numberStyle = .currency
            formatter.currencyCode = vehicle.currencyRaw
            // Yen and forints have no cents, so a round 50 is nothing special there.
            let step = formatter.maximumFractionDigits == 0 || ["HUF", "JPY", "KRW"].contains(vehicle.currencyRaw) ? 5_000.0 : 50.0
            let round = fills.first { fill in
                let total = (fill.totalCost * 100).rounded() / 100
                return total >= step && total.truncatingRemainder(dividingBy: step) == 0
            }
            if let round {
                milestone = Milestone(kind: .onTheDot, value: (round.totalCost * 100).rounded() / 100)
                milestone.reached = .init(date: round.date, event: .fillUp(round))
            }
            return milestone
        }
    }

    /// 77,777 and 123,456: five digits or more, all the same or counting up.
    nonisolated static func isLucky(_ reading: Int) -> Bool {
        let digits = String(reading).compactMap(\.wholeNumberValue)
        guard digits.count >= 5 else { return false }
        return Set(digits).count == 1 || zip(digits, digits.dropFirst()).allSatisfy { $1 == $0 + 1 }
    }
}
