//
//  Complications.swift
//  Fuel Log Watch Widgets
//

import WidgetKit
import SwiftUI
import AppIntents
import FuelLogShared

// MARK: - Timeline

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WatchComplicationSnapshot?
    /// Set by the Service complication only; the summary and economy ones
    /// have nothing time-critical to say.
    var relevance: TimelineEntryRelevance? = nil
}

/// One entry from the latest snapshot, read as of the entry's date (see
/// `WatchComplicationSnapshot.current(at:)`). The app reloads the timelines
/// after every change; the hourly refresh catches a new month starting or a
/// dated service coming due while the app isn't running.
struct SnapshotProvider: TimelineProvider {
    /// Which complication this provider feeds. Only the Service one reports
    /// Smart Stack relevance, so a due service doesn't float all three up.
    var reportsServiceRelevance = false

    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: .now, snapshot: context.isPreview ? (WatchComplicationSnapshot.load() ?? .sample) : WatchComplicationSnapshot.load()?.current()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let snapshot = WatchComplicationSnapshot.load()?.current()
        var entry = SnapshotEntry(date: .now, snapshot: snapshot)
        if reportsServiceRelevance, let snapshot {
            if snapshot.serviceIsDue {
                entry.relevance = TimelineEntryRelevance(score: 80, duration: 24 * 3600)
            } else if let due = snapshot.serviceDueDate, due.timeIntervalSinceNow < 7 * 24 * 3600 {
                entry.relevance = TimelineEntryRelevance(score: 40, duration: 24 * 3600)
            }
        }
        completion(Timeline(entries: [entry], policy: .after(WidgetRefresh.capped(.now.addingTimeInterval(3600)))))
    }

    /// Contextual clues for the watch Smart Stack: a due service is relevant
    /// now, a dated one on its day.
    func relevance() async -> WidgetRelevance<Void> {
        guard reportsServiceRelevance, let snapshot = WatchComplicationSnapshot.load()?.current() else { return WidgetRelevance([]) }
        let now = Date()
        if snapshot.serviceIsDue {
            return WidgetRelevance([WidgetRelevanceAttribute(context: .date(range: now...now.addingTimeInterval(7 * 24 * 3600), kind: .scheduled))])
        }
        if let due = snapshot.serviceDueDate, due > now {
            return WidgetRelevance([WidgetRelevanceAttribute(context: .date(due, kind: .scheduled))])
        }
        return WidgetRelevance([])
    }
}

extension WatchComplicationSnapshot {
    static let sample = WatchComplicationSnapshot(
        vehicleName: "Prius Prime",
        currencyCode: "USD",
        isElectric: false,
        efficiency: 53.5,
        efficiencyUnit: "MPG",
        recentEfficiencies: [48.2, 51.0, 55.4, 53.1, 56.8],
        monthSpend: 187,
        serviceName: "Oil Change",
        serviceRemainingDistance: 1_150,
        distanceUnit: "mi",
        serviceDueDate: nil,
        serviceIsDue: false,
        serviceProgress: 0.77
    )

    var monthSpendText: String {
        monthSpend.formatted(.currency(code: currencyCode).precision(.fractionLength(0)))
    }

    var efficiencyText: String? {
        efficiency?.formatted(.number.precision(.fractionLength(1)))
    }

    /// "Oil in 1,150 mi", "Oil due now", "Oil Mar 2027".
    var serviceLine: String? {
        guard let name = serviceName else { return nil }
        let short = name.split(separator: " ").first.map(String.init) ?? name
        if serviceIsDue { return String(localized: "\(short) due now") }
        if let remaining = serviceRemainingDistance {
            return String(localized: "\(short) in \(remaining.formatted(.number.precision(.fractionLength(0)))) \(distanceUnit)")
        }
        if let due = serviceDueDate {
            return "\(short) \(due.formatted(.dateTime.month(.abbreviated).year()))"
        }
        return nil
    }
}

/// Shown until the watch app has run once and written a snapshot.
private struct OpenAppLabel: View {
    var body: some View {
        Label("Open Fuel Log", systemImage: "fuelpump.fill")
            .font(.caption2)
    }
}

// MARK: - Summary (rectangular, inline)

struct SummaryComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FuelLogSummary", provider: SnapshotProvider()) { entry in
            SummaryView(snapshot: entry.snapshot)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Fuel Log")
        .description("This month's spend and the next service.")
        .supportedFamilies([.accessoryRectangular, .accessoryInline])
    }
}

struct SummaryView: View {
    let snapshot: WatchComplicationSnapshot?
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let snapshot {
            switch family {
            case .accessoryInline:
                if let efficiency = snapshot.efficiencyText {
                    Text("\(efficiency) \(snapshot.efficiencyUnit) · \(snapshot.monthSpendText)")
                } else {
                    Text("\(snapshot.monthSpendText) this month")
                }
            default:
                VStack(alignment: .leading, spacing: 1) {
                    Text(snapshot.vehicleName.uppercased())
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.blue)
                        .widgetAccentable()
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        Image(systemName: snapshot.isElectric ? "bolt.fill" : "fuelpump.fill")
                            .foregroundStyle(.blue)
                            .widgetAccentable()
                        Text("\(snapshot.monthSpendText) this month")
                            .font(.headline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    if let line = snapshot.serviceLine {
                        Text(line)
                            .font(.caption)
                            .foregroundStyle(snapshot.serviceIsDue ? .red : .orange)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            OpenAppLabel()
        }
    }
}

// MARK: - Economy (circular, corner)

struct EconomyComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FuelLogEconomy", provider: SnapshotProvider()) { entry in
            EconomyView(snapshot: entry.snapshot)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Fuel Economy")
        .description("Your average, against your recent best and worst tanks.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner])
    }
}

struct EconomyView: View {
    let snapshot: WatchComplicationSnapshot?
    @Environment(\.widgetFamily) private var family

    /// Worst to best of the recent tanks, so the needle shows where the
    /// average sits. L/100 km is "lower is better", which the gauge ignores:
    /// it shows position in the range, not good or bad.
    private func range(_ snapshot: WatchComplicationSnapshot, value: Double) -> ClosedRange<Double> {
        let low = min(snapshot.recentEfficiencies.min() ?? value, value) * 0.95
        let high = max(snapshot.recentEfficiencies.max() ?? value, value) * 1.05
        return low < high ? low...high : (value * 0.9)...(value * 1.1 + 0.1)
    }

    var body: some View {
        if let snapshot, let value = snapshot.efficiency, let text = snapshot.efficiencyText {
            switch family {
            case .accessoryCorner:
                Text(text)
                    .font(.title3.weight(.semibold))
                    .widgetCurvesContent()
                    .widgetLabel {
                        Gauge(value: value, in: range(snapshot, value: value)) {
                            Text(snapshot.efficiencyUnit)
                        }
                        .tint(.blue)
                    }
            default:
                Gauge(value: value, in: range(snapshot, value: value)) {
                    Text(snapshot.efficiencyUnit)
                } currentValueLabel: {
                    Text(text)
                }
                .gaugeStyle(.accessoryCircular)
                .tint(.blue)
            }
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "fuelpump.fill")
            }
            .accessibilityLabel("Fuel economy not available yet")
        }
    }
}

// MARK: - Service (circular, corner)

struct ServiceComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FuelLogService", provider: SnapshotProvider(reportsServiceRelevance: true)) { entry in
            ServiceGaugeView(snapshot: entry.snapshot)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Next Service")
        .description("How close the next service is.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner])
    }
}

struct ServiceGaugeView: View {
    let snapshot: WatchComplicationSnapshot?
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let snapshot, let progress = snapshot.serviceProgress, let label = snapshot.serviceShortName {
            let tint: Color = snapshot.serviceIsDue ? .red : .orange
            switch family {
            case .accessoryCorner:
                Image(systemName: "wrench.and.screwdriver.fill")
                    .font(.title3)
                    .widgetLabel {
                        Gauge(value: progress) {
                            Text(label)
                        }
                        .tint(tint)
                    }
                    .accessibilityLabel(snapshot.serviceLine ?? label)
            default:
                Gauge(value: progress) {
                    Image(systemName: "wrench.and.screwdriver.fill")
                } currentValueLabel: {
                    Text(label)
                        .font(.system(.caption, design: .rounded, weight: .bold))
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(tint)
                .accessibilityLabel(snapshot.serviceLine ?? label)
            }
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "wrench.and.screwdriver")
            }
            .accessibilityLabel("No service schedule")
        }
    }
}

// MARK: - Charging (circular)

struct ChargingEntry: TimelineEntry {
    let date: Date
    let session: ChargingSession?

    /// A running session is the most relevant thing the app can show.
    var relevance: TimelineEntryRelevance? {
        guard let session else { return nil }
        let end = ChargingEstimate.fullDate(for: session) ?? date.addingTimeInterval(2 * 3600)
        return TimelineEntryRelevance(score: 100, duration: max(5 * 60, end.timeIntervalSince(date)))
    }
}

/// While charging, an entry every five minutes until full (or two hours),
/// so the ring fills without the app running.
struct ChargingProvider: TimelineProvider {
    func placeholder(in context: Context) -> ChargingEntry { ChargingEntry(date: .now, session: nil) }

    func getSnapshot(in context: Context, completion: @escaping (ChargingEntry) -> Void) {
        completion(ChargingEntry(date: .now, session: ChargingSessionStore.loadActive()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ChargingEntry>) -> Void) {
        guard let session = ChargingSessionStore.loadActive() else {
            completion(Timeline(entries: [ChargingEntry(date: .now, session: nil)], policy: .never))
            return
        }
        let end = min(ChargingEstimate.fullDate(for: session) ?? .distantFuture, .now.addingTimeInterval(2 * 3600))
        var entries: [ChargingEntry] = []
        var date = Date.now
        while date <= end {
            entries.append(ChargingEntry(date: date, session: session))
            date.addTimeInterval(5 * 60)
        }
        entries.append(ChargingEntry(date: end, session: session))
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    /// Contextual clue for the Smart Stack: relevant from plug-in until the
    /// estimated full charge (or two hours).
    func relevance() async -> WidgetRelevance<Void> {
        guard let session = ChargingSessionStore.loadActive() else { return WidgetRelevance([]) }
        let end = ChargingEstimate.fullDate(for: session) ?? session.startDate.addingTimeInterval(2 * 3600)
        return WidgetRelevance([WidgetRelevanceAttribute(context: .date(range: session.startDate...max(end, Date().addingTimeInterval(5 * 60)), kind: .scheduled))])
    }
}

struct ChargingComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FuelLogCharging", provider: ChargingProvider()) { entry in
            ChargingGaugeView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Charging")
        .description("Battery level while a charging session runs on your watch.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct ChargingGaugeView: View {
    let entry: ChargingEntry

    var body: some View {
        if let session = entry.session {
            let estimate = session.estimate(at: entry.date)
            if let soc = estimate.stateOfCharge {
                Gauge(value: soc, in: 0...100) {
                    Image(systemName: "bolt.fill")
                } currentValueLabel: {
                    Text("\(Int(soc.rounded()))")
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(.green)
                .accessibilityLabel("Charging, \(Int(soc.rounded())) percent")
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Image(systemName: "bolt.fill")
                            .foregroundStyle(.green)
                        Text(session.startDate, style: .timer)
                            .font(.caption2)
                            .monospacedDigit()
                            .multilineTextAlignment(.center)
                    }
                }
                .accessibilityLabel("Charging")
            }
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "bolt.slash")
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel("Not charging")
        }
    }
}

// MARK: - Previews

#Preview("Summary", as: .accessoryRectangular) {
    SummaryComplication()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}

#Preview("Economy", as: .accessoryCircular) {
    EconomyComplication()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}

#Preview("Service", as: .accessoryCircular) {
    ServiceComplication()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}

#Preview("Charging", as: .accessoryCircular) {
    ChargingComplication()
} timeline: {
    ChargingEntry(date: .now, session: ChargingSession(vehicleID: UUID(), vehicleName: "Model 3", currencyRaw: "USD", chargerTypeRaw: "Home", startDate: .now.addingTimeInterval(-3600), powerKW: 7.2, startSoC: 40, batteryCapacityKWh: 75, pricePerKWh: 0.18))
}

#Preview("Inline", as: .accessoryInline) {
    SummaryComplication()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}
