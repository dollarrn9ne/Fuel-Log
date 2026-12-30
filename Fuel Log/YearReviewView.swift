//
//  YearReviewView.swift
//  Fuel Log
//
//  One vehicle's year: distance, spending, economy and the stops behind it,
//  next to any other year. The summary can be shared as a picture.
//

import SwiftUI
import Charts
import MapKit
import FuelLogShared

/// The figures for one vehicle over a year or the part of one being compared.
struct YearReview {
    let interval: DateInterval
    let spend: FuelSpendSummary
    let serviceCost: Double
    let otherCost: Double
    let distance: Double?
    let efficiency: Double?
    /// Spending per month, January (or the calendar's first month) first.
    let monthlyCosts: [Double]
    let topStation: (name: String, visits: Int)?
    let cheapestFill: FillUp?
    /// The year's places, one pin for each however often it was visited.
    let mapEvents: [VehicleEvent]
    /// Fill-ups and services that have no place to show.
    let stopsWithoutLocation: Int

    var total: Double { spend.totalCost + serviceCost + otherCost }
    var hasData: Bool { spend.entryCount > 0 || serviceCost > 0 || otherCost > 0 }
    /// Average paid per gallon or liter, in liquid (or hydrogen) fuel only.
    let averagePrice: Double?
    /// Fuel in the vehicle's own unit; a second tank sold by weight can't be added.
    let fuelVolume: Double

    init(vehicle: Vehicle, interval: DateInterval, includesServices: Bool, now: Date = .now, calendar: Calendar = .current) {
        self.interval = interval
        spend = FuelSpendSummary(vehicle: vehicle, interval: interval)
        let fills = (vehicle.fillUps ?? []).filter { interval.containsExclusive($0.date) }
        let services = includesServices ? (vehicle.services ?? []).filter { interval.containsExclusive($0.date) } : []
        serviceCost = services.reduce(0) { $0 + $1.cost }
        otherCost = vehicle.expenseCost(in: interval, now: now)

        let stops = (fills.map(VehicleEvent.fillUp) + services.map(VehicleEvent.service)).sorted { $0.date > $1.date }
        let placed = stops.filter { ($0.coordinate?.latitude ?? 0) != 0 || ($0.coordinate?.longitude ?? 0) != 0 }
        var seen = Set<String>()
        mapEvents = placed.filter { event in
            guard let place = event.coordinate else { return false }
            return seen.insert("\(event.icon)|\(place.latitude)|\(place.longitude)").inserted
        }
        stopsWithoutLocation = stops.count - placed.count
        distance = vehicle.distanceDriven(in: interval)
        efficiency = vehicle.averageEfficiency(forGradeNamed: nil, in: interval)

        let payments = fills.map { ($0.date, $0.totalCost) } + services.map { ($0.date, $0.cost) }
            + (vehicle.expenses ?? []).flatMap { expense in expense.paymentDates(in: interval, now: now).map { ($0, expense.amount) } }
        var months: [Double] = []
        var start = interval.start
        while start < interval.end, months.count < 13, let next = calendar.date(byAdding: .month, value: 1, to: start) {
            let month = DateInterval(start: start, end: min(next, interval.end))
            months.append(payments.filter { month.containsExclusive($0.0) }.reduce(0) { $0 + $1.1 })
            start = next
        }
        monthlyCosts = months

        let ownFuel = fills.filter { $0.unit.energyKind == vehicle.fuelUnit.energyKind && $0.unit != .kwh }
        fuelVolume = ownFuel.reduce(0) { $0 + $1.volume(in: vehicle.fuelUnit) }
        averagePrice = fuelVolume > 0 ? ownFuel.reduce(0) { $0 + $1.totalCost } / fuelVolume : nil

        let names = Dictionary(grouping: fills.compactMap { $0.location?.name }.filter { !$0.isEmpty }, by: { $0 })
        topStation = names.max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }.map { ($0.key, $0.value.count) }
        cheapestFill = fills.filter { $0.unit.energyKind == vehicle.fuelUnit.energyKind && $0.pricePerUnit > 0 }.min { $0.pricePerUnit(in: vehicle.fuelUnit) < $1.pricePerUnit(in: vehicle.fuelUnit) }
    }

    /// Whole years with any activity, newest first, always including this one.
    static func years(for vehicle: Vehicle, now: Date = .now, calendar: Calendar = .current) -> [DateInterval] {
        let dates = (vehicle.fillUps ?? []).map(\.date) + (vehicle.services ?? []).map(\.date) + (vehicle.expenses ?? []).flatMap { $0.paymentDates(now: now) }
        let starts = Set((dates + [now]).compactMap { calendar.dateInterval(of: .year, for: $0)?.start }).filter { $0 <= now }
        return starts.sorted(by: >).compactMap { calendar.dateInterval(of: .year, for: $0) }
    }

    /// `year`, cut at the same day as `reference` when that one is still
    /// running: half of this year against all of last year says nothing.
    static func comparable(_ year: DateInterval, to reference: DateInterval, now: Date = .now, calendar: Calendar = .current) -> DateInterval {
        guard reference.containsExclusive(now), year.start < reference.start,
              let elapsed = calendar.dateComponents([.day], from: reference.start, to: now).day,
              let end = calendar.date(byAdding: .day, value: elapsed + 1, to: year.start) else { return year }
        return DateInterval(start: year.start, end: min(end, year.end))
    }
}

struct YearReviewView: View {
    @ObservedObject var vehicle: Vehicle
    /// The year to open with, by its first day; this one unless given.
    var startsWith: Date? = nil
    @AppStorage(ServiceLogging.storageKey) private var serviceLoggingEnabled: Bool = true
    @State private var yearStart: Date?
    @State private var otherStart: Date?
    @State private var sharePicture: Image?
    @State private var mapPosition: MapCameraPosition = .automatic
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    private func name(_ year: DateInterval) -> String { year.start.formatted(.dateTime.year()) }

    var body: some View {
        let years = YearReview.years(for: vehicle)
        let year = years.first { $0.start == yearStart ?? startsWith } ?? years.first
        if let year {
            let others = years.filter { $0.start != year.start }
            // The year before, unless another one was picked.
            let other = others.first { $0.start == otherStart } ?? others.first { $0.start < year.start } ?? others.first
            content(year: year, other: other, years: years, others: others)
        }
    }

    private func content(year: DateInterval, other: DateInterval?, years: [DateInterval], others: [DateInterval]) -> some View {
        let review = YearReview(vehicle: vehicle, interval: year, includesServices: serviceLoggingEnabled)
        let comparedInterval = other.map { YearReview.comparable($0, to: year) }
        let compared = comparedInterval.map { YearReview(vehicle: vehicle, interval: $0, includesServices: serviceLoggingEnabled) }
        let isPartial = other != nil && comparedInterval != other

        return List {
            Section {
                Picker("Year", selection: Binding(get: { year.start }, set: { yearStart = $0 })) {
                    ForEach(years, id: \.start) { Text(verbatim: name($0)).tag($0.start) }
                }
                YearReviewCard(review: review, vehicle: vehicle, yearName: name(year))
                    .listRowInsets(EdgeInsets())
            }

            if !review.mapEvents.isEmpty {
                Section {
                    FlightPathMap(events: review.mapEvents, showLines: false, mapStyle: .standard, bottomPadding: 0, selectedItemID: .constant(nil), position: $mapPosition,
                                  minDistance: 1500, reservesRoomForAnnotationLabels: true, clustersNearbyStops: true)
                        // A year of its own, so the map frames that year's places.
                        .id(year.start)
                        .frame(height: 300)
                        .listRowInsets(EdgeInsets())
                } footer: {
                    if review.stopsWithoutLocation > 0 {
                        Text("\(review.stopsWithoutLocation) stops have no saved location, so they aren't on the map.")
                    }
                }
            }

            if review.hasData {
                Section("Highlights") { highlights(review) }
            }

            if let other, let compared {
                Section {
                    Picker("Compare With", selection: Binding(get: { other.start }, set: { otherStart = $0 })) {
                        ForEach(others, id: \.start) { Text(verbatim: name($0)).tag($0.start) }
                    }
                    monthsChart(review, compared, names: (name(year), name(other)))
                    ForEach(comparisons(review, compared)) { ComparisonRow(comparison: $0, names: (name(year), name(other))) }
                } header: {
                    Text("Year Over Year")
                } footer: {
                    if isPartial {
                        Text("\(name(other)) is counted up to the same day of the year.")
                    }
                }
            }
        }
        .formTitle(Text("Year in Review"))
        .onChange(of: year.start) { mapPosition = .automatic }
        .toolbar {
            if review.hasData, let sharePicture {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: sharePicture, preview: SharePreview(Text(verbatim: "\(vehicle.name) \(name(year))"), image: sharePicture))
                }
            }
        }
        .task(id: ShareKey(year: year.start, total: review.total, dark: colorScheme == .dark)) {
            let card = YearReviewCard(review: review, vehicle: vehicle, yearName: name(year), isShared: true)
                .frame(width: 390)
                // The picture is the same for everyone who receives it.
                .environment(\.dynamicTypeSize, .large)
                .background(Color(.systemBackground))
                .environment(\.colorScheme, colorScheme)
            let renderer = ImageRenderer(content: card)
            renderer.scale = max(displayScale, 2)
            sharePicture = renderer.uiImage.map(Image.init(uiImage:))
        }
    }

    private struct ShareKey: Equatable { let year: Date, total: Double, dark: Bool }

    // MARK: Highlights

    @ViewBuilder
    private func highlights(_ review: YearReview) -> some View {
        if let station = review.topStation {
            LabeledContent("Most Visited", value: "\(station.name) (\(station.visits.formatted()))")
        }
        if let fill = review.cheapestFill {
            LabeledContent("Best Price") {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(verbatim: "\(fill.pricePerUnit(in: vehicle.fuelUnit).formatted(.currency(code: vehicle.currencyRaw))) / \(vehicle.fuelUnit.abbreviation)")
                    Text(fill.date.formatted(date: .abbreviated, time: .omitted)).font(.caption)
                }
            }
        }
        if let dearest = review.monthlyCosts.indices.max(by: { review.monthlyCosts[$0] < review.monthlyCosts[$1] }), review.monthlyCosts[dearest] > 0,
           let month = Calendar.current.date(byAdding: .month, value: dearest, to: review.interval.start) {
            LabeledContent("Most Expensive Month") {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(month.formatted(.dateTime.month(.wide)))
                    Text(review.monthlyCosts[dearest].formatted(.currency(code: vehicle.currencyRaw))).font(.caption)
                }
            }
        }
    }

    // MARK: Comparison

    struct Comparison: Identifiable {
        let title: String
        let value: Double?
        let other: Double?
        let format: (Double) -> String
        var id: String { title }
        /// Change against the other year, when both years have the figure.
        var change: Double? {
            guard let value, let other, other > 0 else { return nil }
            return value / other - 1
        }
    }

    private func comparisons(_ a: YearReview, _ b: YearReview) -> [Comparison] {
        let money: (Double) -> String = { $0.formatted(.currency(code: vehicle.currencyRaw)) }
        func cost(_ value: Double) -> Double? { value > 0 ? value : nil }
        return [
            Comparison(title: String(localized: "Total Cost"), value: cost(a.total), other: cost(b.total), format: money),
            Comparison(title: String(localized: "Distance"), value: a.distance, other: b.distance, format: { vehicle.odometerUnit.text(for: $0) }),
            Comparison(title: String(localized: "Fuel"), value: cost(a.spend.fuelCost), other: cost(b.spend.fuelCost), format: money),
            Comparison(title: String(localized: "Charging"), value: cost(a.spend.chargeCost), other: cost(b.spend.chargeCost), format: money),
            Comparison(title: String(localized: "Service"), value: cost(a.serviceCost), other: cost(b.serviceCost), format: money),
            Comparison(title: String(localized: "Expenses"), value: cost(a.otherCost), other: cost(b.otherCost), format: money),
            Comparison(title: String(localized: "Average Price"), value: a.averagePrice, other: b.averagePrice, format: money),
            Comparison(title: String(localized: "Economy"), value: a.efficiency, other: b.efficiency, format: { "\($0.formatted(.number.precision(.fractionLength(1)))) \(vehicle.efficiencyUnit.displayName)" }),
        ].filter { $0.value != nil || $0.other != nil }
    }

    private struct MonthCost: Identifiable {
        let month: Date
        let year: String
        let cost: Double
        var id: String { "\(year)|\(month.timeIntervalSince1970)" }
    }

    /// Both years on one January-to-December axis, side by side per month.
    private func monthsChart(_ a: YearReview, _ b: YearReview, names: (String, String)) -> some View {
        let calendar = Calendar.current
        func points(_ review: YearReview, _ year: String) -> [MonthCost] {
            review.monthlyCosts.enumerated().compactMap { index, cost in
                calendar.date(byAdding: .month, value: index, to: a.interval.start).map { MonthCost(month: $0, year: year, cost: cost) }
            }
        }
        return Chart(points(b, names.1) + points(a, names.0)) { point in
            BarMark(x: .value("Month", point.month, unit: .month), y: .value("Cost", point.cost))
                .foregroundStyle(by: .value("Year", point.year))
                .position(by: .value("Year", point.year))
                .accessibilityLabel(Text(verbatim: "\(point.month.formatted(.dateTime.month(.wide))) \(point.year)"))
                .accessibilityValue(point.cost.formatted(.currency(code: vehicle.currencyRaw)))
        }
        .chartForegroundStyleScale([names.1: Color.secondary.opacity(0.5), names.0: Color.accentColor])
        .chartXAxis { AxisMarks(values: .stride(by: .month)) { _ in AxisValueLabel(format: .dateTime.month(.narrow), centered: true) } }
        .frame(height: 180)
        .padding(.vertical, 8)
    }
}

private struct ComparisonRow: View {
    let comparison: YearReviewView.Comparison
    let names: (String, String)
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        layout {
            Text(comparison.title)
            if !stacked { Spacer(minLength: 12) }
            VStack(alignment: stacked ? .leading : .trailing, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    // No colour: more miles or a higher bill is neither good
                    // nor bad by itself.
                    if let change = comparison.change, abs(change) >= 0.005 {
                        HStack(spacing: 3) {
                            Image(systemName: change > 0 ? "arrow.up" : "arrow.down")
                            Text(verbatim: abs(change).formatted(.percent.precision(.fractionLength(0))))
                        }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .fixedSize()
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(change > 0 ? Text("Up \(change.formatted(.percent.precision(.fractionLength(0))))") : Text("Down \((-change).formatted(.percent.precision(.fractionLength(0))))"))
                    }
                    Text(verbatim: comparison.value.map(comparison.format) ?? "–").monospacedDigit()
                }
                Text(verbatim: "\(names.1): \(comparison.other.map(comparison.format) ?? "–")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The year at a glance. Also what the share button sends, so it stands on
/// its own and names no places, plates or amounts per station.
private struct YearReviewCard: View {
    let review: YearReview
    let vehicle: Vehicle
    let yearName: String
    var isShared = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: vehicle.name).font(.headline)
                Spacer()
                Text(verbatim: yearName).font(.headline).foregroundStyle(.secondary)
            }
            if review.hasData {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: review.distance.map { vehicle.odometerUnit.text(for: $0) } ?? review.total.formatted(.currency(code: vehicle.currencyRaw)))
                        .font(.largeTitle.weight(.bold))
                        .monospacedDigit()
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    if review.distance != nil {
                        Text("\(review.total.formatted(.currency(code: vehicle.currencyRaw))) spent")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .topLeading), count: typeSize.isAccessibilitySize ? 1 : 2), alignment: .leading, spacing: 12) {
                    if review.spend.fillUpCount > 0 {
                        stat("Fill-Ups", review.spend.fillUpCount.formatted())
                        stat("Fuel", vehicle.fuelUnit.text(for: review.fuelVolume, digits: 0...0))
                    }
                    if review.spend.chargeCount > 0 {
                        stat("Charges", review.spend.chargeCount.formatted())
                        stat("Energy", FuelUnit.kwh.text(for: review.spend.energyKWh, digits: 0...0))
                    }
                    if let efficiency = review.efficiency {
                        stat("Economy", "\(efficiency.formatted(.number.precision(.fractionLength(1)))) \(vehicle.efficiencyUnit.displayName)")
                    }
                    if let price = review.averagePrice {
                        stat("Average Price", price.formatted(.currency(code: vehicle.currencyRaw)))
                    }
                }
            } else {
                Text("Nothing logged this year yet.").foregroundStyle(.secondary)
            }
            if isShared {
                // The app's name isn't translated.
                Label { Text(verbatim: "Fuel Log") } icon: { Image(systemName: "fuelpump.fill") }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func stat(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(verbatim: value).font(.headline).monospacedDigit()
        }
    }
}
