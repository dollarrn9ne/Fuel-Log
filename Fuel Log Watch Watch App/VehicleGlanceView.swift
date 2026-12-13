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
    /// Fetched (rather than read off the relationship) so a fill-up arriving
    /// from iCloud redraws the Glance.
    @FetchRequest private var fillUps: FetchedResults<FillUp>

    init(vehicle: Vehicle) {
        self.vehicle = vehicle
        _fillUps = FetchRequest(
            sortDescriptors: [NSSortDescriptor(key: "date", ascending: false)],
            predicate: NSPredicate(format: "vehicle == %@", vehicle)
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                economy
                logButtons
                if let last = fillUps.first {
                    lastFillUp(last)
                }
                monthSpend
                if let status = vehicle.soonestMaintenance {
                    maintenance(status)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(vehicle.name)
        .navigationBarTitleDisplayMode(.inline)
        .containerBackground(Color.accentColor.gradient, for: .navigation)
    }

    // MARK: - Sections

    private var economy: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let average = vehicle.averageEfficiency {
                Text(average, format: .number.precision(.fractionLength(1)))
                    .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                Text("Average \(vehicle.efficiencyUnit.displayName)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("No average yet")
                    .font(.headline)
                Text("Log two full tanks to see fuel economy.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Fuel for combustion cars, Charge for EVs, both for plug-in hybrids.
    private var logButtons: some View {
        HStack(spacing: 6) {
            if vehicle.fuelType != .electric {
                NavigationLink {
                    QuickLogView(vehicle: vehicle, mode: .fuel)
                } label: {
                    Label("Fuel", systemImage: "fuelpump.fill")
                }
                .accessibilityLabel("Log Fuel")
            }
            if vehicle.fuelType == .electric || vehicle.fuelType == .plugInHybrid {
                NavigationLink {
                    QuickLogView(vehicle: vehicle, mode: .charge)
                } label: {
                    Label("Charge", systemImage: "bolt.fill")
                }
                .accessibilityLabel("Log Charge")
            }
        }
        .buttonStyle(.borderedProminent)
    }

    private func lastFillUp(_ fill: FillUp) -> some View {
        GlanceCard(
            title: fill.unit == .kwh ? "Last Charge" : "Last Fill-Up",
            systemImage: fill.unit == .kwh ? "bolt.fill" : "fuelpump.fill"
        ) {
            Text(fill.totalCost, format: .currency(code: vehicle.currencyRaw))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
            Text(fill.date, format: .relative(presentation: .named))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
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
            if status.isDue {
                Text("Due now")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.orange)
            } else if let remaining = status.remainingDistance {
                Text("In \(remaining, format: .number.precision(.fractionLength(0))) \(distanceUnit)")
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
            } else if let due = status.dueDate {
                Text(due, format: .dateTime.month(.abbreviated).day())
                    .font(.title3.weight(.semibold))
            }
            Text(status.schedule.name)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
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
