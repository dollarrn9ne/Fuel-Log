import SwiftUI
#if canImport(AppIntents)
import AppIntents
#endif

// MARK: - App Theme

public enum AppTheme: String, Codable, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"
    public var id: String { rawValue }

    /// What to show on screen; the raw value stays as stored.
    public var displayName: String {
        switch self {
        case .system: return String(localized: "System", bundle: sharedLocalizationBundle)
        case .light: return String(localized: "Light", bundle: sharedLocalizationBundle)
        case .dark: return String(localized: "Dark", bundle: sharedLocalizationBundle)
        }
    }

    public var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// MARK: - Fuel

public enum FuelType: String, Codable, CaseIterable, Identifiable {
    case gas = "Gasoline"
    case diesel = "Diesel"
    case flexFuel = "Flex-Fuel (E85)"
    case plugInHybrid = "Plug-In Hybrid (PHEV)"
    /// Extended-range EV (BMW i3 REx, Chevy Volt, Mazda MX-30 R-EV): drives on
    /// the battery first, and a petrol generator takes over when it runs low.
    /// Logs charges and fill-ups on the one vehicle, like a plug-in hybrid.
    case rangeExtender = "Range Extender (EREV)"
    case electric = "Electric (EV)"
    /// Fuel-cell EV (Toyota Mirai, Hyundai Nexo): fills with hydrogen, sold
    /// by the kilogram, and has no engine oil and no plug.
    case hydrogen = "Hydrogen (FCEV)"
    /// Runs on autogas alone. A petrol car converted to LPG is `.gas` with a
    /// second tank (see `Vehicle.secondFuel`).
    case lpg = "LPG (Autogas)"
    /// Runs on natural gas alone, sold by the kilogram, cubic meter or, in
    /// the US, the gasoline gallon equivalent.
    case cng = "Natural Gas (CNG)"
    public var id: String { rawValue }

    /// What to show on screen; the raw value stays as stored.
    public var displayName: String {
        switch self {
        case .gas: return String(localized: "Gasoline", bundle: sharedLocalizationBundle)
        case .diesel: return String(localized: "Diesel", bundle: sharedLocalizationBundle)
        case .flexFuel: return String(localized: "Flex-Fuel (E85)", bundle: sharedLocalizationBundle)
        case .plugInHybrid: return String(localized: "Plug-In Hybrid (PHEV)", bundle: sharedLocalizationBundle)
        case .rangeExtender: return String(localized: "Range Extender (EREV)", bundle: sharedLocalizationBundle)
        case .electric: return String(localized: "Electric (EV)", bundle: sharedLocalizationBundle)
        case .hydrogen: return String(localized: "Hydrogen (FCEV)", bundle: sharedLocalizationBundle)
        case .lpg: return String(localized: "LPG (Autogas)", bundle: sharedLocalizationBundle)
        case .cng: return String(localized: "Natural Gas (CNG)", bundle: sharedLocalizationBundle)
        }
    }

    /// Takes a plug, so charging sessions can be logged.
    public var canCharge: Bool {
        switch self {
        case .electric, .plugInHybrid, .rangeExtender: return true
        case .gas, .diesel, .flexFuel, .hydrogen, .lpg, .cng: return false
        }
    }

    /// Logs both fill-ups and charges on the one vehicle ("Fuel / Charge").
    public var logsFuelAndCharging: Bool { self == .plugInHybrid || self == .rangeExtender }

    /// Has a combustion engine, so an oil change is its primary service.
    public var hasEngineOil: Bool {
        switch self {
        case .gas, .diesel, .flexFuel, .plugInHybrid, .rangeExtender, .lpg, .cng: return true
        case .electric, .hydrogen: return false
        }
    }

    /// The fill-up unit a vehicle of this type starts with: kWh for an EV,
    /// kilograms for hydrogen, otherwise nil (gallons or litres by region).
    public var fixedFuelUnit: FuelUnit? {
        switch self {
        case .electric: return .kwh
        case .hydrogen: return .kilograms
        case .gas, .diesel, .flexFuel, .plugInHybrid, .rangeExtender, .lpg, .cng: return nil
        }
    }

    /// The units its fuel is sold in, the usual one first.
    public var fuelUnits: [FuelUnit] {
        if let fixedFuelUnit { return [fixedFuelUnit] }
        return self == .cng ? FuelUnit.naturalGasUnits : FuelUnit.liquidUnits
    }

    /// Cars that burn petrol or diesel can be converted, or built, to carry a
    /// second tank of LPG or natural gas; plug-in hybrids included.
    public var canHaveSecondFuel: Bool {
        switch self {
        case .gas, .diesel, .flexFuel, .plugInHybrid, .rangeExtender: return true
        case .electric, .hydrogen, .lpg, .cng: return false
        }
    }

    /// Grades that make sense to offer for this vehicle at the pump.
    public var availableGrades: [FuelGrade] {
        switch self {
        case .gas, .plugInHybrid, .rangeExtender: return [.regular, .midgrade, .premium, .other]
        case .flexFuel: return [.e85, .regular, .midgrade, .premium, .other]
        case .diesel: return [.diesel, .premiumDiesel, .other]
        // One fuel each, so there is nothing to choose at the pump.
        case .electric, .hydrogen, .lpg, .cng: return []
        }
    }

    /// The grade preselected for a new fill-up.
    public var defaultGrade: FuelGrade? {
        switch self {
        case .gas, .plugInHybrid, .rangeExtender: return .regular
        case .flexFuel: return .e85
        case .diesel: return .diesel
        case .electric, .hydrogen: return nil
        case .lpg: return .lpg
        case .cng: return .cng
        }
    }
}

/// What was actually put in the tank on a given fill-up. Tracked per fill-up
/// because flex-fuel drivers alternate between E85 and gasoline, and the two
/// have materially different energy content (E85 yields noticeably lower MPG),
/// so blending them into one average misrepresents both.
public enum FuelGrade: String, Codable, CaseIterable, Identifiable {
    case regular = "Regular"
    case midgrade = "Midgrade"
    case premium = "Premium"
    case e85 = "E85"
    case diesel = "Diesel"
    /// BP Ultimate, Ampol Premium, Shell V-Power and the like. A fixed case
    /// rather than `.other` so fill-ups from different brands group together
    /// in the efficiency-by-grade comparison (user request, Australia).
    case premiumDiesel = "Premium Diesel"
    case lpg = "LPG"
    case cng = "CNG"
    case other = "Other"
    public var id: String { rawValue }

    /// What to show on screen; the raw value stays as stored.
    public var displayName: String {
        switch self {
        case .regular: return String(localized: "Regular", bundle: sharedLocalizationBundle)
        case .midgrade: return String(localized: "Midgrade", bundle: sharedLocalizationBundle)
        case .premium: return String(localized: "Premium", bundle: sharedLocalizationBundle)
        case .e85: return String(localized: "E85", bundle: sharedLocalizationBundle)
        case .diesel: return String(localized: "Diesel", bundle: sharedLocalizationBundle)
        case .premiumDiesel: return String(localized: "Premium Diesel", bundle: sharedLocalizationBundle)
        case .lpg: return String(localized: "LPG", bundle: sharedLocalizationBundle)
        case .cng: return String(localized: "CNG", bundle: sharedLocalizationBundle)
        case .other: return String(localized: "Other", bundle: sharedLocalizationBundle)
        }
    }
}

/// What a fill-up or an efficiency figure measures. Efficiency is only ever
/// computed from fill-ups of the same kind as the vehicle's efficiency unit,
/// so a plug-in's charges never mix into its MPG.
public enum EnergyKind: Sendable {
    case liquidFuel
    case electricity
    /// Sold by the kilogram: hydrogen, and natural gas in much of Europe.
    /// Which of the two it was is the fill-up's grade.
    case hydrogen
    /// Natural gas by volume.
    case naturalGas
}

public enum FuelUnit: String, Codable, CaseIterable, Identifiable {
    case gallons = "Gallons"
    case liters = "Liters"
    case kwh = "kWh"
    /// Hydrogen, which is sold by the kilogram.
    case kilograms = "kg"
    /// Natural gas in Latin America, Italy, Eastern Europe and Asia.
    case cubicMeters = "m³"
    public var id: String { rawValue }

    /// What to show on screen; the raw value stays as stored.
    public var displayName: String {
        switch self {
        case .gallons: return String(localized: "Gallons", bundle: sharedLocalizationBundle)
        case .liters: return String(localized: "Liters", bundle: sharedLocalizationBundle)
        case .kwh: return String(localized: "kWh", bundle: sharedLocalizationBundle)
        case .kilograms: return String(localized: "Kilograms", bundle: sharedLocalizationBundle)
        case .cubicMeters: return String(localized: "Cubic Meters", bundle: sharedLocalizationBundle)
        }
    }

    /// Short label after a quantity or in a price ("/gal", "12.4 kg").
    public var abbreviation: String {
        switch self {
        case .gallons: return String(localized: "gal", bundle: sharedLocalizationBundle)
        case .liters: return String(localized: "L", bundle: sharedLocalizationBundle)
        case .kwh: return String(localized: "kWh", bundle: sharedLocalizationBundle)
        case .kilograms: return String(localized: "kg", bundle: sharedLocalizationBundle)
        case .cubicMeters: return String(localized: "m³", bundle: sharedLocalizationBundle)
        }
    }

    public var energyKind: EnergyKind {
        switch self {
        case .gallons, .liters: return .liquidFuel
        case .kwh: return .electricity
        case .kilograms: return .hydrogen
        case .cubicMeters: return .naturalGas
        }
    }

    /// The units a pump can sell liquid fuel in (the cross-border choices).
    public static var liquidUnits: [FuelUnit] { [.gallons, .liters] }
    /// Gallons are the US gasoline gallon equivalent natural gas is priced in.
    public static var naturalGasUnits: [FuelUnit] { [.kilograms, .cubicMeters, .gallons] }
}

/// Where an EV charging session happened. Each behaves differently for cost:
/// home uses the household's utility rate, public Level 2 usually has a
/// per-kWh price (occasionally free), and DC fast charging works like a gas
/// station - a brand, a per-kWh price, and sometimes a session fee.
public enum ChargerType: String, Codable, CaseIterable, Identifiable {
    case home = "Home"
    case publicLevel2 = "Public Level 2"
    case dcFast = "DC Fast"
    public var id: String { rawValue }

    /// What to show on screen; the raw value stays as stored.
    public var displayName: String {
        switch self {
        case .home: return String(localized: "Home", bundle: sharedLocalizationBundle)
        case .publicLevel2: return String(localized: "Public Level 2", bundle: sharedLocalizationBundle)
        case .dcFast: return String(localized: "DC Fast", bundle: sharedLocalizationBundle)
        }
    }

    public var systemImage: String {
        switch self {
        case .home: return "house.fill"
        case .publicLevel2: return "bolt.fill"
        case .dcFast: return "bolt.horizontal.fill"
        }
    }

    /// Public networks sometimes add a flat fee per session; a home charger
    /// never does, so the field is hidden there.
    public var canHaveSessionFee: Bool { self != .home }
}

// MARK: - Odometer & Efficiency

extension String {
    /// A unit name for the middle of a sentence or after a number: "74,019
    /// miles". Lowercase, except in German, where nouns keep their capital.
    public var asInlineUnit: String {
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        return language.hasPrefix("de") ? self : lowercased()
    }
}

/// A number with its unit, in the form the language asks for: "74 019 миль" but
/// "74 022 мили", "12,4 литра", "maili 74,019". The system's formatter knows
/// the plural, case and word order that gluing a fixed unit name on can't.
private func inflected<U: Dimension>(_ value: Double, _ unit: U, digits: ClosedRange<Int>, locale: Locale) -> AttributedString {
    Measurement(value: value, unit: unit).formatted(
        .measurement(width: .wide, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(digits)))
            .locale(locale).attributed)
}

/// Only the unit from `inflected`, for a caption under its number.
private func unitWord(in text: AttributedString) -> String {
    text.runs.filter { $0.measurement == .unit }
        .map { String(text[$0.range].characters) }.joined()
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

extension OdometerUnit {
    private var length: UnitLength { self == .miles ? .miles : .kilometers }

    /// "74,019 miles", whole units.
    public func text(for value: Double, locale: Locale = .current) -> String {
        String(inflected(value.rounded(.towardZero), length, digits: 0...0, locale: locale).characters)
    }

    /// "miles", in the form that follows `value`.
    public func word(for value: Double, locale: Locale = .current) -> String {
        unitWord(in: inflected(value.rounded(.towardZero), length, digits: 0...0, locale: locale))
    }
}

extension FuelUnit {
    /// The name after a number. kWh is a symbol, so its capitals stay.
    private var inlineName: String { self == .kwh ? displayName : displayName.asInlineUnit }

    /// What one of this unit is in `other`; nil between kinds of energy.
    public func factor(to other: FuelUnit) -> Double? {
        switch (self, other) {
        case (.gallons, .liters): return CarbonFactors.litresPerUSGallon
        case (.liters, .gallons): return 1 / CarbonFactors.litresPerUSGallon
        default: return self == other ? 1 : nil
        }
    }

    /// "12.4 gallons", in the form the language asks for.
    public func text(for value: Double, digits: ClosedRange<Int> = 0...1, locale: Locale = .current) -> String {
        guard let formatted = systemText(for: value, digits: digits, locale: locale) else {
            return "\(value.formatted(.number.precision(.fractionLength(digits)).locale(locale))) \(inlineName)"
        }
        return Self.withoutCountry(String(formatted.characters))
    }

    /// "gallons", in the form that follows `value`.
    public func word(for value: Double, digits: ClosedRange<Int> = 0...1, locale: Locale = .current) -> String {
        guard let formatted = systemText(for: value, digits: digits, locale: locale) else { return inlineName }
        return Self.withoutCountry(unitWord(in: formatted))
    }

    /// The system's gallons are used only where grammar needs them. Elsewhere
    /// they read worse than the app's own word ("US gallons" in British
    /// English, "195/ጋሎን" in Amharic). kWh and kg don't inflect.
    private func systemText(for value: Double, digits: ClosedRange<Int>, locale: Locale) -> AttributedString? {
        switch self {
        case .liters: return inflected(value, UnitVolume.liters, digits: digits, locale: locale)
        case .cubicMeters: return inflected(value, UnitVolume.cubicMeters, digits: digits, locale: locale)
        case .gallons where ["ru", "uk", "ar", "sw"].contains(locale.language.languageCode?.identifier ?? ""):
            return inflected(value, UnitVolume.gallons, digits: digits, locale: locale)
        default: return nil
        }
    }

    /// Russian adds "амер." to a US gallon; the app's gallons are never marked.
    private static func withoutCountry(_ text: String) -> String {
        text.replacingOccurrences(of: "амер. ", with: "").replacingOccurrences(of: "амер.\u{00A0}", with: "")
    }
}

public enum OdometerUnit: String, Codable, CaseIterable, Identifiable {
    case miles = "Miles"
    case kilometers = "Kilometers"
    public var id: String { rawValue }

    /// What to show on screen; the raw value stays as stored.
    public var displayName: String {
        switch self {
        case .miles: return String(localized: "Miles", bundle: sharedLocalizationBundle)
        case .kilometers: return String(localized: "Kilometers", bundle: sharedLocalizationBundle)
        }
    }
}

public enum EfficiencyUnit: String, Codable, CaseIterable, Identifiable {
    case mpgUS = "MPG (US)"
    case mpgUK = "MPG (UK)"
    case l100km = "L/100 km"
    case kmPerLitre = "km/L"
    case miPerKWh = "mi/kWh"
    case kmPerKWh = "km/kWh"
    case miPerKg = "mi/kg"
    case kmPerKg = "km/kg"
    case kg100km = "kg/100 km"
    case kmPerCubicMeter = "km/m³"
    case cubicMeters100km = "m³/100 km"
    public var id: String { rawValue }

    /// What to show on screen; the raw value stays as stored.
    public var displayName: String {
        switch self {
        case .mpgUS: return String(localized: "MPG (US)", bundle: sharedLocalizationBundle)
        case .mpgUK: return String(localized: "MPG (UK)", bundle: sharedLocalizationBundle)
        case .l100km: return String(localized: "L/100 km", bundle: sharedLocalizationBundle)
        case .kmPerLitre: return String(localized: "km/L", bundle: sharedLocalizationBundle)
        case .miPerKWh: return String(localized: "mi/kWh", bundle: sharedLocalizationBundle)
        case .kmPerKWh: return String(localized: "km/kWh", bundle: sharedLocalizationBundle)
        case .miPerKg: return String(localized: "mi/kg", bundle: sharedLocalizationBundle)
        case .kmPerKg: return String(localized: "km/kg", bundle: sharedLocalizationBundle)
        case .kg100km: return String(localized: "kg/100 km", bundle: sharedLocalizationBundle)
        case .kmPerCubicMeter: return String(localized: "km/m³", bundle: sharedLocalizationBundle)
        case .cubicMeters100km: return String(localized: "m³/100 km", bundle: sharedLocalizationBundle)
        }
    }

    /// Which fill-ups this unit is measured from.
    public var energyKind: EnergyKind {
        switch self {
        case .mpgUS, .mpgUK, .l100km, .kmPerLitre: return .liquidFuel
        case .miPerKWh, .kmPerKWh: return .electricity
        case .miPerKg, .kmPerKg, .kg100km: return .hydrogen
        case .kmPerCubicMeter, .cubicMeters100km: return .naturalGas
        }
    }

    /// Consumption units (L/100 km, kg/100 km, m³/100 km), where a smaller figure is better.
    public var lowerIsBetter: Bool { self == .l100km || self == .kg100km || self == .cubicMeters100km }

    /// The units that make sense for a kind of fill-up, for the vehicle form.
    public static func options(for kind: EnergyKind) -> [EfficiencyUnit] {
        allCases.filter { $0.energyKind == kind }
    }

    /// The usual unit for a kind of fill-up and odometer.
    public static func defaultUnit(for kind: EnergyKind, odometerUnit: OdometerUnit) -> EfficiencyUnit {
        switch kind {
        case .liquidFuel: return odometerUnit == .miles ? .mpgUS : .l100km
        case .electricity: return odometerUnit == .miles ? .miPerKWh : .kmPerKWh
        case .hydrogen: return odometerUnit == .miles ? .miPerKg : .kmPerKg
        case .naturalGas: return .kmPerCubicMeter
        }
    }
}

// MARK: - Currency

public enum Currency: String, Codable, CaseIterable, Identifiable {
    case usd = "USD"
    case eur = "EUR"
    case gbp = "GBP"
    case cad = "CAD"
    case aud = "AUD"
    case jpy = "JPY"
    case inr = "INR"
    case chf = "CHF"
    case cny = "CNY"
    case nzd = "NZD"

    public var id: String { rawValue }
}

// MARK: - Service Type

#if canImport(AppIntents)
public enum ServiceType: String, Codable, CaseIterable, Identifiable, Sendable, AppEnum {
    case oilChange = "Oil Change", tires = "Tires", brakes = "Brakes", battery = "Battery", general = "General", adBlue = "AdBlue / DEF"
    /// Consumables carried rather than fitted - user request from outback
    /// touring, where 60 L of jerry-can diesel, oil, fluids and spares ride
    /// along for 800 km between stations. Logged as services (like AdBlue)
    /// so bought-and-carried fuel never counts as a fill-up and can't skew
    /// efficiency; pouring a can into the tank later is a zero-cost fill-up.
    case spareFuel = "Spare Fuel", fluids = "Fluids", spareParts = "Spare Parts"
    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .oilChange: return "drop.fill"
        case .tires: return "dot.circle"
        case .brakes: return "exclamationmark.circle"
        case .battery: return "battery.100"
        case .general: return "wrench.adjustable"
        case .adBlue: return "drop.triangle.fill"
        case .spareFuel: return "fuelpump.circle.fill"
        case .fluids: return "testtube.2"
        case .spareParts: return "shippingbox.fill"
        }
    }

    public var color: Color {
        switch self {
        case .oilChange: return .orange
        case .tires: return .gray
        case .brakes: return .red
        case .battery: return .green
        case .general: return .blue
        case .adBlue: return .cyan
        case .spareFuel: return .yellow
        case .fluids: return .teal
        case .spareParts: return .brown
        }
    }

    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Service Type"
    public static let caseDisplayRepresentations: [ServiceType: DisplayRepresentation] = [
        .oilChange: "Oil Change",
        .tires: "Tires",
        .brakes: "Brakes",
        .battery: "Battery",
        .general: "General",
        .adBlue: "AdBlue / DEF",
        .spareFuel: "Spare Fuel",
        .fluids: "Fluids",
        .spareParts: "Spare Parts"
    ]
}
#else
public enum ServiceType: String, Codable, CaseIterable, Identifiable, Sendable {
    case oilChange = "Oil Change", tires = "Tires", brakes = "Brakes", battery = "Battery", general = "General", adBlue = "AdBlue / DEF"
    /// Consumables carried rather than fitted - user request from outback
    /// touring, where 60 L of jerry-can diesel, oil, fluids and spares ride
    /// along for 800 km between stations. Logged as services (like AdBlue)
    /// so bought-and-carried fuel never counts as a fill-up and can't skew
    /// efficiency; pouring a can into the tank later is a zero-cost fill-up.
    case spareFuel = "Spare Fuel", fluids = "Fluids", spareParts = "Spare Parts"
    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .oilChange: return "drop.fill"
        case .tires: return "dot.circle"
        case .brakes: return "exclamationmark.circle"
        case .battery: return "battery.100"
        case .general: return "wrench.adjustable"
        case .adBlue: return "drop.triangle.fill"
        case .spareFuel: return "fuelpump.circle.fill"
        case .fluids: return "testtube.2"
        case .spareParts: return "shippingbox.fill"
        }
    }

    public var color: Color {
        switch self {
        case .oilChange: return .orange
        case .tires: return .gray
        case .brakes: return .red
        case .battery: return .green
        case .general: return .blue
        case .adBlue: return .cyan
        case .spareFuel: return .yellow
        case .fluids: return .teal
        case .spareParts: return .brown
        }
    }
}
#endif

#if canImport(AppIntents)
/// Lets Siri and Shortcuts take a charger type as a parameter (LogChargeIntent).
extension ChargerType: AppEnum {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Charger Type"
    public static let caseDisplayRepresentations: [ChargerType: DisplayRepresentation] = [
        .home: DisplayRepresentation(title: "Home", subtitle: "Charging at home, on your own charger or outlet", synonyms: ["home charger", "garage", "wall box"]),
        .publicLevel2: DisplayRepresentation(title: "Public Charger", subtitle: "A public Level 2 charger, such as at work, a store or a parking garage", synonyms: ["Level 2", "public Level 2", "destination charger"]),
        .dcFast: DisplayRepresentation(title: "DC Fast Charger", subtitle: "A DC fast charger, such as a Supercharger or on a highway", synonyms: ["DC fast", "fast charger", "supercharger", "rapid charger"])
    ]
}
#endif

// MARK: - AdBlue / DEF

/// The same urea solution is sold as "AdBlue" in Europe, Australia and most of
/// the world, and as "DEF" (Diesel Exhaust Fluid) in the US and Canada. The
/// stored value is neutral ("AdBlue / DEF"); only what the user sees follows
/// their region.
public enum AdBlueNaming {
    private static let defRegions: Set<String> = ["US", "CA", "PR", "GU", "VI", "AS", "MP"]

    /// The short name for the user's region.
    public static var name: String { name(forRegion: Locale.current.region?.identifier) }

    /// The name for a region code ("US", "DE", ...). Anywhere not known to say
    /// "DEF" - including no region at all - says "AdBlue".
    public static func name(forRegion region: String?) -> String {
        guard let region else { return "AdBlue" }
        return defRegions.contains(region.uppercased()) ? "DEF" : "AdBlue"
    }
}

public extension ServiceType {
    /// What to call this type on screen. AdBlue follows the user's region.
    var displayName: String {
        switch self {
        case .oilChange: return String(localized: "Oil Change", bundle: sharedLocalizationBundle)
        case .tires: return String(localized: "Tires", bundle: sharedLocalizationBundle)
        case .brakes: return String(localized: "Brakes", bundle: sharedLocalizationBundle)
        case .battery: return String(localized: "Battery", bundle: sharedLocalizationBundle)
        case .general: return String(localized: "General", bundle: sharedLocalizationBundle)
        case .adBlue: return AdBlueNaming.name
        case .spareFuel: return String(localized: "Spare Fuel", bundle: sharedLocalizationBundle)
        case .fluids: return String(localized: "Fluids", bundle: sharedLocalizationBundle)
        case .spareParts: return String(localized: "Spare Parts", bundle: sharedLocalizationBundle)
        }
    }
}

// MARK: - Import / Export

public enum ExportEncoding: String, CaseIterable, Identifiable {
    case utf8 = "UTF-8"
    case ascii = "ASCII"
    case windows1252 = "Windows-1252"
    case isoLatin1 = "ISO Latin 1"
    case isoLatin2 = "ISO Latin 2"
    case utf16 = "UTF-16"
    case utf32 = "UTF-32"
    case shiftJIS = "Shift JIS"
    case macRoman = "Mac OS Roman"
    case japaneseEUC = "Japanese (EUC)"

    public var id: String { rawValue }
    public var stringEncoding: String.Encoding {
        switch self {
        case .utf8: return .utf8
        case .ascii: return .ascii
        case .windows1252: return .windowsCP1252
        case .isoLatin1: return .isoLatin1
        case .isoLatin2: return .isoLatin2
        case .utf16: return .utf16
        case .utf32: return .utf32
        case .shiftJIS: return .shiftJIS
        case .macRoman: return .macOSRoman
        case .japaneseEUC: return .japaneseEUC
        }
    }
}

public enum ImportSource: String, CaseIterable, Identifiable {
    case fuelio = "Fuelio"
    case fuelly = "Fuelly"
    case mileIQ = "MileIQ"
    case roadTrip = "Road Trip"
    case none = "Auto-Detect"

    public var id: String { rawValue }

    /// What to show on screen; the raw value stays as stored.
    public var displayName: String {
        switch self {
        case .fuelio: return String(localized: "Fuelio", bundle: sharedLocalizationBundle)
        case .fuelly: return String(localized: "Fuelly", bundle: sharedLocalizationBundle)
        case .mileIQ: return String(localized: "MileIQ", bundle: sharedLocalizationBundle)
        case .roadTrip: return String(localized: "Road Trip", bundle: sharedLocalizationBundle)
        case .none: return String(localized: "Auto-Detect", bundle: sharedLocalizationBundle)
        }
    }
}

// MARK: - Tax

public enum TaxTimeframe: String, CaseIterable, Identifiable {
    case allTime = "All Time"
    case year = "Year"
    case month = "Month"
    case custom = "Custom"
    public var id: String { rawValue }

    /// What to show on screen; the raw value stays as stored.
    public var displayName: String {
        switch self {
        case .allTime: return String(localized: "All Time", bundle: sharedLocalizationBundle)
        case .year: return String(localized: "Year", bundle: sharedLocalizationBundle)
        case .month: return String(localized: "Month", bundle: sharedLocalizationBundle)
        case .custom: return String(localized: "Custom", bundle: sharedLocalizationBundle)
        }
    }
}

// MARK: - Vehicle documents

/// What a `VehicleDocument` is: the paperwork that runs out on a date rather
/// than at a mileage. Raw values are stored; add cases, never rename them.
public enum DocumentKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case insurance = "Insurance"
    case registration = "Registration"
    case inspection = "Inspection"
    case roadTax = "Road Tax"
    case emissions = "Emissions Test"
    case warranty = "Warranty"
    case other = "Other"
    public var id: String { rawValue }

    /// What to show on screen; the raw value stays as stored.
    public var displayName: String {
        switch self {
        case .insurance: return String(localized: "Insurance", bundle: sharedLocalizationBundle)
        case .registration: return String(localized: "Registration", bundle: sharedLocalizationBundle)
        case .inspection: return String(localized: "Inspection", bundle: sharedLocalizationBundle)
        case .roadTax: return String(localized: "Road Tax", bundle: sharedLocalizationBundle)
        case .emissions: return String(localized: "Emissions Test", bundle: sharedLocalizationBundle)
        case .warranty: return String(localized: "Warranty", bundle: sharedLocalizationBundle)
        case .other: return String(localized: "Other", bundle: sharedLocalizationBundle)
        }
    }

    public var icon: String {
        switch self {
        case .insurance: return "shield.lefthalf.filled"
        case .registration: return "doc.text.fill"
        case .inspection: return "checkmark.seal.fill"
        case .roadTax: return "road.lanes"
        case .emissions: return "leaf.fill"
        case .warranty: return "wrench.and.screwdriver.fill"
        case .other: return "doc.fill"
        }
    }

    public var color: Color {
        switch self {
        case .insurance: return .blue
        case .registration: return .indigo
        case .inspection: return .green
        case .roadTax: return .orange
        case .emissions: return .mint
        case .warranty: return .brown
        case .other: return .gray
        }
    }
}
