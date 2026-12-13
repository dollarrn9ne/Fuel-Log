//
//  VehicleGlanceView.swift
//  Fuel Log Watch Watch App
//
//  One vehicle at a glance: fuel economy, the last fill-up, this month's
//  spend and the next service. The numbers come from the same model code the
//  iPhone app and widgets use, so they always agree.
//

import SwiftUI
import CoreData
import FuelLogShared

struct VehicleGlanceView: View {
    @ObservedObject var vehicle: Vehicle
    /// Opens the vehicle switcher; nil when there is only one vehicle.
    var onSwitchVehicle: (() -> Void)?
    /// Fetched (rather than read off the relationship) so a fill-up arriving
    /// from iCloud redraws the Glance.
    @FetchRequest private var fillUps: FetchedResults<FillUp>

    init(vehicle: Vehicle, onSwitchVehicle: (() -> Void)? = nil) {
        self.vehicle = vehicle
        self.onSwitchVehicle = onSwitchVehicle
        _fillUps = FetchRequest(
            sortDescriptors: [NSSortDescriptor(key: "date", ascending: false)],
            predicate: NSPredicate(format: "vehicle == %@", vehicle)
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    vehicleName
                    economy
                    if let last = fillUps.first {
                        lastLogLine(last)
                    }
                }
                logButtons
                    .padding(.vertical, 4)
                monthSpend
                if let status = vehicle.soonestMaintenance {
                    maintenance(status)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Fuel Log")
        .navigationBarTitleDisplayMode(.inline)
        .tint(.blue)
    }

    // MARK: - Sections

    @ViewBuilder
    private var vehicleName: some View {
        if let onSwitchVehicle {
            Button(action: onSwitchVehicle) {
                HStack(spacing: 4) {
                    Text(vehicle.name)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .font(.headline)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Switch vehicle")
        } else {
            Text(vehicle.name)
                .font(.headline)
                .lineLimit(1)
        }
    }

    private var economy: some View {
        Group {
            if let average = vehicle.averageEfficiency {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(average, format: .number.precision(.fractionLength(1)))
                        .font(.system(.title, design: .rounded, weight: .bold))
                        .monospacedDigit()
                    Text(Self.shortUnit(vehicle.efficiencyUnit))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Log two full tanks to see fuel economy.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// "Last fill-up: Sinclair, 2 days ago"
    private func lastLogLine(_ fill: FillUp) -> some View {
        let when = fill.date.formatted(.relative(presentation: .named))
        let place = fill.location?.name ?? ""
        let detail = place.isEmpty ? when : "\(place), \(when)"
        return Group {
            if fill.unit == .kwh {
                Text("Last charge: \(detail)")
            } else {
                Text("Last fill-up: \(detail)")
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .lineLimit(2)
    }

    /// "MPG" rather than "MPG (US)": the region is already set per vehicle.
    private static func shortUnit(_ unit: EfficiencyUnit) -> String {
        switch unit {
        case .mpgUS, .mpgUK: return String(localized: "MPG")
        default: return unit.displayName
        }
    }

    /// Fuel for combustion cars, Charge for EVs, both for plug-in hybrids.
    private var logButtons: some View {
        HStack(spacing: 6) {
            if vehicle.fuelType != .electric {
                NavigationLink {
                    QuickLogView(vehicle: vehicle, mode: .fuel)
                } label: {
                    Label("Fuel", systemImage: "fuelpump.fill")
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .tint(.blue)
                .accessibilityLabel("Log Fuel")
            }
            if vehicle.fuelType == .electric || vehicle.fuelType == .plugInHybrid {
                NavigationLink {
                    QuickLogView(vehicle: vehicle, mode: .charge)
                } label: {
                    Label("Charge", systemImage: "bolt.fill")
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .tint(.green)
                .accessibilityLabel("Log Charge")
            }
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
    }

    private var monthSpend: some View {
        GlanceCard(title: "This Month", systemImage: "calendar") {
            Text(thisMonthSpend, format: .currency(code: vehicle.currencyRaw))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
        }
    }

    private func maintenance(_ status: MaintenanceStatus) -> some View {
        GlanceCard(title: "Next Service", systemImage: "wrench.and.screwdriver.fill") {
            Text(status.schedule.name)
                .font(.headline)
                .lineLimit(2)
            if status.isDue {
                Text("Due now")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            } else if let remaining = status.remainingDistance {
                Text("Due in \(remaining, format: .number.precision(.fractionLength(0))) \(distanceUnit)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            } else if let due = status.dueDate {
                Text("Due \(due, format: .dateTime.month(.abbreviated).year())")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let progress = Self.progress(of: status) {
                ProgressView(value: progress)
                    .tint(status.isDue || progress > 0.85 ? .orange : .green)
                    .accessibilityHidden(true)
            }
        }
    }

    /// How much of the interval is used up, 0...1, or nil with no distance rule.
    private static func progress(of status: MaintenanceStatus) -> Double? {
        if status.isDue { return 1 }
        guard let interval = status.schedule.distanceInterval, interval > 0,
              let remaining = status.remainingDistance else { return nil }
        return min(1, max(0, 1 - remaining / interval))
    }

    // MARK: - Figures

    private var thisMonthSpend: Double {
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .month, for: .now)?.start ?? .now
        let fuel = fillUps.filter { $0.date >= start }.map(\.totalCost).reduce(0, +)
        let service = (vehicle.services ?? []).filter { $0.date >= start }.map(\.cost).reduce(0, +)
        return fuel + service
    }

    private var distanceUnit: String {
        vehicle.odometerUnit == .miles ? String(localized: "mi") : String(localized: "km")
    }
}

/// A rounded tile with a small labelled header, read by VoiceOver as one item.
private struct GlanceCard<Content: View>: View {
    let title: LocalizedStringKey
    let systemImage: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: systemImage)
                .font(.footnote)
                .foregroundStyle(.secondary)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Glance") {
    let context = WatchDemoData.makeContext()
    let request = NSFetchRequest<Vehicle>(entityName: "Vehicle")
    request.sortDescriptors = [NSSortDescriptor(key: "name", ascending: false)]
    let vehicle = (try? context.fetch(request))?.first ?? Vehicle(name: "Preview")
    return NavigationStack { VehicleGlanceView(vehicle: vehicle) }
        .environment(\.managedObjectContext, context)
}
#endif
