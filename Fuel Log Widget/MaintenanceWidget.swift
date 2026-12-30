import WidgetKit
import RelevanceKit
import SwiftUI
import AppIntents
import FuelLogShared

// MARK: - Maintenance Widget

struct MaintenanceEntry: TimelineEntry {
    let date: Date
    let vehicle: FuelLogWidgetVehicle?
    let hasAnyVehicle: Bool

    /// Smart Stack hint: a due service puts the widget forward; one due within
    /// a week or a few hundred units of distance gets a smaller nudge. Scores
    /// share the 0-100 scale used by the Charging widget.
    var relevance: TimelineEntryRelevance? {
        guard let vehicle else { return nil }
        if vehicle.isMaintenanceDue { return TimelineEntryRelevance(score: 80, duration: 24 * 3600) }
        if vehicle.isMaintenanceSoon(from: date) { return TimelineEntryRelevance(score: 40, duration: 24 * 3600) }
        return nil
    }
}

extension FuelLogWidgetVehicle {
    /// Service falls due within seven days or within a tenth of the interval.
    func isMaintenanceSoon(from date: Date) -> Bool {
        if let next = maintenanceNextDate, next > date, next.timeIntervalSince(date) < 7 * 24 * 3600 { return true }
        if let remaining = maintenanceRemainingDistance, maintenanceInterval > 0, remaining > 0, remaining < maintenanceInterval / 10 { return true }
        return false
    }
}

struct MaintenanceProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MaintenanceEntry {
        MaintenanceEntry(date: Date(), vehicle: .placeholder, hasAnyVehicle: true)
    }

    func snapshot(for configuration: VehicleSelectionIntent, in context: Context) async -> MaintenanceEntry {
        makeEntry(for: configuration)
    }

    func timeline(for configuration: VehicleSelectionIntent, in context: Context) async -> Timeline<MaintenanceEntry> {
        let entry = makeEntry(for: configuration)
        let refresh = Calendar.current.date(byAdding: .hour, value: 3, to: Date()) ?? Date().addingTimeInterval(3 * 3600)
        return Timeline(entries: [entry], policy: .after(refresh))
    }

    /// Contextual clues for the Smart Stack (acted on by watchOS, where iPhone
    /// widgets can appear too): each vehicle with a service due is relevant
    /// now, and one with a dated schedule is relevant on that date. Due
    /// vehicles come first because the system may only take the top few.
    @available(iOS 18.0, *)
    func relevance() async -> WidgetRelevance<VehicleSelectionIntent> {
        guard let snapshot = WidgetSnapshotStore.load() else { return WidgetRelevance([]) }
        let now = Date()
        var due: [WidgetRelevanceAttribute<VehicleSelectionIntent>] = []
        var scheduled: [WidgetRelevanceAttribute<VehicleSelectionIntent>] = []
        for vehicle in snapshot.vehicles {
            let configuration = VehicleSelectionIntent()
            configuration.vehicle = VehicleWidgetEntity(id: vehicle.id, name: vehicle.name)
            if vehicle.isMaintenanceDue {
                due.append(WidgetRelevanceAttribute(configuration: configuration, context: .during(now, now.addingTimeInterval(7 * 24 * 3600))))
            } else if let next = vehicle.maintenanceNextDate, next > now {
                scheduled.append(WidgetRelevanceAttribute(configuration: configuration, context: .during(next, next.addingTimeInterval(24 * 3600))))
            }
        }
        return WidgetRelevance(due + scheduled)
    }

    private func makeEntry(for configuration: VehicleSelectionIntent) -> MaintenanceEntry {
        let snapshot = WidgetSnapshotStore.load()
        let vehicle = selectedVehicle(from: configuration, fallback: snapshot)
        return MaintenanceEntry(date: Date(), vehicle: vehicle, hasAnyVehicle: (snapshot?.vehicles.isEmpty == false))
    }
}

struct MaintenanceWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MaintenanceEntry

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: family == .accessoryInline ? .center : .leading)
            .fuelLogWidgetBackground(family)
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryInline: inlineView
        case .accessoryCircular: circularView
        case .accessoryRectangular: rectangularView
        case .systemMedium:
            if let vehicle = entry.vehicle {
                HStack(alignment: .center, spacing: 16) {
                    maintenanceContent(vehicle)
                    Spacer(minLength: 0)
                    logServiceLink(vehicle)
                }
            } else {
                emptyContent
            }
        default:
            if let vehicle = entry.vehicle {
                maintenanceContent(vehicle)
            } else {
                emptyContent
            }
        }
    }

    /// Opens Add Service for this widget's vehicle. A link rather than an
    /// intent button: logging a service needs the odometer and cost, so it
    /// has to happen in the app (buttons are for actions done in place).
    private func logServiceLink(_ vehicle: FuelLogWidgetVehicle) -> some View {
        Link(destination: URL(string: "fuellog://addService?vehicle=\(vehicle.id.uuidString)")!) {
            Label("Log Service", systemImage: "wrench.and.screwdriver.fill")
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: 170)
                .background((vehicle.isMaintenanceDue ? Color.red : Color.accentColor).opacity(0.18), in: Capsule())
        }
    }

    @ViewBuilder private var inlineView: some View {
        if let vehicle = entry.vehicle {
            if vehicle.isMaintenanceDue {
                Label("Service due", systemImage: "exclamationmark.triangle.fill")
            } else if let date = vehicle.maintenanceNextDate {
                Label("Service \(date.formatted(.dateTime.month(.abbreviated).day()))", systemImage: "wrench.and.screwdriver.fill")
            } else {
                Label("Service up to date", systemImage: "wrench.and.screwdriver.fill")
            }
        } else {
            Label("Add a vehicle", systemImage: "car.fill")
        }
    }

    @ViewBuilder private var circularView: some View {
        if let vehicle = entry.vehicle {
            if vehicle.isMaintenanceDue {
                VStack(spacing: 0) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.title3)
                    Text("Due").font(.system(size: 10, weight: .semibold))
                }
            } else {
                Gauge(value: WidgetFormatting.maintenanceProgress(vehicle)) {
                    Image(systemName: "wrench.and.screwdriver.fill")
                } currentValueLabel: {
                    if let remaining = vehicle.maintenanceRemainingDistance {
                        Text("\(Int(max(0, remaining)))").minimumScaleFactor(0.4).lineLimit(1)
                    } else {
                        Image(systemName: "wrench.and.screwdriver.fill")
                    }
                }
                .gaugeStyle(.accessoryCircularCapacity)
            }
        } else {
            Image(systemName: "car.fill").font(.title3)
        }
    }

    @ViewBuilder private var rectangularView: some View {
        if let vehicle = entry.vehicle {
            VStack(alignment: .leading, spacing: 2) {
                Label(vehicle.name, systemImage: "wrench.and.screwdriver.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if vehicle.isMaintenanceDue {
                    Text("Maintenance Due").font(.headline).foregroundStyle(.red)
                } else if let date = vehicle.maintenanceNextDate {
                    Text(date, format: .dateTime.month(.abbreviated).day()).font(.headline)
                    if let remaining = vehicle.maintenanceRemainingDistance {
                        Text("\(WidgetFormatting.remainingDistanceText(remaining, odometerUnitRaw: vehicle.odometerUnitRaw)) to go")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                } else {
                    Text("All set").font(.headline)
                }
            }
        } else {
            Label("Add a vehicle", systemImage: "car.fill").font(.caption)
        }
    }

    @ViewBuilder
    private func maintenanceContent(_ vehicle: FuelLogWidgetVehicle) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "wrench.and.screwdriver.fill")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(vehicle.name)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            if vehicle.isMaintenanceDue {
                Label("Maintenance Due", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                    .foregroundStyle(.red)
                if let remaining = vehicle.maintenanceRemainingDistance {
                    Text("\(WidgetFormatting.remainingDistanceText(max(0, remaining), odometerUnitRaw: vehicle.odometerUnitRaw)) overdue")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if let date = vehicle.maintenanceNextDate {
                Text(date, format: .dateTime.month(.abbreviated).day())
                    .font(.title2.weight(.bold))
                if let remaining = vehicle.maintenanceRemainingDistance {
                    Text("\(WidgetFormatting.remainingDistanceText(remaining, odometerUnitRaw: vehicle.odometerUnitRaw)) to go")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("All set")
                    .font(.headline)
            }

        }
    }

    private var emptyContent: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "car.fill")
                .font(.title2)
                .foregroundStyle(.secondary)
            (entry.hasAnyVehicle ? Text("Select a vehicle to see maintenance.") : Text("Add a vehicle to see maintenance."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct MaintenanceWidget: Widget {
    static let kind = "MaintenanceWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: VehicleSelectionIntent.self, provider: MaintenanceProvider()) { entry in
            MaintenanceWidgetView(entry: entry)
        }
        .configurationDisplayName("Next Maintenance")
        .description("Shows when your next service is due, whichever comes first: distance or time.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

extension RelevantContext {
    /// Relevant from `start` to `end`. The Mac version needs a system where
    /// the older way of saying so is outdated; iOS 18 has nothing else.
    static func during(_ start: Date, _ end: Date) -> RelevantContext {
        #if targetEnvironment(macCatalyst)
        .date(interval: DateInterval(start: start, end: max(start, end)), kind: .default)
        #else
        .date(from: start, to: end)
        #endif
    }
}
