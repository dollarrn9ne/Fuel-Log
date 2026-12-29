import SwiftUI
import Charts
import CoreData
import FuelLogShared

struct VehicleChartsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ObservedObject var vehicle: Vehicle
    /// Duo's left pane of Split View: the close button there is the same X icon
    /// the right pane gets (in the reserved trailing column), instead of the text
    /// "Close", kept at the leading edge where this pane's other controls are.
    var closeAsIcon: Bool = false
    
    @State private var timeframe: ChartTimeframe = .sixMonths
    @State private var scrollPosition: Date = Date()
    @State private var customStart: Date = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    @State private var customEnd: Date = Date()
    
    enum ChartTimeframe: String, CaseIterable, Identifiable {
        case oneMonth = "1M"
        case sixMonths = "6M"
        case year = "1Y"
        case twoYears = "2Y"
        case all = "All"
        case custom = "Custom"
        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .all: return String(localized: "All")
            case .custom: return String(localized: "Custom")
            case .oneMonth: return String(localized: "1M", comment: "Chart range button: one month, as short as possible")
            case .sixMonths: return String(localized: "6M", comment: "Chart range button: six months, as short as possible")
            case .year: return String(localized: "1Y", comment: "Chart range button: one year, as short as possible")
            case .twoYears: return String(localized: "2Y", comment: "Chart range button: two years, as short as possible")
            }
        }
    }
    
    var filteredFills: [FillUp] {
        let sorted = (vehicle.fillUps ?? []).sorted { $0.date < $1.date }
        let now = Date()
        let cal = Calendar.current
        switch timeframe {
        case .oneMonth:
            guard let d = cal.date(byAdding: .month, value: -1, to: now) else { return sorted }
            return sorted.filter { $0.date >= d }
        case .sixMonths:
            guard let d = cal.date(byAdding: .month, value: -6, to: now) else { return sorted }
            return sorted.filter { $0.date >= d }
        case .year:
            guard let d = cal.date(byAdding: .year, value: -1, to: now) else { return sorted }
            return sorted.filter { $0.date >= d }
        case .twoYears:
            guard let d = cal.date(byAdding: .year, value: -2, to: now) else { return sorted }
            return sorted.filter { $0.date >= d }
        case .all:
            return sorted
        case .custom:
            return sorted.filter { $0.date >= customStart && $0.date <= customEnd }
        }
    }
    
    var efficiencyData: [(date: Date, value: Double)] {
        // Same full-tank-to-full-tank segments as the dashboard average (see
        // Vehicle.segmentEfficiencies) - per-point values used to measure only
        // from the previous fill-up, which was wrong after a partial fill.
        let efficiencies = vehicle.segmentEfficiencies()
        return filteredFills.compactMap { f in
            efficiencies[f.id].map { (f.date, $0) }
        }
    }
    
    var totalCost: Double { filteredFills.reduce(0) { $0 + $1.totalCost } }
    /// Fill-ups in the vehicle's own unit: for a plug-in, the petrol stops
    /// without the kWh charges, so volume and price per unit stay in one unit.
    var fuelFills: [FillUp] { filteredFills.filter { $0.unit.energyKind == vehicle.fuelUnit.energyKind } }
    var totalVolume: Double { fuelFills.reduce(0) { $0 + $1.volume(in: vehicle.fuelUnit) } }
    var totalDistance: Double {
        let odos = filteredFills.compactMap(\.odometer)
        guard let minOdo = odos.min(), let maxOdo = odos.max(), maxOdo > minOdo else { return 0 }
        return maxOdo - minOdo
    }
    var avgPrice: Double {
        let fuelCost = fuelFills.reduce(0) { $0 + $1.totalCost }
        return totalVolume > 0 ? fuelCost / totalVolume : 0
    }
    var avgEff: Double? {
        // Accumulate full-tank segments (rolling partial fills into the next full
        // tank) so this matches Vehicle.averageEfficiency / the dashboard value.
        // The earliest fill only "opens" a window; its fuel isn't attributed to
        // any measured distance, which is why a plain (maxOdo-minOdo)/totalVolume
        // under-reports economy.
        let sorted = filteredFills.sorted { $0.date < $1.date }
        // Same rule as the model: only fills of the kind the unit measures
        // (a hydrogen unit must not pick up old litre or gallon fills).
        let measuredKind = vehicle.efficiencyUnit.energyKind
        var dist: Double = 0, vol: Double = 0
        var lastFullOdo: Double? = nil
        var previous: FillUp? = nil
        var volumeSinceLastFull: Double = 0
        for fill in sorted {
            if fill.startsNewMeasurement(after: previous, measuring: measuredKind) { lastFullOdo = nil; volumeSinceLastFull = 0 }
            if fill.unit != .kwh { previous = fill }
            if fill.unit.energyKind != measuredKind { continue }
            // A log without a reading can't end a stretch, but its fuel was
            // burned on it, so it counts toward the next one that does.
            volumeSinceLastFull += fill.volume(in: vehicle.fuelUnit)
            guard let odo = fill.odometer else { continue }
            if fill.isFullTank {
                if let prevOdo = lastFullOdo, odo > prevOdo {
                    dist += (odo - prevOdo)
                    vol += volumeSinceLastFull
                }
                lastFullOdo = odo
                volumeSinceLastFull = 0
            }
        }
        guard vol > 0, dist > 0 else { return nil }
        return EfficiencyConverter.convert(distance: dist, odometerUnit: vehicle.odometerUnit, volume: vol, fuelUnit: vehicle.fuelUnit, to: vehicle.efficiencyUnit)
    }
    var days: Double {
        guard let first = filteredFills.first?.date, let last = filteredFills.last?.date, last > first else { return 1 }
        return max(1, last.timeIntervalSince(first) / 86400)
    }
    var costPerDay: Double { totalCost / days }
    var distPerDay: Double { totalDistance / days }
    
    var visibleDomain: TimeInterval {
        switch timeframe {
        case .oneMonth: return 3600 * 24 * 30
        case .sixMonths: return 3600 * 24 * 180
        case .year: return 3600 * 24 * 180 // When viewing large timespans, scroll chunks
        case .twoYears: return 3600 * 24 * 365
        case .all: return 3600 * 24 * 365
        case .custom: return max(3600 * 24, customEnd.timeIntervalSince(customStart))
        }
    }

    /// The visible window actually applied to the chart. When the data spans less
    /// than `visibleDomain` (the common case), we shrink the window to the data
    /// span so the points fill the width instead of clustering into a thin sliver
    /// on the left. When the data spans more, we keep the timeframe window and let
    /// the chart scroll.
    var effectiveVisibleDomain: TimeInterval {
        guard let first = filteredFills.first?.date, let last = filteredFills.last?.date, last > first else {
            return visibleDomain
        }
        let span = last.timeIntervalSince(first)
        let paddedSpan = span * 1.15 // a little breathing room on each edge
        return min(visibleDomain, max(paddedSpan, 3600 * 24))
    }

    /// Time kept free before the first and after the last fill-up, so their
    /// points aren't cut in half by the chart's edge.
    private var edgeRoom: TimeInterval { effectiveVisibleDomain * 0.03 }

    /// One range for both charts, so their months line up.
    private var chartDomain: ClosedRange<Date> {
        guard let first = filteredFills.first?.date, let last = filteredFills.last?.date else { return Date.now...Date.now.addingTimeInterval(86400) }
        return first.addingTimeInterval(-edgeRoom)...last.addingTimeInterval(trailingRoom)
    }

    /// Room after the last fill-up: at least enough for its month's label,
    /// which starts at the first of the month and was cut off at the edge.
    private var trailingRoom: TimeInterval {
        guard let last = filteredFills.last?.date,
              let monthStart = Calendar.current.dateInterval(of: .month, for: last)?.start else { return edgeRoom }
        let labelTime = effectiveVisibleDomain * Double(monthLabelWidth / plotWidth)
        return max(edgeRoom, monthStart.addingTimeInterval(labelTime).timeIntervalSince(last))
    }

    /// The length of time on screen: everything when it fits or nearly does,
    /// so a six-month range doesn't open a few points short of its first
    /// fill-up; otherwise a window that scrolls.
    private var windowLength: TimeInterval {
        let whole = chartDomain.upperBound.timeIntervalSince(chartDomain.lowerBound)
        return whole <= visibleDomain * 1.25 ? whole : effectiveVisibleDomain
    }

    /// Width of the longest month label in this language and calendar.
    private var monthLabelWidth: CGFloat {
        let font = UIFont.preferredFont(forTextStyle: .caption2)
        let newest = filteredFills.last?.date ?? .now
        let widths = (0..<12).compactMap { Calendar.current.date(byAdding: .month, value: -$0, to: newest) }
            .map { ($0.formatted(monthLabelFormat) as NSString).size(withAttributes: [.font: font]).width }
        return ((widths.max() ?? 40) + 12).rounded(.up)
    }

    @State private var chartsWidth: CGFloat = 360
    private var plotWidth: CGFloat { max(chartsWidth - valueLabelWidth - 12, 120) }

    /// Months that get a label: every one that fits, else every second or
    /// third, counted back from the newest.
    private var labelledMonths: [Date] {
        let calendar = Calendar.current
        guard let newest = (filteredFills.last?.date).flatMap({ calendar.dateInterval(of: .month, for: $0)?.start }) else { return [] }
        let monthsInView = windowLength / (86400 * 30)
        let step = max(1, Int((monthsInView / Double(max(plotWidth / monthLabelWidth, 1))).rounded(.up)))
        var months: [Date] = []
        var month = newest
        while month >= chartDomain.lowerBound, months.count < 600 {
            months.append(month)
            guard let previous = calendar.date(byAdding: .month, value: -step, to: month) else { break }
            month = previous
        }
        return months
    }

    /// Both charts give their value labels the width of the widest one, so the
    /// plots are equally wide and the months above and below line up.
    private var valueLabelWidth: CGFloat {
        let font = UIFont.preferredFont(forTextStyle: .caption2)
        let topPrice = ((filteredFills.map { $0.pricePerUnit(in: vehicle.fuelUnit) }.max() ?? 0) * 1.3).rounded(.up)
        let topEfficiency = ((efficiencyData.map(\.value).max() ?? 0) * 1.3).rounded(.up)
        let labels = [topPrice.formatted(.currency(code: vehicle.currencyRaw)), topEfficiency.formatted()]
        return (labels.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 40).rounded(.up) + 4
    }

    private func valueLabel(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.caption2)
            .lineLimit(1)
            .frame(width: valueLabelWidth, alignment: .leading)
    }

    /// Month labels: "Jul 26". Other calendars have long month names that got
    /// cut off beside the year, so there the month stands alone.
    private var monthLabelFormat: Date.FormatStyle {
        Calendar.current.identifier == .gregorian ? .dateTime.month(.abbreviated).year(.twoDigits) : .dateTime.month(.abbreviated)
    }

    /// The unit above a chart, clear of its bars and lines.
    private func chartCaption(_ text: String, color: Color) -> some View {
        Text(verbatim: text)
            .font(.caption.weight(.bold))
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding([.top, .leading], 8)
            .padding(.bottom, 4)
            .accessibilityHidden(true)
    }

    /// Anchors the scroll so the most recent fill-ups are visible. If the whole
    /// data set fits in the window, this lands on the first fill (showing all).
    private func resetScrollPosition() {
        guard let first = filteredFills.first?.date, let last = filteredFills.last?.date else { return }
        let leading = max(first.timeIntervalSince1970 - edgeRoom, last.timeIntervalSince1970 + trailingRoom - windowLength)
        scrollPosition = Date(timeIntervalSince1970: leading)
    }
    
    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: 20) {
                        Picker("Timeframe", selection: $timeframe) {
                            ForEach(ChartTimeframe.allCases) { tf in
                                Text(tf.displayName).tag(tf)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal)

                        if timeframe == .custom {
                            VStack(alignment: .leading, spacing: 12) {
                                DatePicker("From", selection: $customStart, displayedComponents: .date)
                                DatePicker("To", selection: $customEnd, in: customStart...Date(), displayedComponents: .date)
                            }
                            .padding(.horizontal)
                            .onChange(of: customStart) { _, newStart in
                                if customEnd < newStart { customEnd = newStart }
                            }
                        }

                        if filteredFills.count > 1 {
                            // iPad's own branch, kept separate from iPhone's below so a
                            // change made for one screen size can't reach the other.
                            if isWideLayout(proxy) {
                                if isPortrait(proxy) {
                                    // Portrait: chart on top, details below. The side by
                                    // side split (still used in landscape, right below)
                                    // read here as the chart and the stats competing for
                                    // the same cramped column instead of each getting the
                                    // width it needed.
                                    VStack(spacing: 16) {
                                        chartsCard(priceHeight: 200, efficiencyHeight: 280)
                                        heroEfficiencyCard
                                        statsTileGrid(columns: 3)
                                        gradeComparisonCard
                                        chargingInsightsCard
                                        carbonCard
                                        adBlueInsightsCard
                                    }
                                    .padding(.horizontal)
                                } else {
                                    // Landscape: unchanged - the chart and a column of
                                    // stats beside it, which the width here suits fine.
                                    let heights = landscapeChartHeights(for: proxy)
                                    HStack(alignment: .top, spacing: 20) {
                                        if MacWording.isMac {
                                            // On the Mac the CO₂ card sits under
                                            // the charts: in a window that isn't
                                            // full height the stats column ran far
                                            // longer and left the space below the
                                            // charts empty.
                                            VStack(spacing: 16) {
                                                chartsCard(priceHeight: heights.price, efficiencyHeight: heights.efficiency)
                                                carbonCard
                                            }
                                        } else {
                                            chartsCard(priceHeight: heights.price, efficiencyHeight: heights.efficiency)
                                        }
                                        VStack(spacing: 16) {
                                            heroEfficiencyCard
                                            statsTileGrid(columns: 2)
                                            gradeComparisonCard
                                            chargingInsightsCard
                                            if !MacWording.isMac { carbonCard }
                                            adBlueInsightsCard
                                        }
                                        .frame(width: 380)
                                    }
                                    .padding(.horizontal)
                                }
                            } else {
                                VStack(spacing: 16) {
                                    chartsCard(priceHeight: 120, efficiencyHeight: 160)
                                    heroEfficiencyCard
                                    statsTileGrid(columns: 2)
                                    gradeComparisonCard
                                    chargingInsightsCard
                                    carbonCard
                                    adBlueInsightsCard
                                }
                                .padding(.horizontal)
                            }
                        } else {
                            ContentUnavailableView("Not Enough Data", systemImage: "chart.xyaxis.line", description: Text("Log at least two fill-ups in this timeframe to see your charts."))
                        }
                    }
                    .padding(.vertical)
                }
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Trends & Charts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // With Duo's reserved trailing column present, close moves
                // into it as an X (see `relocatedCloseButton`).
                if trailingClusterWidth == 0 {
                    ToolbarItem(placement: .cancellationAction) {
                        if closeAsIcon, #available(iOS 26.0, *) {
                            Button(role: .close) { dismiss() }
                        } else {
                            Button("Close") { dismiss() }
                        }
                    }
                }
            }
            .onAppear { resetScrollPosition() }
            .onChange(of: timeframe) { _, _ in resetScrollPosition() }
            .onChange(of: customStart) { _, _ in resetScrollPosition() }
            .onChange(of: customEnd) { _, _ in resetScrollPosition() }
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.trailing } action: { trailingInset = $0 }
        .overlay(alignment: .bottomTrailing) {
            if trailingClusterWidth > 0 { relocatedCloseButton }
        }
    }

    /// Width of Duo's reserved trailing column (status cluster) when one
    /// exists, else 0 - same >70pt threshold as the dashboard and Trips.
    @State private var trailingInset: CGFloat = 0
    /// Display sizes that keep their look but follow the user's text size.
    @ScaledMetric(relativeTo: .largeTitle) private var heroValueSize: CGFloat = 40
    private var trailingClusterWidth: CGFloat { trailingInset > 70 ? trailingInset : 0 }

    /// Close as an X in Duo's reserved trailing column, at the bottom -
    /// the same spot as Settings' close button - so it never sits under the
    /// status cluster, which grows taller while location is in use. Centred
    /// in the column with the 6pt correction, `ignoresSafeArea` so it can
    /// reach into the column.
    private var relocatedCloseButton: some View {
        Button { dismiss() } label: {
            let icon = Image(systemName: "xmark")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
            if #available(iOS 26.0, *) {
                icon.glassCircle()
            } else {
                icon.background(.regularMaterial, in: Circle())
            }
        }
        .buttonStyle(.pressFeedback)
        .accessibilityLabel("Close").macHelp("Close")
        // Same offsets as Settings' outer-display close button
        // (`SettingsView.outerDisplayCloseButton`), so both sit at the same height.
        .padding(.bottom, 18)
        .padding(.trailing, max(0, (trailingClusterWidth - 44) / 2 + 6))
        .ignoresSafeArea(.container, edges: [.trailing, .bottom])
    }

    /// Wide enough on an iPad, or an unfolded Duo, to earn taller charts and a
    /// third grid column. Excluded on a compact-width iPhone even in
    /// landscape, where those would stretch the same handful of tiles thinner
    /// rather than looking more considered.
    private func isWideLayout(_ proxy: GeometryProxy) -> Bool {
        horizontalSizeClass == .regular && proxy.size.width > 700
    }

    private func isPortrait(_ proxy: GeometryProxy) -> Bool {
        proxy.size.height >= proxy.size.width
    }

    /// Landscape keeps the side-by-side split, and the chart's height is sized
    /// off the window the way it originally was there: proportional to the
    /// leftover height, floored and capped rather than the portrait branch's
    /// fixed numbers.
    private func landscapeChartHeights(for proxy: GeometryProxy) -> (price: CGFloat, efficiency: CGFloat) {
        let available = proxy.size.height - 100
        let price = min(max(available * 0.24, 200), 320)
        let efficiency = min(max(available * 0.34, 260), 460)
        // Less the captions above each chart, so the pair still fits the screen.
        return (price - 26, efficiency - 26)
    }

    @ViewBuilder
    private func chartsCard(priceHeight: CGFloat, efficiencyHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 0)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { chartsWidth = $0; resetScrollPosition() }
            // Price Chart
            chartCaption("\(vehicle.currencyRaw)/\(vehicle.fuelUnit.abbreviation)", color: .yellow)
            syncableChart(
                Chart(filteredFills) { fillUp in
                    LineMark(
                        x: .value("Date", fillUp.date),
                        y: .value("Price", fillUp.pricePerUnit(in: vehicle.fuelUnit))
                    )
                    .foregroundStyle(Color.yellow)
                    .interpolationMethod(.monotone)

                    PointMark(
                        x: .value("Date", fillUp.date),
                        y: .value("Price", fillUp.pricePerUnit(in: vehicle.fuelUnit))
                    )
                    .foregroundStyle(Color.yellow)
                }
                .chartYAxis {
                    AxisMarks(position: .trailing) { value in
                        AxisGridLine()
                        AxisTick()
                        if let val = value.as(Double.self) {
                            AxisValueLabel { valueLabel(val.formatted(.currency(code: vehicle.currencyRaw))) }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .month, count: 1)) { _ in
                        AxisGridLine()
                    }
                }
                .frame(height: priceHeight)
                .accessibilityLabel("Fuel price per unit over time")
            )

            // Vertical breathing room, not just the hairline itself: Swift
            // Charts can let a y-axis tick label (e.g. the price chart's
            // "$0.00") spill slightly past its chart's own frame, which with
            // no gap here collided with the efficiency chart's "MPG (US)"
            // caption directly beneath it.
            Divider().background(Color.white.opacity(0.1)).padding(.vertical, 8)

            // Efficiency Chart
            chartCaption(vehicle.efficiencyUnit.rawValue, color: .pink)
            syncableChart(
                Chart(efficiencyData, id: \.date) { item in
                    LineMark(
                        x: .value("Date", item.date),
                        y: .value("Efficiency", item.value)
                    )
                    .foregroundStyle(Color.pink)
                    .interpolationMethod(.stepCenter)

                    AreaMark(
                        x: .value("Date", item.date),
                        y: .value("Efficiency", item.value)
                    )
                    .foregroundStyle(LinearGradient(colors: [Color.pink.opacity(0.5), .clear], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.stepCenter)
                }
                .chartYAxis {
                    AxisMarks(position: .trailing) { value in
                        AxisGridLine()
                        AxisTick()
                        if let val = value.as(Double.self) {
                            AxisValueLabel { valueLabel(val.formatted()) }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .month, count: 1)) { _ in
                        AxisGridLine()
                    }
                    AxisMarks(values: labelledMonths) { _ in
                        AxisTick()
                        AxisValueLabel(format: monthLabelFormat)
                    }
                }
                .frame(height: efficiencyHeight)
                .accessibilityLabel(Text("Efficiency over time") + Text(verbatim: ", ") + Text(verbatim: vehicle.efficiencyUnit.rawValue))
            )
        }
        .padding(.top, 8)
        .padding(.bottom, 16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// The headline efficiency number, in its own card rather than stacked
    /// above the other figures - it's the one stat worth reading at a glance
    /// from across the room. Shared by iPhone and iPad.
    @ViewBuilder
    private var heroEfficiencyCard: some View {
        if let eff = avgEff {
            HStack(spacing: 16) {
                Image(systemName: vehicle.fuelType == .electric ? "bolt.car.fill" : "gauge.with.dots.needle.67percent")
                    .font(.title.weight(.bold))
                    .accessibilityHidden(true)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 52, height: 52)
                    .background(Color.accentColor.opacity(0.15), in: Circle())
                VStack(alignment: .leading, spacing: 0) {
                    Text(String(format: "%.2f", locale: .current, eff))
                        .font(.system(size: heroValueSize, weight: .bold, design: .rounded))
                        .tracking(-0.8)
                        .monospacedDigit()
                    Text(vehicle.efficiencyUnit.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding()
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    /// Each stat in its own tile with a coloured icon, shared by iPhone and
    /// iPad; two dense columns of plain text (the original phone card) didn't
    /// hold its own under a full-width chart. Three columns once there's the
    /// width to spare, so the tiles stay roughly card-shaped instead of
    /// stretching into wide, mostly-empty bars.
    private func statsTileGrid(columns: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns), spacing: 12) {
            if vehicle.fuelType.logsFuelAndCharging {
                // Fuel and charging kept apart, each only once it has been
                // logged; a range extender is battery first, so charging leads.
                if vehicle.fuelType == .rangeExtender {
                    chargingTiles
                    fuelTiles
                } else {
                    fuelTiles
                    chargingTiles
                }
            } else {
                StatTile(icon: "dollarsign.circle.fill", tint: .green,
                          value: totalCost.formatted(.currency(code: vehicle.currencyRaw)),
                          label: vehicle.fuelType == .electric ? LocalizedStringKey("Total Energy Cost") : LocalizedStringKey("Total Fuel Cost"))
                StatTile(icon: vehicle.fuelType == .electric ? "bolt.fill" : "fuelpump.fill", tint: .blue,
                          value: vehicle.fuelUnit.text(for: totalVolume.rounded(.towardZero), digits: 0...0),
                          label: "Total Volume")
                StatTile(icon: "tag.fill", tint: .orange,
                          value: String(localized: "\(avgPrice.formatted(.currency(code: vehicle.currencyRaw)))/\(vehicle.fuelUnit.abbreviation)"),
                          label: "Avg Price")
            }
            StatTile(icon: "point.topleft.down.curvedto.point.bottomright.up", tint: .purple,
                      value: vehicle.odometerUnit.text(for: totalDistance),
                      label: "Total Distance")
            StatTile(icon: "calendar", tint: .teal,
                      value: String(localized: "\(String(format: "%.1f", locale: .current, distPerDay)) \(vehicle.odometerUnit == .miles ? "mi" : "km")/day"),
                      label: "Distance / Day")
            StatTile(icon: "creditcard.fill", tint: .pink,
                      value: String(localized: "\(costPerDay.formatted(.currency(code: vehicle.currencyRaw)))/day"),
                      label: "Cost / Day")
        }
    }

    /// The selected timeframe as whole months, for the CO₂ chart's axis: from
    /// the first month of the window to the end of its last month. "All"
    /// starts at the first fill-up.
    private var carbonMonthDomain: ClosedRange<Date> {
        let cal = Calendar.current
        let now = Date()
        let start: Date
        var end = now
        switch timeframe {
        case .oneMonth: start = cal.date(byAdding: .month, value: -1, to: now) ?? now
        case .sixMonths: start = cal.date(byAdding: .month, value: -6, to: now) ?? now
        case .year: start = cal.date(byAdding: .year, value: -1, to: now) ?? now
        case .twoYears: start = cal.date(byAdding: .year, value: -2, to: now) ?? now
        case .all: start = filteredFills.first?.date ?? now
        case .custom:
            start = customStart
            end = customEnd
        }
        let first = cal.dateInterval(of: .month, for: start)?.start ?? start
        let last = cal.dateInterval(of: .month, for: end)?.end ?? end
        return first...max(first, last)
    }

    /// Months between axis labels: every month up to half a year, then
    /// quarterly, half-yearly, yearly as the window grows.
    private var carbonAxisStride: Int {
        let months = Calendar.current.dateComponents([.month], from: carbonMonthDomain.lowerBound, to: carbonMonthDomain.upperBound).month ?? 0
        switch months {
        case ...7: return 1
        case ...13: return 3
        case ...25: return 6
        default: return 12
        }
    }

    /// Label positions: every `carbonAxisStride` months from the window's
    /// first month, stopping inside the window. A stride tick on the closing
    /// boundary (the month after the window, "Jan 27") would sit in the end
    /// padding.
    private var carbonAxisDates: [Date] {
        let cal = Calendar.current
        let domain = carbonMonthDomain
        var dates: [Date] = []
        var date = domain.lowerBound
        while date < domain.upperBound {
            dates.append(date)
            guard let next = cal.date(byAdding: .month, value: carbonAxisStride, to: date) else { break }
            date = next
        }
        return dates
    }

    /// A plug-in's or range extender's fuel: cost, volume and price per unit,
    /// from the fuel fill-ups alone. Nothing until one has been logged.
    @ViewBuilder private var fuelTiles: some View {
        if !fuelFills.isEmpty {
            StatTile(icon: "dollarsign.circle.fill", tint: .green,
                      value: fuelFills.reduce(0) { $0 + $1.totalCost }.formatted(.currency(code: vehicle.currencyRaw)),
                      label: "Total Fuel Cost")
            StatTile(icon: "fuelpump.fill", tint: .blue,
                      value: vehicle.fuelUnit.text(for: totalVolume.rounded(.towardZero), digits: 0...0),
                      label: "Total Volume")
            StatTile(icon: "tag.fill", tint: .orange,
                      value: String(localized: "\(avgPrice.formatted(.currency(code: vehicle.currencyRaw)))/\(vehicle.fuelUnit.abbreviation)"),
                      label: "Avg Price")
        }
    }

    /// The same vehicle's charging: cost and kWh. Nothing until a charge has
    /// been logged.
    @ViewBuilder private var chargingTiles: some View {
        let charges = filteredFills.filter { $0.unit == .kwh }
        if !charges.isEmpty {
            StatTile(icon: "bolt.circle.fill", tint: .mint,
                      value: charges.reduce(0) { $0 + $1.totalCost }.formatted(.currency(code: vehicle.currencyRaw)),
                      label: "Total Energy Cost")
            StatTile(icon: "bolt.fill", tint: .cyan,
                      value: "\(Int(charges.reduce(0) { $0 + $1.volume })) kWh",
                      label: "Total Energy")
        }
    }

    /// Compares efficiency across the fuel grades this vehicle has actually used
    /// (e.g. E85 vs Regular). Only shown when more than one grade is recorded,
    /// since that's the case where a single blended average is misleading.
    ///
    /// Cost per distance is the figure that actually settles whether a cheaper
    /// but less efficient fuel is worth it.
    // MARK: Charging insights

    private func chargerColor(_ type: ChargerType?) -> Color {
        switch type {
        case .home: return .green
        case .publicLevel2: return .blue
        case .dcFast: return .orange
        case nil: return .gray
        }
    }

    private func perKWh(_ value: Double) -> String {
        value.formatted(.currency(code: vehicle.currencyRaw)) + "/kWh"
    }

    /// Energy, cost and speed for the charging sessions in the chosen timeframe:
    /// headline tiles, a by-charger-type breakdown, home versus public, and each
    /// session's average speed over time. Shown only when there are charges, so a
    /// gas car never sees it and a plug-in hybrid sees it beside its fuel stats.
    @ViewBuilder private var chargingInsightsCard: some View {
        let insights = ChargingInsights(fillUps: filteredFills)
        if insights.sessions > 0 {
            VStack(alignment: .leading, spacing: 14) {
                Text("CHARGING")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    StatTile(icon: "bolt.fill", tint: .yellow,
                             value: "\(Int(insights.totalKWh.rounded()).formatted()) kWh",
                             label: "\(insights.sessions) Sessions")
                    if let cost = insights.avgCostPerKWh {
                        StatTile(icon: "tag.fill", tint: .orange, value: perKWh(cost), label: "Avg Cost (fees incl.)")
                    }
                    if let kw = insights.avgKW {
                        StatTile(icon: "speedometer", tint: .blue, value: String(format: "%.1f kW", locale: .current, kw), label: "Avg Charging Speed")
                    }
                    if let kw = insights.fastestKW {
                        StatTile(icon: "bolt.horizontal.fill", tint: .red, value: String(format: "%.1f kW", locale: .current, kw), label: "Fastest Session")
                    }
                }

                if insights.byType.contains(where: { $0.type != nil }) {
                    Divider()
                    Text("BY CHARGER TYPE")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    ForEach(insights.byType) { entry in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: entry.type?.systemImage ?? "questionmark.circle")
                                .foregroundStyle(chargerColor(entry.type))
                                .frame(width: 24)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.title).font(.subheadline.weight(.bold))
                                Text("\(entry.sessions) sessions • \(Int(entry.kWh.rounded()).formatted()) kWh")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                if let cost = entry.avgCostPerKWh { Text(perKWh(cost)).font(.subheadline.weight(.medium)).monospacedDigit() }
                                if let kw = entry.avgKW { Text(String(format: String(localized: "%.1f kW avg"), locale: .current, kw)).font(.caption).foregroundStyle(.secondary).monospacedDigit() }
                            }
                        }
                    }
                }

                if let energyShare = insights.homeEnergyShare {
                    Divider()
                    Text("HOME VS PUBLIC")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.blue.opacity(0.35))
                            Capsule().fill(Color.green).frame(width: geo.size.width * energyShare)
                        }
                    }
                    .frame(height: 10)
                    // The caption below carries the numbers.
                    .accessibilityHidden(true)
                    Text("Home is \(Int((energyShare * 100).rounded()))% of the energy" + (insights.homeCostShare.map { " and \(Int(($0 * 100).rounded()))% of the spend" } ?? "") + ".")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if insights.speedPoints.count > 1 {
                    Divider()
                    Text("AVERAGE POWER PER SESSION (kW)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    Chart(insights.speedPoints) { point in
                        PointMark(x: .value("Date", point.date), y: .value("kW", point.kW))
                            .foregroundStyle(by: .value("Charger", point.type?.displayName ?? String(localized: "Not Recorded")))
                    }
                    .chartForegroundStyleScale([
                        ChargerType.home.displayName: Color.green,
                        ChargerType.publicLevel2.displayName: Color.blue,
                        ChargerType.dcFast.displayName: Color.orange,
                        String(localized: "Not Recorded"): Color.gray
                    ])
                    .chartLegend(position: .bottom)
                    // Keeps the first and last points off the plot's edges and clear of the axis labels.
                    .chartXScale(range: .plotDimension(padding: 14))
                    .frame(height: 150)
                    .accessibilityLabel("Average power per charging session")
                }
            }
            .padding()
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    // MARK: AdBlue / DEF insights

    /// How much AdBlue / DEF the vehicle uses, what that costs, and roughly how far
    /// the tank will last. Based on every top-up (not just the chosen timeframe,
    /// since a refill can be months apart) and shown only for a vehicle that has
    /// AdBlue / DEF switched on and at least one top-up logged.
    @ViewBuilder private var adBlueInsightsCard: some View {
        let insights = AdBlueInsights(vehicle: vehicle)
        if vehicle.usesAdBlue && insights.topUps > 0 {
            let distanceUnit = vehicle.odometerUnit == .kilometers ? "km" : "mi"
            let volumeUnit = vehicle.fluidUnitLabel
            VStack(alignment: .leading, spacing: 14) {
                Text(AdBlueNaming.name.uppercased())
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    if let rate = insights.consumptionPer1000 {
                        StatTile(icon: "drop.triangle.fill", tint: .cyan,
                                 value: String(format: "%.2f %@", locale: .current, rate, volumeUnit),
                                 label: "Use per 1,000 \(distanceUnit)")
                    }
                    if let cost = insights.costPer1000 {
                        StatTile(icon: "tag.fill", tint: .orange,
                                 value: cost.formatted(.currency(code: vehicle.currencyRaw)),
                                 label: "Cost per 1,000 \(distanceUnit)")
                    }
                    StatTile(icon: "drop.fill", tint: .blue,
                             value: String(format: "%.1f %@", locale: .current, insights.totalVolume, volumeUnit),
                             label: "\(insights.topUps) Top-ups")
                    if let range = insights.rangeLeft {
                        StatTile(icon: "road.lanes", tint: insights.isLow ? .red : .green,
                                 value: "≈ \(Int((range / 100).rounded() * 100).formatted()) \(distanceUnit)",
                                 label: "Range Left")
                    }
                }

                if let fraction = insights.remainingFraction, let remaining = insights.remainingVolume, let capacity = vehicle.adBlueCapacity {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.gray.opacity(0.25))
                            Capsule().fill(insights.isLow ? Color.red : Color.cyan).frame(width: geo.size.width * min(max(fraction, 0), 1))
                        }
                    }
                    .frame(height: 10)
                    Text("About \(Int((fraction * 100).rounded()))% left (\(String(format: "%.1f", locale: .current, remaining)) of \(String(format: "%.1f", locale: .current, capacity)) \(volumeUnit))" + (insights.isLow ? " - time to top up." : "."))
                        .font(.caption)
                        .foregroundStyle(insights.isLow ? Color.red : Color.secondary)
                }

                // Say why something is missing instead of leaving a gap.
                if insights.consumptionPer1000 == nil {
                    Text("Log two top-ups that filled the tank to see how much you use.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if vehicle.adBlueCapacity == nil {
                    Text("Add the \(AdBlueNaming.name) tank size in Edit Vehicle for a range estimate.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if insights.rangeLeft == nil {
                    Text("The latest top-up didn't fill the tank, so the level can't be estimated.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Text("Use is measured between top-ups that filled the tank, so partial top-ups are counted toward the next full one.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding()
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    // MARK: CO₂ estimate

    /// Grams of CO₂ per kWh the person set, or 0 for the region default.
    @AppStorage(GridIntensity.overrideKey) private var gridOverrideGrams: Int = 0
    @State private var showingCustomGrid = false
    @State private var customGridText = ""
    /// Grows with the text size so the axis labels keep their spacing at
    /// accessibility sizes instead of stacking on a fixed-height plot.
    @ScaledMetric(relativeTo: .body) private var carbonChartHeight: CGFloat = 150

    private var gridGrams: Int { gridOverrideGrams > 0 ? gridOverrideGrams : GridIntensity.regionDefaultGrams }

    /// "128 kg" or "1.3 t", in the user's number format.
    private func carbonMassText(_ kg: Double) -> String {
        if kg >= 1000 {
            return Measurement(value: kg / 1000, unit: UnitMass.metricTons)
                .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1))))
        }
        return Measurement(value: kg, unit: UnitMass.kilograms)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    /// Carbon behind the logs in the chosen timeframe: a total, the figure per
    /// mile or kilometre, how fuel and electricity split for a plug-in, and a
    /// month-by-month chart. Fuel factors are fixed; the electricity figure
    /// follows the grid, so the card says which grid figure it used and lets
    /// the person change it.
    @ViewBuilder private var carbonCard: some View {
        let insights = CarbonInsights(fillUps: filteredFills, fuelType: vehicle.fuelType, gridGramsPerKWh: gridGrams)
        if insights.totalKg > 0 {
            let fuelLabel = String(localized: "Fuel")
            let electricityLabel = String(localized: "Electricity")
            let distanceSuffix = vehicle.odometerUnit == .miles ? "mi" : "km"
            VStack(alignment: .leading, spacing: 14) {
                Text("CO₂ ESTIMATE")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    StatTile(icon: "carbon.dioxide.cloud.fill", tint: .gray,
                             value: carbonMassText(insights.totalKg),
                             label: "Total CO₂")
                    // Per distance counts only the fuel burned inside the window.
                    if let grams = CarbonInsights(fillUps: CarbonInsights.drivenFills(filteredFills), fuelType: vehicle.fuelType, gridGramsPerKWh: gridGrams).gramsPerDistance(distance: totalDistance) {
                        StatTile(icon: "road.lanes", tint: .teal,
                                 value: "\(Int(grams.rounded()).formatted()) g/\(distanceSuffix)",
                                 label: vehicle.odometerUnit == .miles ? LocalizedStringKey("CO₂ per Mile") : LocalizedStringKey("CO₂ per Kilometre"))
                    }
                }

                if let fuelShare = insights.fuelShare {
                    Divider()
                    Text("FUEL VS ELECTRICITY")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.green.opacity(0.35))
                            Capsule().fill(Color.orange).frame(width: geo.size.width * fuelShare)
                        }
                    }
                    .frame(height: 10)
                    // The caption below carries the numbers.
                    .accessibilityHidden(true)
                    Text("Fuel is \(fuelShare.formatted(.percent.precision(.fractionLength(0)))) of the CO₂, electricity \((1 - fuelShare).formatted(.percent.precision(.fractionLength(0)))).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if insights.months.count > 1 {
                    Divider()
                    Text("kg CO₂")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    Chart(insights.months) { bucket in
                        if bucket.fuelKg > 0 {
                            BarMark(x: .value("Month", bucket.month, unit: .month), y: .value("kg", bucket.fuelKg))
                                .foregroundStyle(by: .value("Source", fuelLabel))
                        }
                        if bucket.electricKg > 0 {
                            BarMark(x: .value("Month", bucket.month, unit: .month), y: .value("kg", bucket.electricKg))
                                .foregroundStyle(by: .value("Source", electricityLabel))
                        }
                    }
                    .chartForegroundStyleScale([fuelLabel: Color.orange, electricityLabel: Color.green])
                    .chartLegend(insights.fuelShare == nil ? .hidden : .visible)
                    // The axis spans the whole selected timeframe (2Y is two
                    // years of months even with gaps at either end), with a
                    // label stride that keeps it to a handful of labels.
                    // End padding leaves room for the last label (the current
                    // month), which otherwise ran off the plot and was dropped.
                    .chartXScale(domain: carbonMonthDomain, range: .plotDimension(endPadding: 28))
                    .chartXAxis {
                        AxisMarks(values: carbonAxisDates) { _ in
                            AxisGridLine()
                            AxisValueLabel(format: monthLabelFormat)
                        }
                    }
                    .frame(height: carbonChartHeight)
                    .accessibilityLabel("CO₂ by month")
                }

                if insights.kWh > 0 || vehicle.fuelType.canCharge {
                    Menu {
                        Button {
                            gridOverrideGrams = 0
                        } label: {
                            Label("Region Default: \(GridIntensity.regionDefaultGrams) g/kWh", systemImage: gridOverrideGrams == 0 ? "checkmark" : "globe")
                        }
                        .disabled(gridOverrideGrams == 0)
                        Button {
                            customGridText = String(gridGrams)
                            showingCustomGrid = true
                        } label: {
                            Label("Custom…", systemImage: gridOverrideGrams > 0 ? "checkmark" : "pencil")
                        }
                    } label: {
                        Label("Grid: \(gridGrams) g CO₂/kWh", systemImage: "bolt.fill")
                            .font(.caption.weight(.semibold))
                    }
                    .menuStyle(.button)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityHint("Changes the carbon intensity used for charging")
                }

                // A fuel cell leaves only water, so its CO₂ is where the
                // hydrogen was made; the tailpipe wording would be wrong.
                Group {
                    if insights.hydrogenKg > 0 {
                        Text("Hydrogen leaves only water at the tailpipe; its CO₂ is from making it, about 10 kg per kg when made from natural gas, as most is today. Green hydrogen is far lower. An estimate: transport and building the car are not counted.")
                    } else {
                        Text("Tailpipe CO₂ from the fuel logged, plus the grid's average for the electricity. An estimate: refining, transmission losses and building the car are not counted.")
                    }
                }
                    .font(.caption2)
                    .foregroundStyle(.secondary) // tertiary fell under 4.5:1 at this size
            }
            .padding()
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .alert("Grid Carbon Intensity", isPresented: $showingCustomGrid) {
                TextField("g CO₂ per kWh", text: $customGridText)
                    .keyboardType(.numberPad)
                Button("Save") {
                    if let grams = Int(customGridText.trimmingCharacters(in: .whitespaces)), grams > 0 { gridOverrideGrams = grams }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Grams of CO₂ per kilowatt-hour for the electricity you charge with. Your utility, or a site such as Electricity Maps, publishes it. Zero carbon? Enter 1.")
            }
        }
    }

    @ViewBuilder private var gradeComparisonCard: some View {
        let comparison = vehicle.efficiencyByGrade
        if comparison.count > 1 {
            VStack(alignment: .leading, spacing: 12) {
                Text("BY FUEL GRADE")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)

                ForEach(comparison, id: \.name) { entry in
                    HStack(alignment: .firstTextBaseline) {
                        Text(entry.name)
                            .font(.subheadline.weight(.bold))
                            .frame(minWidth: 70, alignment: .leading)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(String(format: "%.1f", locale: .current, entry.efficiency)) \(vehicle.efficiencyUnit.rawValue)")
                                .font(.subheadline.weight(.medium))
                                .monospacedDigit()
                            if let costPer = costPerDistance(for: entry) {
                                Text(costPer)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        Spacer()
                    }
                }

                Text("Efficiency is measured only from tanks filled with a single grade, so mixed tanks are excluded.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding()
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    /// Average fuel cost per unit of distance for a grade, e.g. "$0.15/mi".
    private func costPerDistance(for entry: (name: String, efficiency: Double)) -> String? {
        guard let price = vehicle.averagePrice(forGradeNamed: entry.name), price > 0, entry.efficiency > 0 else { return nil }
        // For L/100 km, efficiency is consumption (volume per distance) rather
        // than distance per volume, so the cost math inverts.
        let perDistance: Double
        switch vehicle.efficiencyUnit {
        case .l100km, .kg100km, .cubicMeters100km:
            perDistance = price * entry.efficiency / 100
        default:
            perDistance = price / entry.efficiency
        }
        let distanceSuffix = vehicle.odometerUnit == .miles ? "mi" : "km"
        return perDistance.formatted(.currency(code: vehicle.currencyRaw).precision(.fractionLength(3))) + "/\(distanceSuffix)"
    }

    @ViewBuilder
    private func syncableChart<C: View>(_ chart: C) -> some View {
        if #available(iOS 17.0, *) {
            chart
                .chartXScale(domain: chartDomain)
                .chartScrollableAxes(.horizontal)
                .chartXVisibleDomain(length: windowLength)
                .chartScrollPosition(x: $scrollPosition)
        } else {
            ScrollView(.horizontal) {
                chart.frame(width: max(800, CGFloat(filteredFills.count) * 40))
            }
        }
    }
}

/// One figure in the iPad stats grid: an icon over a value over its label,
/// each in its own rounded card so six numbers read as a small dashboard
/// rather than a wall of text.
private struct StatTile: View {
    let icon: String
    let tint: Color
    let value: String
    let label: LocalizedStringKey
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(tint.opacity(0.15), in: Circle())
                .accessibilityHidden(true)
            Text(value)
                .font(.title3.weight(.bold))
                .monospacedDigit()
                // Shrink a little at regular sizes; wrap at accessibility sizes,
                // where shrinking still truncated amounts like "$6,04…".
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 1 : 0.7)
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                // Wrap instead of shrink at accessibility sizes.
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 1 : 0.8)
        }
        .accessibilityElement(children: .combine)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

#if DEBUG
/// A plug-in with nine months of fill-ups and home charges, so the CO₂ card's
/// fuel-versus-electricity branch can be seen without logging charges on a
/// real store.
/// Kept alive for the preview's lifetime: objects only hold their context
/// weakly, so a stack local to the preview body is gone before the first
/// render and every relationship reads back empty.
private enum ChartsPreviewStore {
    static let persistence = try! FuelLogPersistence(mode: .inMemory)
}

#Preview("Plug-in CO₂") {
    let context = ChartsPreviewStore.persistence.viewContext
    let vehicle = Vehicle(name: "Volt", fuelType: .plugInHybrid, odometerUnit: .miles, fuelUnit: .gallons, efficiencyUnit: .mpgUS, currency: .usd)
    context.insert(vehicle)
    let calendar = Calendar.current
    var odometer = 10_000.0
    for monthsAgo in stride(from: 8, through: 0, by: -1) {
        let date = calendar.date(byAdding: .month, value: -monthsAgo, to: .now) ?? .now
        odometer += 900
        _ = FillUp(date: date, odometer: odometer, volume: 7, pricePerUnit: 3.6, unit: .gallons, grade: .regular, vehicle: vehicle)
        _ = FillUp(date: calendar.date(byAdding: .day, value: 10, to: date) ?? date, odometer: odometer + 300, volume: 180, pricePerUnit: 0.16, unit: .kwh, vehicle: vehicle, chargerType: .home)
    }
    return VehicleChartsView(vehicle: vehicle)
}

extension VehicleChartsView {
    /// The CO₂ card on its own, so the preview below lands on it instead of
    /// the screen's top half.
    fileprivate var carbonCardForPreview: some View {
        ScrollView { carbonCard.padding() }
            .background(Color(uiColor: .systemGroupedBackground))
    }
}

#Preview("Plug-in CO₂ card") {
    let context = ChartsPreviewStore.persistence.viewContext
    let vehicle = Vehicle(name: "Volt", fuelType: .plugInHybrid, odometerUnit: .miles, fuelUnit: .gallons, efficiencyUnit: .mpgUS, currency: .usd)
    context.insert(vehicle)
    let calendar = Calendar.current
    var odometer = 10_000.0
    for monthsAgo in stride(from: 5, through: 0, by: -1) {
        let date = calendar.date(byAdding: .month, value: -monthsAgo, to: .now) ?? .now
        odometer += 900
        _ = FillUp(date: date, odometer: odometer, volume: 7, pricePerUnit: 3.6, unit: .gallons, grade: .regular, vehicle: vehicle)
        _ = FillUp(date: calendar.date(byAdding: .day, value: 10, to: date) ?? date, odometer: odometer + 300, volume: 180, pricePerUnit: 0.16, unit: .kwh, vehicle: vehicle, chargerType: .home)
    }
    return VehicleChartsView(vehicle: vehicle).carbonCardForPreview
}
#endif
