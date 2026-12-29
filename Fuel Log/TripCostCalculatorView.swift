//
//  TripCostCalculatorView.swift
//  Fuel Log
//
//  Trips > Trip Cost Calculator: what a drive would cost in this vehicle,
//  whatever it runs on. Economy and price are filled in from its own logs
//  and can be changed to try another route or price.
//

import SwiftUI
import FuelLogShared

/// One thing a vehicle can drive on, with the units it is measured in.
struct TripEnergy: Identifiable, Hashable {
    enum Kind: Hashable { case main, second, electricity, asLogged }
    let kind: Kind
    let title: String
    let fuelUnit: FuelUnit
    let efficiencyUnit: EfficiencyUnit
    var id: Kind { kind }

    /// Everything the vehicle runs on, the usual choice first. A plug-in
    /// starts with the mix it has really been driven on: its fuel economy and
    /// its mi/kWh are each measured over all its miles, so neither alone says
    /// what a trip costs.
    static func options(for vehicle: Vehicle) -> [TripEnergy] {
        func unit(for fuel: FuelUnit) -> EfficiencyUnit {
            vehicle.efficiencyUnit.energyKind == fuel.energyKind ? vehicle.efficiencyUnit : .defaultUnit(for: fuel.energyKind, odometerUnit: vehicle.odometerUnit)
        }
        var options: [TripEnergy] = []
        let type = vehicle.fuelType
        if type.logsFuelAndCharging, costPerDistance(for: vehicle) != nil {
            options.append(TripEnergy(kind: .asLogged, title: String(localized: "Fuel and Charging"), fuelUnit: vehicle.fuelUnit, efficiencyUnit: vehicle.efficiencyUnit))
        }
        if type != .electric {
            let title = type.logsFuelAndCharging ? String(localized: "Fuel") : type.displayName
            options.append(TripEnergy(kind: .main, title: title, fuelUnit: vehicle.fuelUnit, efficiencyUnit: unit(for: vehicle.fuelUnit)))
        }
        if let second = vehicle.secondFuel {
            options.append(TripEnergy(kind: .second, title: second.displayName, fuelUnit: vehicle.secondFuelUnit, efficiencyUnit: unit(for: vehicle.secondFuelUnit)))
        }
        if type.canCharge {
            options.append(TripEnergy(kind: .electricity, title: String(localized: "Charging"), fuelUnit: .kwh, efficiencyUnit: unit(for: .kwh)))
        }
        return options
    }

    /// All fuel and charging over all the distance logged, as Siri and Ask
    /// Fuel Log report it.
    static func costPerDistance(for vehicle: Vehicle) -> Double? {
        let distance = vehicle.totalDistanceLogged, spent = FuelSpendSummary(vehicle: vehicle, interval: nil).totalCost
        return distance > 0 && spent > 0 ? spent / distance : nil
    }

    func averageEfficiency(of vehicle: Vehicle) -> Double? {
        switch kind {
        case .asLogged: return nil
        case .main: return vehicle.averageEfficiency(forGradeNamed: nil, unit: efficiencyUnit, secondFuel: vehicle.secondFuel == nil ? nil : false)
        case .second: return vehicle.averageEfficiency(forGradeNamed: nil, unit: efficiencyUnit, secondFuel: true)
        case .electricity: return vehicle.averageEfficiency(forGradeNamed: nil, unit: efficiencyUnit)
        }
    }

    func lastPrice(of vehicle: Vehicle) -> Double? {
        (vehicle.fillUps ?? []).filter { fill in
            guard fill.pricePerUnit > 0 else { return false }
            switch kind {
            case .asLogged: return false
            case .electricity: return fill.unit == .kwh
            case .main: return fill.unit != .kwh && !fill.isSecondFuel
            case .second: return fill.isSecondFuel
            }
        }.max { $0.date < $1.date }?.pricePerUnit(in: fuelUnit)
    }

    /// Fuel or energy for a distance, in `fuelUnit`. Knows that L/100 km
    /// counts the other way round from MPG.
    func amount(distance: Double, odometerUnit: OdometerUnit, efficiency: Double) -> Double {
        guard distance > 0, efficiency > 0 else { return 0 }
        // The economy this drive would have on a single unit of fuel; the
        // amount needed scales from there.
        let perUnit = EfficiencyConverter.convert(distance: distance, odometerUnit: odometerUnit, volume: 1, fuelUnit: fuelUnit, to: efficiencyUnit)
        guard perUnit > 0 else { return 0 }
        return efficiencyUnit.lowerIsBetter ? efficiency / perUnit : perUnit / efficiency
    }
}

struct TripCostCalculatorView: View {
    @ObservedObject var vehicle: Vehicle
    @State private var kind: TripEnergy.Kind?
    @State private var distanceText = ""
    @State private var efficiencyText = ""
    @State private var priceText = ""

    private func number(_ text: String) -> Double { Double(text.decimalNormalized) ?? 0 }

    var body: some View {
        let options = TripEnergy.options(for: vehicle)
        let energy = options.first { $0.kind == kind } ?? options.first
        Form {
            if let energy {
                Section("Trip Details") {
                    if options.count > 1 {
                        Picker("Fuel / Energy", selection: Binding(get: { energy.kind }, set: { kind = $0 })) {
                            ForEach(options) { Text($0.title).tag($0.kind) }
                        }
                    }
                    field("Total Distance", text: $distanceText, unit: vehicle.odometerUnit == .miles ? String(localized: "mi") : String(localized: "km"))
                    if energy.kind != .asLogged {
                        field("Vehicle Efficiency", text: $efficiencyText, unit: energy.efficiencyUnit.displayName)
                        field(energy.kind == .electricity ? "Price" : "Fuel Price", text: $priceText, unit: "\(vehicle.currencyRaw) / \(energy.fuelUnit.abbreviation)")
                    }
                }
                Section {
                    result(for: energy)
                } header: {
                    Text("Estimated Cost")
                } footer: {
                    if energy.kind == .asLogged {
                        Text("From everything this vehicle has spent on fuel and charging over the distance logged.")
                    } else {
                        Text("Economy and price start from your own logs. Change them to try another car, route or price.")
                    }
                }
                .onChange(of: energy.kind, initial: true) { fill(from: energy) }
            }
        }
        .navigationTitle("Cost Calculator")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func result(for energy: TripEnergy) -> some View {
        let distance = number(distanceText)
        let amount = energy.kind == .asLogged ? 0 : energy.amount(distance: distance, odometerUnit: vehicle.odometerUnit, efficiency: number(efficiencyText))
        let rate = energy.kind == .asLogged ? TripEnergy.costPerDistance(for: vehicle) ?? 0 : 0
        let cost = energy.kind == .asLogged ? distance * rate : amount * number(priceText)
        return VStack(spacing: 4) {
            Text(cost.formatted(.currency(code: vehicle.currencyRaw)))
                .font(.largeTitle.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.blue)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Group {
                if energy.kind == .asLogged {
                    let money = rate.formatted(.currency(code: vehicle.currencyRaw).precision(.fractionLength(2...3)))
                    Text(vehicle.odometerUnit == .miles ? "\(money) per mile" : "\(money) per kilometer")
                } else if amount > 0 {
                    Text(verbatim: energy.fuelUnit.text(for: amount))
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private func field(_ title: LocalizedStringKey, text: Binding<String>, unit: String) -> some View {
        HStack {
            Text(title)
            TextField("0", text: text)
                .multilineTextAlignment(.trailing)
                .keyboardType(.decimalPad)
                .accessibilityLabel(Text(title) + Text(verbatim: ", \(unit)"))
            Text(verbatim: unit).foregroundStyle(.secondary).accessibilityHidden(true)
        }
    }

    private func fill(from energy: TripEnergy) {
        func text(_ value: Double?, digits: Int) -> String {
            value.map { $0.formatted(.number.grouping(.never).precision(.fractionLength(0...digits))) } ?? ""
        }
        efficiencyText = text(energy.averageEfficiency(of: vehicle), digits: 1)
        priceText = text(energy.lastPrice(of: vehicle), digits: 3)
    }
}
