import WidgetKit
import SwiftUI
import AppIntents
import FuelLogShared

// MARK: - Charging Widget

/// Home Screen / Lock Screen widget for a plug-in vehicle's charging session:
/// a Start button when idle, the live elapsed time plus a Stop button while
/// charging, and a "ready to log" state once stopped. The session itself is
/// read straight from the App Group (ChargingSessionStore); the buttons run
/// LiveActivityIntents in the app's process (see ChargingIntents.swift).
struct ChargingEntry: TimelineEntry {
    let date: Date
    let vehicle: FuelLogWidgetVehicle?
    /// The running session for `vehicle`, if any.
    let active: ChargingSession?
    /// Stopped but not yet logged, for `vehicle`.
    let pending: ChargingSession?
    let hasAnyVehicle: Bool

    var canCharge: Bool { vehicle.map { $0.canCharge ?? $0.isElectric } ?? false }

    /// Smart Stack hint: a running session is the most relevant thing the app
    /// has to show; a stopped-but-unlogged one still wants attention.
    var relevance: TimelineEntryRelevance? {
        if let active {
            let end = ChargingEstimate.fullDate(for: active) ?? date.addingTimeInterval(2 * 3600)
            return TimelineEntryRelevance(score: 100, duration: max(15 * 60, end.timeIntervalSince(date)))
        }
        if pending != nil { return TimelineEntryRelevance(score: 60, duration: 6 * 3600) }
        return nil
    }
}

struct ChargingProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ChargingEntry {
        var vehicle = FuelLogWidgetVehicle.placeholder
        vehicle.canCharge = true
        return ChargingEntry(date: Date(), vehicle: vehicle, active: nil, pending: nil, hasAnyVehicle: true)
    }

    func snapshot(for configuration: VehicleSelectionIntent, in context: Context) async -> ChargingEntry {
        makeEntry(for: configuration)
    }

    func timeline(for configuration: VehicleSelectionIntent, in context: Context) async -> Timeline<ChargingEntry> {
        let entry = makeEntry(for: configuration)
        // While charging the kWh estimate moves, so refresh now and then; the
        // elapsed time is a live timer and needs no reloads. Idle, nothing
        // changes until the app or a button reloads us.
        let minutes = entry.active == nil ? 6 * 60 : 15
        let refresh = Calendar.current.date(byAdding: .minute, value: minutes, to: Date()) ?? Date().addingTimeInterval(Double(minutes) * 60)
        return Timeline(entries: [entry], policy: .after(refresh))
    }

    /// Contextual clue for the Smart Stack: the charging vehicle's widget is
    /// relevant from plug-in until the estimated full charge (or two hours).
    @available(iOS 18.0, *)
    func relevance() async -> WidgetRelevance<VehicleSelectionIntent> {
        guard let session = ChargingSessionStore.loadActive() else { return WidgetRelevance([]) }
        let configuration = VehicleSelectionIntent()
        configuration.vehicle = VehicleWidgetEntity(id: session.vehicleID, name: session.vehicleName)
        let end = ChargingEstimate.fullDate(for: session) ?? session.startDate.addingTimeInterval(2 * 3600)
        return WidgetRelevance([WidgetRelevanceAttribute(configuration: configuration, context: .date(from: session.startDate, to: max(end, Date().addingTimeInterval(15 * 60))))])
    }

    /// The car an unconfigured Charging widget shows: the one charging (or
    /// waiting to be logged) first, then the dashboard's car if it can charge,
    /// then the first car that can. Following the dashboard alone showed
    /// "choose a plug-in vehicle" while another car was charging.
    static func defaultVehicle(in snapshot: FuelLogWidgetSnapshot?) -> FuelLogWidgetVehicle? {
        guard let snapshot else { return nil }
        let vehicles = snapshot.vehicles
        func canCharge(_ v: FuelLogWidgetVehicle) -> Bool { v.canCharge ?? v.isElectric }
        for sessionVehicleID in [ChargingSessionStore.loadActive()?.vehicleID, ChargingSessionStore.loadPending()?.vehicleID].compactMap({ $0 }) {
            if let match = vehicles.first(where: { $0.id == sessionVehicleID }) { return match }
        }
        let dashboard = snapshot.lastSelectedVehicleID.flatMap { id in vehicles.first { $0.id == id } }
        if let dashboard, canCharge(dashboard) { return dashboard }
        return vehicles.first(where: canCharge) ?? dashboard ?? vehicles.first
    }

    private func makeEntry(for configuration: VehicleSelectionIntent) -> ChargingEntry {
        let snapshot = WidgetSnapshotStore.load()
        let vehicle = configuration.vehicle == nil
            ? Self.defaultVehicle(in: snapshot)
            : selectedVehicle(from: configuration, fallback: snapshot)
        let active = ChargingSessionStore.loadActive().flatMap { $0.vehicleID == vehicle?.id ? $0 : nil }
        let pending = ChargingSessionStore.loadPending().flatMap { $0.vehicleID == vehicle?.id ? $0 : nil }
        return ChargingEntry(date: Date(), vehicle: vehicle, active: active, pending: pending, hasAnyVehicle: (snapshot?.vehicles.isEmpty == false))
    }
}

struct ChargingWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ChargingEntry

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .fuelLogWidgetBackground(family)
            // Tapping the body while a session exists opens the app straight
            // to finishing / logging it, as the Live Activity does.
            .widgetURL(entry.active != nil || entry.pending != nil ? ChargingSessionAttributes.finishURL : nil)
    }

    @ViewBuilder private var content: some View {
        if let vehicle = entry.vehicle, entry.canCharge {
            switch family {
            case .accessoryRectangular: rectangularView(vehicle)
            case .systemMedium: mediumView(vehicle)
            default: smallView(vehicle)
            }
        } else {
            emptyContent
        }
    }

    // MARK: Layouts

    private func smallView(_ vehicle: FuelLogWidgetVehicle) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            header(vehicle)
            Spacer(minLength: 0)
            status
            Spacer(minLength: 0)
            if family != .accessoryRectangular {
                actionButton(vehicle)
            }
        }
    }

    private func mediumView(_ vehicle: FuelLogWidgetVehicle) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                header(vehicle)
                Spacer(minLength: 0)
                status
                if let active = entry.active, let full = ChargingEstimate.fullDate(for: active), full > .now {
                    Text("Full by \(full, style: .time)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            actionButton(vehicle)
                .frame(maxWidth: 170)
        }
    }

    private func rectangularView(_ vehicle: FuelLogWidgetVehicle) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(vehicle.name, systemImage: "bolt.car.fill")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let active = entry.active {
                Text(timerInterval: active.startDate...Date.distantFuture, countsDown: false)
                    .font(.headline)
                    .monospacedDigit()
                Text(estimateText(active) ?? String(localized: "Charging"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if entry.pending != nil {
                Text("Charge ready to log").font(.headline)
            } else {
                Text("Not charging").font(.headline)
            }
        }
    }

    // MARK: Pieces

    private func header(_ vehicle: FuelLogWidgetVehicle) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "bolt.car.fill")
                .font(.footnote)
                .foregroundStyle(entry.active != nil ? .green : .secondary)
            Text(vehicle.name)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
        }
    }

    /// What the session is doing. Marked invalidatable so the text dims
    /// while a button tap is being applied.
    @ViewBuilder private var status: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let active = entry.active {
                Text("Charging")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
                Text(timerInterval: active.startDate...Date.distantFuture, countsDown: false)
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
                    .lineLimit(1)
                if let estimate = estimateText(active) {
                    Text(estimate)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else if entry.pending != nil {
                Text("Charge ready to log")
                    .font(.headline)
                Text("Tap to log it")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text("Not charging")
                    .font(.headline)
            }
        }
        .invalidatableContent()
    }

    /// "~5.1 kWh · 48%" from the charger power and elapsed time, when known.
    private func estimateText(_ session: ChargingSession) -> String? {
        let estimate = session.estimate()
        var parts: [String] = []
        if let kWh = estimate.kWh {
            parts.append("~\(kWh.formatted(.number.precision(.fractionLength(0...1)))) kWh")
        }
        if let soc = estimate.stateOfCharge {
            parts.append("\(Int(soc.rounded()))%")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func actionButton(_ vehicle: FuelLogWidgetVehicle) -> some View {
        if entry.active != nil {
            Button(intent: StopChargingIntent()) {
                buttonLabel("Stop", systemImage: "stop.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(.small)
        } else if entry.pending != nil {
            Link(destination: ChargingSessionAttributes.finishURL) {
                buttonLabel("Log Charge", systemImage: "square.and.pencil")
                    .font(.caption.weight(.semibold))
                    .padding(.vertical, 6)
                    .background(Color.green.opacity(0.2), in: Capsule())
            }
        } else {
            Button(intent: StartHomeChargingIntent(vehicleID: vehicle.id)) {
                buttonLabel("Start at Home", systemImage: "house.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
            .controlSize(.small)
        }
    }

    /// One line always: the small widget has no room for an icon plus
    /// "Start at Home", so there the icon goes and the text may shrink a little.
    private func buttonLabel(_ title: LocalizedStringKey, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .labelStyle(family == .systemSmall ? AnyLabelStyle(.titleOnly) : AnyLabelStyle(.titleAndIcon))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity)
    }
}

/// Type-erased label style so a view can pick one at runtime.
private struct AnyLabelStyle: LabelStyle {
    private let make: (Configuration) -> AnyView
    init<S: LabelStyle>(_ style: S) { make = { AnyView(style.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}

extension ChargingWidgetView {

    private var emptyContent: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "bolt.car.fill")
                .font(.title2)
                .foregroundStyle(.secondary)
            (entry.hasAnyVehicle ? Text("Choose a plug-in vehicle to use this widget.") : Text("Add a plug-in vehicle to see charging."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct ChargingWidget: Widget {
    static let kind = FuelLogWidgetSnapshot.chargingWidgetKind

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: VehicleSelectionIntent.self, provider: ChargingProvider()) { entry in
            ChargingWidgetView(entry: entry)
        }
        .configurationDisplayName("Charging")
        .description("Start or stop a home charging session and watch the live estimate.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}
