//
//  MaintenanceView.swift
//  Fuel Log Watch Watch App
//
//  Every maintenance schedule with how far along it is, and a quick way to
//  log the service that resets it. Status comes from the shared model, the
//  same as the iPhone banner, reminders and widgets.
//

import SwiftUI
import CoreData
import WatchKit
import FuelLogShared

struct MaintenanceView: View {
    @ObservedObject var vehicle: Vehicle
    /// Refetched so a service saved here (or arriving from iCloud) redraws.
    @FetchRequest private var services: FetchedResults<ServiceRecord>

    init(vehicle: Vehicle) {
        self.vehicle = vehicle
        _services = FetchRequest(
            sortDescriptors: [NSSortDescriptor(key: "date", ascending: false)],
            predicate: NSPredicate(format: "vehicle == %@", vehicle)
        )
    }

    var body: some View {
        let statuses = vehicle.maintenanceStatuses
        ScrollView {
            VStack(spacing: 8) {
                if statuses.isEmpty {
                    Text("No schedules yet. Set intervals in Fuel Log on iPhone.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(statuses, id: \.schedule.id) { status in
                        NavigationLink {
                            LogServiceView(vehicle: vehicle, schedule: status.schedule)
                        } label: {
                            ScheduleRow(status: status, distanceUnit: Self.distanceUnit(for: vehicle))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .navigationTitle("Service")
        .navigationBarTitleDisplayMode(.inline)
        .tint(.orange)
    }

    static func distanceUnit(for vehicle: Vehicle) -> String {
        vehicle.odometerUnit == .miles ? String(localized: "mi") : String(localized: "km")
    }

    /// How much of the interval is used, 0...1: the further along of the
    /// distance and time rules, so the bar matches whichever comes due first.
    static func progress(of status: MaintenanceStatus, now: Date = .now) -> Double? {
        if status.isDue { return 1 }
        var used: Double?
        if let interval = status.schedule.distanceInterval, interval > 0, let remaining = status.remainingDistance {
            used = 1 - remaining / interval
        }
        if let due = status.dueDate, let start = status.baseline?.date {
            let total = due.timeIntervalSince(start)
            if total > 0 {
                let timeUsed = now.timeIntervalSince(start) / total
                used = max(used ?? 0, timeUsed)
            }
        }
        return used.map { min(1, max(0, $0)) }
    }
}

/// A thin bar on a neutral track, so an empty bar reads as empty rather
/// than as a full bar in a dim colour (which ProgressView's tinted track did).
struct ScheduleBar: View {
    let progress: Double
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.15))
                Capsule()
                    .fill(color)
                    .frame(width: max(progress > 0 ? 6 : 0, proxy.size.width * progress))
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

private struct ScheduleRow: View {
    let status: MaintenanceStatus
    let distanceUnit: String

    private var progress: Double? { MaintenanceView.progress(of: status) }
    private var barColor: Color {
        if status.isDue { return .red }
        if let progress, progress > 0.85 { return .orange }
        return status.schedule.serviceType.color
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: status.schedule.serviceType.icon)
                    .foregroundStyle(status.schedule.serviceType.color)
                    .accessibilityHidden(true)
                Text(status.schedule.name)
                    .font(.headline)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            dueText
                .font(.footnote)
                .foregroundStyle(status.isDue ? Color.red : .secondary)
                .monospacedDigit()
            if let progress {
                ScheduleBar(progress: progress, color: barColor)
            }
        }
        .modifier(FormRowStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Log this service")
    }

    @ViewBuilder
    private var dueText: some View {
        if status.isDue {
            Text("Due now")
        } else if let remaining = status.remainingDistance {
            Text("Due in \(remaining, format: .number.precision(.fractionLength(0))) \(distanceUnit)")
        } else if let due = status.dueDate {
            Text("Due \(due, format: .dateTime.month(.abbreviated).year())")
        } else {
            Text("Log a fill-up with the odometer to start tracking.")
        }
    }
}

/// Log the service that resets a schedule: odometer and cost, nothing else.
/// Notes, receipts and the rest stay on iPhone.
private struct LogServiceView: View {
    @ObservedObject var vehicle: Vehicle
    let schedule: MaintenanceSchedule

    @Environment(\.dismiss) private var dismiss
    @State private var cost: Double
    @State private var odometerText = ""
    @State private var saveFailed = false

    init(vehicle: Vehicle, schedule: MaintenanceSchedule) {
        self.vehicle = vehicle
        self.schedule = schedule
        // Start from what this kind of service cost last time.
        let last = (vehicle.services ?? [])
            .filter { $0.type == schedule.serviceType && $0.cost > 0 }
            .max { $0.date < $1.date }
        _cost = State(initialValue: (last?.cost ?? 0).rounded())
        if let odometer = vehicle.dashboardOdometer(vehicle.lastOdometer, on: .now) {
            _odometerText = State(initialValue: odometer.formatted(.number.precision(.fractionLength(0)).grouping(.never)))
        }
    }

    private var odometer: Double? {
        Double(odometerText.odometerNormalized)
    }

    /// The service that resets this schedule: the main one is an oil change,
    /// or a general service for an EV.
    private var serviceType: ServiceType { schedule.serviceType }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: serviceType.icon)
                        .foregroundStyle(serviceType.color)
                        .accessibilityHidden(true)
                    Text(schedule.name)
                        .font(.headline)
                }
                .padding(.horizontal, 4)

                CrownNumberField(title: "Cost", unitLabel: vehicle.currencyRaw, value: $cost, step: 1, range: 0...1_000_000, fractionDigits: 0, focusesOnAppear: true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Odometer")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                    TextField("Odometer", text: $odometerText)
                    Text("Resets this schedule from here.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                }

                Button(action: save) {
                    Label("Log Service", systemImage: "checkmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(.orange)
                .disabled(odometer == nil)
                .padding(.top, 4)
            }
        }
        .navigationTitle("Service")  // "Log Service" clips in the 40 mm title bar once translated.
        .navigationBarTitleDisplayMode(.inline)
        .alert("Couldn't Save", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Try again, or log it on your iPhone.")
        }
    }

    private func save() {
        guard let context = vehicle.managedObjectContext, let odometer else { saveFailed = true; return }
        let record = ServiceRecord(odometer: vehicle.totalOdometer(odometer, on: .now) ?? odometer, type: serviceType, cost: cost, notes: schedule.isPrimary ? "" : schedule.name, vehicle: vehicle)
        context.insert(record, alongside: vehicle)
        do {
            try context.save()
            WKInterfaceDevice.current().play(.success)
            dismiss()
        } catch {
            context.rollback()
            saveFailed = true
        }
    }
}

#if DEBUG
#Preview("Service") {
    let context = WatchDemoData.makeContext()
    let request = NSFetchRequest<Vehicle>(entityName: "Vehicle")
    request.predicate = NSPredicate(format: "name == %@", "Fuel Log")
    let vehicle = (try? context.fetch(request))?.first ?? Vehicle(name: "Preview")
    return NavigationStack { MaintenanceView(vehicle: vehicle) }
        .environment(\.managedObjectContext, context)
}
#endif
