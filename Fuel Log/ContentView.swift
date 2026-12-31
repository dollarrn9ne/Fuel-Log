// xcode: set sdk=iOS

//
//  ContentView.swift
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

// MARK: - Root View
struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.managedObjectContext) private var modelContext
    
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "name", ascending: true)]) private var vehicleResults: FetchedResults<Vehicle>
    private var vehicles: [Vehicle] { Array(vehicleResults) }
    @FetchRequest(sortDescriptors: []) private var fillUpResults: FetchedResults<FillUp>
    private var fillUps: [FillUp] { Array(fillUpResults) }
    @FetchRequest(sortDescriptors: []) private var serviceResults: FetchedResults<ServiceRecord>
    private var services: [ServiceRecord] { Array(serviceResults) }
    @AppStorage("lastSelectedVehicleID") private var lastSelectedVehicleID: String = ""
    @AppStorage("appTheme") private var appTheme: AppTheme = .system
    @AppStorage("hasSeenSplash") private var hasSeenSplash: Bool = false
    @AppStorage("lastSyncDate") private var lastSyncDate: Double = Date().timeIntervalSince1970
    @AppStorage("appLockEnabled") private var appLockEnabled: Bool = false
    @AppStorage("acknowledgedReportMonth") private var acknowledgedReportMonth: String = ""
    /// The last version whose What's New welcome was shown (or skipped as a
    /// fresh install). Differs from the running version after an update.
    @AppStorage("lastSeenWhatsNewVersion") private var lastSeenWhatsNewVersion: String = ""
    @State private var showingWhatsNew = false
    #if DEBUG
    @State private var debugPage: DebugPage?
    #endif
    
    @State private var showingAddVehicle = false
    @StateObject private var quickActionManager = QuickActionManager.shared
    @StateObject private var menuCommands = MenuCommandBus.shared
    /// A borrower ("share for logging") link that opened the full app.
    @StateObject private var sharedLinks = SharedLinkRouter.shared
    /// Snapshot from a restore that didn't finish, offered back to the user.
    @State private var pendingRecovery: Data?
    @State private var recoveryFailed = false
    @ObservedObject private var lockState = AppLockState.shared

    var unarchivedVehicles: [Vehicle] { vehicles.filter { !$0.isArchived } }
    var selectedVehicle: Vehicle? { unarchivedVehicles.first(where: { $0.id.uuidString == lastSelectedVehicleID }) ?? unarchivedVehicles.first }

    /// Steps to the next or previous vehicle, wrapping at either end so the
    /// shortcut keeps working rather than going dead on the last one.
    private func cycleVehicle(forward: Bool) {
        let list = unarchivedVehicles
        guard list.count > 1, let current = selectedVehicle,
              let index = list.firstIndex(where: { $0.id == current.id }) else { return }
        let step = forward ? 1 : -1
        let next = (index + step + list.count) % list.count
        lastSelectedVehicleID = list[next].id.uuidString
    }

    var newReportMonth: Date? {
        let calendar = Calendar.current
        let today = Date()
        guard acknowledgedReportMonth != today.monthIdentifier else { return nil }
        if CommandLine.arguments.contains("-ForceMonthlyReport") {
            return calendar.date(byAdding: .month, value: -1, to: today)
        }
        guard let previousMonth = calendar.date(byAdding: .month, value: -1, to: today),
              let monthStart = calendar.dateInterval(of: .month, for: previousMonth)?.start,
              let nextMonthStart = calendar.dateInterval(of: .month, for: today)?.start else { return nil }
        guard fillUps.contains(where: { $0.date >= monthStart && $0.date < nextMonthStart }) else { return nil }
        return previousMonth
    }

    private var widgetDataSignature: String {
        "\(vehicles.count)-\(fillUps.count)-\(services.count)-\(lastSelectedVehicleID)-\(vehicles.map { ($0.monthlyBudget ?? 0) + ($0.monthlyChargingBudget ?? 0) }.reduce(0, +))"
    }

    /// Changes whenever a vehicle is added, renamed, re-badged or archived -
    /// the facts Spotlight indexes (see `VehicleSpotlightIndexer`).
    private var spotlightSignature: String {
        vehicles.map { "\($0.id.uuidString)|\($0.name)|\($0.make)|\($0.model)|\($0.year ?? 0)|\($0.isArchived)" }.joined(separator: ",")
    }

    var body: some View {
        ZStack {
            // Main Dashboard Content
            //
            // Deliberately NOT gated on lock state: this content (and any sheet
            // presented over it, e.g. an in-progress Add Fill-Up form) must stay
            // mounted while locked so its @State survives backgrounding. Locking
            // is instead handled by LockOverlayWindow, a separate top-level
            // UIWindow (see LockScreenView.swift) - it has to outrank any sheet
            // presented from this hierarchy, which a same-window zIndex can't do.
            Group {
                // Like the onboarding splash, the What's New welcome takes the
                // dashboard's place rather than overlaying it: the dashboard's
                // permanent pill is a real sheet presentation, which would sit
                // above anything drawn in this ZStack.
                if hasSeenSplash && !showingWhatsNew {
                    if unarchivedVehicles.isEmpty {
                        EmptyGarageView(showingAdd: $showingAddVehicle)
                    } else if let vehicle = selectedVehicle {
                        MainDashboardView(vehicle: vehicle, allVehicles: unarchivedVehicles, onSelectVehicle: { newID in
                            lastSelectedVehicleID = newID.uuidString
                            if let picked = unarchivedVehicles.first(where: { $0.id == newID }) {
                                IntentDonations.vehicleOpened(picked)
                            }
                        }, newReportMonth: newReportMonth, onAcknowledgeReport: { acknowledgedReportMonth = Date().monthIdentifier })
                            .modifier(DuoFixedColumnLayout())
                            // Tells Siri and Apple Intelligence which vehicle is on
                            // screen, so "log fuel for this car" resolves to it.
                            .userActivity(VehicleEntity.viewActivityType, element: vehicle.id) { id, activity in
                                activity.title = vehicle.name
                                if #available(iOS 18.2, *) {
                                    activity.appEntityIdentifier = EntityIdentifier(for: VehicleEntity.self, identifier: id)
                                }
                                activity.isEligibleForHandoff = false
                                activity.isEligibleForSearch = false
                            }
                    }
                } else {
                    Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
                }
            }
            .transition(.opacity)
            .zIndex(1)

            // Splash Screen Layer
            if !hasSeenSplash {
                SplashScreenView(hasSeenSplash: $hasSeenSplash)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(2)
            }

            // What's New, once per version after an update (see onAppear).
            if hasSeenSplash, showingWhatsNew, let note = ReleaseNotes.current {
                WhatsNewView(note: note, showsThanks: true) {
                    lastSeenWhatsNewVersion = ReleaseNotes.currentVersion
                    showingWhatsNew = false
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(3)
            }
        }
        .animation(.spring(response: 0.6, dampingFraction: 0.9), value: hasSeenSplash)
        .animation(.spring(response: 0.6, dampingFraction: 0.9), value: showingWhatsNew)
        .fontDesign(.rounded)
        .onAppear {
            applyTheme(appTheme)
            decideWhatsNew()
            injectMockDataIfNeeded()
            #if DEBUG && targetEnvironment(macCatalyst)
            stageMacScreenshotsIfNeeded()
            #endif
            WidgetSnapshotUpdater.update(from: modelContext, lastSelectedVehicleID: lastSelectedVehicleID)
            handlePendingControlAction()
            // A cold launch from a Home Screen quick action sets
            // quickActionManager.action before this view even exists, so the
            // .onChange below - which only fires on a *transition* - never
            // sees it. Handle whatever's already sitting there too.
            handleQuickAction(quickActionManager.action)
            updateLockOverlay()
        }
        .onChange(of: appTheme) { _, newTheme in applyTheme(newTheme) }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                ChargingSessionCoordinator.shared.refresh()
                if ChargingSessionCoordinator.shared.pendingLog != nil, quickActionManager.action == nil {
                    quickActionManager.action = .finishCharging
                }
            }
            if newPhase == .background {
                // Deliberately does NOT re-lock here: locking only on a genuine
                // cold launch (AppLockState.isUnlocked starts false and is only
                // ever reset by a fresh process) means backgrounding/switching
                // apps never needs to interrupt an in-progress form.
                try? modelContext.save()
                lastSyncDate = Date().timeIntervalSince1970
                WidgetSnapshotUpdater.update(from: modelContext, lastSelectedVehicleID: lastSelectedVehicleID)
            } else if newPhase == .active {
                WidgetSnapshotUpdater.update(from: modelContext, lastSelectedVehicleID: lastSelectedVehicleID)
                handlePendingControlAction()
            }
        }
        .onChange(of: lockState.isUnlocked) { _, _ in updateLockOverlay() }
        .onChange(of: appLockEnabled) { _, _ in updateLockOverlay() }
        .task(id: spotlightSignature) {
            await VehicleSpotlightIndexer.reindex(vehicles)
        }
        // A tapped notification: show its vehicle; the dashboard opens the page.
        .onChange(of: NotificationRoute.shared.pending, initial: true) { _, destination in
            guard let id = destination?.vehicle else { return }
            if unarchivedVehicles.contains(where: { $0.id == id }) { lastSelectedVehicleID = id.uuidString } else { NotificationRoute.shared.pending = nil }
        }
        .onChange(of: widgetDataSignature) {
            WidgetSnapshotUpdater.update(from: modelContext, lastSelectedVehicleID: lastSelectedVehicleID)
        }
        .sheet(isPresented: $showingAddVehicle) { NavigationStack { AddVehicleView() } }
        // A snapshot still on disk means a restore didn't finish, so offer it back
        // rather than leaving the user to find the file themselves.
        .task { pendingRecovery = FullBackup.pendingSafetyCopy }
        .alert("Finish Restoring?", isPresented: Binding(
            get: { pendingRecovery != nil },
            set: { if !$0 { pendingRecovery = nil } }
        )) {
            Button("Recover Previous Data") {
                guard let data = pendingRecovery else { return }
                pendingRecovery = nil
                do { try FullBackup.restore(from: data, context: modelContext) }
                catch { recoveryFailed = true }
            }
            Button("Keep Current Data", role: .destructive) {
                FullBackup.discardSafetyCopy()
                pendingRecovery = nil
            }
            Button("Decide Later", role: .cancel) { pendingRecovery = nil }
        } message: {
            Text("A restore didn't finish last time, so some logs may be missing. Fuel Log saved a copy of everything from just before it started.")
        }
        .alert("Recovery Failed", isPresented: $recoveryFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The saved copy couldn't be restored. It's been kept, so Fuel Log will offer it again next time you open the app.")
        }
        // Vehicle switching lives here, since this is where the selection is held.
        .onChange(of: menuCommands.pending) { _, command in
            guard let command, command == .nextVehicle || command == .previousVehicle else { return }
            cycleVehicle(forward: command == .nextVehicle)
            menuCommands.consume(command)
        }
        .onChange(of: quickActionManager.action) { _, action in
            handleQuickAction(action)
        }
        // With the full app installed, iOS opens it instead of the App Clip
        // for a borrower's share link, so the app has to honor the link too.
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
            if let url = activity.webpageURL { handleSharedLink(url) }
        }
        // The borrower form, while the dashboard is not on screen. The
        // dashboard presents its own copy, nested inside its permanent sheet.
        .sheet(item: Binding(
            get: { isDashboardOnScreen ? nil : sharedLinks.pending },
            set: { sharedLinks.pending = $0 }
        )) { link in
            NavigationStack { AppClipFuelEntryView(descriptor: link.descriptor) }
        }
        #if DEBUG
        .sheet(item: $debugPage) { debugPageView($0).frame(minWidth: 620, minHeight: 640) }
        #endif
        .onOpenURL { url in
            if url.scheme == "https" {
                handleSharedLink(url)
                return
            }
            guard url.scheme == "fuellog" else { return }
            #if DEBUG
            // Debug builds only: `open fuellog://debug/<command>` drives the
            // app on the Mac, where UI scripting needs a permission developer
            // tools can't get. Commands are the menu-bar ones plus skipWelcome.
            if url.host == "debug" {
                handleDebugURL(url)
                return
            }
            #endif
            // Widgets name the vehicle they show (?vehicle=<id>); switch to it
            // first so the action below lands on that vehicle's dashboard.
            if let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "vehicle" })?.value,
               UUID(uuidString: id) != nil {
                lastSelectedVehicleID = id
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                if url.host == "addFuel" { quickActionManager.action = .addFuel }
                else if url.host == "addService" { quickActionManager.action = .addService }
                else if url.host == "finishCharging" {
                    // From the charging Live Activity: end the session, log it.
                    ChargingSessionCoordinator.shared.finish()
                    quickActionManager.action = .finishCharging
                }
            }
        }
    }
    
    /// True when MainDashboardView is what's showing (so its permanent
    /// iPhone sheet is up and this view must not present one of its own).
    private var isDashboardOnScreen: Bool {
        hasSeenSplash && !showingWhatsNew && !unarchivedVehicles.isEmpty
    }

    /// A share-for-logging link. If it names a vehicle that is already in
    /// this garage (the owner tapped their own link, or the vehicle is shared
    /// with them through iCloud), open the normal Log Fuel form for it;
    /// otherwise show the borrower form that sends the fill-up to the owner.
    private func handleSharedLink(_ url: URL) {
        guard url.host?.lowercased() == SharedLogging.linkHost,
              let descriptor = SharedVehicleDescriptor(url: url) else { return }
        if let own = unarchivedVehicles.first(where: { $0.id == descriptor.vehicleID }) {
            lastSelectedVehicleID = own.id.uuidString
            quickActionManager.action = .addFuel
        } else {
            sharedLinks.pending = SharedLinkRouter.Link(descriptor: descriptor)
        }
    }

    #if DEBUG
    private struct DebugPage: Identifiable { let id: String }

    /// `fuellog://debug/page/expenses` and so on: pages a level down, which
    /// can't be clicked to on the Mac without a scripting permission.
    @ViewBuilder
    private func debugPageView(_ page: DebugPage) -> some View {
        if let vehicle = unarchivedVehicles.first(where: { $0.id.uuidString == lastSelectedVehicleID }) ?? unarchivedVehicles.first {
            NavigationStack {
                switch page.id {
                case "expenses": ExpensesView(vehicle: vehicle)
                case "addExpense": ExpenseEditor(vehicle: vehicle, expense: nil)
                case "tires": TireSetsView(vehicle: vehicle)
                case "year": YearReviewView(vehicle: vehicle)
                case "milestones": MilestonesView(vehicle: vehicle)
                case "stamping":
                    // Every reached milestone lands again, for checks.
                    MilestonesView(vehicle: vehicle, toStamp: Milestones.all(for: vehicle).filter(\.isReached).prefix(3).map(\.id))
                case "calculator": TripCostCalculatorView(vehicle: vehicle)
                case "months": MonthlyReportsView(vehicle: vehicle)
                case "rates": MileageRatesView()
                case "editVehicle": AddVehicleView(editingVehicle: vehicle)
                case "charge": AddFillUpView(vehicle: vehicle, entryMode: .charge)
                case "startCharging": StartChargingView(vehicle: vehicle)
                case "whatsNew": WhatsNewHistoryView()
                default: Text(verbatim: page.id)
                }
            }
        }
    }

    private func handleDebugURL(_ url: URL) {
        let name = url.lastPathComponent
        let commands: [String: MenuCommandBus.Command] = [
            "showFuelLogs": .showFuelLogs, "showServiceLogs": .showServiceLogs,
            "toggleSatellite": .toggleSatellite, "showCharts": .showCharts,
            "showTrips": .showTrips, "showSettings": .showSettings,
            "showArchivedVehicles": .showArchivedVehicles,
            "nextVehicle": .nextVehicle, "previousVehicle": .previousVehicle,
            "taxReport": .taxReport, "serviceReport": .serviceReport,
        ]
        if name == "sharedLink" {
            // `fuellog://debug/sharedLink?token=…&vehicle=…&name=…`: the same
            // query a real share link carries, since a simulator can't route
            // the https link to the app.
            var components = URLComponents()
            components.scheme = SharedLogging.linkScheme
            components.host = SharedLogging.linkHost
            components.path = "/"
            components.percentEncodedQuery = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedQuery
            if let link = components.url { handleSharedLink(link) }
        } else if url.path.hasPrefix("/page/") {
            debugPage = DebugPage(id: name)
        } else if name == "skipWelcome" {
            hasSeenSplash = true
            lastSeenWhatsNewVersion = ReleaseNotes.currentVersion
            showingWhatsNew = false
        } else if name == "addFuel" {
            quickActionManager.action = .addFuel
        } else if name == "addService" {
            quickActionManager.action = .addService
        } else if name == "addVehicle" {
            quickActionManager.action = .addVehicle
        } else if let command = commands[name] {
            menuCommands.send(command)
        }
    }
    #endif

    /// Only handles the empty-garage case, where this view's own
    /// showingAddVehicle-driven sheet is the sole presentation active and
    /// safe to trigger. Once a vehicle exists, MainDashboardView is what's on
    /// screen and it owns a matching handler for its own already-nested
    /// sheets - this one used to also drive a sheet declared here for that
    /// case, which silently failed to present because MainDashboardView's
    /// child (DashboardSheetContent) already has a permanent sheet active on
    /// iPhone, and SwiftUI can't present two sheets from the same hierarchy
    /// at once.
    private func handleQuickAction(_ action: QuickActionManager.QuickAction?) {
        guard action != nil else { return }
        guard unarchivedVehicles.isEmpty else { return }
        // The delay lets the UI settle when the app is launching from a Home
        // Screen quick action or a URL. A menu command arrives with the app
        // already on screen, where the same wait just feels unresponsive.
        let delay = quickActionManager.actionIsImmediate ? 0 : 0.5
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            showingAddVehicle = true
            quickActionManager.action = nil
            quickActionManager.actionIsImmediate = false
        }
    }

    /// Shows/hides the lock screen's own top-level window to match current
    /// lock state. See `LockOverlayWindow` for why this can't just be a view
    /// in this ZStack: it has to outrank any `.sheet`/`.fullScreenCover`
    /// presented elsewhere in the app, which a same-window zIndex cannot do.
    private func updateLockOverlay() {
        if appLockEnabled && !lockState.isUnlocked {
            LockOverlayWindow.shared.show()
        } else {
            LockOverlayWindow.shared.hide()
        }
    }

    /// Picks up a quick action requested by the Log Fuel control (written to the
    /// App Group) and routes it through the existing quick-action presentation.
    private func handlePendingControlAction() {
        guard let defaults = UserDefaults(suiteName: FuelLogWidgetSnapshot.appGroupIdentifier),
              let action = defaults.string(forKey: FuelLogWidgetSnapshot.pendingActionKey) else { return }
        defaults.removeObject(forKey: FuelLogWidgetSnapshot.pendingActionKey)
        switch action {
        case "addFuel": quickActionManager.action = .addFuel
        case "addService": quickActionManager.action = .addService
        default: break
        }
    }

    /// Shows the What's New welcome on the first launch after an update - once
    /// per version, and only when notes exist for the running version. A fresh
    /// install has nothing "new" to compare against, so it records the current
    /// version silently and the onboarding splash is all that shows.
    private func decideWhatsNew() {
        let version = ReleaseNotes.currentVersion
        guard !version.isEmpty else { return }
        if !hasSeenSplash {
            if lastSeenWhatsNewVersion.isEmpty { lastSeenWhatsNewVersion = version }
            return
        }
        if lastSeenWhatsNewVersion != version, ReleaseNotes.current != nil {
            showingWhatsNew = true
        }
    }

    private func applyTheme(_ theme: AppTheme) {
        // Not simply the first scene: that can be CarPlay's.
        guard let windowScene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        for window in windowScene.windows {
            switch theme {
            case .system: window.overrideUserInterfaceStyle = .unspecified
            case .light: window.overrideUserInterfaceStyle = .light
            case .dark: window.overrideUserInterfaceStyle = .dark
            }
        }
    }
    
    #if DEBUG && targetEnvironment(macCatalyst)
    // MARK: - Mac store screenshot staging (development builds only)
    /// Launch arguments used when capturing Mac App Store screenshots. Mac
    /// development builds keep their data in a local-only store, so nothing
    /// renamed here can reach iCloud.
    /// - `-ScreenshotNames`: the car shows as "Fuel Log" and station names
    ///   drop their bracketed cross streets, as in the iPhone and iPad sets;
    ///   that car also gets a sample budget and documents if it has none.
    /// - `-DebugWindowSize 1440x900`: sizes the window, in points.
    private func stageMacScreenshotsIfNeeded() {
        guard FuelLogPersistence.isMacDevelopmentBuild else { return }
        if CommandLine.arguments.contains("-ScreenshotNames") {
            for vehicle in (try? modelContext.fetch(Vehicle.self)) ?? [] where vehicle.name == "Prius Prime 2.0" {
                vehicle.name = "Fuel Log"
            }
            for location in (try? modelContext.fetch(GasLocation.self)) ?? [] {
                if let bracket = location.name.range(of: " (") {
                    location.name = String(location.name[..<bracket.lowerBound])
                }
            }
            // The listing's slides need a budget, documents and expenses; the
            // restored backup has none of them.
            if let car = ((try? modelContext.fetch(Vehicle.self)) ?? []).first(where: { $0.name == "Fuel Log" }) {
                stageStoreCar(car)
            }
            try? modelContext.save()
        }
        if let value = UserDefaults.standard.string(forKey: "DebugWindowSize") {
            let parts = value.split(separator: "x").compactMap { Double($0) }
            guard parts.count == 2 else { return }
            let size = CGSize(width: parts[0], height: parts[1])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                    scene.sizeRestrictions?.minimumSize = size
                    scene.sizeRestrictions?.maximumSize = size
                }
            }
        }
    }
    #endif

    // MARK: - Mock Data Injector (For UI Tests)
    private func injectMockDataIfNeeded() {
        guard CommandLine.arguments.contains("-UITestMockData") else { return }
        
        #if DEBUG
        if CommandLine.arguments.contains("-MilestoneSample") { return injectMilestoneSample() }
        #endif

        // Skip splash screen
        UserDefaults.standard.set(true, forKey: "hasSeenSplash")
        
        // Only beside cars the UI tests made themselves, never beside real ones.
        let existing = Set(((try? modelContext.fetch(Vehicle.self)) ?? []).map(\.name))
        if existing.contains("2024 Toyota RAV4") {
            if let sample = ((try? modelContext.fetch(Vehicle.self)) ?? []).first(where: { $0.name == "2024 Toyota RAV4" }), !sample.isArchived { lastSelectedVehicleID = sample.id.uuidString }
            return
        }
        guard existing.isSubset(of: ["First Car", "Test EV", "Session EV"]) else { return }
        
        let vehicle = Vehicle(name: "2024 Toyota RAV4", make: "Toyota", model: "RAV4", year: 2024)
        modelContext.insert(vehicle)
        lastSelectedVehicleID = vehicle.id.uuidString
        
        let now = Date()
        let cal = Calendar.current
        
        let costco = GasLocation(name: "Costco Gas", latitude: 37.33233141, longitude: -122.0312186)
        let shell = GasLocation(name: "Shell", latitude: 37.4, longitude: -122.1)
        modelContext.insert(costco)
        modelContext.insert(shell)
        
        let f1 = FillUp(date: cal.date(byAdding: .day, value: -25, to: now)!, odometer: 15200, volume: 11.2, pricePerUnit: 4.35, isFullTank: true, notes: "", unit: .gallons, vehicle: vehicle, location: costco)
        let f2 = FillUp(date: cal.date(byAdding: .day, value: -14, to: now)!, odometer: 15550, volume: 10.8, pricePerUnit: 4.49, isFullTank: true, notes: "Road trip start", unit: .gallons, vehicle: vehicle, location: shell)
        let f3 = FillUp(date: cal.date(byAdding: .day, value: -2, to: now)!, odometer: 15910, volume: 12.1, pricePerUnit: 4.29, isFullTank: true, notes: "", unit: .gallons, vehicle: vehicle, location: costco)
        
        modelContext.insert(f1, alongside: vehicle)
        modelContext.insert(f2, alongside: vehicle)
        modelContext.insert(f3, alongside: vehicle)
        vehicle.fillUps = [f1, f2, f3]
        f1.missedPrevious = true
        
        let s1 = ServiceRecord(date: cal.date(byAdding: .day, value: -40, to: now)!, odometer: 14800, type: .oilChange, cost: 89.99, notes: "Synthetic oil change and tire rotation", vehicle: vehicle, location: GasLocation(name: "Toyota Dealership", latitude: 37.3, longitude: -122.0))
        modelContext.insert(s1, alongside: vehicle)
        vehicle.services = [s1]
        
        let cat = TripCategory(name: "Vacation")
        modelContext.insert(cat)
        let t1 = Trip(name: "Weekend Getaway", startDate: cal.date(byAdding: .day, value: -14, to: now)!, endDate: cal.date(byAdding: .day, value: -12, to: now)!, startOdometer: 15550, endOdometer: 15800, category: cat, vehicle: vehicle)
        modelContext.insert(t1, alongside: vehicle)
        vehicle.trips = [t1]

        vehicle.licensePlate = "7ABC123"
        vehicle.purchasePrice = 32_000; vehicle.currentValue = 27_500
        vehicle.purchaseDate = cal.date(byAdding: .month, value: -20, to: now)
        let costs: [(Int, Double, ExpenseCategory, String, ExpenseRepeat?)] = [
            (-420, 118, .insurance, "", .monthly), (-9, 24, .parking, "Airport Parking", nil), (-16, 7.25, .tolls, "", nil),
            (-31, 18, .carWash, "", nil), (-200, 312, .registration, "", .yearly),
        ]
        for (days, amount, category, name, repeats) in costs {
            modelContext.insert(VehicleExpense(date: cal.date(byAdding: .day, value: days, to: now)!, amount: amount, category: category, name: name, repeats: repeats, vehicle: vehicle), alongside: vehicle)
        }
        // A few fill-ups last year, for the year-over-year figures.
        for (index, days) in [-400, -388, -376].enumerated() {
            let fill = FillUp(date: cal.date(byAdding: .day, value: days, to: now)!, odometer: 9_000 + Double(index) * 340, volume: 11.4, pricePerUnit: 3.99, unit: .gallons, vehicle: vehicle, location: costco)
            modelContext.insert(fill, alongside: vehicle)
        }
        
        try? modelContext.save()
        lastSelectedVehicleID = vehicle.id.uuidString
    }
}

#if DEBUG
extension ContentView {
    /// What the store pictures show besides fill-ups, if the car has none.
    private func stageStoreCar(_ car: Vehicle) {
        func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: .now) ?? .now }
        if car.monthlyBudget == nil { car.monthlyBudget = 300 }
        if car.monthlyChargingBudget == nil { car.monthlyChargingBudget = 30 }
        if (car.documents ?? []).isEmpty {
            let samples: [(DocumentKind, Int)] = [(.registration, 368), (.inspection, 733), (.roadTax, 382), (.warranty, 748), (.emissions, 417), (.other, 444), (.insurance, 457)]
            for (kind, days) in samples {
                modelContext.insert(VehicleDocument(kind: kind, expiryDate: day(days), vehicle: car), alongside: car)
            }
        }
        if (car.expenses ?? []).isEmpty {
            let costs: [(Int, Double, ExpenseCategory, String, ExpenseRepeat?)] = [
                (-330, 118, .insurance, "", .monthly), (-200, 212, .registration, "", .yearly), (-6, 24, .parking, "Airport Parking", nil),
                (-13, 7.25, .tolls, "", nil), (-21, 18, .carWash, "", nil), (-48, 64.90, .accessories, "Floor Mats", nil),
            ]
            for (days, amount, category, name, repeats) in costs {
                modelContext.insert(VehicleExpense(date: day(days), amount: amount, category: category, name: name, repeats: repeats, vehicle: car), alongside: car)
            }
        }
    }

    /// A plug-in with five years of logs and most milestones behind it.
    /// With `-ScreenshotNames` it is the car of the store pictures.
    private func injectMilestoneSample() {
        UserDefaults.standard.set(true, forKey: "hasSeenSplash")
        let forStore = CommandLine.arguments.contains("-ScreenshotNames")
        let name = forStore ? "Fuel Log" : "Daily Driver"
        let all = (try? modelContext.fetch(Vehicle.self)) ?? []
        if let sample = all.first(where: { $0.name == name }) { lastSelectedVehicleID = sample.id.uuidString; return }
        // Never beside real cars.
        guard Set(all.map(\.name)).isSubset(of: ["First Car", "Test EV", "Session EV", "Widget EV", "2024 Toyota RAV4"]) else { return }
        let calendar = Calendar.current, now = Date()
        func ago(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: now)! }
        let car = Vehicle(name: name, make: "Toyota", model: "Prius Prime", year: 2021, fuelType: .plugInHybrid)
        modelContext.insert(car)
        car.purchaseDate = ago(2_000); car.monthlyBudget = 220
        car.maintenanceInterval = 7_500; car.maintenanceIntervalMonths = 12
        var odometer = 41_200.0
        for index in 0..<190 {
            // A road trip east halfway through, otherwise around the bay.
            let isAway = (90..<97).contains(index)
            let place = GasLocation(name: ["Costco Gas", "Shell", "Chevron", "Arco"][index % 4],
                                    latitude: isAway ? 38 + Double(index - 90) * 0.4 : 37.3 + Double(index % 28) * 0.02,
                                    longitude: isAway ? -122 + Double(index - 90) * 6.4 : -122)
            modelContext.insert(place, alongside: car)
            let day = ago(1_990 - index * 10)
            odometer += 270 + Double((index * 37) % 90)
            modelContext.insert(FillUp(date: day, odometer: odometer, volume: 5.6 + Double((index * 13) % 9) / 10, pricePerUnit: 3.19 + Double((index * 7) % 19) / 10, unit: .gallons, vehicle: car, location: place), alongside: car)
            if index % 16 == 5 {
                modelContext.insert(ServiceRecord(date: day, odometer: odometer, type: .oilChange, cost: 79, vehicle: car, location: place), alongside: car)
            }
            if index % 9 == 2 {
                modelContext.insert(FillUp(date: day.addingTimeInterval(7_200), odometer: odometer + 20, volume: 9.5, pricePerUnit: 0.31, unit: .kwh, vehicle: car, location: place, chargerType: index > 20 ? .publicLevel2 : .home), alongside: car)
            }
        }
        modelContext.insert(Trip(name: "Road Trip East", startDate: ago(1_090), endDate: ago(1_030), vehicle: car), alongside: car)
        if forStore { stageStoreCar(car) }
        try? modelContext.save()
        lastSelectedVehicleID = car.id.uuidString
    }
}
#endif
