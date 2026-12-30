// xcode: set sdk=iOS

//
//  TripViews.swift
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

// MARK: - Trips View
struct TripsListView: View {
    @ObservedObject var vehicle: Vehicle
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "startDate", ascending: false)]) private var allTripsResults: FetchedResults<Trip>
    private var allTrips: [Trip] { Array(allTripsResults) }
    @FetchRequest(sortDescriptors: []) private var categoriesResults: FetchedResults<TripCategory>
    private var categories: [TripCategory] { Array(categoriesResults) }
    @Environment(\.managedObjectContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var showingAdd = false
    @State private var tripToEdit: Trip?
    /// Sidebar selection on iPad, and on an unfolded Duo. Unused in a compact
    /// width, which pushes instead.
    @State private var selectedDestination: TripDestination?

    @AppStorage(Milestones.enabledKey) private var milestonesEnabled = true

    enum TripDestination: Hashable {
        case costCalculator, monthlyReports, yearReview, milestones, trip(UUID)
    }

    var trips: [Trip] { allTrips.filter { $0.vehicle?.id == vehicle.id } }

    /// Width of Duo's reserved trailing column (status bar / camera cluster)
    /// when one exists, else 0 - read from the trailing safe-area inset, with
    /// the same >70pt threshold the dashboard uses so an ordinary landscape
    /// iPhone's small notch inset doesn't count.
    @State private var trailingInset: CGFloat = 0
    private var trailingClusterWidth: CGFloat { trailingInset > 70 ? trailingInset : 0 }

    /// How far below the top edge the relocated buttons start, to clear the
    /// status cluster. Same calibrated value as the dashboard's
    /// `MainDashboardView.trailingClusterHeightEstimate`.
    private static let clusterClearance: CGFloat = 130
    private static let relocatedButtonDiameter: CGFloat = 44

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                padLayout
            } else {
                phoneLayout
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.trailing } action: { trailingInset = $0 }
        .overlay(alignment: .topTrailing) {
            if horizontalSizeClass == .regular && trailingClusterWidth > 0 { relocatedButtons }
        }
        .sheet(isPresented: $showingAdd) { NavigationStack { AddTripView(defaultVehicle: vehicle) } }
        .sheet(item: $tripToEdit) { t in NavigationStack { AddTripView(editingTrip: t) } }
        .onAppear { if categories.isEmpty { [String(localized: "Business"), String(localized: "Personal"), String(localized: "Vacation")].forEach { modelContext.insert(TripCategory(name: $0)) }; try? modelContext.save() } }
    }

    /// One list that pushes to its destinations, the way it always has. Right
    /// for a phone, where a sidebar would only add a level to dive through.
    private var phoneLayout: some View {
        NavigationStack {
            ZStack {
                Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
                List {
                    Section {
                        NavigationLink(destination: TripCostCalculatorView(vehicle: vehicle)) {
                            HStack {
                                Image(systemName: "dollarsign.arrow.circlepath")
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 24)
                                    .accessibilityHidden(true)
                                Text("Trip Cost Calculator")
                                    .font(.headline.weight(.bold))
                            }
                            .padding(.vertical, 4)
                        }
                        .listRowBackground(Color(uiColor: .secondarySystemGroupedBackground))
                        NavigationLink(destination: MonthlyReportsView(vehicle: vehicle)) {
                            HStack {
                                Image(systemName: "clock.arrow.circlepath")
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(Color.accentColor)
                                    .accessibilityHidden(true)
                                    .frame(width: 24)
                                Text("Monthly Reports")
                                    .font(.headline.weight(.bold))
                            }
                            .padding(.vertical, 4)
                        }
                        .listRowBackground(Color(uiColor: .secondarySystemGroupedBackground))
                        NavigationLink(destination: YearReviewView(vehicle: vehicle)) {
                            HStack {
                                Image(systemName: "calendar")
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(Color.accentColor)
                                    .accessibilityHidden(true)
                                    .frame(width: 24)
                                Text("Year in Review")
                                    .font(.headline.weight(.bold))
                            }
                            .padding(.vertical, 4)
                        }
                        .listRowBackground(Color(uiColor: .secondarySystemGroupedBackground))
                        if milestonesEnabled {
                            NavigationLink(destination: MilestonesView(vehicle: vehicle)) {
                                HStack {
                                    Image(systemName: "checkmark.seal")
                                        .font(.title3.weight(.bold))
                                        .foregroundStyle(Color.accentColor)
                                        .accessibilityHidden(true)
                                        .frame(width: 24)
                                    Text("Milestones")
                                        .font(.headline.weight(.bold))
                                }
                                .padding(.vertical, 4)
                            }
                            .listRowBackground(Color(uiColor: .secondarySystemGroupedBackground))
                        }
                    }
                    Section("Trip Log") {
                        ForEach(trips) { trip in
                            NavigationLink(destination: TripDetailView(trip: trip)) { TripRow(trip: trip) }
                            .swipeActions(edge: .leading) { Button { tripToEdit = trip } label: { Label("Edit", systemImage: "pencil") } }
                            .macContextMenu { tripMenu(trip) }.listRowBackground(Color(uiColor: .secondarySystemGroupedBackground))
                        }.onDelete(perform: deleteTrips)
                    }
                }
                .overlay(emptyStateOverlay)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Trips")
            .toolbar { closeButton; addButton }
        }
    }

    /// The same rows in a sidebar, with whichever one is selected shown
    /// alongside rather than pushed over it - the calculator and monthly
    /// reports read as destinations in their own right, so they're selectable
    /// rows too rather than being buried above a list that's otherwise all
    /// trips.
    private var padLayout: some View {
        NavigationSplitView {
            List(selection: $selectedDestination) {
                Section {
                    Label("Trip Cost Calculator", systemImage: "dollarsign.arrow.circlepath")
                        .tag(TripDestination.costCalculator)
                    Label("Monthly Reports", systemImage: "clock.arrow.circlepath")
                        .tag(TripDestination.monthlyReports)
                    Label("Year in Review", systemImage: "calendar")
                        .tag(TripDestination.yearReview)
                    if milestonesEnabled {
                        Label("Milestones", systemImage: "checkmark.seal")
                            .tag(TripDestination.milestones)
                    }
                }
                Section("Trip Log") {
                    ForEach(trips) { trip in
                        TripRow(trip: trip)
                            .tag(TripDestination.trip(trip.id))
                            .swipeActions(edge: .leading) { Button { tripToEdit = trip } label: { Label("Edit", systemImage: "pencil") } }
                            .macContextMenu { tripMenu(trip) }
                    }.onDelete(perform: deleteTrips)
                }
            }
            .overlay(emptyStateOverlay)
            .navigationTitle("Trips")
            #if DEBUG && targetEnvironment(macCatalyst)
            // Mac store screenshots: `-DebugOpenTrip "Cross Country"` opens
            // that trip, since nothing can click the sidebar for the capture.
            .onAppear {
                if selectedDestination == nil, let name = UserDefaults.standard.string(forKey: "DebugOpenTrip"),
                   let trip = trips.first(where: { $0.name == name }) {
                    selectedDestination = .trip(trip.id)
                }
            }
            #endif
            // With Duo's trailing column present, close and add move out of
            // the sidebar into that column (see `relocatedButtons`).
            .toolbar { if trailingClusterWidth == 0 { closeButton; addButton } }
            // The sidebar toggle is dropped - requested directly.
            .toolbar(removing: .sidebarToggle)
        } detail: {
            // Its own stack, so a selected trip can still push to its edit sheet
            // or map without disturbing the sidebar's selection.
            NavigationStack {
                switch selectedDestination {
                case .costCalculator:
                    TripCostCalculatorView(vehicle: vehicle)
                case .monthlyReports:
                    MonthlyReportsView(vehicle: vehicle)
                case .yearReview:
                    YearReviewView(vehicle: vehicle)
                case .milestones:
                    MilestonesView(vehicle: vehicle)
                case .trip(let id):
                    if let trip = trips.first(where: { $0.id == id }) {
                        TripDetailView(trip: trip)
                    } else {
                        ContentUnavailableView("Trip Deleted", systemImage: "map.slash")
                    }
                case nil:
                    ContentUnavailableView("Select a Trip", systemImage: "map", description: Text("Choose a trip from the list, or use the calculator above it."))
                    // The Mac names the window after the detail column; with
                    // nothing selected that fell back to the app's name.
                    #if targetEnvironment(macCatalyst)
                        .navigationTitle("Trips")
                    #endif
                }
            }
        }
    }

    @ViewBuilder
    private var emptyStateOverlay: some View {
        if trips.isEmpty {
            VStack { Spacer(); ContentUnavailableView("No Trips", systemImage: "map", description: MacWording.isMac ? Text("Click + to log your first trip for \(vehicle.name).") : Text("Tap + to log your first trip for \(vehicle.name).")); Spacer() }.offset(y: 40)
        }
    }

    /// Close and add as a vertical pair in Duo's reserved trailing column,
    /// below the status cluster - centred in the column the same way the
    /// dashboard's relocated icons are (including its 6pt correction, since
    /// the column isn't flush against the true trailing edge).
    /// `ignoresSafeArea` lets the buttons reach into the column at all.
    private var relocatedButtons: some View {
        VStack(spacing: 12) {
            Button { dismiss() } label: { relocatedButtonLabel("xmark") }
                .accessibilityLabel("Close").macHelp("Close")
            Button { showingAdd = true } label: { relocatedButtonLabel("plus") }
                .accessibilityLabel("Add Trip").macHelp("Add Trip")
        }
        .buttonStyle(.plain)
        // One extra button slot (44 + 12 spacing) below the cluster: the
        // detail pane's own NavigationStack puts the system's back button
        // into this same column, directly under the status cluster, whenever
        // something is pushed (e.g. a monthly report) - confirmed on-device
        // that starting right at `clusterClearance` drew the close button on
        // top of it. Always reserving the slot keeps these clear whether or
        // not a back button is showing.
        .padding(.top, Self.clusterClearance + Self.relocatedButtonDiameter + 12)
        .padding(.trailing, max(0, (trailingClusterWidth - Self.relocatedButtonDiameter) / 2 + 6))
        .ignoresSafeArea(.container, edges: .trailing)
    }

    @ViewBuilder
    private func relocatedButtonLabel(_ systemImage: String) -> some View {
        let icon = Image(systemName: systemImage)
            .font(.title3.weight(.semibold))
            .foregroundStyle(.primary)
            .frame(width: Self.relocatedButtonDiameter, height: Self.relocatedButtonDiameter)
        if #available(iOS 26.0, *) {
            icon.glassCircle()
        } else {
            icon.background(.regularMaterial, in: Circle())
        }
    }

    private var closeButton: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.primary).font(.title3) }
                .accessibilityLabel("Close").macHelp("Close")
        }
    }

    private var addButton: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button { showingAdd = true } label: { Image(systemName: "plus.circle.fill").font(.title2) }
                .accessibilityLabel("Add Trip").macHelp("Add Trip")
        }
    }

    /// The trip row's swipe actions as menu items, for the Mac's context menu.
    @ViewBuilder
    private func tripMenu(_ trip: Trip) -> some View {
        Button { tripToEdit = trip } label: { Label("Edit", systemImage: "pencil") }
        Button(role: .destructive) {
            if let index = trips.firstIndex(where: { $0.id == trip.id }) { deleteTrips(at: IndexSet(integer: index)) }
        } label: { Label("Delete", systemImage: "trash") }
    }

    private func deleteTrips(at offsets: IndexSet) {
        for i in offsets {
            let trip = trips[i]
            trip.vehicle?.trips?.removeAll(where: { $0.id == trip.id })
            modelContext.delete(trip)
        }
        try? modelContext.save()
    }
}

struct TripRow: View {
    /// "Dec 14 – 16, 2026": short enough for one line on every iPhone.
    static func dates(of trip: Trip) -> String {
        guard trip.endDate > trip.startDate else { return trip.startDate.formatted(date: .abbreviated, time: .omitted) }
        return (trip.startDate..<trip.endDate).formatted(date: .abbreviated, time: .omitted)
    }

    @ObservedObject var trip: Trip
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // In one line where it fits; iPads show this list in a narrow column.
            ViewThatFits(in: .horizontal) {
                HStack { title.lineLimit(1); Spacer(); labels }
                VStack(alignment: .leading, spacing: 6) { title; labels }
            }
            HStack { Image(systemName: "clock").accessibilityHidden(true); if trip.startDate == .distantPast { Text("All Time") } else if trip.endDate == .distantFuture { Text(trip.startDate, format: .dateTime.year().month(.abbreviated).day()); Text("-"); Text("Present") } else { Text(verbatim: Self.dates(of: trip)) } }.font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            if let dist = trip.distance, dist > 0 { HStack { Image(systemName: "point.topleft.down.curvedto.point.bottomright.up").accessibilityHidden(true); distanceText(dist).monospacedDigit(); if let worth = trip.mileageValue { Text(verbatim: "· " + worth.formatted(.currency(code: trip.vehicle?.currencyRaw ?? "USD"))).monospacedDigit().foregroundStyle(.secondary) } }.font(.caption.weight(.heavy)) }
        }.padding(.vertical, 4)
    }

    private var title: some View { Text(trip.name).font(.headline.weight(.bold)) }

    private var labels: some View {
        HStack {
            if let vehicle = trip.vehicle { label(vehicle.name, color: .blue) }
            if let category = trip.category { label(category.name, color: .secondary) }
        }
    }

    private func label(_ text: String, color: Color) -> some View {
        Text(text).font(.caption.weight(.heavy)).lineLimit(1).padding(.horizontal, 8).padding(.vertical, 4).background(color.opacity(0.2), in: Capsule())
    }

    /// The trip's length in its vehicle's unit ("250 miles"). A trip with no
    /// vehicle has no unit to name, so it keeps the generic wording.
    private func distanceText(_ dist: Double) -> Text {
        if let unit = trip.vehicle?.odometerUnit {
            return Text(verbatim: unit.text(for: dist))
        }
        return Text("\(Int(dist).formatted()) distance")
    }
}

struct TripDetailView: View {
    @ObservedObject var trip: Trip
    @FetchRequest(sortDescriptors: []) private var allFillUpsResults: FetchedResults<FillUp>
    private var allFillUps: [FillUp] { Array(allFillUpsResults) }
    @FetchRequest(sortDescriptors: []) private var allServicesResults: FetchedResults<ServiceRecord>
    private var allServices: [ServiceRecord] { Array(allServicesResults) }
    
    @State private var showingEdit = false
    @State private var selectedEventID: UUID?
    @State private var eventToEdit: VehicleEvent?
    @State private var mapEventToView: VehicleEvent?
    @State private var showFullScreenMap = false
    
    var relevantEvents: [VehicleEvent] {
        let f = allFillUps.filter { fill in if let tv = trip.vehicle, fill.vehicle?.id != tv.id { return false }; guard fill.date >= trip.startDate && fill.date <= trip.endDate else { return false }; if let tStart = trip.startOdometer, let tEnd = trip.endOdometer, let fOdo = fill.odometer { return fOdo >= tStart && fOdo <= tEnd }; return true }.map { VehicleEvent.fillUp($0) }
        let s = allServices.filter { service in if let tv = trip.vehicle, service.vehicle?.id != tv.id { return false }; guard service.date >= trip.startDate && service.date <= trip.endDate else { return false }; if let tStart = trip.startOdometer, let tEnd = trip.endOdometer { return service.odometer >= tStart && service.odometer <= tEnd }; return true }.map { VehicleEvent.service($0) }
        return (f + s).sorted { $0.date > $1.date }
    }
    var totalTripCost: Double { relevantEvents.map(\.cost).reduce(0, +) }
    /// The caption under the trip's distance, in the form that follows it.
    var vehicleDistanceUnit: String {
        guard let unit = trip.vehicle?.odometerUnit ?? allFillUps.first?.vehicle?.odometerUnit else { return String(localized: "distance") }
        return derivedDistance.map { unit.word(for: $0) } ?? unit.displayName.asInlineUnit
    }

    /// Total fuel logged during the trip, used for the trip efficiency figure.
    var tripFuelVolume: Double {
        relevantEvents.reduce(0) { total, event in
            if case .fillUp(let fill) = event { return total + fill.volume }
            return total
        }
    }
    /// The trip's own odometer span when both readings were entered, else the
    /// span of the odometer readings on the fill-ups and services inside it -
    /// so an "all time" trip without start/end readings still has a distance.
    var derivedDistance: Double? {
        if let d = trip.distance { return d }
        let odos = relevantEvents.compactMap(\.odometer)
        guard let lo = odos.min(), let hi = odos.max(), hi > lo else { return nil }
        return hi - lo
    }
    /// Trip efficiency (distance / fuel logged), in the vehicle's efficiency unit.
    var tripEfficiency: Double? {
        guard let v = trip.vehicle, let dist = derivedDistance, dist > 0, tripFuelVolume > 0 else { return nil }
        return EfficiencyConverter.convert(distance: dist, odometerUnit: v.odometerUnit, volume: tripFuelVolume, fuelUnit: v.fuelUnit, to: v.efficiencyUnit)
    }
    var efficiencyUnitLabel: String { trip.vehicle?.efficiencyUnit.rawValue ?? "MPG (US)" }

    var body: some View {
        ZStack(alignment: .top) {
            Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
                .sheet(isPresented: $showingEdit) { NavigationStack { AddTripView(editingTrip: trip) } }
                .sheet(item: $eventToEdit) { ev in NavigationStack { switch ev { case .fillUp(let f): if let v = f.vehicle { AddFillUpView(vehicle: v, editingFillUp: f) }; case .service(let s): if let v = s.vehicle { AddServiceView(vehicle: v, editingService: s) } } } }
                .sheet(item: $mapEventToView) { ev in RecordReadOnlyDetailView(event: ev).onDisappear { selectedEventID = nil } }
                .fullScreenCover(isPresented: $showFullScreenMap) { NavigationStack { TripMapView(trip: trip, events: relevantEvents) } }
            
            ScrollView {
                VStack(spacing: 0) {
                    if !relevantEvents.filter({ $0.coordinate != nil }).isEmpty {
                        ZStack(alignment: .topTrailing) {
                            FlightPathMap(events: relevantEvents, showLines: true, mapStyle: .standard, bottomPadding: 0, selectedItemID: $selectedEventID, position: .constant(.automatic), reservesRoomForAnnotationLabels: true)
                                .frame(height: 250).clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous)).padding(.horizontal, 8).padding(.top, 8)
                                .onChange(of: selectedEventID) { _, newID in if let id = newID, let ev = relevantEvents.first(where: { $0.id == id }) { mapEventToView = ev; selectedEventID = nil } }
                            Button { showFullScreenMap = true } label: { Image(systemName: "arrow.up.left.and.arrow.down.right").font(.subheadline.weight(.bold)).foregroundColor(.primary).padding(10).background(.regularMaterial).clipShape(Circle()).shadow(radius: 2) }.padding(16).hoverEffect(.highlight).accessibilityLabel("Expand Map")
                        }.padding(.horizontal, 8).padding(.top, 8)
                    }
                    HStack(spacing: 12) {
                        let code = trip.vehicle?.currencyRaw ?? "USD"
                        FlightyStatBox(value: totalTripCost.formatted(.currency(code: code)), unit: String(localized: "total \(code) cost"), alignment: .center)
                        FlightyStatBox(value: tripEfficiency.map { String(format: "%.1f", locale: .current, $0) } ?? "-", unit: efficiencyUnitLabel, alignment: .center)
                        FlightyStatBox(value: derivedDistance.map { "\(Int($0).formatted())" } ?? "-", unit: vehicleDistanceUnit, alignment: .center)
                    }.padding()
                    
                    VStack(alignment: .leading, spacing: 0) {
                        Text("TRIP LOGS").font(.caption.weight(.bold)).foregroundStyle(.secondary).padding(.horizontal, 24).padding(.bottom, 8)
                        if relevantEvents.isEmpty { Text("No logs found for this trip.").font(.subheadline).foregroundStyle(.secondary).padding(.horizontal, 24).padding(.top, 16) } else {
                            ForEach(Array(relevantEvents.enumerated()), id: \.element.id) { index, event in
                                TimelineRow(event: event, isFirst: index == 0, isLast: index == relevantEvents.count - 1, previousOdometer: relevantEvents[(index + 1)...].first(where: { $0.odometer != nil })?.odometer, distanceUnit: vehicleDistanceUnit, useGlassBackground: false)
                                .contentShape(Rectangle()).onTapGesture { eventToEdit = event }.accessibilityAddTraits(.isButton)
                                .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityHint("Edits this log")
                            }
                        }
                    }
                }
            }
        }.navigationTitle(trip.name).toolbar { Button("Edit") { showingEdit = true } }
    }
}

struct AddTripView: View {
    @Environment(\.managedObjectContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    var defaultVehicle: Vehicle?, editingTrip: Trip?
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "name", ascending: true)]) private var allVehiclesResults: FetchedResults<Vehicle>
    private var allVehicles: [Vehicle] { Array(allVehiclesResults) }
    @FetchRequest(sortDescriptors: []) private var categoriesResults: FetchedResults<TripCategory>
    private var categories: [TripCategory] { Array(categoriesResults) }
    
    @State private var name: String = ""
    @State private var startDate: Date = .now
    @State private var endDate: Date = .now
    @State private var startOdoStr: String = ""
    @State private var endOdoStr: String = ""
    @State private var selectedVehicle: Vehicle?
    @State private var selectedCategory: TripCategory?

    var body: some View {
        Form {
            Section("Trip Identity") {
                FormTextField(title: "Trip Name", placeholder: "e.g., Roadtrip", text: $name)
                Picker("Vehicle", selection: $selectedVehicle) { Text("Select a Vehicle").tag(Vehicle?.none); ForEach(allVehicles) { v in Text(v.name).tag(v as Vehicle?) } }
                Picker("Category", selection: $selectedCategory) { Text("None").tag(TripCategory?.none); ForEach(FamilySharing.shared.compatibleCategories(for: selectedVehicle, from: categories)) { c in Text(c.name).tag(c as TripCategory?) } }
            }
            Section("Date & Time") { DatePicker("Start Date", selection: $startDate); DatePicker("End Date", selection: $endDate) }
            Section("Distance Tracking (Optional)") {
                FormTextField(title: "Start Odometer", placeholder: "0.0", text: $startOdoStr, keyboardType: .decimalPad)
                FormTextField(title: "End Odometer", placeholder: "0.0", text: $endOdoStr, keyboardType: .decimalPad)
            }
        }
        .formTitle(editingTrip == nil ? Text("Log Trip") : Text("Edit Trip"))
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("Save") { saveTrip() }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) } }
        .onAppear { if let t = editingTrip { name = t.name; startDate = t.startDate; endDate = t.endDate; if let so = t.vehicle?.dashboardOdometer(t.startOdometer, on: t.startDate) ?? t.startOdometer { startOdoStr = so.odometerString }; if let eo = t.vehicle?.dashboardOdometer(t.endOdometer, on: t.endDate) ?? t.endOdometer { endOdoStr = eo.odometerString }; selectedVehicle = t.vehicle; selectedCategory = t.category } else { selectedVehicle = defaultVehicle ?? allVehicles.first } }
    }
    
    private func saveTrip() {
        let startReading = Double(startOdoStr.odometerNormalized), endReading = Double(endOdoStr.odometerNormalized)
        let startOdo = selectedVehicle?.totalOdometer(startReading, on: startDate) ?? startReading
        let endOdo = selectedVehicle?.totalOdometer(endReading, on: endDate) ?? endReading
        if let t = editingTrip { t.name = name; t.startDate = startDate; t.endDate = endDate; t.startOdometer = startOdo; t.endOdometer = endOdo; t.vehicle = selectedVehicle; t.category = selectedCategory } else {
            let newTrip = Trip(name: name, startDate: startDate, endDate: endDate, startOdometer: startOdo, endOdometer: endOdo, category: selectedCategory, vehicle: selectedVehicle)
            modelContext.insert(newTrip)
            if selectedVehicle?.trips == nil { selectedVehicle?.trips = [] }
            selectedVehicle?.trips?.append(newTrip)
        }
        
        // Force UI update
        if let v = selectedVehicle {
            let temp = v.fuelUnitRaw
            v.fuelUnitRaw = ""
            v.fuelUnitRaw = temp
        }
        
        try? modelContext.save(); dismiss()
    }
}
