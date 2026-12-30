import Foundation
import CoreData
import CoreLocation

// MARK: - Efficiency Conversion

public enum EfficiencyConverter {
    public static func convert(distance: Double, odometerUnit: OdometerUnit, volume: Double, fuelUnit: FuelUnit, to efficiencyUnit: EfficiencyUnit) -> Double {
        let miles = odometerUnit == .kilometers ? distance * 0.621371 : distance
        let km = miles * 1.609344
        let gallons = fuelUnit == .liters ? volume * 0.264172 : volume
        let liters = fuelUnit == .gallons ? volume * 3.78541 : volume

        switch efficiencyUnit {
        case .mpgUS:
            return gallons > 0 ? miles / gallons : 0
        case .mpgUK:
            let imperialGallons = gallons * 0.832674184
            return imperialGallons > 0 ? miles / imperialGallons : 0
        case .l100km:
            return km > 0 ? (liters / km) * 100 : 0
        case .kmPerLitre:
            return liters > 0 ? km / liters : 0
        case .miPerKWh:
            return volume > 0 ? miles / volume : 0
        case .kmPerKWh:
            return volume > 0 ? km / volume : 0
        case .miPerKg:
            return volume > 0 ? miles / volume : 0
        case .kmPerKg:
            return volume > 0 ? km / volume : 0
        case .kg100km, .cubicMeters100km:
            return km > 0 ? (volume / km) * 100 : 0
        case .kmPerCubicMeter:
            return volume > 0 ? km / volume : 0
        }
    }
}

// MARK: - Vehicle

public class Vehicle: NSManagedObject {
    public var id: UUID {
        get { uuidValue(forKey: "id") }
        set { setValue(newValue, forKey: "id") }
    }
    public var name: String {
        get { stringValue(forKey: "name") }
        set { setValue(newValue, forKey: "name") }
    }
    public var make: String {
        get { stringValue(forKey: "make") }
        set { setValue(newValue, forKey: "make") }
    }
    public var model: String {
        get { stringValue(forKey: "model") }
        set { setValue(newValue, forKey: "model") }
    }
    public var year: Int? {
        get { optionalValue(forKey: "year") }
        set { setOptionalValue(newValue, forKey: "year") }
    }

    @NSManaged public var photoData: Data?

    public var fuelTypeRaw: String {

        get { stringValue(forKey: "fuelTypeRaw") }

        set { setValue(newValue, forKey: "fuelTypeRaw") }

    }
    public var odometerUnitRaw: String {
        get { stringValue(forKey: "odometerUnitRaw") }
        set { setValue(newValue, forKey: "odometerUnitRaw") }
    }
    public var fuelUnitRaw: String {
        get { stringValue(forKey: "fuelUnitRaw") }
        set { setValue(newValue, forKey: "fuelUnitRaw") }
    }
    public var efficiencyUnitRaw: String {
        get { stringValue(forKey: "efficiencyUnitRaw") }
        set { setValue(newValue, forKey: "efficiencyUnitRaw") }
    }
    public var currencyRaw: String {
        get { stringValue(forKey: "currencyRaw") }
        set { setValue(newValue, forKey: "currencyRaw") }
    }
    /// The grade this vehicle normally takes. Used to preselect new fill-ups and
    /// to interpret older fill-ups that predate per-fill grade tracking, so users
    /// don't have to restate it every time or backfill their history.
    @NSManaged public var defaultGradeRaw: String?
    /// Free-text name when the default grade is `.other` (e.g. "Race Fuel").
    @NSManaged public var customGradeLabel: String?
    public var tankCapacity: Double? {
        get { optionalValue(forKey: "tankCapacity") }
        set { setOptionalValue(newValue, forKey: "tankCapacity") }
    }
    public var batteryCapacity: Double? {
        get { optionalValue(forKey: "batteryCapacity") }
        set { setOptionalValue(newValue, forKey: "batteryCapacity") }
    }
    /// Whether this vehicle has an SCR system that takes AdBlue / DEF. Off by
    /// default: older diesels don't have one, so it's a per-vehicle choice.
    @NSManaged public var usesAdBlue: Bool
    /// Size of the AdBlue / DEF tank, in the vehicle's fuel unit (litres or gallons).
    public var adBlueCapacity: Double? {
        get { optionalValue(forKey: "adBlueCapacity") }
        set { setOptionalValue(newValue, forKey: "adBlueCapacity") }
    }
    /// Vehicle Identification Number, entered by hand. Optional so existing
    /// vehicles (and older synced records) simply have none.
    @NSManaged public var vin: String?
    @NSManaged public var licensePlate: String?
    /// What a replaced odometer ended on, what the new one started from, and
    /// the day it was swapped. See `OdometerReplacement.swift`.
    public var oldOdometerReading: Double? {
        get { optionalValue(forKey: "oldOdometerReading") }
        set { setOptionalValue(newValue, forKey: "oldOdometerReading") }
    }
    public var newOdometerReading: Double? {
        get { optionalValue(forKey: "newOdometerReading") }
        set { setOptionalValue(newValue, forKey: "newOdometerReading") }
    }
    @NSManaged public var odometerReplacedOn: Date?
    @NSManaged public var secondFuelRaw: String?
    @NSManaged public var secondFuelUnitRaw: String?
    /// In `secondFuelUnit`.
    public var secondTankCapacity: Double? {
        get { optionalValue(forKey: "secondTankCapacity") }
        set { setOptionalValue(newValue, forKey: "secondTankCapacity") }
    }

    /// LPG or natural gas in a second tank; nil for every other car. A
    /// fill-up of it carries this as its grade.
    public var secondFuel: FuelGrade? {
        get { fuelType.canHaveSecondFuel ? secondFuelRaw.flatMap { FuelGrade(rawValue: $0) } : nil }
        set { secondFuelRaw = newValue?.rawValue }
    }
    /// LPG is sold like petrol, so it always shares the vehicle's own unit.
    public var secondFuelUnit: FuelUnit {
        get { secondFuel == .cng ? secondFuelUnitRaw.flatMap { FuelUnit(rawValue: $0) } ?? .kilograms : fuelUnit }
        set { secondFuelUnitRaw = newValue.rawValue }
    }

    /// The vehicle's main service schedule (oil changes; any service for an
    /// EV): distance and months between services. Kept as two plain fields
    /// for compatibility; see `primaryMaintenanceSchedule`.
    @NSManaged public var maintenanceInterval: Double
    @NSManaged public var maintenanceIntervalMonths: Double
    /// Extra schedules (tyres, brakes, inspections...) as a JSON array of
    /// `MaintenanceSchedule`. One optional string rather than a new model so
    /// the CloudKit schema change is a single additive field and older
    /// builds simply ignore it. Nil means none.
    @NSManaged public var maintenanceSchedulesJSON: String?

    @NSManaged public var purchaseDate: Date?
    public var purchasePrice: Double? {
        get { optionalValue(forKey: "purchasePrice") }
        set { setOptionalValue(newValue, forKey: "purchasePrice") }
    }
    public var currentValue: Double? {
        get { optionalValue(forKey: "currentValue") }
        set { setOptionalValue(newValue, forKey: "currentValue") }
    }
    @NSManaged public var isArchived: Bool
    /// Monthly spending target for fuel and charging, in the vehicle's
    /// currency. Nil means no budget. Services are left out on purpose: the
    /// budget tracks what the car drinks month to month; a repair bill is a
    /// separate event. See `budgetProgress(now:calendar:)`.
    public var monthlyBudget: Double? {
        get { optionalValue(forKey: "monthlyBudget") }
        set { setOptionalValue(newValue, forKey: "monthlyBudget") }
    }
    /// Monthly charging target for EVs and plug-in hybrids; see BudgetKind.
    public var monthlyChargingBudget: Double? {
        get { optionalValue(forKey: "monthlyChargingBudget") }
        set { setOptionalValue(newValue, forKey: "monthlyChargingBudget") }
    }

    // CloudKit strict rule: Arrays MUST be Optional.
    public var fillUps: [FillUp]? {
        get { toManyArray(forKey: "fillUps") }
        set { setToManyArray(newValue, forKey: "fillUps") }
    }
    public var services: [ServiceRecord]? {
        get { toManyArray(forKey: "services") }
        set { setToManyArray(newValue, forKey: "services") }
    }
    public var trips: [Trip]? {
        get { toManyArray(forKey: "trips") }
        set { setToManyArray(newValue, forKey: "trips") }
    }
    /// Summer and winter tires and the like; see `VehicleTireSet`.
    public var tireSets: [VehicleTireSet]? {
        get { toManyArray(forKey: "tireSets") }
        set { setToManyArray(newValue, forKey: "tireSets") }
    }
    /// Parking, tolls, insurance and other running costs; see `VehicleExpense`.
    public var expenses: [VehicleExpense]? {
        get { toManyArray(forKey: "expenses") }
        set { setToManyArray(newValue, forKey: "expenses") }
    }
    /// Insurance, registration and the like; see `VehicleDocument`.
    public var documents: [VehicleDocument]? {
        get { toManyArray(forKey: "documents") }
        set { setToManyArray(newValue, forKey: "documents") }
    }

    public var fuelType: FuelType {
        get { FuelType(rawValue: fuelTypeRaw) ?? .gas }
        set { fuelTypeRaw = newValue.rawValue }
    }

    public var odometerUnit: OdometerUnit {
        get { OdometerUnit(rawValue: odometerUnitRaw) ?? .miles }
        set { odometerUnitRaw = newValue.rawValue }
    }

    public var fuelUnit: FuelUnit {
        get { FuelUnit(rawValue: fuelUnitRaw) ?? .gallons }
        set { fuelUnitRaw = newValue.rawValue }
    }

    public var efficiencyUnit: EfficiencyUnit {
        get { EfficiencyUnit(rawValue: efficiencyUnitRaw) ?? .mpgUS }
        set { efficiencyUnitRaw = newValue.rawValue }
    }

    public var currency: Currency {
        get { Currency(rawValue: currencyRaw) ?? .usd }
        set { currencyRaw = newValue.rawValue }
    }

    /// The vehicle's usual grade. Falls back to the one implied by its fuel type
    /// (diesel cars take diesel), so single-fuel vehicles need no configuration.
    public var defaultFuelGrade: FuelGrade? {
        get { defaultGradeRaw.flatMap { FuelGrade(rawValue: $0) } ?? fuelType.defaultGrade }
        set { defaultGradeRaw = newValue?.rawValue }
    }

    public convenience init(id: UUID = UUID(), name: String, make: String = "", model: String = "", year: Int? = nil, fuelType: FuelType = .gas, odometerUnit: OdometerUnit = .miles, fuelUnit: FuelUnit = .gallons, efficiencyUnit: EfficiencyUnit = .mpgUS, currency: Currency = .usd, tankCapacity: Double? = nil, batteryCapacity: Double? = nil) {
        self.init(entity: FuelLogManagedObjectModel.entity(named: "Vehicle"), insertInto: nil)
        self.id = id; self.name = name; self.make = make; self.model = model; self.year = year
        self.fuelTypeRaw = fuelType.rawValue
        self.odometerUnitRaw = odometerUnit.rawValue
        self.fuelUnitRaw = fuelUnit.rawValue
        self.efficiencyUnitRaw = efficiencyUnit.rawValue
        self.currencyRaw = currency.rawValue
        self.tankCapacity = tankCapacity
        self.batteryCapacity = batteryCapacity
    }

    public var averageEfficiency: Double? { averageEfficiency(forGradeNamed: nil) }

    /// Average efficiency in the vehicle's chosen unit. Pass a `grade` to measure
    /// only the tanks filled with that fuel, so (for example) a flex-fuel driver
    /// can compare E85 against gasoline instead of averaging them together.
    ///
    /// A segment counts toward the requested grade only when the fuel added since
    /// the previous full tank was all of that grade; mixed segments are skipped
    /// because the distance can't be attributed to one fuel.
    /// - Parameter name: the fuel's display name, or nil for every fuel together.
    ///   Named rather than a `FuelGrade`, because two custom fuels are both stored
    ///   as `.other` and matching on the case alone averaged them together.
    /// - Parameter interval: only tanks finished inside it count (its end is
    ///   exclusive); a tank started before still counts whole. Nil means all.
    /// - Parameter unit: measure in this unit (and its kind of energy) instead
    ///   of the vehicle's own.
    /// - Parameter secondFuel: only one tank of a two-tank car; nil for both.
    public func averageEfficiency(forGradeNamed name: String?, in interval: DateInterval? = nil, unit: EfficiencyUnit? = nil, secondFuel: Bool? = nil) -> Double? {
        let efficiencyUnit = unit ?? self.efficiencyUnit
        let sorted = (fillUps ?? []).sorted(by: FillUp.isEarlier)
        guard sorted.count >= 2 else { return nil }
        let measuredKind = efficiencyUnit.energyKind
        var dist: Double = 0, vol: Double = 0
        // Roll partial fill-ups into the next full-tank segment: a full tank
        // "closes" a measurement window, and the fuel used to cover the distance
        // since the previous full tank is the sum of every fill-up in between
        // (including the closing full tank, excluding the opening one).
        var lastFullOdo: Double? = nil
        var volumeSinceLastFull: Double = 0
        var segmentMatchesGrade = true
        var previous: FillUp? = nil
        for fill in sorted {
            // Fuel that was never logged, or a turn to the other tank: the
            // distance up to here can't be matched to a volume.
            if fill.startsNewMeasurement(after: previous, measuring: measuredKind) { lastFullOdo = nil; volumeSinceLastFull = 0; segmentMatchesGrade = true }
            if fill.unit != .kwh { previous = fill }
            // Only mix fill-ups whose energy type matches the efficiency unit.
            if fill.unit.energyKind != measuredKind { continue }
            // A log without a reading can't end a stretch, but its fuel was
            // burned on it, so it counts toward the next one that does.
            volumeSinceLastFull += fill.volume(in: fuelUnit)
            if let name, fill.effectiveGradeName != name { segmentMatchesGrade = false }
            if let secondFuel, fill.isSecondFuel != secondFuel { segmentMatchesGrade = false }
            guard let odo = fill.odometer else { continue }
            if fill.isFullTank {
                if let prevOdo = lastFullOdo, odo > prevOdo, segmentMatchesGrade, interval.map({ fill.date >= $0.start && fill.date < $0.end }) ?? true {
                    dist += (odo - prevOdo)
                    vol += volumeSinceLastFull
                }
                lastFullOdo = odo
                volumeSinceLastFull = 0
                segmentMatchesGrade = true
            }
        }
        guard vol > 0, dist > 0 else { return nil }
        return EfficiencyConverter.convert(distance: dist, odometerUnit: odometerUnit, volume: vol, fuelUnit: fuelUnit, to: efficiencyUnit)
    }

    /// Efficiency of each full-tank fill-up, keyed by fill-up id, in the
    /// vehicle's efficiency unit - the per-log counterpart of
    /// `averageEfficiency`, and built from the same full-tank-to-full-tank
    /// segments so the two always agree.
    ///
    /// A full tank "closes" a segment: distance since the previous *full* tank,
    /// divided by every fill-up since then (any partial fill-ups in between plus
    /// the closing one). Measuring only from the immediately preceding fill-up
    /// - which is what the log rows, charts and widget used to do - gave the
    /// wrong figure after a partial fill: the closing fill refills what was
    /// burned since the *full* tank, not just since the partial one (e.g. 150mi
    /// / 7.5gal = 20 MPG shown, against a true 300mi / 10gal = 30 MPG).
    ///
    /// Fill-ups that aren't full tanks, have no odometer, or whose energy type
    /// doesn't match the efficiency unit (a plug-in's charges) get no entry.
    public func segmentEfficiencies() -> [UUID: Double] {
        Dictionary(tankSegments().map { ($0.fill.id, $0.efficiency) }, uniquingKeysWith: { _, last in last })
    }

    /// One stretch between two full tanks (see `segmentEfficiencies`).
    public struct TankSegment {
        /// The full tank that ended it.
        public let fill: FillUp
        public let distance: Double
        /// In the vehicle's efficiency unit.
        public let efficiency: Double
        /// Driven without topping up along the way.
        public let isSingleTank: Bool
    }

    /// Every measured stretch, oldest first.
    public func tankSegments() -> [TankSegment] {
        let sorted = (fillUps ?? []).sorted(by: FillUp.isEarlier)
        let measuredKind = efficiencyUnit.energyKind
        var result: [TankSegment] = []
        var lastFullOdo: Double? = nil
        var volumeSinceLastFull: Double = 0
        var stops = 0
        var previous: FillUp? = nil
        for fill in sorted {
            if fill.startsNewMeasurement(after: previous, measuring: measuredKind) { lastFullOdo = nil; volumeSinceLastFull = 0; stops = 0 }
            if fill.unit != .kwh { previous = fill }
            if fill.unit.energyKind != measuredKind { continue }
            // A log without a reading can't end a stretch, but its fuel was
            // burned on it, so it counts toward the next one that does.
            volumeSinceLastFull += fill.volume(in: fuelUnit)
            stops += 1
            guard let odo = fill.odometer else { continue }
            if fill.isFullTank {
                if let prevOdo = lastFullOdo, odo > prevOdo, volumeSinceLastFull > 0 {
                    let efficiency = EfficiencyConverter.convert(distance: odo - prevOdo, odometerUnit: odometerUnit, volume: volumeSinceLastFull, fuelUnit: fuelUnit, to: efficiencyUnit)
                    result.append(TankSegment(fill: fill, distance: odo - prevOdo, efficiency: efficiency, isSingleTank: stops == 1))
                }
                lastFullOdo = odo
                volumeSinceLastFull = 0
                stops = 0
            }
        }
        return result
    }

    /// kWh a charge from `start`% to `end`% would add, from the battery
    /// capacity. Used to offer a starting value when the user knows the battery
    /// percentages but not the kWh; nil without a capacity or a real gain.
    public func estimatedKWh(fromSoC start: Double, toSoC end: Double) -> Double? {
        // A plug-in hybrid has a separate battery size. A pure EV's single
        // "Capacity (kWh)" field is stored as tankCapacity, so fall back to it.
        let capacity = batteryCapacity ?? (fuelType == .electric ? tankCapacity : nil)
        guard let capacity, capacity > 0, end > start else { return nil }
        return capacity * (end - start) / 100.0
    }

    /// "L" or "gal" for AdBlue / DEF volumes, following the vehicle's fuel unit.
    public var fluidUnitLabel: String { fuelUnit == .gallons ? "gal" : "L" }

    // MARK: Full-tank sanity check

    /// A "full tank" fill-up smaller than this share of the vehicle's usual
    /// full tank is probably a partial fill with the Full Tank switch left on.
    public static let smallFullTankFraction: Double = 0.6

    /// Fewest earlier full-tank fill-ups needed before their sizes are trusted
    /// as "usual" when no tank capacity has been entered.
    private static let minimumFillUpsForUsualTank = 3

    /// What this vehicle normally takes to fill from empty-ish, in its own fuel
    /// unit: the entered tank capacity if there is one, otherwise the median size
    /// of its earlier full-tank fill-ups (needs a few, so a new vehicle gets no
    /// answer rather than a bad one). Charging is excluded. Pass the id of a
    /// fill-up being edited so it isn't compared against itself.
    /// Each tank of a two-tank car is judged on its own size.
    public func usualFullTankVolume(excluding excludedID: UUID? = nil, secondFuel: Bool = false) -> Double? {
        if let capacity = secondFuel ? secondTankCapacity : tankCapacity, capacity > 0 { return capacity }
        let volumes = (fillUps ?? [])
            .filter { $0.isFullTank && $0.unit != .kwh && $0.volume > 0 && $0.id != excludedID && $0.isSecondFuel == secondFuel }
            .map { $0.volume(in: secondFuel ? secondFuelUnit : fuelUnit) }
            .sorted()
        guard volumes.count >= Self.minimumFillUpsForUsualTank else { return nil }
        let mid = volumes.count / 2
        return volumes.count % 2 == 0 ? (volumes[mid - 1] + volumes[mid]) / 2 : volumes[mid]
    }

    /// True when `volume` (in the vehicle's fuel unit) is far enough below the
    /// usual full tank that flagging it "full" will probably skew MPG.
    public func isSuspiciouslySmallFullTank(volume: Double, excluding excludedID: UUID? = nil, secondFuel: Bool = false) -> Bool {
        guard volume > 0, let usual = usualFullTankVolume(excluding: excludedID, secondFuel: secondFuel) else { return false }
        return volume < usual * Self.smallFullTankFraction
    }

    /// Average efficiency per fuel grade, for grades that have enough data to
    /// produce a figure. Ordered by `FuelGrade`'s declaration order.
    /// One row per fuel actually used, keyed on the name shown to the user.
    ///
    /// Keyed on the name rather than the `FuelGrade` case: two fuels the user
    /// named themselves are both stored as `.other`, so keying on the case
    /// collapsed them into a single "Other" row whose figure averaged both and
    /// whose label discarded both names.
    public var efficiencyByGrade: [(name: String, efficiency: Double)] {
        let usedNames = Set((fillUps ?? []).compactMap(\.effectiveGradeName))
        guard usedNames.count > 1 else { return [] }
        // Standard grades keep their canonical order; custom names have no case
        // to order by, so they follow, alphabetically.
        let ordered = usedNames.sorted { lhs, rhs in
            let l = FuelGrade.allCases.firstIndex { $0.rawValue == lhs } ?? FuelGrade.allCases.count
            let r = FuelGrade.allCases.firstIndex { $0.rawValue == rhs } ?? FuelGrade.allCases.count
            return l == r ? lhs < rhs : l < r
        }
        return ordered.compactMap { name in
            guard let value = averageEfficiency(forGradeNamed: name) else { return nil }
            return (name, value)
        }
    }

    /// Average price paid per unit for a grade, for cost-per-distance comparisons.
    /// Named rather than a `FuelGrade`, for the same reason as
    /// `averageEfficiency(forGradeNamed:)`: custom fuels share the `.other` case.
    public func averagePrice(forGradeNamed name: String) -> Double? {
        let matching = (fillUps ?? []).filter { $0.effectiveGradeName == name && $0.volume > 0 }
        guard !matching.isEmpty else { return nil }
        let volume = matching.map { $0.volume(in: fuelUnit) }.reduce(0, +)
        guard volume > 0 else { return nil }
        return matching.map(\.totalCost).reduce(0, +) / volume
    }

    public var totalCost: Double { totalFuelCost + totalServiceCost }
    public var totalFuelCost: Double { (fillUps ?? []).map(\.totalCost).reduce(0, +) }

    /// What was spent on one kind of energy: a plug-in's fuel without its
    /// charges, or its charges without the fuel.
    public func totalCost(of kind: EnergyKind) -> Double {
        (fillUps ?? []).filter { $0.unit.energyKind == kind }.map(\.totalCost).reduce(0, +)
    }

    /// The kind of energy the dashboard's single cost figure should total:
    /// the one its efficiency measures, unless nothing of that kind has been
    /// logged yet, then whichever kind has. Only differs from "everything"
    /// for vehicles that log both fuel and charging.
    public var headlineCostKind: EnergyKind {
        let logged = Set((fillUps ?? []).map(\.unit.energyKind))
        let measured = efficiencyUnit.energyKind
        if logged.contains(measured) || logged.isEmpty { return measured }
        return logged.contains(fuelUnit.energyKind) ? fuelUnit.energyKind : .electricity
    }

    /// The dashboard's cost figure: every fill-up for single-energy vehicles,
    /// only `headlineCostKind` for plug-ins and range extenders.
    public var headlineCost: Double {
        fuelType.logsFuelAndCharging ? totalCost(of: headlineCostKind) : totalFuelCost
    }
    public var totalServiceCost: Double { (services ?? []).map(\.cost).reduce(0, +) }

    public var totalDistanceLogged: Double {
        let odos = ((fillUps ?? []).compactMap(\.odometer) + (services ?? []).compactMap(\.odometer))
        guard let minOdo = odos.min(), let maxOdo = odos.max(), maxOdo > minOdo else { return 0 }
        return maxOdo - minOdo
    }

    public var lastOdometer: Double? { (fillUps ?? []).compactMap(\.odometer).max() ?? (services ?? []).compactMap(\.odometer).max() }

    /// The services that reset the maintenance clock: oil changes, or any
    /// service at all for an EV (no oil to change).
    public var maintenanceResettingServices: [ServiceRecord] {
        !fuelType.hasEngineOil ? (services ?? []) : (services ?? []).filter { $0.type == .oilChange }
    }

    /// Where the maintenance interval is measured from - shared by the
    /// dashboard banner (`isMaintenanceDue`), the reminder scheduler and the
    /// widget snapshot so the three can't disagree.
    ///
    /// With a qualifying service on record: that service's odometer and date.
    /// With none - a brand-new car, or one whose owner only started logging
    /// here - the clock starts where the log does: the first odometer reading
    /// logged, and the later of the purchase date and the first log's date.
    /// The old behaviour treated "never serviced" as due immediately (banner)
    /// or counted from odometer zero (reminder, widget), which flagged a
    /// one-month-old truck at 1,500 km on a 5,000 km interval (user report).
    /// Nil until something with an odometer has been logged.
    public var maintenanceBaseline: MaintenanceBaseline? {
        let resetting = maintenanceResettingServices
        if let lastServiceDate = resetting.map(\.date).max(), let lastServiceOdo = resetting.map(\.odometer).max() {
            return MaintenanceBaseline(odometer: lastServiceOdo, date: lastServiceDate)
        }
        let odometers = (fillUps ?? []).compactMap(\.odometer) + (services ?? []).map(\.odometer)
        guard let firstOdometer = odometers.min() else { return nil }
        let firstLogDate = ((fillUps ?? []).map(\.date) + (services ?? []).map(\.date)).min() ?? Date()
        let date = purchaseDate.map { max($0, firstLogDate) } ?? firstLogDate
        return MaintenanceBaseline(odometer: firstOdometer, date: date)
    }

    // MARK: Maintenance schedules

    /// The main schedule, built from `maintenanceInterval` /
    /// `maintenanceIntervalMonths`. Oil changes reset it; for an EV, any
    /// service does. An interval of zero means that rule is off.
    public var primaryMaintenanceSchedule: MaintenanceSchedule {
        MaintenanceSchedule(
            id: MaintenanceSchedule.primaryID,
            name: !fuelType.hasEngineOil ? String(localized: "Inspection", bundle: sharedLocalizationBundle) : String(localized: "Oil Change", bundle: sharedLocalizationBundle),
            serviceType: !fuelType.hasEngineOil ? .general : .oilChange,
            distanceInterval: maintenanceInterval > 0 ? maintenanceInterval : nil,
            monthInterval: maintenanceIntervalMonths > 0 ? Int(maintenanceIntervalMonths) : nil
        )
    }

    /// The additional schedules stored in `maintenanceSchedulesJSON`.
    public var extraMaintenanceSchedules: [MaintenanceSchedule] {
        get {
            guard let json = maintenanceSchedulesJSON, let data = json.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode([MaintenanceSchedule].self, from: data) else { return [] }
            return decoded.filter { !$0.isPrimary }
        }
        set {
            let kept = newValue.filter { !$0.isPrimary }
            if kept.isEmpty {
                maintenanceSchedulesJSON = nil
            } else if let data = try? JSONEncoder().encode(kept) {
                maintenanceSchedulesJSON = String(data: data, encoding: .utf8)
            }
        }
    }

    /// Every schedule, main one first.
    public var maintenanceSchedules: [MaintenanceSchedule] { [primaryMaintenanceSchedule] + extraMaintenanceSchedules }

    /// The services that reset a given schedule's clock.
    public func maintenanceResettingServices(for schedule: MaintenanceSchedule) -> [ServiceRecord] {
        schedule.isPrimary ? maintenanceResettingServices : (services ?? []).filter { $0.type == schedule.serviceType }
    }

    /// Where a schedule is measured from: its last resetting service, else
    /// where the log starts (see `maintenanceBaseline`).
    public func maintenanceBaseline(for schedule: MaintenanceSchedule) -> MaintenanceBaseline? {
        let resetting = maintenanceResettingServices(for: schedule)
        if let lastServiceDate = resetting.map(\.date).max(), let lastServiceOdo = resetting.map(\.odometer).max() {
            return MaintenanceBaseline(odometer: lastServiceOdo, date: lastServiceDate)
        }
        let odometers = (fillUps ?? []).compactMap(\.odometer) + (services ?? []).map(\.odometer)
        guard let firstOdometer = odometers.min() else { return nil }
        let firstLogDate = ((fillUps ?? []).map(\.date) + (services ?? []).map(\.date)).min() ?? Date()
        let date = purchaseDate.map { max($0, firstLogDate) } ?? firstLogDate
        return MaintenanceBaseline(odometer: firstOdometer, date: date)
    }

    /// How far along a schedule is: distance left, the time-based due date,
    /// and whether either limit has been reached. Shared by the dashboard
    /// banner, the reminder scheduler and the widget snapshot.
    public func maintenanceStatus(for schedule: MaintenanceSchedule, now: Date = Date()) -> MaintenanceStatus {
        let baseline = maintenanceBaseline(for: schedule)
        var remaining: Double? = nil
        var dueDate: Date? = nil
        var due = false
        if let baseline {
            if let interval = schedule.distanceInterval, let current = lastOdometer {
                let left = baseline.odometer + interval - current
                remaining = left
                if left <= 0 { due = true }
            }
            if let months = schedule.monthInterval,
               let date = Calendar.current.date(byAdding: .month, value: max(1, months), to: baseline.date) {
                dueDate = date
                if now >= date { due = true }
            }
        }
        return MaintenanceStatus(schedule: schedule, baseline: baseline, remainingDistance: remaining, dueDate: dueDate, isDue: due)
    }

    /// Status of every enabled schedule, main one first.
    public var maintenanceStatuses: [MaintenanceStatus] {
        maintenanceSchedules.filter(\.isEnabled).map { maintenanceStatus(for: $0) }
    }

    /// The schedules whose distance or time limit has been reached.
    public var dueMaintenance: [MaintenanceStatus] { maintenanceStatuses.filter(\.isDue) }

    /// Any schedule due - what the dashboard banner and widgets key off.
    public var isMaintenanceDue: Bool { !dueMaintenance.isEmpty }

    /// The schedule that will come due first (or is already due): a due one
    /// if any, otherwise the one with the smallest share of its interval
    /// left, by distance or by time. Drives the single reminder and the
    /// widget's countdown.
    public var soonestMaintenance: MaintenanceStatus? {
        let statuses = maintenanceStatuses.filter { $0.baseline != nil }
        if let due = statuses.first(where: \.isDue) { return due }
        func fractionLeft(_ status: MaintenanceStatus) -> Double {
            var fraction = Double.infinity
            if let left = status.remainingDistance, let interval = status.schedule.distanceInterval, interval > 0 {
                fraction = min(fraction, left / interval)
            }
            if let dueDate = status.dueDate, let baseline = status.baseline {
                let total = dueDate.timeIntervalSince(baseline.date)
                if total > 0 { fraction = min(fraction, dueDate.timeIntervalSinceNow / total) }
            }
            return fraction
        }
        return statuses.min { fractionLeft($0) < fractionLeft($1) }
    }
}

/// One maintenance schedule: what it's for, which service resets it, and
/// how far / how long between services. The main schedule is synthesised
/// from the vehicle's interval fields; extras live in
/// `Vehicle.maintenanceSchedulesJSON`.
public struct MaintenanceSchedule: Codable, Identifiable, Equatable, Hashable, Sendable {
    public static let primaryID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    public var id: UUID
    public var name: String
    public var serviceTypeRaw: String
    /// In the vehicle's odometer unit. Nil: no distance rule.
    public var distanceInterval: Double?
    /// Nil: no time rule.
    public var monthInterval: Int?
    public var isEnabled: Bool

    public init(id: UUID = UUID(), name: String, serviceType: ServiceType, distanceInterval: Double?, monthInterval: Int?, isEnabled: Bool = true) {
        self.id = id
        self.name = name
        self.serviceTypeRaw = serviceType.rawValue
        self.distanceInterval = distanceInterval
        self.monthInterval = monthInterval
        self.isEnabled = isEnabled
    }

    public var serviceType: ServiceType {
        get { ServiceType(rawValue: serviceTypeRaw) ?? .general }
        set { serviceTypeRaw = newValue.rawValue }
    }
    public var isPrimary: Bool { id == Self.primaryID }

    /// "Every 30,000 miles or 36 months" and the like.
    public func intervalDescription(odometerUnit: OdometerUnit) -> String {
        var parts: [String] = []
        if let distanceInterval, distanceInterval > 0 {
            parts.append(odometerUnit.text(for: distanceInterval))
        }
        if let monthInterval, monthInterval > 0 {
            parts.append(monthInterval == 1 ? String(localized: "1 month", bundle: sharedLocalizationBundle) : String(localized: "\(monthInterval) months", bundle: sharedLocalizationBundle))
        }
        if parts.isEmpty { return String(localized: "No interval set", bundle: sharedLocalizationBundle) }
        return String(localized: "Every \(parts.joined(separator: String(localized: " or ", bundle: sharedLocalizationBundle)))", bundle: sharedLocalizationBundle)
    }
}

/// See `Vehicle.maintenanceStatus(for:)`.
public struct MaintenanceStatus: Equatable, Sendable {
    public let schedule: MaintenanceSchedule
    public let baseline: MaintenanceBaseline?
    public let remainingDistance: Double?
    public let dueDate: Date?
    public let isDue: Bool
    public init(schedule: MaintenanceSchedule, baseline: MaintenanceBaseline?, remainingDistance: Double?, dueDate: Date?, isDue: Bool) {
        self.schedule = schedule; self.baseline = baseline; self.remainingDistance = remainingDistance; self.dueDate = dueDate; self.isDue = isDue
    }
}

/// See `Vehicle.maintenanceBaseline`.
public struct MaintenanceBaseline: Sendable, Equatable {
    public let odometer: Double
    public let date: Date
    public init(odometer: Double, date: Date) { self.odometer = odometer; self.date = date }
}

// MARK: - FillUp

public class FillUp: NSManagedObject {
    public var id: UUID {
        get { uuidValue(forKey: "id") }
        set { setValue(newValue, forKey: "id") }
    }
    public var date: Date {
        get { dateValue(forKey: "date") }
        set { setValue(newValue, forKey: "date") }
    }
    public var odometer: Double? {
        get { optionalValue(forKey: "odometer") }
        set { setOptionalValue(newValue, forKey: "odometer") }
    }
    @NSManaged public var volume: Double
    @NSManaged public var pricePerUnit: Double
    @NSManaged public var isFullTank: Bool
    /// The fill-up before this one was never logged. Economy isn't measured
    /// across the gap (see `Vehicle.averageEfficiency`); costs are unaffected.
    @NSManaged public var missedPrevious: Bool
    public var notes: String {
        get { stringValue(forKey: "notes") }
        set { setValue(newValue, forKey: "notes") }
    }
    public var unitRaw: String {
        get { stringValue(forKey: "unitRaw") }
        set { setValue(newValue, forKey: "unitRaw") }
    }
    /// What went in the tank (E85, Regular, ...). Optional so existing records
    /// migrate without a version bump; nil means "not recorded".
    @NSManaged public var gradeRaw: String?
    /// Free-text name when the grade is `.other` (e.g. "Race Fuel").
    @NSManaged public var customGradeLabel: String?
    @NSManaged public var vehicle: Vehicle?
    @NSManaged public var location: GasLocation?

    // EV charging session details. All optional so existing records (and every
    // gas fill-up) migrate untouched; nil means "not recorded".
    /// `ChargerType` raw value: home, public Level 2, or DC fast.
    @NSManaged public var chargerTypeRaw: String?
    /// Battery state of charge, in percent (0-100), when the session started/ended.
    public var startSoC: Double? {
        get { optionalValue(forKey: "startSoC") }
        set { setOptionalValue(newValue, forKey: "startSoC") }
    }
    public var endSoC: Double? {
        get { optionalValue(forKey: "endSoC") }
        set { setOptionalValue(newValue, forKey: "endSoC") }
    }
    /// How long the session lasted, in minutes.
    public var durationMinutes: Int? {
        get { optionalValue(forKey: "durationMinutes") }
        set { setOptionalValue(newValue, forKey: "durationMinutes") }
    }
    /// Flat per-session fee charged on top of the energy (public networks).
    public var sessionFee: Double? {
        get { optionalValue(forKey: "sessionFee") }
        set { setOptionalValue(newValue, forKey: "sessionFee") }
    }
    /// Name of the home rate plan this charge was priced with, and how many of
    /// its kWh fell in the off-peak window. `pricePerUnit` already holds the
    /// blended result, so totals never depend on the plan still existing.
    @NSManaged public var ratePlanName: String?
    public var offPeakKWh: Double? {
        get { optionalValue(forKey: "offPeakKWh") }
        set { setOptionalValue(newValue, forKey: "offPeakKWh") }
    }

    @NSManaged public var receiptData: Data?
    /// A PDF kept with the record. Its own field, so an older app version that
    /// only knows photos can't drop it.
    @NSManaged public var pdfData: Data?

    public var unit: FuelUnit {
        get { FuelUnit(rawValue: unitRaw) ?? .gallons }
        set { unitRaw = newValue.rawValue }
    }

    public var chargerType: ChargerType? {
        get { chargerTypeRaw.flatMap { ChargerType(rawValue: $0) } }
        set { chargerTypeRaw = newValue?.rawValue }
    }

    /// Average power over the session, in kW: energy added divided by time.
    /// Nil unless this is a charge with a recorded duration.
    public var averageChargingKW: Double? {
        guard unit == .kwh, let minutes = durationMinutes else { return nil }
        return FillUp.averageChargingKW(kWh: volume, minutes: minutes)
    }

    /// Percentage points gained, when both ends of the session were recorded.
    public var socGain: Double? {
        guard let startSoC, let endSoC, endSoC > startSoC else { return nil }
        return endSoC - startSoC
    }

    /// "38 min", "1 h", "1 h 25 min" - compact enough for a log row.
    public static func durationText(minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        switch (hours, rest) {
        case (0, _): return String(localized: "\(rest) min", bundle: sharedLocalizationBundle)
        case (_, 0): return String(localized: "\(hours) h", bundle: sharedLocalizationBundle)
        default: return String(localized: "\(hours) h \(rest) min", bundle: sharedLocalizationBundle)
        }
    }

    /// kWh / hours. Shared with the entry form so it can show the figure live,
    /// before anything is saved.
    public static func averageChargingKW(kWh: Double, minutes: Int) -> Double? {
        guard kWh > 0, minutes > 0 else { return nil }
        return kWh / (Double(minutes) / 60.0)
    }

    /// The volume in the vehicle's current unit. A log keeps the unit it was
    /// entered in, so a car switched from gallons to liters has both.
    public func volume(in other: FuelUnit) -> Double {
        volume * (unit.factor(to: other) ?? 1)
    }

    /// The price per one `other`, the same way.
    public func pricePerUnit(in other: FuelUnit) -> Double {
        pricePerUnit / (unit.factor(to: other) ?? 1)
    }

    /// Went into the LPG or natural gas tank of a two-tank car.
    public var isSecondFuel: Bool {
        guard let second = vehicle?.secondFuel else { return false }
        return fuelGrade == second
    }

    /// Whether economy has to be measured afresh from this fill-up instead of
    /// from the last full tank. True when a fill-up in between wasn't logged,
    /// and when a two-tank car turns to its other tank: the odometer can't
    /// tell which fuel covered that stretch.
    public func startsNewMeasurement(after previous: FillUp?, measuring kind: EnergyKind) -> Bool {
        if missedPrevious && unit.energyKind == kind { return true }
        // A charge goes in the battery, not in either tank.
        guard unit != .kwh else { return false }
        guard let previous, vehicle?.secondFuel != nil else { return false }
        return isSecondFuel != previous.isSecondFuel
    }

    public var fuelGrade: FuelGrade? {
        get { gradeRaw.flatMap { FuelGrade(rawValue: $0) } }
        set { gradeRaw = newValue?.rawValue }
    }

    /// The grade to treat this fill-up as: what was recorded, otherwise the
    /// vehicle's usual grade. This lets fill-ups logged before grade tracking
    /// existed count toward the right grade without rewriting stored data, and
    /// keeps following the vehicle if its default is changed later.
    public var effectiveGrade: FuelGrade? {
        switch unit.energyKind {
        // Charging has no fuel grade.
        case .electricity: return nil
        case .liquidFuel: return fuelGrade ?? vehicle?.defaultFuelGrade
        // By weight it is hydrogen, which has none, unless it is natural gas.
        case .hydrogen: return fuelGrade == .cng || vehicle?.fuelType == .cng ? .cng : nil
        case .naturalGas: return .cng
        }
    }

    /// What to show the user for this fill-up's grade: the custom name when the
    /// grade is "Other", otherwise the grade itself. Falls back to the vehicle's
    /// configured label for entries that predate per-fill grade tracking.
    public var effectiveGradeName: String? {
        guard let grade = effectiveGrade else { return nil }
        guard grade == .other else { return grade.displayName }
        let own = customGradeLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let own, !own.isEmpty { return own }
        // Inherited from the vehicle only when this fill-up has no grade of its own.
        if fuelGrade == nil, let inherited = vehicle?.customGradeLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !inherited.isEmpty {
            return inherited
        }
        return grade.displayName
    }

    /// The order fill-ups happened in: by date, then by odometer. Relationships
    /// come back in no particular order, so with the date alone two logs in the
    /// same minute (an import with days but no times) swapped places from one
    /// launch to the next and the average economy changed with them.
    public static func isEarlier(_ a: FillUp, _ b: FillUp) -> Bool {
        if a.date != b.date { return a.date < b.date }
        // Without a reading its fuel counts toward the next log that has one.
        let first = a.odometer ?? -1, second = b.odometer ?? -1
        return first != second ? first < second : a.id.uuidString < b.id.uuidString
    }

    public convenience init(id: UUID = UUID(), date: Date = .now, odometer: Double? = nil, volume: Double, pricePerUnit: Double, isFullTank: Bool = true, notes: String = "", unit: FuelUnit = .gallons, grade: FuelGrade? = nil, vehicle: Vehicle? = nil, location: GasLocation? = nil, receiptData: Data? = nil, chargerType: ChargerType? = nil, startSoC: Double? = nil, endSoC: Double? = nil, durationMinutes: Int? = nil, sessionFee: Double? = nil, ratePlanName: String? = nil, offPeakKWh: Double? = nil) {
        self.init(entity: FuelLogManagedObjectModel.entity(named: "FillUp"), insertInto: vehicle?.managedObjectContext ?? location?.managedObjectContext)
        adoptRelated(vehicle, location)
        self.id = id; self.date = date; self.odometer = odometer; self.volume = volume; self.pricePerUnit = pricePerUnit; self.isFullTank = isFullTank; self.notes = notes
        self.unitRaw = unit.rawValue
        self.gradeRaw = grade?.rawValue
        self.vehicle = vehicle; self.location = location; self.receiptData = receiptData
        self.chargerTypeRaw = chargerType?.rawValue
        self.startSoC = startSoC; self.endSoC = endSoC; self.durationMinutes = durationMinutes; self.sessionFee = sessionFee
        self.ratePlanName = ratePlanName; self.offPeakKWh = offPeakKWh
    }
    /// Energy plus any flat session fee - what the session actually cost. Every
    /// total (dashboard, reports, charts) goes through this, so a fee is counted
    /// everywhere without each caller knowing about it.
    public var totalCost: Double { volume * pricePerUnit + (sessionFee ?? 0) }
}

// MARK: - AdBlue / DEF insights

/// How much AdBlue / DEF a vehicle uses, what it costs, and roughly how far the
/// tank will last. Pure over the vehicle's services, so it can be checked on its
/// own with fixed inputs.
///
/// Consumption is measured between full top-ups, with any partial top-ups in
/// between rolled into the next full one - the same method as MPG between full
/// tanks. Measuring from the volume of every top-up regardless would be wrong
/// whenever the tank wasn't filled to the same level each time.
public struct AdBlueInsights {
    /// Top-ups logged with a volume.
    public let topUps: Int
    public let totalVolume: Double
    public let totalCost: Double
    /// Volume used per 1,000 distance units (the vehicle's odometer unit). nil
    /// until two full top-ups bracket some distance.
    public let consumptionPer1000: Double?
    public let costPer1000: Double?
    /// Fluid left in the tank, from the last full top-up, the typical rate and the
    /// distance driven since. nil unless the tank size is set and the latest
    /// top-up filled the tank.
    public let remainingVolume: Double?
    public let remainingFraction: Double?
    /// Distance the remaining fluid should cover.
    public let rangeLeft: Double?

    /// At or below this share of the tank is "low".
    public static let lowFraction: Double = 0.2

    public var isLow: Bool { (remainingFraction ?? 1) <= Self.lowFraction }

    public init(vehicle: Vehicle) {
        let services = (vehicle.services ?? [])
            .filter { $0.type == .adBlue && ($0.volume ?? 0) > 0 }
            .sorted { $0.date < $1.date }
        topUps = services.count
        totalVolume = services.map { $0.volume ?? 0 }.reduce(0, +)
        totalCost = services.map(\.cost).reduce(0, +)

        var distance = 0.0, volume = 0.0, cost = 0.0
        var lastFullOdometer: Double? = nil
        var volumeSince = 0.0, costSince = 0.0
        for service in services {
            volumeSince += service.volume ?? 0
            costSince += service.cost
            guard service.filledToFull ?? true else { continue }
            if let previous = lastFullOdometer, service.odometer > previous {
                distance += service.odometer - previous
                volume += volumeSince
                cost += costSince
            }
            lastFullOdometer = service.odometer
            volumeSince = 0
            costSince = 0
        }
        let rate: Double? = (distance > 0 && volume > 0) ? volume / distance * 1000 : nil
        consumptionPer1000 = rate
        costPer1000 = distance > 0 ? cost / distance * 1000 : nil

        if let rate, let capacity = vehicle.adBlueCapacity, capacity > 0,
           let last = services.last, last.filledToFull ?? true {
            let current = max(vehicle.lastOdometer ?? last.odometer, last.odometer)
            let used = rate / 1000 * (current - last.odometer)
            let remaining = max(0, capacity - used)
            remainingVolume = remaining
            remainingFraction = remaining / capacity
            rangeLeft = remaining / (rate / 1000)
        } else {
            remainingVolume = nil
            remainingFraction = nil
            rangeLeft = nil
        }
    }
}

// MARK: - Charging insights

/// Summary figures over a set of EV charging sessions: how much energy, what it
/// cost per kWh (session fees included), how fast it charged, and how home
/// charging compares with public. Pure over the fill-ups it's given, so a
/// timeframe filter just passes fewer of them.
public struct ChargingInsights {
    /// One row of the by-charger-type breakdown. `type` is nil for sessions that
    /// didn't record one.
    public struct TypeSummary: Identifiable {
        public let type: ChargerType?
        public let sessions: Int
        public let kWh: Double
        public let cost: Double
        /// Energy-weighted average over sessions that recorded a duration.
        public let avgKW: Double?
        public var id: String { type?.rawValue ?? "Not Recorded" }
        public var title: String { type?.displayName ?? String(localized: "Not Recorded", bundle: sharedLocalizationBundle) }
        public var avgCostPerKWh: Double? { kWh > 0 ? cost / kWh : nil }
    }

    public struct SpeedPoint: Identifiable {
        public let id: UUID
        public let date: Date
        public let kW: Double
        public let type: ChargerType?
    }

    public let sessions: Int
    public let totalKWh: Double
    public let totalCost: Double
    /// Total energy divided by total time, over sessions that recorded a duration -
    /// so one long slow overnight charge isn't averaged equally with a short fast one.
    public let avgKW: Double?
    public let fastestKW: Double?
    public let byType: [TypeSummary]
    public let speedPoints: [SpeedPoint]
    /// Home's share of the energy / spend among sessions whose charger type is
    /// known; nil unless both home and public charging are present.
    public let homeEnergyShare: Double?
    public let homeCostShare: Double?

    public var avgCostPerKWh: Double? { totalKWh > 0 ? totalCost / totalKWh : nil }

    public init(fillUps: [FillUp]) {
        let charges = fillUps.filter { $0.unit == .kwh && $0.volume > 0 }
        sessions = charges.count
        totalKWh = charges.map(\.volume).reduce(0, +)
        totalCost = charges.map(\.totalCost).reduce(0, +)

        func averageKW(_ list: [FillUp]) -> Double? {
            let timed = list.filter { ($0.durationMinutes ?? 0) > 0 }
            let hours = timed.map { Double($0.durationMinutes ?? 0) / 60.0 }.reduce(0, +)
            guard hours > 0 else { return nil }
            return timed.map(\.volume).reduce(0, +) / hours
        }
        avgKW = averageKW(charges)
        fastestKW = charges.compactMap(\.averageChargingKW).max()

        let order: [ChargerType?] = [.home, .publicLevel2, .dcFast, nil]
        byType = order.compactMap { type in
            let group = charges.filter { $0.chargerType == type }
            guard !group.isEmpty else { return nil }
            return TypeSummary(type: type, sessions: group.count, kWh: group.map(\.volume).reduce(0, +), cost: group.map(\.totalCost).reduce(0, +), avgKW: averageKW(group))
        }

        speedPoints = charges
            .sorted { $0.date < $1.date }
            .compactMap { fill in fill.averageChargingKW.map { SpeedPoint(id: fill.id, date: fill.date, kW: $0, type: fill.chargerType) } }

        let home = byType.first { $0.type == .home }
        let publicTypes = byType.filter { $0.type == .publicLevel2 || $0.type == .dcFast }
        if let home, !publicTypes.isEmpty {
            let publicKWh = publicTypes.map(\.kWh).reduce(0, +)
            let publicCost = publicTypes.map(\.cost).reduce(0, +)
            homeEnergyShare = (home.kWh + publicKWh) > 0 ? home.kWh / (home.kWh + publicKWh) : nil
            homeCostShare = (home.cost + publicCost) > 0 ? home.cost / (home.cost + publicCost) : nil
        } else {
            homeEnergyShare = nil
            homeCostShare = nil
        }
    }
}

// MARK: - ServiceRecord

public class ServiceRecord: NSManagedObject {
    public var id: UUID {
        get { uuidValue(forKey: "id") }
        set { setValue(newValue, forKey: "id") }
    }
    public var date: Date {
        get { dateValue(forKey: "date") }
        set { setValue(newValue, forKey: "date") }
    }
    @NSManaged public var odometer: Double
    public var typeRaw: String {
        get { stringValue(forKey: "typeRaw") }
        set { setValue(newValue, forKey: "typeRaw") }
    }
    @NSManaged public var cost: Double
    public var notes: String {
        get { stringValue(forKey: "notes") }
        set { setValue(newValue, forKey: "notes") }
    }
    @NSManaged public var vehicle: Vehicle?
    @NSManaged public var location: GasLocation?
    /// Litres or gallons of fluid added, for an AdBlue / DEF top-up (the vehicle's
    /// fuel unit). nil for every other kind of service.
    public var volume: Double? {
        get { optionalValue(forKey: "volume") }
        set { setOptionalValue(newValue, forKey: "volume") }
    }
    /// Whether an AdBlue / DEF top-up filled the tank. Consumption can only be
    /// measured between full top-ups (the same idea as MPG between full tanks).
    /// nil means not recorded, which is treated as full.
    public var filledToFull: Bool? {
        get { optionalValue(forKey: "filledToFull") }
        set { setOptionalValue(newValue, forKey: "filledToFull") }
    }

    @NSManaged public var receiptData: Data?
    /// A PDF kept with the record. Its own field, so an older app version that
    /// only knows photos can't drop it.
    @NSManaged public var pdfData: Data?

    public var type: ServiceType {
        get { ServiceType(rawValue: typeRaw) ?? .general }
        set { typeRaw = newValue.rawValue }
    }

    public convenience init(id: UUID = UUID(), date: Date = .now, odometer: Double, type: ServiceType, cost: Double, notes: String = "", vehicle: Vehicle? = nil, location: GasLocation? = nil, receiptData: Data? = nil, volume: Double? = nil, filledToFull: Bool? = nil) {
        self.init(entity: FuelLogManagedObjectModel.entity(named: "ServiceRecord"), insertInto: vehicle?.managedObjectContext ?? location?.managedObjectContext)
        adoptRelated(vehicle, location)
        self.id = id; self.date = date; self.odometer = odometer
        self.typeRaw = type.rawValue
        self.cost = cost; self.notes = notes; self.vehicle = vehicle; self.location = location; self.receiptData = receiptData
        self.volume = volume; self.filledToFull = filledToFull
    }
}

// MARK: - GasLocation

public class GasLocation: NSManagedObject {
    public var id: UUID {
        get { uuidValue(forKey: "id") }
        set { setValue(newValue, forKey: "id") }
    }
    public var name: String {
        get { stringValue(forKey: "name") }
        set { setValue(newValue, forKey: "name") }
    }
    @NSManaged public var latitude: Double
    @NSManaged public var longitude: Double

    public var fillUps: [FillUp]? {
        get { toManyArray(forKey: "fillUps") }
        set { setToManyArray(newValue, forKey: "fillUps") }
    }
    public var services: [ServiceRecord]? {
        get { toManyArray(forKey: "services") }
        set { setToManyArray(newValue, forKey: "services") }
    }

    public convenience init(id: UUID = UUID(), name: String, latitude: Double, longitude: Double) {
        self.init(entity: FuelLogManagedObjectModel.entity(named: "GasLocation"), insertInto: nil)
        self.id = id; self.name = name; self.latitude = latitude; self.longitude = longitude
    }
}

public extension GasLocation {
    /// Two stations nearer than this are taken to be the same forecourt, so
    /// re-logging at one reuses its record instead of piling up duplicate pins.
    static let samePlaceRadiusMetres: Double = 150

    /// The record for a station, or nil when a new one is needed.
    ///
    /// Matches on name *and* position. Name alone folded distinct stations that
    /// share a brand into one record - every Chevron in the state became a single
    /// pin - and since the match returned the existing record untouched, later
    /// logs silently inherited the first one's coordinates.
    static func matching(name: String, latitude: Double, longitude: Double, in candidates: [GasLocation]) -> GasLocation? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let named = candidates.filter { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }
        guard latitude != 0 || longitude != 0 else { return named.first }
        // The station at this position comes first. Records from CSV import and
        // Shortcuts carry no coordinates, so there is nothing to compare and the
        // name has to stand on its own, but only when no station is really here.
        let here = CLLocation(latitude: latitude, longitude: longitude)
        return named.first {
            $0.hasCoordinates && CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: here) <= samePlaceRadiusMetres
        } ?? named.first { !$0.hasCoordinates }
    }

    var hasCoordinates: Bool { latitude != 0 || longitude != 0 }
}

// MARK: - VehicleDocument

/// A piece of paperwork that expires on a date: insurance, registration,
/// inspection, road tax... Unlike a maintenance schedule it has no distance
/// rule and nothing resets it; renewing means editing the expiry date. The
/// optional photo is the document itself (external binary, like receipts).
public class VehicleDocument: NSManagedObject {
    public var id: UUID {
        get { uuidValue(forKey: "id") }
        set { setValue(newValue, forKey: "id") }
    }
    public var kindRaw: String {
        get { stringValue(forKey: "kindRaw") }
        set { setValue(newValue, forKey: "kindRaw") }
    }
    /// Optional custom title ("Allianz comprehensive"); empty means the
    /// kind's name is shown. See `title`.
    public var name: String {
        get { stringValue(forKey: "name") }
        set { setValue(newValue, forKey: "name") }
    }
    public var expiryDate: Date {
        get { dateValue(forKey: "expiryDate") }
        set { setValue(newValue, forKey: "expiryDate") }
    }
    public var notes: String {
        get { stringValue(forKey: "notes") }
        set { setValue(newValue, forKey: "notes") }
    }
    /// How many days before the expiry date the document counts as expiring
    /// soon (dashboard amber, first reminder). Default 30.
    @NSManaged public var reminderDays: Int64
    @NSManaged public var pdfData: Data?
    @NSManaged public var photoData: Data?
    @NSManaged public var vehicle: Vehicle?

    public var kind: DocumentKind {
        get { DocumentKind(rawValue: kindRaw) ?? .other }
        set { kindRaw = newValue.rawValue }
    }

    /// The name if one was given, else the kind ("Insurance").
    public var title: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? kind.displayName : trimmed
    }

    public func status(now: Date = .now, calendar: Calendar = .current) -> DocumentStatus {
        DocumentStatus(expiryDate: expiryDate, reminderDays: Int(reminderDays), now: now, calendar: calendar)
    }

    public convenience init(id: UUID = UUID(), kind: DocumentKind, name: String = "", expiryDate: Date, notes: String = "", reminderDays: Int = 30, photoData: Data? = nil, vehicle: Vehicle? = nil) {
        self.init(entity: FuelLogManagedObjectModel.entity(named: "VehicleDocument"), insertInto: vehicle?.managedObjectContext)
        adoptRelated(vehicle)
        self.id = id
        self.kindRaw = kind.rawValue
        self.name = name
        self.expiryDate = expiryDate
        self.notes = notes
        self.reminderDays = Int64(reminderDays)
        self.photoData = photoData
        self.vehicle = vehicle
    }
}

/// Where a document stands against its expiry date, in whole calendar days
/// so "expires today" reads as 0 whatever the time. Pure, so the dashboard,
/// the Settings rows and the reminder scheduler agree.
public struct DocumentStatus: Equatable, Sendable {
    public enum Level: Sendable { case valid, expiringSoon, expired }

    /// Calendar days from today to the expiry day; negative once expired.
    public let daysLeft: Int
    public let level: Level

    public init(expiryDate: Date, reminderDays: Int, now: Date = .now, calendar: Calendar = .current) {
        let days = Self.daysBetween(now, expiryDate, calendar: calendar)
        daysLeft = days
        if days < 0 {
            level = .expired
        } else if days <= max(0, reminderDays) {
            level = .expiringSoon
        } else {
            level = .valid
        }
    }

    public var isExpired: Bool { level == .expired }
    /// Expired or inside the reminder window: anything worth flagging.
    public var needsAttention: Bool { level != .valid }

    /// Whole days from the start of `from`'s day to the start of `to`'s day.
    public static func daysBetween(_ from: Date, _ to: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: from), to: calendar.startOfDay(for: to)).day ?? 0
    }
}

public extension Vehicle {
    /// Every document, soonest expiry first.
    var documentsByExpiry: [VehicleDocument] {
        (documents ?? []).sorted { ($0.expiryDate, $0.id.uuidString) < ($1.expiryDate, $1.id.uuidString) }
    }

    /// Documents that have expired or are inside their reminder window,
    /// soonest first. Drives the dashboard alert.
    func documentsNeedingAttention(now: Date = .now, calendar: Calendar = .current) -> [VehicleDocument] {
        documentsByExpiry.filter { $0.status(now: now, calendar: calendar).needsAttention }
    }
}

// MARK: - TripCategory

public class TripCategory: NSManagedObject {
    public var id: UUID {
        get { uuidValue(forKey: "id") }
        set { setValue(newValue, forKey: "id") }
    }
    public var name: String {
        get { stringValue(forKey: "name") }
        set { setValue(newValue, forKey: "name") }
    }
    public var trips: [Trip]? {
        get { toManyArray(forKey: "trips") }
        set { setToManyArray(newValue, forKey: "trips") }
    }
    /// What one mile or kilometre of this kind of trip is worth, for tax or
    /// reimbursement. Nil means these trips aren't claimed.
    public var mileageRate: Double? {
        get { optionalValue(forKey: "mileageRate") }
        set { setOptionalValue(newValue, forKey: "mileageRate") }
    }
    @NSManaged public var mileageRateUnitRaw: String?
    /// The distance `mileageRate` is for. Stored, since cars in miles and in
    /// kilometres can share a category.
    public var mileageRateUnit: OdometerUnit {
        get { mileageRateUnitRaw.flatMap { OdometerUnit(rawValue: $0) } ?? .miles }
        set { mileageRateUnitRaw = newValue.rawValue }
    }

    public convenience init(id: UUID = UUID(), name: String) { self.init(entity: FuelLogManagedObjectModel.entity(named: "TripCategory"), insertInto: nil); self.id = id; self.name = name }
}

// MARK: - Trip

public class Trip: NSManagedObject {
    public var id: UUID {
        get { uuidValue(forKey: "id") }
        set { setValue(newValue, forKey: "id") }
    }
    public var name: String {
        get { stringValue(forKey: "name") }
        set { setValue(newValue, forKey: "name") }
    }
    public var startDate: Date {
        get { dateValue(forKey: "startDate") }
        set { setValue(newValue, forKey: "startDate") }
    }
    public var endDate: Date {
        get { dateValue(forKey: "endDate") }
        set { setValue(newValue, forKey: "endDate") }
    }
    public var startOdometer: Double? {
        get { optionalValue(forKey: "startOdometer") }
        set { setOptionalValue(newValue, forKey: "startOdometer") }
    }
    public var endOdometer: Double? {
        get { optionalValue(forKey: "endOdometer") }
        set { setOptionalValue(newValue, forKey: "endOdometer") }
    }
    @NSManaged public var category: TripCategory?
    @NSManaged public var vehicle: Vehicle?

    public var distance: Double? {
        guard let s = startOdometer, let e = endOdometer, e >= s else { return nil }
        return e - s
    }

    /// The trip's distance times its category's rate, in the vehicle's
    /// currency; nil without a distance or a rate.
    public var mileageValue: Double? {
        guard let distance, let category, let rate = category.mileageRate, rate > 0 else { return nil }
        let unit = vehicle?.odometerUnit ?? category.mileageRateUnit
        let kilometresPerMile = 1.609344
        let inRateUnit: Double
        switch (unit, category.mileageRateUnit) {
        case (.miles, .kilometers): inRateUnit = distance * kilometresPerMile
        case (.kilometers, .miles): inRateUnit = distance / kilometresPerMile
        default: inRateUnit = distance
        }
        return inRateUnit * rate
    }

    public convenience init(id: UUID = UUID(), name: String, startDate: Date = .now, endDate: Date = .now, startOdometer: Double? = nil, endOdometer: Double? = nil, category: TripCategory? = nil, vehicle: Vehicle? = nil) {
        self.init(entity: FuelLogManagedObjectModel.entity(named: "Trip"), insertInto: vehicle?.managedObjectContext ?? category?.managedObjectContext)
        adoptRelated(vehicle, category)
        self.id = id; self.name = name; self.startDate = startDate; self.endDate = endDate; self.startOdometer = startOdometer; self.endOdometer = endOdometer; self.category = category; self.vehicle = vehicle
    }
}

// MARK: - ShareToken

/// Records a "share for logging" link the owner created for a vehicle. The
/// owner's app imports public FuelSubmission records tagged with an active
/// token; revoking flips `isActive` so submissions are ignored.
public class ShareToken: NSManagedObject {
    public var id: UUID {
        get { uuidValue(forKey: "id") }
        set { setValue(newValue, forKey: "id") }
    }
    public var token: UUID {
        get { uuidValue(forKey: "token") }
        set { setValue(newValue, forKey: "token") }
    }
    public var vehicleID: UUID {
        get { uuidValue(forKey: "vehicleID") }
        set { setValue(newValue, forKey: "vehicleID") }
    }
    public var vehicleName: String {
        get { stringValue(forKey: "vehicleName") }
        set { setValue(newValue, forKey: "vehicleName") }
    }
    public var createdAt: Date {
        get { dateValue(forKey: "createdAt") }
        set { setValue(newValue, forKey: "createdAt") }
    }
    @NSManaged public var isActive: Bool

    public convenience init(id: UUID = UUID(), token: UUID = UUID(), vehicleID: UUID, vehicleName: String = "", createdAt: Date = Date(), isActive: Bool = true) {
        self.init(entity: FuelLogManagedObjectModel.entity(named: "ShareToken"), insertInto: nil)
        self.id = id
        self.token = token
        self.vehicleID = vehicleID
        self.vehicleName = vehicleName
        self.createdAt = createdAt
        self.isActive = isActive
    }
}

// MARK: - Identity

// SwiftData models were Identifiable by their `id` attribute; keep that so
// `ForEach`, `.sheet(item:)` and selection code continue to key on the UUID.
extension Vehicle: Identifiable {}
extension FillUp: Identifiable {}
extension ServiceRecord: Identifiable {}
extension GasLocation: Identifiable {}
extension Trip: Identifiable {}
extension TripCategory: Identifiable {}
extension ShareToken: Identifiable {}
extension VehicleExpense: Identifiable {}
extension VehicleTireSet: Identifiable {}
