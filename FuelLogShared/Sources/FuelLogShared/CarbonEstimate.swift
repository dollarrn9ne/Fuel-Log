//
//  CarbonEstimate.swift
//  FuelLogShared
//
//  An estimate of the CO₂ behind the logs: the tailpipe carbon in the fuel
//  burned, plus the carbon behind the electricity used to charge. Fuel
//  factors are physics and don't vary by place; electricity depends on the
//  grid, so it defaults by region and can be overridden.
//
//  All figures are estimates and are labelled that way in the UI. Fuel is
//  tank-to-wheel (what leaves the exhaust), electricity is the grid's average
//  generation intensity. Hydrogen leaves only water at the tailpipe, so like
//  electricity it is counted where it is made: today mostly from natural gas.
//  None includes refining, transmission losses or making the car.
//

import Foundation

public enum CarbonFactors {
    /// Tailpipe CO₂ per litre burned, kilograms. Petrol and diesel follow the
    /// US EPA figures (8.887 and 10.180 kg per US gallon); E85 is the blend of
    /// 85 % ethanol (1.51 kg/L) and 15 % petrol.
    public static let petrolKgPerLitre = 2.348
    public static let dieselKgPerLitre = 2.689
    public static let e85KgPerLitre = 1.636
    /// LPG and natural gas from the same source (5.68 kg per gallon of
    /// propane, 0.0544 kg per cubic foot of gas). A gasoline gallon
    /// equivalent of natural gas is 2.567 kg of it.
    public static let lpgKgPerLitre = 1.500
    public static let cngKgPerKg = 2.74
    public static let cngKgPerCubicMeter = 1.92
    public static let cngKgPerLitreEquivalent = 1.858
    /// CO₂ per kilogram of hydrogen at the pump, from production. Most
    /// hydrogen sold today is made from natural gas by steam reforming, at
    /// roughly 10 kg CO₂ per kg; green hydrogen from renewables is far lower,
    /// so this is an upper-end average, not a figure for a given station.
    public static let hydrogenKgPerKg = 10.0

    public static let litresPerUSGallon = 3.78541
    public static let kmPerMile = 1.609344

    /// The factor for a fill-up, from its grade when recorded, else from what
    /// the vehicle normally burns.
    public static func kgPerLitre(grade: FuelGrade?, fuelType: FuelType) -> Double {
        switch grade {
        case .diesel, .premiumDiesel: return dieselKgPerLitre
        case .e85: return e85KgPerLitre
        case .lpg: return lpgKgPerLitre
        case .cng: return cngKgPerLitreEquivalent
        case .regular, .midgrade, .premium: return petrolKgPerLitre
        case .other, nil:
            switch fuelType {
            case .diesel: return dieselKgPerLitre
            case .flexFuel: return e85KgPerLitre
            case .lpg: return lpgKgPerLitre
            case .cng: return cngKgPerLitreEquivalent
            case .gas, .plugInHybrid, .rangeExtender, .electric, .hydrogen: return petrolKgPerLitre
            }
        }
    }

    /// Kilograms of CO₂ for a volume of fuel in the given unit (kilograms for
    /// hydrogen). Charging is counted from the grid instead, so kWh is zero here.
    public static func kg(volume: Double, unit: FuelUnit, grade: FuelGrade?, fuelType: FuelType) -> Double {
        let litres: Double
        switch unit {
        case .liters: litres = volume
        case .gallons: litres = volume * litresPerUSGallon
        case .kwh: return 0
        case .kilograms: return volume * (grade == .cng || fuelType == .cng ? cngKgPerKg : hydrogenKgPerKg)
        case .cubicMeters: return volume * cngKgPerCubicMeter
        }
        return litres * kgPerLitre(grade: grade, fuelType: fuelType)
    }
}

/// Average carbon intensity of grid electricity, grams of CO₂ per kWh. A
/// region table gives a sensible starting point (rounded 2023 annual
/// averages from public grid data); the person can set their own figure,
/// which wins everywhere once set.
public enum GridIntensity {
    /// UserDefaults key for the override, in grams per kWh. Absent or zero
    /// means "use the region default".
    public static let overrideKey = "gridCarbonIntensityGrams"

    /// Used when the region is unknown or not in the table: a world average.
    public static let worldAverageGrams = 480

    static let regionGrams: [String: Int] = [
        "US": 390, "CA": 120, "MX": 430, "BR": 100, "AR": 350, "CL": 330, "CO": 190,
        "GB": 210, "IE": 290, "FR": 55, "DE": 380, "NL": 270, "BE": 130, "LU": 110,
        "ES": 170, "PT": 130, "IT": 260, "CH": 30, "AT": 110, "SE": 20, "NO": 20,
        "DK": 150, "FI": 80, "PL": 660, "CZ": 420, "SK": 130, "HU": 210, "RO": 250,
        "GR": 350, "UA": 250, "RU": 360, "TR": 440,
        "ZA": 700, "KE": 90, "NG": 400, "EG": 470, "MA": 620, "ET": 20, "TZ": 350,
        "IN": 710, "CN": 580, "JP": 470, "KR": 430, "TW": 530, "SG": 470, "TH": 500,
        "VN": 480, "ID": 650, "MY": 580, "PH": 600, "PK": 400, "BD": 570,
        "AU": 650, "NZ": 110, "AE": 490, "SA": 560, "IL": 500, "QA": 490
    ]

    /// The default for a region code ("US", "DE", ...), or the world average.
    public static func defaultGrams(forRegion region: String?) -> Int {
        guard let region, let grams = regionGrams[region.uppercased()] else { return worldAverageGrams }
        return grams
    }

    /// The default for the device's region.
    public static var regionDefaultGrams: Int { defaultGrams(forRegion: Locale.current.region?.identifier) }

    /// What to use right now: the override when one is set, else the region default.
    public static func currentGrams(defaults: UserDefaults = .standard) -> Int {
        let override = defaults.integer(forKey: overrideKey)
        return override > 0 ? override : regionDefaultGrams
    }

    /// True when the figure in use is the person's own, not the region default.
    public static func isOverridden(defaults: UserDefaults = .standard) -> Bool {
        defaults.integer(forKey: overrideKey) > 0
    }
}

/// CO₂ over a set of fill-ups and charges. Pure over what it's given, so a
/// timeframe filter just passes fewer logs, the same way ChargingInsights works.
public struct CarbonInsights: Equatable {
    /// One calendar month's share, for the stacked bar chart.
    public struct MonthBucket: Identifiable, Equatable {
        /// The first day of the month.
        public let month: Date
        public let fuelKg: Double
        public let electricKg: Double
        public var totalKg: Double { fuelKg + electricKg }
        public var id: Date { month }
    }

    public let fuelKg: Double
    public let electricKg: Double
    public let fuelLitres: Double
    /// Hydrogen filled, in kilograms. Its CO₂ is part of `fuelKg`.
    public let hydrogenKg: Double
    public let kWh: Double
    /// Fuel stops and charges that contributed.
    public let entries: Int
    public let gridGramsPerKWh: Int
    public let months: [MonthBucket]

    public var totalKg: Double { fuelKg + electricKg }
    /// Share of the total that came from fuel; nil unless both sources are present.
    public var fuelShare: Double? {
        guard fuelKg > 0, electricKg > 0 else { return nil }
        return fuelKg / totalKg
    }

    public init(fillUps: [FillUp], fuelType: FuelType, gridGramsPerKWh: Int, calendar: Calendar = .current) {
        var fuel = 0.0, electric = 0.0, litres = 0.0, hydrogen = 0.0, energy = 0.0, count = 0
        var buckets: [Date: (fuel: Double, electric: Double)] = [:]
        for fill in fillUps where fill.volume > 0 {
            let kg: Double
            if fill.unit == .kwh {
                kg = fill.volume * Double(gridGramsPerKWh) / 1000
                electric += kg
                energy += fill.volume
            } else {
                kg = CarbonFactors.kg(volume: fill.volume, unit: fill.unit, grade: fill.effectiveGrade, fuelType: fuelType)
                fuel += kg
                switch fill.unit {
                case .gallons: litres += fill.volume * CarbonFactors.litresPerUSGallon
                case .liters: litres += fill.volume
                // Natural gas by weight isn't hydrogen.
                case .kilograms: if fill.effectiveGrade != .cng { hydrogen += fill.volume }
                case .kwh, .cubicMeters: break
                }
            }
            count += 1
            let components = calendar.dateComponents([.year, .month], from: fill.date)
            guard let month = calendar.date(from: components) else { continue }
            var bucket = buckets[month] ?? (0, 0)
            if fill.unit == .kwh { bucket.electric += kg } else { bucket.fuel += kg }
            buckets[month] = bucket
        }
        fuelKg = fuel
        electricKg = electric
        fuelLitres = litres
        hydrogenKg = hydrogen
        kWh = energy
        entries = count
        self.gridGramsPerKWh = gridGramsPerKWh
        months = buckets.keys.sorted().map { MonthBucket(month: $0, fuelKg: buckets[$0]!.fuel, electricKg: buckets[$0]!.electric) }
    }

    /// The fill-ups whose fuel was burned inside the odometer window: every
    /// one but the lowest-odometer entry, whose fuel covered driving before
    /// the window began. Use these, not all fill-ups, for a per-distance
    /// figure, or a short window overstates it by a whole tank.
    public static func drivenFills(_ fillUps: [FillUp]) -> [FillUp] {
        let first = fillUps.filter { $0.odometer != nil }.min { ($0.odometer ?? 0) < ($1.odometer ?? 0) }
        return fillUps.filter { $0 !== first }
    }

    /// Grams of CO₂ per unit of distance travelled, when a distance is known.
    public func gramsPerDistance(distance: Double) -> Double? {
        guard distance > 0, totalKg > 0 else { return nil }
        return totalKg * 1000 / distance
    }
}
