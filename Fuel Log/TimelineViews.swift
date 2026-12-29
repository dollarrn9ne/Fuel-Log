// xcode: set sdk=iOS

//
//  TimelineViews.swift
//  Fuel Log
//
//  Created by Denis Yeremuk on 3/12/26.
//

import SwiftUI
import CoreData
import Charts
import CoreLocation
import MapKit
import PhotosUI
import StoreKit
import UniformTypeIdentifiers
import Combine
#if canImport(UIKit)
import UIKit
#endif
import UserNotifications
@preconcurrency import Vision
import VisionKit
import AppIntents
import LocalAuthentication
import FuelLogShared

// MARK: - Flight Path Map
/// How the map draws a stop. Chosen in Settings > Appearance, remembered per
/// device, and read by every `FlightPathMap` in the app.
enum MapPinStyle: String, CaseIterable, Identifiable {
    /// A coloured circle with the stop's glyph (the app's original look).
    case circles
    /// MapKit's own balloon marker with the glyph.
    case markers
    /// A pushpin, as iOS drew them before balloon markers.
    case classicPins

    static let storageKey = "mapPinStyle"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .circles: return String(localized: "Circles")
        case .markers: return String(localized: "Markers")
        case .classicPins: return String(localized: "Classic Pins")
        }
    }
}

/// The real classic iOS pin: MapKit's own pin annotation view (deprecated
/// since iOS 16 but still shipped), hosted inside a SwiftUI annotation so
/// the artwork, tint and shadow are Apple's, not a redrawing. The view is
/// wider than the pin because the shadow falls to the right; `anchor` maps
/// the needle's point onto the coordinate using MapKit's own centerOffset.
/// MapKit's classic pin class, reached through the Objective-C runtime.
/// `MKPinAnnotationView` is deprecated but still ships; naming it in Swift
/// raises a warning at every reference, while the runtime lookup keeps the
/// exact artwork and gracefully falls back to a plain annotation view if a
/// future SDK drops the class.
private enum ClassicPinClass {
    static let type: MKAnnotationView.Type? =
        NSClassFromString("MKPinAnnotationView") as? MKAnnotationView.Type

    static func makeView() -> MKAnnotationView {
        guard let type else { return MKAnnotationView(annotation: nil, reuseIdentifier: nil) }
        let view = type.init(annotation: nil, reuseIdentifier: nil)
        if view.responds(to: NSSelectorFromString("setAnimatesDrop:")) {
            view.setValue(false, forKey: "animatesDrop")
        }
        return view
    }

    static func setTint(_ color: UIColor, on view: MKAnnotationView) {
        guard view.responds(to: NSSelectorFromString("setPinTintColor:")) else { return }
        view.setValue(color, forKey: "pinTintColor")
    }

    /// A mask that keeps the pin and drops the shadow MapKit bakes into the
    /// pin artwork. Measured on iOS 27: the pin body is fully opaque while the
    /// shadow never passes about half alpha, so a soft alpha threshold
    /// separates the two cleanly. Dozens of those shadows stacked into a
    /// dark smear wherever stops cluster, which is why it goes.
    static let shadowFreeMask: UIImage? = {
        guard let image = makeView().image, let cg = image.cgImage else { return nil }
        let width = cg.width, height = cg.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space, bitmapInfo: info) else { return nil }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        for i in stride(from: 0, to: pixels.count, by: 4) {
            // Alpha below 100/255 is shadow and vanishes; 160/255 and above
            // is pin and stays; the band between keeps the edges smooth.
            let alpha = Int(pixels[i + 3])
            let kept = UInt8(max(0, min(255, (alpha - 100) * 255 / 60)))
            pixels[i] = kept; pixels[i + 1] = kept; pixels[i + 2] = kept; pixels[i + 3] = kept
        }
        guard let maskCG = context.makeImage() else { return nil }
        return UIImage(cgImage: maskCG, scale: image.scale, orientation: .up)
    }()

    /// One of the class's stock head colours (`redPinColor`, `greenPinColor`,
    /// `purplePinColor`), or the fallback when the class is unavailable.
    static func stockColor(_ selectorName: String, fallback: UIColor) -> UIColor {
        guard let type else { return fallback }
        let selector = NSSelectorFromString(selectorName)
        let classObject = type as AnyObject
        guard classObject.responds(to: selector),
              let color = classObject.perform(selector)?.takeUnretainedValue() as? UIColor
        else { return fallback }
        return color
    }
}

private struct ClassicPinView: UIViewRepresentable {
    let color: Color

    /// Size and centre offset MapKit uses for the pin, read once from a
    /// throwaway instance so the anchor below matches the shipped artwork.
    static let metrics: (size: CGSize, centerOffset: CGPoint) = {
        let view = ClassicPinClass.makeView()
        return (view.bounds.size, view.centerOffset)
    }()

    /// Where, in unit coordinates of the view, the needle's point sits.
    static var anchor: UnitPoint {
        let (size, offset) = metrics
        guard size.width > 0, size.height > 0 else { return .bottom }
        return UnitPoint(x: (size.width / 2 - offset.x) / size.width,
                         y: (size.height / 2 - offset.y) / size.height)
    }

    func makeUIView(context: Context) -> MKAnnotationView {
        let view = ClassicPinClass.makeView()
        view.canShowCallout = false
        view.isUserInteractionEnabled = false
        ClassicPinClass.setTint(UIColor(color), on: view)
        return view
    }

    func updateUIView(_ view: MKAnnotationView, context: Context) {
        ClassicPinClass.setTint(UIColor(color), on: view)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MKAnnotationView, context: Context) -> CGSize? {
        Self.metrics.size
    }
}

extension VehicleEvent {
    /// The classic pin's head colour: the three tints a classic map used,
    /// red for fuel, green for charging, orange for service.
    var classicPinColor: Color {
        switch icon {
        case "bolt.car.fill": return Color(uiColor: ClassicPinClass.stockColor("greenPinColor", fallback: .systemGreen))
        case "fuelpump.fill": return Color(uiColor: ClassicPinClass.stockColor("redPinColor", fallback: .systemRed))
        default: return .orange
        }
    }
}

/// One stop on a map in the user's chosen pin style. Every map that shows a
/// stop goes through this, so the dashboard, the trip maps and the stop's
/// own preview all agree.
struct StopPin: MapContent {
    let event: VehicleEvent
    let coordinate: CLLocationCoordinate2D
    let style: MapPinStyle

    var body: some MapContent {
        if style == .markers {
            Marker(event.title, systemImage: event.icon, coordinate: coordinate)
                .tint(event.color)
                .tag(event.id)
        } else if style == .classicPins {
            Annotation(event.title, coordinate: coordinate, anchor: ClassicPinView.anchor) {
                ClassicPinView(color: event.classicPinColor)
                    .frame(width: ClassicPinView.metrics.size.width, height: ClassicPinView.metrics.size.height)
                    // No drop shadow, see `ClassicPinClass.shadowFreeMask`.
                    .mask {
                        if let mask = ClassicPinClass.shadowFreeMask {
                            Image(uiImage: mask).resizable()
                        } else {
                            Rectangle()
                        }
                    }
            }.tag(event.id)
        } else {
            Annotation(event.title, coordinate: coordinate) {
                Image(systemName: event.icon).font(.system(size: 14, weight: .bold)).foregroundColor(.white).frame(width: 32, height: 32).background(event.color, in: Circle()).overlay(Circle().stroke(Color.white, lineWidth: 2)).accessibilityHidden(true)
            }.tag(event.id)
        }
    }
}

/// Stops close enough on screen to overlap, merged into one bubble.
struct StopCluster: Identifiable {
    let id: UUID
    let members: [VehicleEvent]
    let coordinate: CLLocationCoordinate2D

    /// Greedy screen-space grouping: each stop joins the first cluster whose
    /// seed lies within `radius` points at the current zoom. Run only when
    /// the camera settles or the stops change, never per frame.
    static func make(from events: [VehicleEvent], region: MKCoordinateRegion, size: CGSize, radius: CGFloat = 44) -> [StopCluster] {
        guard size.width > 0, size.height > 0, region.span.longitudeDelta > 0, region.span.latitudeDelta > 0 else {
            return events.compactMap { e in e.coordinate.map { StopCluster(id: e.id, members: [e], coordinate: $0) } }
        }
        let ptPerLon = size.width / region.span.longitudeDelta
        let ptPerLat = size.height / region.span.latitudeDelta
        var seeds: [(coord: CLLocationCoordinate2D, members: [VehicleEvent])] = []
        for event in events {
            guard let c = event.coordinate else { continue }
            if let i = seeds.firstIndex(where: { seed in
                let dx = (c.longitude - seed.coord.longitude) * ptPerLon
                let dy = (c.latitude - seed.coord.latitude) * ptPerLat
                return dx * dx + dy * dy < radius * radius
            }) {
                seeds[i].members.append(event)
            } else {
                seeds.append((c, [event]))
            }
        }
        return seeds.map { seed in
            guard seed.members.count > 1 else { return StopCluster(id: seed.members[0].id, members: seed.members, coordinate: seed.coord) }
            let coords = seed.members.compactMap(\.coordinate)
            let lat = coords.map(\.latitude).reduce(0, +) / Double(coords.count)
            let lon = coords.map(\.longitude).reduce(0, +) / Double(coords.count)
            // A stop belongs to exactly one cluster, so the seed's id is unique
            // and stays put while the same stops stay grouped.
            return StopCluster(id: seed.members[0].id, members: seed.members, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon))
        }
    }

    /// The map rect that frames every member with some room around it.
    var fittingRect: MKMapRect {
        let rect = members.compactMap(\.coordinate).map { MKMapPoint($0) }
            .reduce(MKMapRect.null) { $0.union(MKMapRect(origin: $1, size: MKMapSize(width: 0, height: 0))) }
        let pad = max(rect.size.width, rect.size.height, 2_000) * 0.35
        return rect.insetBy(dx: -pad, dy: -pad)
    }
}

/// A numbered bubble standing for several stops; tapping zooms in to them.
struct StopClusterBubble: View {
    let cluster: StopCluster
    let style: MapPinStyle

    private var tint: Color {
        // The most common kind among the members sets the colour.
        let counts = Dictionary(grouping: cluster.members) { style == .classicPins ? $0.classicPinColor : $0.color }.mapValues(\.count)
        return counts.max { $0.value < $1.value }?.key ?? .blue
    }

    var body: some View {
        Text(cluster.members.count, format: .number)
            .font(.subheadline.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .frame(minWidth: 36, minHeight: 36)
            .background(tint, in: Capsule())
            .overlay(Capsule().stroke(Color.white, lineWidth: 2))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("\(cluster.members.count) stops"))
            .accessibilityHint(Text("Zooms in to these stops"))
            .accessibilityAddTraits(.isButton)
    }
}

struct FlightPathMap: View {
    @AppStorage(MapPinStyle.storageKey) private var pinStyleRaw: String = MapPinStyle.circles.rawValue
    private var pinStyle: MapPinStyle { MapPinStyle(rawValue: pinStyleRaw) ?? .circles }
    /// Settings › Appearance › Group Nearby Stops.
    @AppStorage("mapGroupsNearbyStops") private var groupsNearbyStops = true
    @State private var settledRegion: MKCoordinateRegion?
    @State private var mapSize: CGSize = .zero
    @State private var clustersCache: [StopCluster] = []

    let events: [VehicleEvent]
    let showLines: Bool
    let mapStyle: MapStyle
    let bottomPadding: CGFloat
    @Binding var selectedItemID: UUID?
    @Binding var position: MapCameraPosition
    var minDistance: CLLocationDistance = 0
    var topPadding: CGFloat = 0
    var horizontalPadding: CGFloat = 0
    /// Extra inset on the trailing edge only, for layouts that put a panel beside
    /// the map rather than over its bottom.
    var trailingPadding: CGFloat = 0
    /// Opt in for short map cards, where a pin fitted to the edge would have its
    /// title label clipped. Off by default because these insets also push
    /// MapKit's own compass and scale bar inward, which looks wrong on
    /// full-screen maps.
    var reservesRoomForAnnotationLabels: Bool = false
    /// Reports the settled region so callers tracking zoom themselves stay in
    /// step with pinch gestures.
    var onCameraChange: ((MKCoordinateRegion) -> Void)? = nil
    /// Merge stops that overlap at the current zoom into numbered bubbles.
    /// Only for maps whose camera the caller drives (a bubble tap moves it).
    var clustersNearbyStops: Bool = false

    private var orderedEvents: [VehicleEvent] {
        events.filter { $0.coordinate != nil }.sorted { lhs, rhs in (lhs.icon == "fuelpump.fill" || lhs.icon == "bolt.car.fill") == (rhs.icon == "fuelpump.fill" || rhs.icon == "bolt.car.fill") ? lhs.date < rhs.date : (rhs.icon == "fuelpump.fill" || rhs.icon == "bolt.car.fill") }
    }

    private var clustering: Bool { clustersNearbyStops && groupsNearbyStops }

    private func recluster() {
        guard clustering, let region = settledRegion else { clustersCache = []; return }
        clustersCache = StopCluster.make(from: orderedEvents, region: region, size: mapSize)
    }

    var body: some View {
        Map(position: $position, bounds: minDistance > 0 ? MapCameraBounds(minimumDistance: minDistance) : nil, selection: $selectedItemID) {
            if showLines { MapPolyline(coordinates: events.compactMap(\.coordinate)).stroke(.blue, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)) }
            if clustering && !clustersCache.isEmpty {
                ForEach(clustersCache) { cluster in
                    if cluster.members.count == 1, let event = cluster.members.first {
                        StopPin(event: event, coordinate: cluster.coordinate, style: pinStyle)
                    } else {
                        Annotation("", coordinate: cluster.coordinate) {
                            Button {
                                Haptics.success()
                                withAnimation(.easeInOut(duration: 0.5)) { position = .rect(cluster.fittingRect) }
                            } label: {
                                StopClusterBubble(cluster: cluster, style: pinStyle)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else {
                ForEach(orderedEvents) { event in
                    StopPin(event: event, coordinate: event.coordinate!, style: pinStyle)
                }
            }
            if #available(iOS 17.0, *) { UserAnnotation() }
        }
        .mapStyle(mapStyle)
        .safeAreaPadding(insets)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            mapSize = size
            recluster()
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            settledRegion = context.region
            recluster()
            onCameraChange?(context.region)
        }
        .onChange(of: events.map(\.id)) { _, _ in recluster() }
        .onChange(of: groupsNearbyStops) { _, _ in recluster() }
    }

    /// Insets steer where the camera frames content. When reserving room for
    /// annotation labels they're floored so a pin fitted to the edge keeps its
    /// title on screen.
    private var insets: EdgeInsets {
        guard reservesRoomForAnnotationLabels else {
            return EdgeInsets(top: topPadding, leading: horizontalPadding, bottom: bottomPadding, trailing: horizontalPadding + trailingPadding)
        }
        return EdgeInsets(
            top: max(topPadding, Self.minimumAnnotationInset),
            leading: max(horizontalPadding, Self.minimumAnnotationInset),
            bottom: max(bottomPadding, Self.minimumAnnotationLabelInset),
            trailing: max(horizontalPadding, Self.minimumAnnotationInset)
        )
    }

    /// Half the 32pt marker plus a little slack.
    private static let minimumAnnotationInset: CGFloat = 28
    /// Marker plus the title label that draws underneath it.
    private static let minimumAnnotationLabelInset: CGFloat = 46
}

// MARK: - Stats Grid

/// What the dashboard's first stat box shows. User request (via App Store
/// feedback): some people want the car's actual odometer reading on the
/// home screen, not the distance the app has seen. Settings > Appearance.
enum DistanceStatMode: String, CaseIterable, Identifiable {
    /// Last odometer minus first odometer across all logs.
    case tracked = "Distance Tracked"
    /// The newest odometer reading logged.
    case odometer = "Odometer"
    var id: String { rawValue }
    var displayName: String { self == .tracked ? String(localized: "Distance Tracked") : String(localized: "Odometer") }

    static let storageKey = "distanceStatMode"
}

struct FlightyStatsGrid: View {
    /// Height one `FlightyStatBox` row adds to the dashboard pill (22pt value
    /// + 14pt caption at -2 spacing, 12pt padding top and bottom; measured
    /// 65.5pt on-device). The pill's fixed-fraction resting stops on Duo
    /// add this when `fuelOnlyStats` is showing, so the Trends button below
    /// the extra row isn't cut off at the pill's bottom edge.
    static let fuelOnlyRowHeight: CGFloat = 66

    @ObservedObject var vehicle: Vehicle
    let selectedTab: LogTabChoice
    /// Duo's narrow panels: equal columns shrank only the longest figure
    /// ("$6,089.23"), so there the columns take their natural widths and all
    /// three figures step down together if they still don't fit.
    var matchesValueSizes = false
    @AppStorage(DistanceStatMode.storageKey) private var distanceStatMode: DistanceStatMode = .tracked
    /// See `ServiceLogging`: with the service row gone there's room for a
    /// second stats row (`fuelOnlyStats`) - the rest of the same user request.
    @AppStorage(ServiceLogging.storageKey) private var serviceLoggingEnabled: Bool = true
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The caption names which figure it is, so the two modes can't be
    /// confused at a glance - "miles tracked" vs "odometer miles".
    private func distanceStat(_ mode: DistanceStatMode) -> (value: String, unit: String) {
        Self.distanceStat(for: vehicle, mode: mode)
    }

    /// Shared with `CompactStatsLine`, so the melted header shows the very
    /// same figure the grid did.
    static func distanceStat(for vehicle: Vehicle, mode: DistanceStatMode) -> (value: String, unit: String) {
        let isMiles = vehicle.odometerUnit == .miles
        let unit = vehicle.odometerUnit.displayName.asInlineUnit
        guard let last = vehicle.lastOdometer else { return ("-", unit) }
        switch mode {
        case .tracked:
            return ("\(Int(vehicle.totalDistanceLogged).formatted())",
                    isMiles ? String(localized: "miles tracked") : String(localized: "kilometers tracked"))
        case .odometer:
            return ("\(Int(last).formatted())",
                    isMiles ? String(localized: "odometer miles") : String(localized: "odometer kilometers"))
        }
    }

    /// Efficiency of the most recent full-tank fill-up, from the same
    /// segment maths as the log cards and the dashboard average (see
    /// `Vehicle.segmentEfficiencies()`), so all three agree.
    private var lastFillUpEfficiency: Double? {
        let segments = vehicle.segmentEfficiencies()
        return (vehicle.fillUps ?? []).sorted { $0.date > $1.date }.lazy.compactMap { segments[$0.id] }.first
    }

    private var lastFillUp: FillUp? { (vehicle.fillUps ?? []).max { $0.date < $1.date } }

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            accessibilityStats
        } else if matchesValueSizes && serviceLoggingEnabled && selectedTab != .service {
            ViewThatFits(in: .horizontal) {
                matchedStats(value: .title2, caption: .subheadline)
                matchedStats(value: .title3, caption: .subheadline)
                matchedStats(value: .title3, caption: .caption)
                // Long translations ("coût total du carburant"): captions take
                // two lines before the figures shrink any further.
                matchedStats(value: .title2, caption: .caption, captionWidth: 88)
                matchedStats(value: .title3, caption: .caption, captionWidth: 86)
                matchedStats(value: .headline, caption: .caption, captionWidth: 86)
            }
        } else {
            equalColumns
        }
    }

    /// One row, every figure in the same size, columns as wide as they need.
    private func matchedStats(value: Font, caption: Font, captionWidth: CGFloat? = nil) -> some View {
        let distance = distanceStat(distanceStatMode)
        return HStack(alignment: .top, spacing: 0) {
            FlightyStatBox(value: distance.value, unit: distance.unit, alignment: .leading, valueFont: value, unitFont: caption, fillsColumn: false, unitWidth: captionWidth)
            Spacer(minLength: 8)
            FlightyStatBox(value: efficiencyValue, unit: vehicle.efficiencyUnit.rawValue, alignment: .center, valueFont: value, unitFont: caption, fillsColumn: false, unitWidth: captionWidth)
            Spacer(minLength: 8)
            FlightyStatBox(value: costValue, unit: costCaption, alignment: .trailing, valueFont: value, unitFont: caption, fillsColumn: false, unitWidth: captionWidth)
        }
    }

    private var equalColumns: some View {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    let distance = distanceStat(distanceStatMode)
                    FlightyStatBox(value: distance.value, unit: distance.unit, alignment: selectedTab == .service ? .center : .leading)

                    let isFuelStat = selectedTab != .service
                    if isFuelStat { FlightyStatBox(value: efficiencyValue, unit: vehicle.efficiencyUnit.rawValue, alignment: .center) }

                    FlightyStatBox(value: costValue, unit: costCaption, alignment: selectedTab == .service ? .center : .trailing)
                }
                if !serviceLoggingEnabled && selectedTab != .service { fuelOnlyStats }
            }
    }

    private var efficiencyValue: String {
        vehicle.averageEfficiency.map { String(format: "%.1f", locale: .current, $0) } ?? "-"
    }

    private var costValue: String {
        let cost = selectedTab != .service ? vehicle.headlineCost : vehicle.totalServiceCost
        return cost > 0 ? cost.formatted(.currency(code: vehicle.currencyRaw)) : "-"
    }

    private var costCaption: String {
        selectedTab != .service ? Self.fuelCostCaption(for: vehicle) : String(localized: "total service cost")
    }

    /// Accessibility text sizes: three columns can't hold the grown figures
    /// ("$6,0…"), so each stat gets its own full-width line, value then
    /// caption. Default sizes keep the three-column grid unchanged.
    private var accessibilityStats: some View {
        VStack(alignment: .leading, spacing: 6) {
            let distance = distanceStat(distanceStatMode)
            accessibilityStatLine(distance.value, distance.unit)
            if selectedTab != .service {
                accessibilityStatLine(efficiencyValue, vehicle.efficiencyUnit.rawValue)
            }
            accessibilityStatLine(costValue, costCaption)
            if !serviceLoggingEnabled && selectedTab != .service {
                let other = distanceStat(distanceStatMode == .tracked ? .odometer : .tracked)
                accessibilityStatLine(other.value, other.unit)
                accessibilityStatLine(lastFillUpEfficiency.map { String(format: "%.1f", locale: .current, $0) } ?? "-", String(localized: "last \(vehicle.efficiencyUnit.rawValue)"))
                accessibilityStatLine(lastFillUp.map { $0.totalCost.formatted(.currency(code: vehicle.currencyRaw)) } ?? "-", String(localized: "last fill-up cost"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }

    private func accessibilityStatLine(_ value: String, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: -2) {
            Text(value).font(.title2.weight(.heavy)).fontDesign(.rounded).tracking(-0.4).foregroundStyle(.primary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(caption).font(.subheadline.weight(.bold)).fontDesign(.rounded).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    /// "total energy cost" when the figure is charging (an EV, or a plug-in
    /// whose efficiency is per kWh), otherwise "total fuel cost".
    static func fuelCostCaption(for vehicle: Vehicle) -> String {
        let charging = vehicle.fuelType == .electric || (vehicle.fuelType.logsFuelAndCharging && vehicle.headlineCostKind == .electricity)
        return charging ? String(localized: "total energy cost") : String(localized: "total fuel cost")
    }

    /// Second row for fuel-only use: whichever distance figure the first
    /// row isn't showing, the last fill-up's efficiency, and its cost.
    private var fuelOnlyStats: some View {
        HStack(spacing: 12) {
            let other = distanceStat(distanceStatMode == .tracked ? .odometer : .tracked)
            FlightyStatBox(value: other.value, unit: other.unit, alignment: .leading)
            FlightyStatBox(value: lastFillUpEfficiency.map { String(format: "%.1f", locale: .current, $0) } ?? "-", unit: String(localized: "last \(vehicle.efficiencyUnit.rawValue)"), alignment: .center)
            FlightyStatBox(value: lastFillUp.map { $0.totalCost.formatted(.currency(code: vehicle.currencyRaw)) } ?? "-", unit: String(localized: "last fill-up cost"), alignment: .trailing)
        }
    }
}

/// `FlightyStatsGrid` boiled down to one line, for the dashboard sheet's
/// melted header: the same three figures (distance, efficiency, cost) with
/// their units as captions, then a badge for each alert card that has
/// scrolled out of view. The cost carries no caption on screen - the
/// currency symbol says what it is - but VoiceOver still hears the grid's
/// wording. Not used at accessibility text sizes, where one line can't
/// hold three figures; the pinned control stands alone there.
struct CompactStatsLine: View {
    @ObservedObject var vehicle: Vehicle
    let selectedTab: LogTabChoice
    var maintenanceDue = false
    var documentsDue = false
    @AppStorage(DistanceStatMode.storageKey) private var distanceStatMode: DistanceStatMode = .tracked

    var body: some View {
        let distance = FlightyStatsGrid.distanceStat(for: vehicle, mode: distanceStatMode)
        let isFuelStat = selectedTab != .service
        let cost = isFuelStat ? vehicle.headlineCost : vehicle.totalServiceCost
        let costText = cost > 0 ? cost.formatted(.currency(code: vehicle.currencyRaw)) : "-"
        let costCaption = isFuelStat ? FlightyStatsGrid.fuelCostCaption(for: vehicle) : String(localized: "total service cost")
        HStack(spacing: 10) {
            stat(distance.value, caption: distance.unit)
            if isFuelStat {
                separator
                stat(vehicle.averageEfficiency.map { String(format: "%.1f", locale: .current, $0) } ?? "-", caption: vehicle.efficiencyUnit.rawValue)
            }
            separator
            stat(costText, caption: nil)
                .accessibilityLabel(Text(verbatim: "\(costText) \(costCaption)"))
            Spacer(minLength: 0)
            if maintenanceDue { badge("wrench.and.screwdriver.fill", label: Text("MAINTENANCE DUE")) }
            if documentsDue { badge("doc.text.fill", label: Text("DOCUMENTS")) }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stat(_ value: String, caption: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value).font(.subheadline.weight(.heavy)).fontDesign(.rounded).foregroundStyle(.primary).monospacedDigit()
            if let caption, !caption.isEmpty {
                Text(caption).font(.caption.weight(.bold)).fontDesign(.rounded).foregroundStyle(.secondary)
            }
        }
        .minimumScaleFactor(0.8)
        .accessibilityElement(children: .combine)
    }

    private var separator: some View {
        Circle().fill(.tertiary).frame(width: 3, height: 3).accessibilityHidden(true)
    }

    /// Same orange as the alert cards it stands in for.
    private func badge(_ systemImage: String, label: Text) -> some View {
        Image(systemName: systemImage)
            .font(.caption.weight(.bold))
            .foregroundStyle(Color.accessibleOrange)
            .frame(width: 24, height: 24)
            .background(Color.accessibleOrange.opacity(0.15), in: Circle())
            .accessibilityLabel(label)
    }
}

struct FlightyStatBox: View {
    let value: String
    let unit: String
    var alignment: HorizontalAlignment
    var valueFont: Font = .title2
    var unitFont: Font = .subheadline
    /// False lets the box be as wide as its text instead of a full column.
    var fillsColumn = true
    /// Set to let the unit wrap onto a second line within this width.
    var unitWidth: CGFloat? = nil
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    
    var body: some View {
        // At accessibility sizes a 0.5 scale factor cancelled the growth, so
        // the floor rises and the unit may wrap instead.
        let scale: CGFloat = dynamicTypeSize.isAccessibilitySize ? 0.8 : 0.5
        // The value can't wrap, so it may shrink further than the unit: at
        // accessibility sizes 0.6 of the grown font is still bigger than the
        // default, and a four-figure total no longer truncates ("$6,04…").
        let valueScale: CGFloat = dynamicTypeSize.isAccessibilitySize ? 0.6 : 0.5
        VStack(alignment: alignment, spacing: -2) {
            // Text styles so the stats grow with the user's text size; the
            // scale factor still lets a long value fit its column.
            Text(value).font(valueFont.weight(.heavy)).fontDesign(.rounded).tracking(-0.4).foregroundStyle(.primary).monospacedDigit().lineLimit(1).minimumScaleFactor(valueScale)
            if !unit.isEmpty { Text(unit).font(unitFont.weight(.bold)).fontDesign(.rounded).foregroundStyle(.secondary).lineLimit(dynamicTypeSize.isAccessibilitySize || unitWidth != nil ? 2 : 1).minimumScaleFactor(scale)
                .multilineTextAlignment(alignment == .leading ? .leading : (alignment == .trailing ? .trailing : .center))
                .frame(width: unitWidth, alignment: alignment == .leading ? .leading : (alignment == .trailing ? .trailing : .center))
                .fixedSize(horizontal: false, vertical: unitWidth != nil) }
        }
        .accessibilityElement(children: .combine).frame(maxWidth: fillsColumn ? .infinity : nil, alignment: alignment == .leading ? .leading : (alignment == .trailing ? .trailing : .center)).padding(.vertical, 12)
    }
}

// MARK: - Timeline Row
struct TimelineRow: View {
    let event: VehicleEvent
    /// Events compare equal by id, so SwiftUI saw nothing to redraw after an
    /// edit. Observing the record covers its own edits; observing the vehicle
    /// covers a neighbour's, which can change this row's economy.
    @ObservedObject private var record: NSManagedObject
    @ObservedObject private var owner: NSManagedObject
    let isFirst: Bool
    let isLast: Bool
    let previousOdometer: Double?
    let distanceUnit: String
    /// Liquid Glass looks right over the dashboard's map/sheet, but washes out on
    /// flat pages like the trip detail. Those callers set this to false.
    var useGlassBackground: Bool = true

    init(event: VehicleEvent, isFirst: Bool, isLast: Bool, previousOdometer: Double?, distanceUnit: String, useGlassBackground: Bool = true) {
        self.event = event
        self.isFirst = isFirst
        self.isLast = isLast
        self.previousOdometer = previousOdometer
        self.distanceUnit = distanceUnit
        self.useGlassBackground = useGlassBackground
        let record: NSManagedObject
        switch event {
        case .fillUp(let fillUp): record = fillUp
        case .service(let service): record = service
        }
        self.record = record
        owner = event.vehicle ?? record
    }

    var dateAndTypeText: String {
        var parts = [event.date.formatted(date: .abbreviated, time: .omitted)]
        switch event {
        case .service(let s):
            parts.append(s.type.displayName)
        case .fillUp(let f):
            // Surface the grade alongside the row's efficiency figure, so a
            // lower MPG on an E85 tank is self-explanatory. Falls back to the
            // vehicle's usual grade for entries logged before grade tracking.
            if let gradeName = f.effectiveGradeName { parts.append(gradeName) }
            if let charger = f.chargerType { parts.append(charger.displayName) }
        }
        return parts.joined(separator: " • ")
    }

    /// "20% → 80% • 38 min" for a charge that recorded either.
    var chargeDetailText: String? {
        // An AdBlue / DEF top-up: show how much went in.
        if case .service(let s) = event, s.type == .adBlue, let volume = s.volume {
            return "\(String(format: "%.1f", locale: .current, volume)) \(s.vehicle?.fluidUnitLabel ?? "L")"
        }
        guard case .fillUp(let f) = event, f.unit == .kwh else { return nil }
        var parts: [String] = []
        if let start = f.startSoC, let end = f.endSoC { parts.append("\(Int(start.rounded()))% → \(Int(end.rounded()))%") }
        if let minutes = f.durationMinutes { parts.append(FillUp.durationText(minutes: minutes)) }
        return parts.isEmpty ? nil : parts.joined(separator: " • ")
    }

    /// Set on a fuel fill-up flagged "full" whose size is far below the vehicle's
    /// usual full tank - same rule as the warning in the Log Fuel form, so an
    /// older partial fill left on "full" is spotted too. Edit the log to fix it.
    var smallFullTankFlag: String? {
        guard case .fillUp(let f) = event, f.isFullTank, f.unit != .kwh,
              event.vehicle?.isSuspiciouslySmallFullTank(volume: f.volume(in: f.isSecondFuel ? event.vehicle?.secondFuelUnit ?? f.unit : event.vehicle?.fuelUnit ?? f.unit), excluding: f.id, secondFuel: f.isSecondFuel) == true else { return nil }
        return String(localized: "Small for a full tank - partial fill?")
    }

    var chargeSpeedText: String? {
        guard case .fillUp(let f) = event, let kw = f.averageChargingKW else { return nil }
        return String(format: String(localized: "%.1f kW avg"), locale: .current, kw)
    }
    
    var tripDistanceText: String? {
        if case .fillUp = event, let odo = event.odometer, let prev = previousOdometer, odo > prev {
            // The unit itself, never `distanceUnit`: that is translated, so
            // comparing it with "miles" called every mile "km" outside English.
            let isMiles = (event.vehicle?.odometerUnit ?? .miles) == .miles
            let distanceText = "\(Int(odo - prev).formatted()) \(isMiles ? String(localized: "mile") : String(localized: "km"))"
            return String(localized: "\(distanceText) trip")
        }
        return nil
    }
    
    var tripEfficiencyText: String? {
        if case .fillUp(let f) = event, let odo = event.odometer, let prev = previousOdometer, odo > prev, f.isFullTank, !f.missedPrevious {
            let dist = odo - prev
            let vol = f.volume
            guard vol > 0 else { return nil }
            if f.unit == .kwh {
                let unitString = (event.vehicle?.odometerUnit == .kilometers) ? "km/kWh" : "mi/kWh"
                return String(format: "%.1f %@", locale: .current, dist / vol, unitString)
            }
            let effUnit = event.vehicle?.efficiencyUnit ?? .mpgUS
            // Measured from the previous *full* tank across any partial fills
            // in between, so it matches the dashboard average - not from the
            // immediately preceding fill-up, which was wrong after a partial.
            guard let val = event.vehicle?.segmentEfficiencies()[f.id] else { return nil }
            
            let unitString: String
            switch effUnit {
            case .mpgUS: unitString = "MPG (US)"
            case .mpgUK: unitString = "MPG (UK)"
            case .l100km: unitString = "L/100km"
            case .kmPerLitre: unitString = "km/L"
            case .miPerKWh: unitString = "mi/kWh"
            case .kmPerKWh: unitString = "km/kWh"
            case .miPerKg: unitString = "mi/kg"
            case .kmPerKg: unitString = "km/kg"
            case .kg100km: unitString = "kg/100km"
            case .kmPerCubicMeter: unitString = "km/m³"
            case .cubicMeters100km: unitString = "m³/100km"
            }
            
            return String(format: "%.1f %@", locale: .current, val, unitString)
        }
        return nil
    }
    
    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                Rectangle().fill(isFirst ? Color.clear : Color(uiColor: .separator)).frame(width: 3)
                ZStack { Circle().fill(event.color).frame(width: 28, height: 28); Image(systemName: event.icon).font(.system(size: 14, weight: .bold)).foregroundColor(.white) }.padding(.vertical, 8).accessibilityHidden(true)
                Rectangle().fill(isLast ? Color.clear : Color(uiColor: .separator)).frame(width: 3)
            }.frame(width: 44)
            
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(event.title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    
                    Text(dateAndTypeText)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    
                    if let odo = event.odometer {
                        // Verbatim: as a localized format each half is isolated,
                        // which put the unit before the number in Arabic.
                        Text(verbatim: event.vehicle.map { $0.odometerUnit.text(for: odo) } ?? "\(Int(odo).formatted()) \(distanceUnit)")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let chargeText = chargeDetailText {
                        Text(chargeText)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let flag = smallFullTankFlag {
                        Label(flag, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.warningText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 6) {
                    Text(event.cost, format: .currency(code: event.vehicle?.currencyRaw ?? "USD"))
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(.primary)
                        .monospacedDigit()
                    
                    if let mpgText = tripEfficiencyText {
                        Text(mpgText)
                            .font(.body.weight(.bold))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    if let speedText = chargeSpeedText {
                        Text(speedText)
                            .font(.body.weight(.bold))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    
                    if let tripText = tripDistanceText {
                        Text(tripText)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }
            .padding()
            .applyLiquidGlassOrBackground(cornerRadius: 24, useGlass: useGlassBackground)
            .padding(.vertical, 6)
            .padding(.trailing, 24)
        }
    }
}

// MARK: - Vehicle Map Full View
struct VehicleMapView: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.colorScheme) var colorScheme
    @ObservedObject var vehicle: Vehicle
    @Binding var useSatellite: Bool
    let selectedTab: LogTabChoice
    let initialSelection: VehicleEvent?
    
    @State private var position: MapCameraPosition
    @State private var selectedItemID: UUID?
    @State private var eventToView: VehicleEvent?
    
    init(vehicle: Vehicle, useSatellite: Binding<Bool>, selectedTab: LogTabChoice, initialSelection: VehicleEvent? = nil) {
        self.vehicle = vehicle
        self._useSatellite = useSatellite
        self.selectedTab = selectedTab
        self.initialSelection = initialSelection
        self._selectedItemID = State(initialValue: initialSelection?.id)
        self._position = State(initialValue: (initialSelection?.coordinate != nil) ? .region(MKCoordinateRegion(center: initialSelection!.coordinate!, latitudinalMeters: 1000, longitudinalMeters: 1000)) : .automatic)
    }
    
    var timelineEvents: [VehicleEvent] {
        ((vehicle.fillUps ?? []).map(VehicleEvent.fillUp) + (vehicle.services ?? []).map(VehicleEvent.service)).filter { ev in
            ev.coordinate != nil && (selectedTab == .fuel ? String(describing: ev).contains("fillUp") : String(describing: ev).contains("service"))
        }.sorted { $0.date < $1.date }
    }
    
    var body: some View {
        ZStack {
            FlightPathMap(events: timelineEvents, showLines: false, mapStyle: colorScheme == .dark ? .standard : (useSatellite ? .imagery : .standard), bottomPadding: 0, selectedItemID: $selectedItemID, position: $position, clustersNearbyStops: true)
                .onChange(of: selectedItemID) { _, newID in if let id = newID, let ev = timelineEvents.first(where: { $0.id == id }), let coord = ev.coordinate { withAnimation(.easeInOut(duration: 0.5)) { position = .region(MKCoordinateRegion(center: coord, latitudinalMeters: 250, longitudinalMeters: 250)) } } }
                .sheet(item: $eventToView) { ev in RecordReadOnlyDetailView(event: ev).onDisappear { selectedItemID = nil } }
            
            VStack {
                Spacer()
                if let id = selectedItemID, let event = timelineEvents.first(where: { $0.id == id }) {
                    SelectedEventCard(event: event) { eventToView = event }
                }
            }
        }
        .animation(.easeInOut, value: selectedItemID).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.primary).font(.title3) }.accessibilityLabel("Close").macHelp("Close") }
            if colorScheme != .dark { ToolbarItem(placement: .topBarTrailing) { Button { useSatellite.toggle() } label: { Image(systemName: useSatellite ? "map.fill" : "globe.americas.fill").foregroundStyle(.primary) }.accessibilityLabel(useSatellite ? Text("Show Standard Map") : Text("Show Satellite Map")) } }
        }
    }
}

// MARK: - Trip Map View (Full Screen)
struct TripMapView: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.colorScheme) var colorScheme
    @ObservedObject var trip: Trip
    let events: [VehicleEvent]
    
    @State private var useSatellite = false
    @State private var position: MapCameraPosition = .automatic
    @State private var selectedItemID: UUID?
    @State private var eventToView: VehicleEvent?
    
    var body: some View {
        ZStack {
            FlightPathMap(events: events, showLines: true, mapStyle: colorScheme == .dark ? .standard : (useSatellite ? .imagery : .standard), bottomPadding: 0, selectedItemID: $selectedItemID, position: $position)
                .onChange(of: selectedItemID) { _, newID in if let id = newID, let ev = events.first(where: { $0.id == id }), let coord = ev.coordinate { withAnimation(.easeInOut(duration: 0.5)) { position = .region(MKCoordinateRegion(center: coord, latitudinalMeters: 250, longitudinalMeters: 250)) } } }
                .sheet(item: $eventToView) { ev in RecordReadOnlyDetailView(event: ev).onDisappear { selectedItemID = nil } }
            
            VStack {
                Spacer()
                if let id = selectedItemID, let event = events.first(where: { $0.id == id }) {
                    SelectedEventCard(event: event) { eventToView = event }
                }
            }
        }
        .animation(.easeInOut, value: selectedItemID).navigationTitle(trip.name).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.primary).font(.title3) }.accessibilityLabel("Close").macHelp("Close") }
            if colorScheme != .dark { ToolbarItem(placement: .topBarTrailing) { Button { useSatellite.toggle() } label: { Image(systemName: useSatellite ? "map.fill" : "globe.americas.fill").foregroundStyle(.primary) }.accessibilityLabel(useSatellite ? Text("Show Standard Map") : Text("Show Satellite Map")) } }
        }
    }
}

// MARK: - Record Detail View
struct RecordReadOnlyDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let event: VehicleEvent
    /// Duo's left pane of Split View keeps its controls on the leading side, so
    /// Done moves there too.
    var doneOnLeading: Bool = false

    /// Hands the stop to Apple Maps, named so it shows up as the stop's label.
    private func openInAppleMaps(_ coordinate: CLLocationCoordinate2D) {
        let item: MKMapItem
        if #available(iOS 26.0, *) {
            item = MKMapItem(location: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude), address: nil)
        } else {
            item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        }
        item.name = event.title
        item.openInMaps()
    }
    var body: some View {
        NavigationStack {
            List {
                // Where it happened. The pop-up covers most of the map it was opened
                // from (and on Duo it docks over the map half), so the stop gets its
                // own small map. Static, since a pannable map inside a list fights the
                // list's own scrolling; tapping it opens the stop in Apple Maps instead.
                if let coordinate = event.coordinate {
                    Section {
                        Button { openInAppleMaps(coordinate) } label: {
                            Map(initialPosition: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 1500, longitudinalMeters: 1500)), interactionModes: []) {
                                StopPin(event: event, coordinate: coordinate, style: MapPinStyle(rawValue: UserDefaults.standard.string(forKey: MapPinStyle.storageKey) ?? "") ?? .circles)
                            }
                            .frame(height: 180)
                            .overlay(alignment: .bottomTrailing) {
                                Label("Open in Maps", systemImage: "arrow.up.forward.app")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(.regularMaterial, in: Capsule())
                                    .padding(8)
                            }
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Open \(event.title) in Apple Maps")
                        .accessibilityAddTraits(.isButton)
                    }
                }
                Section("Log Information") { LabeledContent("Location", value: event.title); LabeledContent("Date", value: event.date.formatted(date: .abbreviated, time: .shortened)); LabeledContent("Cost", value: event.cost.formatted(.currency(code: event.vehicle?.currencyRaw ?? "USD"))); if let odo = event.odometer { LabeledContent("Odometer", value: "\(Int(odo).formatted())") } }
                switch event {
                case .fillUp(let f):
                    Section("Fuel Details") { LabeledContent("Volume", value: "\(f.volume) \(f.unit.displayName)"); if let gradeName = f.effectiveGradeName { LabeledContent("Fuel Grade", value: gradeName) };LabeledContent("Price per Unit", value: f.pricePerUnit.formatted(.currency(code: event.vehicle?.currencyRaw ?? "USD"))); if f.isFullTank { LabeledContent("Fill Type", value: "Full Tank") }; if f.missedPrevious { Label(f.unit == .kwh ? "A charge before this one wasn't logged" : "A fill-up before this one wasn't logged", systemImage: "questionmark.circle").foregroundStyle(.secondary) } }
                    if f.unit == .kwh, f.chargerType != nil || f.startSoC != nil || f.durationMinutes != nil || (f.sessionFee ?? 0) > 0 || f.ratePlanName != nil {
                        Section("Charging Session") {
                            if let charger = f.chargerType { LabeledContent("Charger Type", value: charger.displayName) }
                            if let start = f.startSoC, let end = f.endSoC { LabeledContent("Battery", value: "\(Int(start.rounded()))% → \(Int(end.rounded()))%") }
                            if let minutes = f.durationMinutes { LabeledContent("Duration", value: FillUp.durationText(minutes: minutes)) }
                            if let kw = f.averageChargingKW { LabeledContent("Average Speed", value: String(format: "%.1f kW", locale: .current, kw)) }
                            if let plan = f.ratePlanName { LabeledContent("Rate Plan", value: plan) }
                            if let off = f.offPeakKWh {
                                LabeledContent("Off-Peak Energy", value: String(format: "%.1f kWh", locale: .current, off))
                                LabeledContent("Peak Energy", value: String(format: "%.1f kWh", locale: .current, max(0, f.volume - off)))
                            }
                            if let fee = f.sessionFee, fee > 0 { LabeledContent("Session Fee", value: fee.formatted(.currency(code: event.vehicle?.currencyRaw ?? "USD"))) }
                        }
                    }
                    if !f.notes.isEmpty { Section("Notes") { Text(f.notes).font(.body) } }
                case .service(let s):
                    Section("Service Details") { LabeledContent("Type", value: s.type.displayName); if let volume = s.volume { LabeledContent("\(AdBlueNaming.name) Added", value: "\(String(format: "%.1f", locale: .current, volume)) \(event.vehicle?.fluidUnitLabel ?? "L")") } }
                    if !s.notes.isEmpty { Section("Notes") { Text(s.notes).font(.body) } }
                }
                
                if let pdf = event.pdfData {
                    Section { PDFAttachmentRow(pdf: .constant(pdf), title: event.title, isEditable: false) }
                }
                if let rData = event.receiptData, let uiImage = UIImage(data: rData) {
                    Section("Receipt") {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .accessibilityLabel("Receipt photo")
                    }
                }
            }
            .navigationTitle(event.title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: doneOnLeading ? .topBarLeading : .topBarTrailing) { Button("Done") { dismiss() }.font(.headline) } }
        }
    }
}


