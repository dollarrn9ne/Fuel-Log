import Foundation

// MARK: - Widget Snapshot

/// A lightweight, codable snapshot of vehicle data that the containing app writes
/// to a shared App Group UserDefaults container so widgets can render quickly
/// without touching the CloudKit-backed SwiftData store.
public struct FuelLogWidgetSnapshot: Codable, Sendable {
    public var lastSelectedVehicleID: UUID?
    public var vehicles: [FuelLogWidgetVehicle]

    public init(lastSelectedVehicleID: UUID?, vehicles: [FuelLogWidgetVehicle]) {
        self.lastSelectedVehicleID = lastSelectedVehicleID
        self.vehicles = vehicles
    }

    public static let appGroupIdentifier = "group.com.motosung.fuellog"
    public static let storeKey = "fuelLogWidgetSnapshot"
    /// App Group key a Control writes to request the app open a quick action
    /// (e.g. "addFuel") the next time it becomes active.
    public static let pendingActionKey = "pendingControlAction"
    /// Kind of the Charging widget; the app reloads it when a session starts or stops.
    public static let chargingWidgetKind = "ChargingWidget"
}

public struct FuelLogWidgetVehicle: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var make: String
    public var model: String
    public var odometerUnitRaw: String
    public var fuelUnitRaw: String
    public var efficiencyUnitRaw: String
    public var currencyRaw: String
    public var isElectric: Bool
    public var lastOdometer: Double?
    public var averageEfficiency: Double?
    public var thisMonthSpend: Double
    public var lastFillUpDate: Date?
    public var isMaintenanceDue: Bool
    public var maintenanceNextDate: Date?
    public var maintenanceRemainingDistance: Double?
    public var maintenanceInterval: Double
    public var maintenanceIntervalMonths: Double
    public var lastPricePerUnit: Double?
    public var thisYearFuelSpend: Double
    public var thisYearServiceSpend: Double
    /// Recent per-segment efficiency values (oldest→newest) for a sparkline.
    public var recentEfficiencyPoints: [Double]
    /// The vehicle's monthly fuel budget, or nil when none is set. Optional
    /// so snapshots written by older builds still decode.
    public var monthlyBudget: Double?
    /// Monthly charging budget (EVs and plug-in hybrids), or nil.
    public var monthlyChargingBudget: Double?
    /// This month's spend split the way the budgets are: fuel fill-ups and
    /// kWh charges. Optional for the same decode reason; `thisMonthSpend`
    /// stays the total of both.
    public var thisMonthFuelSpend: Double?
    public var thisMonthChargingSpend: Double?
    /// True for EVs and plug-in hybrids, the vehicles the Charging widget
    /// serves. Optional for the same decode reason; nil falls back to isElectric.
    public var canCharge: Bool?

    public init(
        id: UUID,
        name: String,
        make: String,
        model: String,
        odometerUnitRaw: String,
        fuelUnitRaw: String,
        efficiencyUnitRaw: String,
        currencyRaw: String,
        isElectric: Bool,
        lastOdometer: Double?,
        averageEfficiency: Double?,
        thisMonthSpend: Double,
        lastFillUpDate: Date?,
        isMaintenanceDue: Bool,
        maintenanceNextDate: Date?,
        maintenanceRemainingDistance: Double?,
        maintenanceInterval: Double,
        maintenanceIntervalMonths: Double,
        lastPricePerUnit: Double? = nil,
        thisYearFuelSpend: Double = 0,
        thisYearServiceSpend: Double = 0,
        recentEfficiencyPoints: [Double] = [],
        monthlyBudget: Double? = nil,
        monthlyChargingBudget: Double? = nil,
        thisMonthFuelSpend: Double? = nil,
        thisMonthChargingSpend: Double? = nil,
        canCharge: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.make = make
        self.model = model
        self.odometerUnitRaw = odometerUnitRaw
        self.fuelUnitRaw = fuelUnitRaw
        self.efficiencyUnitRaw = efficiencyUnitRaw
        self.currencyRaw = currencyRaw
        self.isElectric = isElectric
        self.lastOdometer = lastOdometer
        self.averageEfficiency = averageEfficiency
        self.thisMonthSpend = thisMonthSpend
        self.lastFillUpDate = lastFillUpDate
        self.isMaintenanceDue = isMaintenanceDue
        self.maintenanceNextDate = maintenanceNextDate
        self.maintenanceRemainingDistance = maintenanceRemainingDistance
        self.maintenanceInterval = maintenanceInterval
        self.maintenanceIntervalMonths = maintenanceIntervalMonths
        self.lastPricePerUnit = lastPricePerUnit
        self.thisYearFuelSpend = thisYearFuelSpend
        self.thisYearServiceSpend = thisYearServiceSpend
        self.recentEfficiencyPoints = recentEfficiencyPoints
        self.monthlyBudget = monthlyBudget
        self.monthlyChargingBudget = monthlyChargingBudget
        self.thisMonthFuelSpend = thisMonthFuelSpend
        self.thisMonthChargingSpend = thisMonthChargingSpend
        self.canCharge = canCharge
    }

    /// The budgets this snapshot can show, fuel first, measured against the
    /// calendar at render time (the snapshot can be hours old).
    public func budgetProgresses(now: Date = .now) -> [BudgetProgress] {
        let elapsed = BudgetProgress.monthElapsed(now: now)
        var result: [BudgetProgress] = []
        if !isElectric, let target = monthlyBudget, target > 0 {
            result.append(BudgetProgress(kind: .fuel, budget: target, spent: thisMonthFuelSpend ?? thisMonthSpend, monthElapsed: elapsed))
        }
        if let target = monthlyChargingBudget, target > 0 {
            result.append(BudgetProgress(kind: .charging, budget: target, spent: thisMonthChargingSpend ?? 0, monthElapsed: elapsed))
        }
        return result
    }
}
