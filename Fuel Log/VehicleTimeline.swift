// xcode: set sdk=iOS

//
//  VehicleTimeline.swift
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

// MARK: - Empty State
/// The garage with no vehicles in it: a new user's first screen after the
/// welcome pages, and what anyone sees after archiving or deleting their
/// last vehicle. Besides adding a vehicle it offers every way to arrive
/// with data: a CSV from another app, a Fuel Log backup, or a shared vehicle.
struct EmptyGarageView: View {
    @Binding var showingAdd: Bool
    @Environment(\.managedObjectContext) private var modelContext
    @StateObject private var csvImporter = CSVImporter()
    @AppStorage("lastSelectedVehicleID") private var lastSelectedVehicleID: String = ""
    /// Every vehicle, archived ones included (this screen shows whenever
    /// none are unarchived).
    @FetchRequest(sortDescriptors: []) private var storedVehicles: FetchedResults<Vehicle>

    /// What the one file importer is currently picking. (One importer for
    /// both kinds: two `fileImporter`s on the same view don't both present.)
    private enum FileKind { case csv, backup }

    @State private var showingImportSourcePicker = false
    @State private var showFileImporter = false
    @State private var fileKind: FileKind = .csv
    @State private var pendingImportSource: ImportSource = .none
    @State private var selectedEncoding: ExportEncoding = .utf8
    /// Set when an import added no records, so the empty garage doesn't just
    /// sit there unchanged with no explanation.
    @State private var showingNothingImportedAlert = false
    /// Otherwise there's no way to reach Settings at all with no vehicle to
    /// host the dashboard's own gearshape button.
    @State private var showingSettings = false
    @State private var showingRestoreConfirmation = false
    @State private var isRestoring = false
    @State private var restoreError: String?
    @State private var showingJoinPrompt = false
    @State private var joinLinkText = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    GarageHeroScene()
                        .frame(height: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .padding(.bottom, 24)

                    Text("Your Garage Is Ready")
                        .font(.title.weight(.heavy))
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    Text("Add a vehicle to start logging fuel, charging and service.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, 6)
                        .padding(.bottom, 24)

                    Button { showingAdd = true } label: {
                        Label("Add Vehicle", systemImage: "plus")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(Color.accentColor, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 28)

                    Text("Already have data?")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 16)
                        .padding(.bottom, 8)
                        .accessibilityAddTraits(.isHeader)

                    VStack(spacing: 0) {
                        GarageOptionRow(symbol: "square.and.arrow.down", color: .blue,
                                        title: "Import from Another App",
                                        detail: "Bring in a CSV file exported from another fuel app.") {
                            showingImportSourcePicker = true
                        }
                        // On the row, so the chooser opens from it rather than
                        // from the middle of the screen.
                        .confirmationDialog("Select Source App", isPresented: $showingImportSourcePicker, titleVisibility: .visible) {
                            ForEach(ImportSource.allCases) { source in
                                Button(source.rawValue) { pendingImportSource = source; fileKind = .csv; showFileImporter = true }
                            }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("Select the app that generated your CSV.")
                        }
                        Divider().padding(.leading, 62)
                        GarageOptionRow(symbol: "clock.arrow.circlepath", color: .orange,
                                        title: "Restore a Backup",
                                        detail: "Pick a Fuel Log backup file to bring everything back.") {
                            startRestore()
                        }
                        Divider().padding(.leading, 62)
                        GarageOptionRow(symbol: "person.2.fill", color: .pink,
                                        title: "Join a Shared Vehicle",
                                        detail: "Paste the iCloud link someone sent you.",
                                        isBusy: FamilySharing.shared.isJoining) {
                            joinLinkText = UIPasteboard.general.url?.absoluteString ?? ""
                            showingJoinPrompt = true
                        }
                    }
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .centredContentColumn(maxWidth: 520)
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Garage")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingSettings = true } label: { Image(systemName: "gearshape.fill") }
                        .accessibilityLabel("Settings")
                }
            }
            .fileImporter(isPresented: $showFileImporter, allowedContentTypes: fileKind == .csv ? [.commaSeparatedText] : [.json]) { result in
                guard case .success(let url) = result, url.startAccessingSecurityScopedResource() else { return }
                defer { url.stopAccessingSecurityScopedResource() }
                switch fileKind {
                case .csv:
                    if let data = try? String(contentsOf: url, encoding: selectedEncoding.stringEncoding) {
                        Task {
                            let imported = await csvImporter.performImport(data: data, source: pendingImportSource, modelContext: modelContext)
                            if imported == 0 { showingNothingImportedAlert = true }
                        }
                    }
                case .backup:
                    if let data = try? Data(contentsOf: url) {
                        Task { await restoreFromBackup(data: data) }
                    }
                }
            }
            .overlay {
                if csvImporter.isImporting { ProgressOverlay(title: "Importing Data...", progress: csvImporter.importProgress) }
                else if isRestoring { ProgressOverlay(title: "Restoring Backup...", progress: 0) }
            }
            .alert("Nothing Imported", isPresented: $showingNothingImportedAlert) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("No records in this file matched the app you selected. Check the source app, or try Auto-Detect.")
            }
            .alert("Restore Backup?", isPresented: $showingRestoreConfirmation) {
                Button("Cancel", role: .cancel) { }
                Button("Choose Backup…", role: .destructive) { fileKind = .backup; showFileImporter = true }
            } message: {
                Text("Restoring will replace all current vehicles, trips, categories, and logs with the contents of the backup you select. This cannot be undone.")
            }
            .alert("Backup & Restore", isPresented: Binding(get: { restoreError != nil }, set: { if !$0 { restoreError = nil } })) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(restoreError ?? "")
            }
            .familySharingPresentations(vehicleToManage: .constant(nil), showingJoinPrompt: $showingJoinPrompt, joinLinkText: $joinLinkText)
            .sheet(isPresented: $showingSettings) {
                SettingsView()
                    .presentationCompactAdaptation(.fullScreenCover)
                    .roomySheetOnPad()
            }
        }
    }

    /// A restore replaces everything. With nothing stored (a new user) there
    /// is nothing to warn about, so the file picker opens straight away; the
    /// warning only shows when archived vehicles would be replaced.
    private func startRestore() {
        if storedVehicles.isEmpty {
            fileKind = .backup
            showFileImporter = true
        } else {
            showingRestoreConfirmation = true
        }
    }

    @MainActor private func restoreFromBackup(data: Data) async {
        isRestoring = true
        defer { isRestoring = false }
        do {
            try? await Task.sleep(nanoseconds: 100_000_000)
            try FullBackup.restore(from: data, context: modelContext)
            lastSelectedVehicleID = ""
        } catch {
            restoreError = String(localized: "Restore failed: \(error.localizedDescription)")
        }
    }
}

/// One way to arrive with data, as a row in the empty garage's list.
private struct GarageOptionRow: View {
    let symbol: String
    let color: Color
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    var isBusy = false
    let action: () -> Void
    @ScaledMetric(relativeTo: .body) private var tile: CGFloat = 34

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: tile * 0.47, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: tile, height: tile)
                    .background(color.gradient, in: RoundedRectangle(cornerRadius: tile * 0.26, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if isBusy {
                    ProgressView()
                } else {
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
    }
}

/// The top of the welcome road scene (sky, sun, hills and the road coming
/// over the crest) as a picture for the empty garage, so the first screen
/// after the welcome pages still looks like the same app.
private struct GarageHeroScene: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var geometry: WhatsNewGeometry?
    /// The drawing is laid out for a phone-wide scrolling page; at a
    /// little under half size the sun and hills fill a short banner.
    private static let scale: CGFloat = 0.45

    var body: some View {
        let palette = WhatsNewPalette(isDark: colorScheme == .dark)
        ZStack(alignment: .topLeading) {
            palette.land
            if let geometry {
                WhatsNewStaticScene(geometry: geometry, palette: palette)
                    .equatable()
                    .scaleEffect(Self.scale, anchor: .topLeading)
                    .frame(width: geometry.fullWidth * Self.scale, height: geometry.height * Self.scale, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // The scene never mirrors.
        .environment(\.layoutDirection, .leftToRight)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            rebuild(size)
        }
        .accessibilityHidden(true)
    }

    private func rebuild(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let width = size.width / Self.scale, height = size.height / Self.scale
        // No cards and no final bend: only the top of the road shows.
        let end = WhatsNewRoad.Card(top: height + 2000, height: 0)
        let road = WhatsNewRoad(width: width, height: height, viewport: height, cards: [], end: end)
        geometry = WhatsNewGeometry(road: road, map: road, columnX: 0, fullWidth: width, height: height,
                                    cardMids: [], version: (geometry?.version ?? 0) + 1)
    }
}

// MARK: - Unified Timeline Models
enum VehicleEvent: Identifiable, Hashable, Equatable {
    case fillUp(FillUp), service(ServiceRecord)
    var id: UUID { switch self { case .fillUp(let f): return f.id; case .service(let s): return s.id } }
    static func == (lhs: VehicleEvent, rhs: VehicleEvent) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    
    var date: Date { switch self { case .fillUp(let f): return f.date; case .service(let s): return s.date } }
    var odometer: Double? { switch self { case .fillUp(let f): return f.odometer; case .service(let s): return s.odometer } }
    var icon: String { 
        switch self { 
        case .fillUp(let f): return f.unit == .kwh ? "bolt.car.fill" : "fuelpump.fill"
        case .service(let s): return s.type.icon 
        } 
    }
    var color: Color { 
        switch self { 
        case .fillUp(let f):
            if f.unit == .kwh { return .red }
            return f.vehicle?.fuelType == .diesel ? .green : .blue
        case .service(let s): return s.type.color 
        } 
    }
    var cost: Double { switch self { case .fillUp(let f): return f.totalCost; case .service(let s): return s.cost } }
    var vehicle: Vehicle? { switch self { case .fillUp(let f): return f.vehicle; case .service(let s): return s.vehicle } }
    var title: String {
        switch self {
        case .fillUp(let f): return f.location?.name.isEmpty == false ? f.location!.name : String(localized: "Fuel Station")
        case .service(let s): return s.location?.name.isEmpty == false ? s.location!.name : String(localized: "Service")
        }
    }
    var pdfData: Data? {
        switch self {
        case .fillUp(let f): return f.pdfData
        case .service(let s): return s.pdfData
        }
    }
    var receiptData: Data? {
        switch self {
        case .fillUp(let f): return f.receiptData
        case .service(let s): return s.receiptData
        }
    }
    var coordinate: CLLocationCoordinate2D? {
        switch self {
        case .fillUp(let f): 
            if let loc = f.location, loc.latitude != 0 {
                return CLLocationCoordinate2D(latitude: loc.latitude, longitude: loc.longitude)
            }
            return nil
        case .service(let s): 
            if let loc = s.location, loc.latitude != 0 {
                return CLLocationCoordinate2D(latitude: loc.latitude, longitude: loc.longitude)
            }
            return nil
        }
    }
}

// MARK: - Current Location Manager
class CurrentLocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    @Published var location: CLLocation?
    var onLocationUpdate: ((CLLocation) -> Void)?
    
    override init() { super.init(); manager.delegate = self; manager.desiredAccuracy = kCLLocationAccuracyBest }
    func requestLocation() { manager.requestWhenInUseAuthorization(); manager.startUpdatingLocation() }
    /// True until the user has answered the system location prompt.
    var needsAuthorizationPrompt: Bool { manager.authorizationStatus == .notDetermined }
    /// Called once, when the user answers the system location prompt.
    var onAuthorizationDecided: (() -> Void)?
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard manager.authorizationStatus != .notDetermined else { return }
        onAuthorizationDecided?()
        onAuthorizationDecided = nil
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        self.location = loc; self.onLocationUpdate?(loc); manager.stopUpdatingLocation()
    }
}


