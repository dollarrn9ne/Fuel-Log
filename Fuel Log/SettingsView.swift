import SwiftUI
import CoreData
import UniformTypeIdentifiers
import LocalAuthentication
import FuelLogShared

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var modelContext
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// Forces the iPad sidebar layout even though `horizontalSizeClass` reads
    /// `.compact` here. A `.sheet()` presented from a `.phone`-idiom device
    /// always gives its content a compact horizontal size class internally,
    /// regardless of the presenting window's own size class or the sheet's
    /// actual on-screen width - confirmed on-device: Duo's unfolded inner
    /// display is `.regular` everywhere else, but this sheet still rendered
    /// `phoneLayout`. Set `true` only from the one call site that represents
    /// Duo's fully-open side panel (see `DashboardSheetContent`'s own
    /// equivalent flag); real iPad needs no help, since its sheets do get a
    /// usable size class from their actual presented width.
    var forcesRegularLayout = false
    private var usesPadLayout: Bool { horizontalSizeClass == .regular || forcesRegularLayout }
    /// True only on Duo's own *outer* display - same 70pt reserved-column
    /// threshold as `MainDashboardView.trailingClusterWidth(_:)`, measured
    /// locally here rather than threaded in, since (unlike
    /// `forcesRegularLayout`) nothing upstream already computes this for
    /// Settings' one caller on that display. `closeButton` below uses it to
    /// match the plain-glyph-in-a-glass-circle treatment used everywhere
    /// else on Duo, instead of the self-contained `xmark.circle.fill`
    /// symbol that reads fine inline in a normal nav bar but looked out of
    /// place floating in this display's reserved column - requested
    /// directly ("See the 'X' icon? Make it the same as in inner screen").
    @State private var hasReservedTrailingColumn = false
    @AppStorage("appTheme") private var appTheme: AppTheme = .system
    @AppStorage(MapPinScope.storageKey) private var mapPinScopeRaw: String = MapPinScope.all.rawValue
    @AppStorage(MapPinStyle.storageKey) private var mapPinStyleRaw: String = MapPinStyle.circles.rawValue
    @AppStorage("mapGroupsNearbyStops") private var mapGroupsNearbyStops = true
    @AppStorage("showsBudgetOnDashboard") private var showsBudgetOnDashboard = true
    @AppStorage(DistanceStatMode.storageKey) private var distanceStatMode: DistanceStatMode = .tracked
    @AppStorage(ServiceLogging.storageKey) private var serviceLoggingEnabled: Bool = true
    @AppStorage(PriceEntry.centsKey) private var priceEntryInCents: Bool = false
    /// See `serviceLoggingToggle` - shown instead of switching off straight
    /// away when a vehicle in the garage uses AdBlue / DEF.
    @State private var showingHideServiceWarning = false
    @AppStorage("lastSelectedVehicleID") private var lastSelectedVehicleID: String = ""
    @AppStorage("smartRemindersEnabled") private var smartRemindersEnabled: Bool = false
    @AppStorage("appLockEnabled") private var appLockEnabled: Bool = false
    @AppStorage("liveActivityEnabled") private var liveActivityEnabled: Bool = true
    @AppStorage(BudgetAlerts.enabledKey) private var budgetAlertsEnabled: Bool = false
    @AppStorage(SharedActivityNotifier.enabledKey) private var sharedLogAlertsEnabled: Bool = true
    @FetchRequest(sortDescriptors: []) private var vehiclesResults: FetchedResults<Vehicle>
    private var vehicles: [Vehicle] { Array(vehiclesResults) }
    @ObservedObject private var syncManager = SyncManager.shared
    
    @State private var selectedEncoding: ExportEncoding = .utf8
    @State private var showFileExporter = false
    @State private var showFileImporter = false
    @StateObject private var menuCommands = MenuCommandBus.shared
    @State private var showingImportSourcePicker = false
    @State private var showingExportVehiclePicker = false
    @State private var showingTaxReportSheet = false
    @State private var showingServiceReportSheet = false
    @State private var showingPurgeConfirmation = false
    @State private var isImporting = false
    /// Set when an import finished but added no records - see `runCSVImport`.
    @State private var showingNothingImportedAlert = false
    @State private var isExporting = false
    @State private var importProgress: Double = 0.0
    @State private var exportProgress: Double = 0.0
    @State private var pendingImportSource: ImportSource = .none
    @State private var csvDocument: CSVDocument?
    @State private var exportFilename = "VehicleData"
    /// Set when a CSV arrived by drag and drop rather than the file importer, so
    /// the source-app dialog importing it doesn't need to reopen the picker.
    @State private var pendingDroppedCSVText: String?
    /// Highlights the import row while a drag is over it. iPad's multitasking
    /// makes dragging a CSV in from Files a real path, not just a phone-style
    /// tap-then-browse flow.
    @State private var isTargetingCSVDrop = false

    @State private var backupDocument: JSONDocument?
    @State private var showingBackupExporter = false
    @State private var showingRestoreImporter = false
    @State private var showingRestoreConfirmation = false
    @State private var isBackingUp = false
    @State private var isRestoring = false
    @State private var backupProgress: Double = 0.0
    @State private var restoreProgress: Double = 0.0
    @State private var showBackupSuccess = false
    @State private var showRestoreSuccess = false
    @State private var backupErrorMessage: String?
    @State private var showingBackupError = false
    
    @State private var showExportSuccess = false
    @State private var showImportSuccess = false
    @State private var showingBiometricError = false
    @State private var unlockMethodName = String(localized: "Biometrics")
    @Environment(\.layoutDirection) private var layoutDirection
    /// Sidebar selection on iPad. Unused on iPhone, which shows every section.
    @State private var selectedSection: SettingsSection? = .appearance
    #if DEBUG && targetEnvironment(macCatalyst)
    @State private var didApplyDebugSection = false
    #endif
    
    /// Settings categories, shown as the iPad sidebar.
    private enum SettingsSection: String, CaseIterable, Identifiable {
        case assistant, garage, appearance, backup, security, notifications, budget, maintenance, documents, reports, charging, transfer, sharing, danger, whatsNew, about

        var id: String { rawValue }

        var title: String {
            switch self {
            case .assistant: return String(localized: "Ask Fuel Log")
            case .garage: return String(localized: "Garage")
            case .appearance: return String(localized: "Appearance")
            case .backup: return String(localized: "Backup & Restore")
            case .security: return String(localized: "Security")
            case .notifications: return String(localized: "Notifications")
            case .budget: return String(localized: "Fuel Budget")
            case .maintenance: return String(localized: "Maintenance Schedules")
            case .documents: return String(localized: "Expenses & Documents")
            case .reports: return String(localized: "Reports")
            case .charging: return String(localized: "Home Charging Rates")
            case .transfer: return String(localized: "Import & Export")
            case .sharing: return String(localized: "Shared Vehicles")
            case .danger: return String(localized: "Danger Zone")
            case .whatsNew: return String(localized: "What's New")
            case .about: return String(localized: "About Fuel Log")
            }
        }

        var icon: String {
            switch self {
            case .assistant: return "apple.intelligence"
            case .garage: return "door.garage.closed"
            case .appearance: return "paintbrush.fill"
            case .backup: return "arrow.triangle.2.circlepath"
            case .security: return "lock.fill"
            case .notifications: return "bell.badge.fill"
            case .budget: return "banknote.fill"
            case .maintenance: return "wrench.and.screwdriver.fill"
            case .documents: return "creditcard.fill"
            case .reports: return "doc.text.fill"
            case .charging: return "bolt.fill"
            case .transfer: return "square.and.arrow.up.on.square.fill"
            case .sharing: return "person.2.fill"
            case .danger: return "exclamationmark.triangle.fill"
            case .whatsNew: return "sparkles"
            case .about: return "info.circle.fill"
            }
        }

        /// Colour of the iPhone list's row glyph.
        var tileColor: Color {
            switch self {
            case .assistant: return .indigo
            case .garage: return .blue
            case .appearance: return .purple
            case .backup: return .blue
            case .security: return .green
            case .notifications: return .red
            case .budget: return .mint
            case .maintenance: return .brown
            case .documents: return .blue
            case .reports: return .indigo
            case .charging: return .orange
            case .transfer: return .teal
            case .sharing: return .cyan
            case .danger: return .red
            case .whatsNew: return .pink
            case .about: return .gray
            }
        }

        /// The iPhone top level, grouped the way the system Settings app
        /// groups its own rows: how the app looks and behaves, day-to-day
        /// features, your data, then the one-way door and About.
        static let phoneGroups: [[SettingsSection]] = [
            [.assistant],
            [.garage, .appearance, .notifications, .security],
            [.budget, .maintenance, .documents, .charging, .sharing],
            [.transfer, .reports],
            [.danger],
            [.whatsNew, .about]
        ]

        /// Ask Fuel Log needs the on-device model (iOS 26 and Apple
        /// Intelligence); everywhere else the row is simply absent.
        static var assistantSupported: Bool {
            if #available(iOS 26.0, *) { return FuelLogAssistant.isAvailable }
            return false
        }
        /// Extra schedules only matter while services are being logged;
        /// the page follows the same switch as the vehicle form's fields did.
        static func isVisible(_ section: SettingsSection) -> Bool {
            switch section {
            case .assistant: return assistantSupported
            case .maintenance: return ServiceLogging.isEnabled
            default: return true
            }
        }
        static var visibleCases: [SettingsSection] { allCases.filter { isVisible($0) } }
        static var visiblePhoneGroups: [[SettingsSection]] { phoneGroups.map { $0.filter { isVisible($0) } }.filter { !$0.isEmpty } }

        /// Which section a File-menu command's controls live in, so the
        /// phone layout can push it (and the iPad sidebar select it) before
        /// the command's dialog tries to present from inside that section.
        static func section(for action: MenuCommandBus.SettingsAction) -> SettingsSection {
            switch action {
            case .exportBackup: return .backup
            case .exportCSV, .importCSV: return .transfer
            case .taxReport, .serviceReport: return .reports
            case .showGarage: return .garage
            }
        }
    }

    /// iPhone navigation path - the section pushed from the top-level list.
    @State private var phonePath: [SettingsSection] = []

    var body: some View {
        Group {
            if usesPadLayout {
                // Book mode gets no special treatment here, unlike
                // MainDashboardView's side panel - requested directly:
                // keep Settings' layout the same regardless of hinge
                // state, after an attempt at a hinge-flush book-mode
                // treatment (narrowing+repositioning padLayout, then a
                // second attempt reusing phoneLayout for it) didn't carry
                // its weight for this screen.
                padLayout
            } else {
                phoneLayout
            }
        }
        .onGeometryChange(for: Bool.self, of: { proxy in
            proxy.safeAreaInsets.trailing > 70
        }, action: { hasReservedTrailingColumn = $0 })
        // A File menu command opens Settings with an action waiting; run it once
        // this view exists, since the exporters and importers below belong to it.
        .task {
            guard let action = menuCommands.pendingSettingsAction else { return }
            menuCommands.pendingSettingsAction = nil
            // The dialogs these open are attached inside their section's
            // controls, which have to be on screen to present them.
            let section = SettingsSection.section(for: action)
            if usesPadLayout { selectedSection = section } else if section != .backup { phonePath = [section] }
            switch action {
            case .exportBackup: await generateLocalBackup()
            case .exportCSV: showingExportVehiclePicker = true
            case .importCSV: showingImportSourcePicker = true
            case .taxReport: showingTaxReportSheet = true
            case .serviceReport: if serviceLoggingEnabled { showingServiceReportSheet = true }
            case .showGarage: break
            }
        }
        .fileExporter(isPresented: $showFileExporter, document: csvDocument, contentType: .commaSeparatedText, defaultFilename: exportFilename) { result in
            if case .success = result {
                withAnimation { showExportSuccess = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                    withAnimation { showExportSuccess = false }
                }
            }
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.commaSeparatedText]) { result in
            if case .success(let url) = result, url.startAccessingSecurityScopedResource() {
                if let data = try? String(contentsOf: url, encoding: selectedEncoding.stringEncoding) {
                    Task { await runCSVImport(data: data, source: pendingImportSource) }
                }
                url.stopAccessingSecurityScopedResource()
            }
        }
        .fileExporter(isPresented: $showingBackupExporter, document: backupDocument, contentType: .json, defaultFilename: defaultBackupFilename) { result in
            if case .success = result {
                withAnimation { showBackupSuccess = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                    withAnimation { showBackupSuccess = false }
                }
            }
        }
        .fileImporter(isPresented: $showingRestoreImporter, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result, url.startAccessingSecurityScopedResource() {
                if let data = try? Data(contentsOf: url) {
                    Task { await restoreFromBackup(data: data) }
                }
                url.stopAccessingSecurityScopedResource()
            }
        }
        .sheet(isPresented: $showingTaxReportSheet) {
            NavigationStack {
                TaxReportConfigView(vehicles: vehicles)
            }
        }
        .sheet(isPresented: $showingServiceReportSheet) {
            NavigationStack {
                ServiceReportConfigView(vehicles: vehicles)
            }
        }
        .alert("Hide Service Logging?", isPresented: $showingHideServiceWarning) {
            Button("Cancel", role: .cancel) { }
            Button("Hide Anyway", role: .destructive) { setServiceLogging(false) }
        } message: {
            Text("Not recommended for this garage: \(AdBlueNaming.name) refills are logged as services, so hiding service logging also hides \(AdBlueNaming.name) logging and its refill reminder.")
        }
        .alert("Biometrics Unavailable", isPresented: $showingBiometricError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Your device does not support Face ID, Touch ID, or Passcode, or they are not configured.")
        }
        .alert("Restore Backup?", isPresented: $showingRestoreConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button("Choose Backup…", role: .destructive) { showingRestoreImporter = true }
        } message: {
            Text("Restoring will replace all current vehicles, trips, categories, and logs with the contents of the backup you select. This cannot be undone.")
        }
        .alert("Nothing Imported", isPresented: $showingNothingImportedAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("No records in this file matched the app you selected. Check the source app, or try Auto-Detect.")
        }
        .alert("Backup & Restore", isPresented: $showingBackupError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(backupErrorMessage ?? String(localized: "Something went wrong."))
        }
        .overlay {
            if isImporting { ProgressOverlay(title: "Importing Data...", progress: importProgress) }
            else if isExporting { ProgressOverlay(title: "Generating CSV...", progress: exportProgress) }
            else if isBackingUp { ProgressOverlay(title: "Creating Backup...", progress: backupProgress) }
            else if isRestoring { ProgressOverlay(title: "Restoring Backup...", progress: restoreProgress) }
            else if showExportSuccess { SuccessOverlay(title: "Saved Successfully!") }
            else if showImportSuccess { SuccessOverlay(title: "Import Complete!") }
            else if showBackupSuccess { SuccessOverlay(title: "Backup Saved!") }
            else if showRestoreSuccess { SuccessOverlay(title: "Restore Complete!") }
        }
        .onAppear {
            unlockMethodName = LAContext().biometryName
        }
        .task {
            syncManager.loadPersistedLastSync()
            await syncManager.checkStatus()
        }
    }

    /// A top-level list of sections in the system Settings app's idiom -
    /// icon tile, title, chevron - each pushing its own page. Requested
    /// directly: the previous single scrolling Form had grown too long once
    /// Appearance alone held five controls.
    private var phoneLayout: some View {
        NavigationStack(path: $phonePath) {
            Form {
                // Backup & Restore stays on the front page, up top - requested
                // directly; it's the one group worth seeing without a tap.
                backupSection
                ForEach(Array(SettingsSection.visiblePhoneGroups.enumerated()), id: \.offset) { _, group in
                    Section {
                        ForEach(group) { section in
                            NavigationLink(value: section) { sectionRow(section) }
                        }
                    }
                }
            }
            .navigationDestination(for: SettingsSection.self) { section in
                sectionPage(for: section)
            }
            .navigationTitle("Settings")
            // Dropped for Duo's outer display, same reasoning as the inner
            // display's own `forcesRegularLayout` case just below: a plain
            // toolbar item there lands at the *top* of the reserved
            // column, right by the clock, which read as out of place
            // (requested directly - "why is the 'X' up in the right
            // corner?"). The bottom-trailing overlay replaces it.
            .toolbar { if !hasReservedTrailingColumn { closeButton } }
        }
        .overlay(alignment: .bottomTrailing) {
            if hasReservedTrailingColumn {
                outerDisplayCloseButton
            }
        }
    }

    /// Back to the plain-glyph-plus-glass-circle treatment, same as the
    /// inner display's own close button and every other floating icon on
    /// Duo. `xmark.circle.fill` can't actually carry Liquid Glass itself
    /// ("where is the liquid glass" - correctly called out): that symbol
    /// paints one solid, opaque shape, and `glassEffect` renders its
    /// material *behind* whatever it's attached to, so a glass circle
    /// behind an already-opaque filled circle stays entirely hidden under
    /// it. Getting a genuinely glassy circle means the circle has to be
    /// its own non-opaque layer, with a plain glyph (no circle baked into
    /// the symbol) drawn on top of it - this two-piece version, not the
    /// one-piece symbol.
    private var outerDisplayCloseButton: some View {
        Group {
            if #available(iOS 26.0, *) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.title3).foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                        .glassCircle()
                }
                .buttonStyle(.pressFeedback)
                .accessibilityLabel("Close").macHelp("Close")
            } else {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.title3).foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                        .background(.regularMaterial, in: Circle())
                }
                .buttonStyle(.pressFeedback)
                .accessibilityLabel("Close").macHelp("Close")
            }
        }
        // Lowered from 32, then further still, then raised back up a bit,
        // then lowered slightly again - requested directly, to align with
        // the system Settings app's own bottom-left "Search" button when
        // the two sit side by side in Split View. Converging via the same
        // screenshot-ruler technique each round; 18pt is the latest
        // estimate.
        .padding(.bottom, 18)
        .padding(.trailing, 26)
        .ignoresSafeArea(.container, edges: [.trailing, .bottom])
    }

    /// Categories in a sidebar with their controls alongside, rather than one long
    /// form scaled up from the phone.
    private var padLayout: some View {
        NavigationSplitView {
            #if DEBUG && targetEnvironment(macCatalyst)
            // Mac store screenshots: `-DebugSettingsSection documents` opens
            // that page, since nothing can click the sidebar for the capture.
            let _ = DispatchQueue.main.async {
                if let raw = UserDefaults.standard.string(forKey: "DebugSettingsSection"),
                   let section = SettingsSection(rawValue: raw), !didApplyDebugSection {
                    didApplyDebugSection = true
                    selectedSection = section
                }
            }
            #endif
            List(SettingsSection.visibleCases, selection: $selectedSection) { section in
                Label(section.title, systemImage: section.icon)
                    // listItemTint rather than foregroundStyle on the image: the
                    // latter is absolute, so a selected row painted the icon in
                    // the same blue as its own highlight and it disappeared. This
                    // hands the colour to the list, which inverts it on selection.
                    .listItemTint(section == .danger ? .red : .accentColor)
                    .tag(section)
            }
            .navigationTitle("Settings")
            // The system close button, only on real iPad: three different
            // attempts at moving the *nav bar's own* position on Duo's
            // full-screen presentation (a List's safeAreaInset, a sibling
            // spacer outside the split view, a safeAreaInset on the split
            // view itself) each either had no effect on the toolbar specifically,
            // or came with a side effect (a mismatched background seam)
            // worse than the problem. Dropping the system item for Duo
            // entirely and drawing a plain overlay button below instead -
            // that's ordinary view placement with no nav-bar chrome
            // involved, so it isn't subject to whatever that chrome's own
            // positioning rules are doing here.
            .toolbar { if !forcesRegularLayout { closeButton } }
            // Requested directly, for Duo's full-screen presentation: the
            // sidebar should always stay visible, with no control to
            // resize/collapse it away. Per Apple's own documented example,
            // this goes on the sidebar view passed to `NavigationSplitView`'s
            // first closure, not the split view itself. `nil` on real iPad
            // leaves the system default (collapsing is normal there, and
            // wasn't asked for).
            .toolbar(removing: forcesRegularLayout ? .sidebarToggle : nil)
        } detail: {
            // Its own stack, so the Sharing and About rows can still push.
            NavigationStack {
                let section = selectedSection ?? .appearance
                sectionPage(for: section)
            }
        }
        // Duo's clock and camera column is on the physical right in every
        // language, so on Duo the close button below is placed left to right;
        // the settings themselves keep the language's own direction.
        .environment(\.layoutDirection, layoutDirection)
        .overlay(alignment: .bottomTrailing) {
            // Bottom-trailing, requested directly - matches where
            // MainDashboardView's own relocated gear/settings icon lives
            // in its icon column, rather than up by the status bar.
            if forcesRegularLayout {
                // Same glyph-plus-circle treatment as every other floating
                // icon on Duo (MainDashboardView's mapControlButton/
                // quickIconButton) - see the comment above those for why
                // not the self-contained `xmark.circle.fill` symbol
                // `closeButton` above uses. Back to Liquid Glass, requested
                // directly - the opaque background was a fix for this
                // button blending with a pushed view's back chevron when
                // it sat at the top; now that it's moved to the bottom
                // corner, away from nav-bar chrome, that collision is far
                // less likely, and glass matches the rest of the app's
                // floating icons.
                Group {
                    if #available(iOS 26.0, *) {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").font(.title3).foregroundStyle(.primary)
                                .frame(width: 44, height: 44)
                                .glassCircle()
                        }
                        .buttonStyle(.pressFeedback)
                        .accessibilityLabel("Close").macHelp("Close")
                    } else {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").font(.title3).foregroundStyle(.primary)
                                .frame(width: 44, height: 44)
                                .background(.regularMaterial, in: Circle())
                        }
                        .buttonStyle(.pressFeedback)
                        .accessibilityLabel("Close").macHelp("Close")
                    }
                }
                .padding(.bottom, 32)
                // Trailing padding that centres a 44pt button within the
                // 84pt reserved column, plus the same 6pt correction
                // MainDashboardView.reservedColumnRightMargin applies for
                // its own circular buttons in this identical column on
                // this identical display: (84-44)/2 + 6 = 26. Reusing that
                // already-validated formula instead of eyeballing a fresh
                // number from screenshots - two guesses in a row from pixel
                // measurements alone went in overshooting/wrong directions.
                .padding(.trailing, 26)
                .ignoresSafeArea(.container, edges: .trailing)
            }
        }
        .environment(\.layoutDirection, forcesRegularLayout ? .leftToRight : layoutDirection)
    }

    /// The page a section opens to, on iPhone (pushed) and iPad (the detail
    /// pane) alike. Three sections are whole screens rather than groups of
    /// controls, so they show directly - going through a page holding a
    /// single row that pushes to them was a menu leading to a menu
    /// (requested directly for Shared Vehicles and Home Charging Rates).
    @ViewBuilder
    private func sectionPage(for section: SettingsSection) -> some View {
        switch section {
        case .assistant: assistantPage
        case .garage: GarageSettingsView()
        case .about: AboutView()
        case .whatsNew: WhatsNewHistoryView()
        case .charging: RatePlansView()
        case .sharing: SharedLinksView()
        case .budget: FuelBudgetSettingsView()
        case .maintenance: MaintenanceSchedulesView()
        case .documents: VehicleDocumentsView()
        default:
            Form { sectionContent(for: section) }
                .navigationTitle(section.title)
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    @ViewBuilder
    private var assistantPage: some View {
        if #available(iOS 26.0, *) {
            AssistantView()
        } else {
            EmptyView()
        }
    }

    @ViewBuilder
    private func sectionContent(for section: SettingsSection) -> some View {
        switch section {
        case .assistant: EmptyView()
        case .appearance: appearanceSection
        case .backup: backupSection
        case .security: securitySection
        case .notifications: notificationsSection
        case .garage, .budget, .maintenance, .documents: EmptyView()
        case .reports: reportsSection
        case .charging: chargingSection
        case .transfer: transferSection
        case .sharing: sharingSection
        case .danger: dangerSection
        case .whatsNew: EmptyView()
        case .about: aboutSection
        }
    }

    /// A top-level row on iPhone: the section's glyph in its colour, then
    /// its title; the NavigationLink supplies the chevron. Plain glyphs, no
    /// tile - chosen over filled / tinted tiles and glass circles after
    /// comparing all four on a device.
    private func sectionRow(_ section: SettingsSection) -> some View {
        HStack(spacing: 14) {
            Image(systemName: section.icon)
                .font(.body.weight(.medium))
                .foregroundStyle(section.tileColor)
                .frame(width: 29, height: 29)
                .accessibilityHidden(true)
            Text(section.title)
        }
    }

    /// Blank everywhere now: each section is its own page on iPhone as well
    /// as its own pane on iPad, and the navigation title already names it.
    private func sectionHeader(_ title: String) -> Text {
        Text("")
    }

    /// Only ever shown where there's no reserved trailing column to worry
    /// about (a real iPhone, or real iPad's `padLayout`) - both Duo
    /// displays replace this with their own bottom-trailing glass-circle
    /// button instead (`outerDisplayCloseButton`, and `padLayout`'s own
    /// `forcesRegularLayout` overlay), so this stays the plain
    /// self-contained symbol with no extra branching.
    private var closeButton: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.primary).font(.title3)
            }
            .accessibilityLabel("Close").macHelp("Close")
        }
    }

    // MARK: - Sections

    private var appearanceSection: some View {
        Section(header: sectionHeader("Appearance")) {
            NavigationLink { AppIconPickerView() } label: {
                // Plain title like the other Appearance rows (no leading glyph).
                // Reads the shared AppIconState, so it updates the moment the
                // picker pops back.
                HStack {
                    Text("App Icon")
                    Spacer()
                    Text(AppIconState.shared.current.title).foregroundStyle(.secondary)
                }
            }
            // The Mac keeps one Dock icon; alternate icons are iPhone/iPad only.
            .iPhoneOnly()
            Picker("Theme", selection: $appTheme) { ForEach(AppTheme.allCases) { theme in Text(theme.displayName).tag(theme) } }
            Picker("Distance Stat", selection: $distanceStatMode) { ForEach(DistanceStatMode.allCases) { Text($0.displayName).tag($0) } }
            Toggle("Budget on Dashboard", isOn: $showsBudgetOnDashboard)
            Group { if MacWording.isMac { Text("Shows your budget bars on the main card when a budget is set. Click the bars to see the amounts.") } else { Text("Shows your budget bars on the main card when a budget is set. Tap the bars to see the amounts.") } }.font(.caption).foregroundStyle(.secondary)
            Picker("Map Pins", selection: $mapPinStyleRaw) { ForEach(MapPinStyle.allCases) { Text($0.title).tag($0.rawValue) } }
            Picker("Map Shows", selection: $mapPinScopeRaw) { ForEach(MapPinScope.allCases) { Text($0.title).tag($0.rawValue) } }
            Text("Pressing and holding the map's recenter control also changes how many stops it shows.").font(.caption).foregroundStyle(.secondary)
            Toggle("Group Nearby Stops", isOn: $mapGroupsNearbyStops)
            Group { if MacWording.isMac { Text("Grouped stops show as a number; click one to zoom in.") } else { Text("Grouped stops show as a number; tap one to zoom in.") } }.font(.caption).foregroundStyle(.secondary)
            Toggle("Enter Prices in Cents", isOn: $priceEntryInCents)
            Text("Type pump prices the way they're posted in Australia and New Zealand, e.g. 277.9 for $2.779 per liter. Logs and totals still show dollars.").font(.caption).foregroundStyle(.secondary)
            serviceLoggingToggle
            Text("Off hides the Service button, Service Logs, maintenance alerts and reminders. Your service records are kept and come back when you turn it on again.").font(.caption).foregroundStyle(.secondary)
        }
    }

    /// `ServiceLogging` switch. Turning it off while any active vehicle uses
    /// AdBlue / DEF goes through a warning first (requested directly: still
    /// allowed, just flagged), because those refills live in the service log.
    private var serviceLoggingToggle: some View {
        Toggle("Service Logging", isOn: Binding(
            get: { serviceLoggingEnabled },
            set: { on in
                if !on, vehicles.contains(where: { $0.usesAdBlue && !$0.isArchived }) {
                    showingHideServiceWarning = true
                } else {
                    setServiceLogging(on)
                }
            }
        ))
    }

    /// Flips the switch and pushes the change to everything that caches it
    /// outside SwiftUI: Home Screen quick actions, scheduled maintenance
    /// reminders, and the widget snapshot's maintenance-due flag.
    private func setServiceLogging(_ on: Bool) {
        serviceLoggingEnabled = on
        AppDelegate.installShortcutItems()
        if smartRemindersEnabled {
            for v in vehicles { SmartRemindersManager.shared.updateReminders(for: v) }
        }
        WidgetSnapshotUpdater.update(from: modelContext, lastSelectedVehicleID: lastSelectedVehicleID)
    }

    @ViewBuilder
    private var backupSection: some View {
        Section(header: sectionHeader("Backup & Restore")) {
                HStack {
                    Image(systemName: syncManager.status.icon)
                        .foregroundStyle(syncManager.status.tintColor)
                        .font(.title2)
                    VStack(alignment: .leading) {
                        Text(syncManager.status.label).font(.headline)
                        Text(syncManager.status.detail).font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 4)
                
                if isCloudUsable {
                    LabeledContent {
                        HStack(spacing: 12) {
                            Text(lastSyncedText)
                                .foregroundStyle(.secondary)
                            Button {
                                Task { await syncNow() }
                            } label: {
                                HStack(spacing: 4) {
                                    Text("Sync Now")
                                    if syncManager.status.isBusy {
                                        ProgressView().controlSize(.small)
                                    }
                                }
                            }
                            .disabled(syncManager.status.isBusy)
                        }
                    } label: {
                        Text("Last Synced")
                    }
                }
                
                Button {
                    Task { await generateLocalBackup() }
                } label: {
                    Label("Local Backup", systemImage: "square.and.arrow.up")
                }
                .disabled(isBackingUp || isRestoring)
                
                Button {
                    showingRestoreConfirmation = true
                } label: {
                    Label("Local Restore", systemImage: "square.and.arrow.down")
                }
                .disabled(isBackingUp || isRestoring)
        }
    }

    private var securitySection: some View {
        Section(header: sectionHeader("Security")) {
                Toggle("Require \(unlockMethodName)", isOn: Binding(
                    get: { appLockEnabled },
                    set: { newValue in
                        if newValue {
                            let context = LAContext()
                            var error: NSError?
                            if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
                                context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: String(localized: "Enable App Lock")) { success, _ in
                                    DispatchQueue.main.async {
                                        if success {
                                            appLockEnabled = true
                                        }
                                    }
                                }
                            } else {
                                showingBiometricError = true
                            }
                        } else {
                            appLockEnabled = false
                        }
                    }
                ))
        }
    }

    @ViewBuilder
    private var notificationsSection: some View {
        Section(header: sectionHeader("Smart Notifications")) {
                Toggle("Maintenance Reminders", isOn: $smartRemindersEnabled)
                    .onChange(of: smartRemindersEnabled) { _, isEnabled in
                        if isEnabled {
                            SmartRemindersManager.shared.requestPermission { granted in
                                Task { @MainActor in
                                    if granted {
                                        for v in vehicles {
                                            SmartRemindersManager.shared.updateReminders(for: v)
                                        }
                                    } else {
                                        smartRemindersEnabled = false
                                    }
                                }
                            }
                        } else {
                            UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
                        }
                    }
                // Shown whether or not the toggle is on, so the person can
                // read what they would be turning on.
                Text("Fuel Log reminds you when your next service is due; whichever comes first: distance (e.g., 5,000 mi) or time (e.g., 6 months). For diesels that track AdBlue / DEF, Fuel Log also reminds you when it should be running low. Documents (Settings > Expenses & Documents) remind you before they expire and on the day. All predictions run privately, on-device.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Budget Alerts", isOn: $budgetAlertsEnabled)
                    .onChange(of: budgetAlertsEnabled) { _, isEnabled in
                        guard isEnabled else { return }
                        SmartRemindersManager.shared.requestPermission { granted in
                            Task { @MainActor in
                                if !granted { budgetAlertsEnabled = false }
                            }
                        }
                    }
                Text("When a fill-up or charge takes a vehicle past nine tenths of a monthly budget, and again when it goes over. Checked as you save, so nothing runs in the background.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("New Log Alerts", isOn: $sharedLogAlertsEnabled)
                    .onChange(of: sharedLogAlertsEnabled) { _, isEnabled in
                        guard isEnabled else { return }
                        SmartRemindersManager.shared.requestPermission { granted in
                            Task { @MainActor in
                                if !granted { sharedLogAlertsEnabled = false }
                            }
                        }
                    }
                Text("Get a notification when someone you share a vehicle with logs a fill-up or service.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                // A Mac has neither a Lock Screen activity nor a Dynamic Island.
                if !MacWording.isMac {
                    Toggle("Fill-Up Live Activity", isOn: $liveActivityEnabled)
                    Text("While you enter a fill-up, the running total appears on the lock screen and Dynamic Island. Turn off to stop starting new Live Activities.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
        }
    }

    private var reportsSection: some View {
        Section(header: sectionHeader("Reports")) {
                Text("Export a formatted report of trips, mileage, and expenses for tax purposes, or export your service records as proof of maintenance upkeep; ideal when selling the car.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                
                Button { showingTaxReportSheet = true } label: { Label("Export Tax Report", systemImage: "doc.text.fill") }
                
                if serviceLoggingEnabled {
                    Button { showingServiceReportSheet = true } label: { Label("Export Service Report", systemImage: "wrench.and.screwdriver.fill") }
                }
        }
    }

    private var transferSection: some View {
        Section(header: sectionHeader("Import & Export")) {
                Text("Import data from another app, or export your data to use in another app.").font(.caption).foregroundStyle(.secondary)
                Picker("CSV Text Encoding", selection: $selectedEncoding) { ForEach(ExportEncoding.allCases) { enc in Text(enc.rawValue).tag(enc) } }
                
                Button { showingExportVehiclePicker = true } label: { Label("Export Vehicle Data (CSV)", systemImage: "square.and.arrow.up") }
                .confirmationDialog("Select Vehicle to Export", isPresented: $showingExportVehiclePicker, titleVisibility: .visible) {
                    Button("All Vehicles") { Task { await generateCSV(for: nil) } }
                    ForEach(vehicles) { vehicle in Button("\(vehicle.name)\(vehicle.isArchived ? " (Archived)" : "")") { Task { await generateCSV(for: vehicle) } } }
                    Button("Cancel", role: .cancel) {}
                } message: { Text("Choose which vehicle's logs to export, or export them all together.") }
                
                Button { showingImportSourcePicker = true } label: { Label("Import Vehicle Data (CSV)", systemImage: "square.and.arrow.down") }
                .confirmationDialog("Select Source App", isPresented: $showingImportSourcePicker, titleVisibility: .visible) {
                    ForEach(ImportSource.allCases) { source in
                        Button(source.rawValue) {
                            pendingImportSource = source
                            if let text = pendingDroppedCSVText {
                                pendingDroppedCSVText = nil
                                Task { await runCSVImport(data: text, source: source) }
                            } else {
                                showFileImporter = true
                            }
                        }
                    }
                    Button("Cancel", role: .cancel) { pendingDroppedCSVText = nil }
                } message: { Text("Select the app that generated your CSV so it can be formatted correctly.") }
                // Drop a CSV in from Files or another app's window, rather than
                // only reaching it through the button's own file browser -
                // iPad's multitasking makes that drag a real path to expect.
                .onDrop(of: [.commaSeparatedText, .plainText], isTargeted: $isTargetingCSVDrop) { handleCSVDrop($0) }
                .listRowBackground(isTargetingCSVDrop ? Color.accentColor.opacity(0.15) : nil)

                // Imports from older exports or other apps have stop names but no
                // positions; this looks them up in Apple Maps (it also runs on its own
                // after an import).
                let geocoder = LocationGeocoder.shared
                Button { geocoder.fillMissingInBackground(modelContext: modelContext, retryMisses: true) } label: { Label("Find Map Locations", systemImage: "mappin.and.ellipse") }
                    .disabled(geocoder.isRunning)
                if geocoder.isRunning {
                    ProgressView(value: Double(geocoder.processed), total: Double(max(geocoder.total, 1)))
                    Text("Looking up \(geocoder.processed) of \(geocoder.total) stops...").font(.caption).foregroundStyle(.secondary)
                } else if let result = geocoder.lastResult {
                    Text(result).font(.caption).foregroundStyle(.secondary)
                }
                Text("Looks up map positions for stops that were imported with only a name, using Apple Maps. A stop is only placed when its name and city match, so some may stay off the map.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var chargingSection: some View {
        Section(header: sectionHeader("Charging Rates")) {
            NavigationLink { RatePlansView() } label: {
                Label("Home Charging Rates", systemImage: "bolt.fill")
            }
            // Two short lines of similar length, each meant to fit on one line:
            // SwiftUI can't balance a wrapped paragraph, and one long sentence
            // left a short orphan on its last line.
            Text("Fixed, time of use, tiered or seasonal plans.\nHome charges are priced from your plan.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var sharingSection: some View {
        Section(header: sectionHeader("Sharing")) {
                NavigationLink { SharedLinksView() } label: {
                    Label("Shared Vehicles", systemImage: "person.2.fill")
                }
                Text("Share a vehicle with your family so you both keep its log, or share a link so someone borrowing it can log fuel from the App Clip. Manage both here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
        }
    }

    private var dangerSection: some View {
        Section(header: sectionHeader("Danger Zone")) {
                Button(role: .destructive) { showingPurgeConfirmation = true } label: { Label("Erase All App Data", systemImage: "trash.fill") }
                .alert("Erase All App Data?", isPresented: $showingPurgeConfirmation) { Button("Cancel", role: .cancel) {}; Button("Erase Everything", role: .destructive) { purgeAllData() } } message: { Text("This will permanently delete all vehicles, trips, categories, and logs. This action cannot be undone.") }
        }
    }

    private var aboutSection: some View {
        Section { NavigationLink(destination: AboutView()) { Text("About Fuel Log") } }
    }
    
    private var lastSyncedText: String {
        guard let date = syncManager.lastSuccessfulSync else { return String(localized: "Never") }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    /// Whether iCloud is in a state where a "Last Synced / Sync Now" row makes
    /// sense. Hidden when the user isn't signed in / iCloud is unavailable, so we
    /// don't show a stale sync time alongside a "Not Signed In" status.
    private var isCloudUsable: Bool {
        switch syncManager.status {
        case .active, .syncing, .checking, .error: return true
        case .notSignedIn, .restricted, .unavailable: return false
        }
    }
    
    private func syncNow() async {
        await syncManager.forceSync()
    }
    
    private func purgeAllData() {
        do {
            // ShareToken isn't a SwiftData relationship on Vehicle - just a
            // copied vehicleID - so it wouldn't be touched by the deletes
            // below. Revoke each one's CloudKit subscription before it's
            // wiped, the same way SharedLinksView.revoke does, so a borrower's
            // link stops working rather than quietly outliving the vehicle it
            // pointed to.
            let activeTokens = try modelContext.fetch(ShareToken.self)
            for token in activeTokens {
                SharedLoggingImporter.shared.removeSubscription(for: token.token)
            }
            try modelContext.deleteAll(Vehicle.self)
            try modelContext.deleteAll(Trip.self)
            try modelContext.deleteAll(TripCategory.self)
            try modelContext.deleteAll(GasLocation.self)
            try modelContext.deleteAll(ShareToken.self)
            try modelContext.save()
            lastSelectedVehicleID = ""
            dismiss()
        } catch { print("Failed to purge data: \(error)") }
    }
    
    @MainActor private func generateCSV(for targetVehicle: Vehicle?) async {
        isExporting = true; exportProgress = 0.0; exportFilename = targetVehicle != nil ? "\(targetVehicle!.name)_Logs" : "All_Vehicles_Logs"
        try? await Task.sleep(nanoseconds: 100_000_000)
        
        // "Fuel Grade" is appended as a trailing column so older importers that
        // read only the first eight fields keep working.
        var csvString = "Vehicle,Record Type,Date,Odometer,Cost,Details,Location,Notes,Fuel Grade,Charger Type,Start %,End %,Minutes,Session Fee,Rate Plan,Off-Peak kWh,Fluid Volume,Filled To Full,Latitude,Longitude,Vehicle Details,Missed Previous,Expense Name,Repeats,Repeats Until\n"
        // One fixed form: the device's short style read back wrongly in another
        // region (day and month swapped, or another calendar's year).
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.calendar = Calendar(identifier: .gregorian)
        df.dateFormat = "yyyy-MM-dd HH:mm"
        let vehiclesToExport = targetVehicle == nil ? vehicles : [targetVehicle!]
        let totalEvents = vehiclesToExport.reduce(0) { $0 + ($1.fillUps ?? []).count + ($1.services ?? []).count + ($1.expenses ?? []).count }
        let totalDouble = Double(max(1, totalEvents)); var currentCount = 0.0
        
        for vehicle in vehiclesToExport {
            // The vehicle's own settings, as one row ahead of its logs (see VehicleCSVDetails).
            csvString.append("\"\(vehicle.name.replacingOccurrences(of: "\"", with: "\"\""))\",\"Vehicle\"" + String(repeating: ",\"\"", count: CSVImporter.vehicleDetailsColumn - 2) + ",\"\(VehicleCSVDetails(vehicle: vehicle).csvField.replacingOccurrences(of: "\"", with: "\"\""))\"\n")
            for f in (vehicle.fillUps ?? []) {
                csvString.append("\"\(vehicle.name)\",\"Fuel\",\"\(df.string(from: f.date))\",\"\(f.odometer?.odometerString ?? "")\",\"\(f.totalCost)\",\"\(f.volume) \(f.unit.rawValue)\",\"\(f.location?.name.replacingOccurrences(of: "\"", with: "\"\"") ?? "")\",\"\(f.notes.replacingOccurrences(of: "\"", with: "\"\""))\",\"\(f.fuelGrade?.rawValue ?? "")\",\"\(f.chargerTypeRaw ?? "")\",\"\(f.startSoC.map { String($0) } ?? "")\",\"\(f.endSoC.map { String($0) } ?? "")\",\"\(f.durationMinutes.map { String($0) } ?? "")\",\"\(f.sessionFee.map { String($0) } ?? "")\",\"\(f.ratePlanName?.replacingOccurrences(of: "\"", with: "\"\"") ?? "")\",\"\(f.offPeakKWh.map { String($0) } ?? "")\",\"\",\"\(f.isFullTank ? "1" : "0")\",\(coordinateFields(f.location)),\"\",\"\(f.missedPrevious ? "1" : "")\"\n")
                currentCount += 1; if Int(currentCount) % 20 == 0 { exportProgress = currentCount / totalDouble; try? await Task.sleep(nanoseconds: 10_000_000) }
            }
            for s in (vehicle.services ?? []) {
                csvString.append("\"\(vehicle.name)\",\"Service\",\"\(df.string(from: s.date))\",\"\(s.odometer.odometerString)\",\"\(s.cost)\",\"\(s.type.rawValue)\",\"\(s.location?.name.replacingOccurrences(of: "\"", with: "\"\"") ?? "")\",\"\(s.notes.replacingOccurrences(of: "\"", with: "\"\""))\",\"\",\"\",\"\",\"\",\"\",\"\",\"\",\"\",\"\(s.volume.map { String($0) } ?? "")\",\"\(s.filledToFull.map { $0 ? "1" : "0" } ?? "")\",\(coordinateFields(s.location)),\"\"\n")
                currentCount += 1; if Int(currentCount) % 20 == 0 { exportProgress = currentCount / totalDouble; try? await Task.sleep(nanoseconds: 10_000_000) }
            }
            for e in (vehicle.expenses ?? []) {
                csvString.append(CSVImporter.exportRow(for: e, vehicleName: vehicle.name, dateFormatter: df))
                currentCount += 1; if Int(currentCount) % 20 == 0 { exportProgress = currentCount / totalDouble; try? await Task.sleep(nanoseconds: 10_000_000) }
            }
        }
        exportProgress = 1.0; try? await Task.sleep(nanoseconds: 200_000_000)
        csvDocument = CSVDocument(text: csvString, encoding: selectedEncoding.stringEncoding); isExporting = false; showFileExporter = true
    }
    
    /// The location's coordinates as two quoted CSV fields (empty when it has
    /// none). Without them an exported file only knew a stop's *name*, so
    /// importing it elsewhere gave every location the same "no position" and the
    /// map came back empty.
    private func coordinateFields(_ location: GasLocation?) -> String {
        guard let location, location.hasCoordinates else { return "\"\",\"\"" }
        return "\"\(String(format: "%.6f", location.latitude))\",\"\(String(format: "%.6f", location.longitude))\""
    }

    @MainActor private func performImport(data: String, source: ImportSource) async -> Int {
        let importer = CSVImporter()
        return await importer.performImport(data: data, source: source, modelContext: modelContext)
    }

    /// Runs the import and its progress/success UI, shared by the file importer
    /// and a dropped CSV alike - the two differ only in how the text arrived.
    @MainActor private func runCSVImport(data: String, source: ImportSource) async {
        isImporting = true
        importProgress = 0.0
        let imported = await performImport(data: data, source: source)
        isImporting = false
        // An import that matched nothing used to end in "Import Complete!"
        // anyway, leaving a customer with an empty app and no clue why.
        guard imported > 0 else { showingNothingImportedAlert = true; return }
        withAnimation { showImportSuccess = true }
        // Longer than the other confirmations: an import is the one a person
        // looks away from while it runs, and 2 seconds was easy to miss.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
            withAnimation { showImportSuccess = false }
        }
    }

    /// Reads a CSV dropped in from Files (or another app) and hands its text to
    /// the same source-app picker the "Import Vehicle Data" button uses, since
    /// we still need to know which app's column layout to expect.
    private func handleCSVDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        let typeIdentifier = provider.hasItemConformingToTypeIdentifier(UTType.commaSeparatedText.identifier)
            ? UTType.commaSeparatedText.identifier
            : UTType.plainText.identifier
        guard provider.hasItemConformingToTypeIdentifier(typeIdentifier) else { return false }
        _ = provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, _ in
            guard let url, let text = try? String(contentsOf: url, encoding: selectedEncoding.stringEncoding) else { return }
            DispatchQueue.main.async {
                pendingDroppedCSVText = text
                showingImportSourcePicker = true
            }
        }
        return true
    }


    private var defaultBackupFilename: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return "FuelLog_Backup_\(formatter.string(from: Date()))"
    }
    
    @MainActor private func generateLocalBackup() async {
        isBackingUp = true
        backupProgress = 0.0
        defer { isBackingUp = false }
        do {
            try? await Task.sleep(nanoseconds: 150_000_000)
            let data = try FullBackup.exportData(context: modelContext)
            backupProgress = 1.0
            backupDocument = JSONDocument(data: data)
            showingBackupExporter = true
        } catch {
            backupErrorMessage = String(localized: "Backup failed: \(error.localizedDescription)")
            showingBackupError = true
        }
    }
    
    @MainActor private func restoreFromBackup(data: Data) async {
        isRestoring = true
        restoreProgress = 0.0
        defer { isRestoring = false }
        do {
            try? await Task.sleep(nanoseconds: 100_000_000)
            try FullBackup.restore(from: data, context: modelContext)
            restoreProgress = 1.0
            lastSelectedVehicleID = ""
            withAnimation { showRestoreSuccess = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                withAnimation { showRestoreSuccess = false }
            }
        } catch {
            backupErrorMessage = String(localized: "Restore failed: \(error.localizedDescription)")
            showingBackupError = true
        }
    }
}

// MARK: - Shared Vehicles Management

/// Lists the vehicles the user has shared for logging, and lets them re-share
/// the link or revoke it (which stops imports and removes its push subscription).
struct SharedLinksView: View {
    @Environment(\.managedObjectContext) private var modelContext
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "createdAt", ascending: false)], predicate: NSPredicate(format: "isActive == YES"))
    private var tokenResults: FetchedResults<ShareToken>
    private var tokens: [ShareToken] { Array(tokenResults) }
    @FetchRequest(sortDescriptors: []) private var vehiclesResults: FetchedResults<Vehicle>
    private var vehicles: [Vehicle] { Array(vehiclesResults) }

    @State private var shareItem: VehicleShareItem?
    /// The share-link list under Check Now, collapsed by default.
    @State private var showingLinks = false
    // Family Sharing presentation state, hosted here so its sheet and alerts
    // attach to the List once rather than to every row of the section.
    @State private var vehicleToManage: Vehicle?
    @State private var showingJoinPrompt = false
    @State private var joinLinkText = ""
    private var importer: SharedLoggingImporter { SharedLoggingImporter.shared }

    var body: some View {
        List {
            FamilySharingSection(vehicleToManage: $vehicleToManage, showingJoinPrompt: $showingJoinPrompt, joinLinkText: $joinLinkText)
            if tokens.isEmpty {
                Section {
                    ContentUnavailableView(
                        "No Borrower Links",
                        systemImage: "person.2.slash",
                        description: Text("Share a vehicle for logging from its dashboard to let someone log fuel for it from the App Clip.")
                    )
                } header: {
                    Text("Borrower Links")
                }
            } else {
                // Outcome of the last check for borrower fill-ups, so "nothing
                // arrived" can be told apart from "the check is failing"
                // (which went unnoticed for months when it only hit the log).
                Section {
                    importStatusRow
                    if !importer.pending.isEmpty {
                        NavigationLink {
                            PendingSubmissionsView()
                        } label: {
                            Label("\(importer.pending.count) fill-ups waiting for review", systemImage: "person.crop.circle.badge.clock")
                        }
                    }
                    Toggle("Review Before Adding", isOn: Binding(
                        get: { importer.reviewBeforeImport },
                        set: { importer.reviewBeforeImport = $0 }
                    ))
                    Button {
                        importer.noteUserAttention()
                        Task { await importer.importNow() }
                    } label: {
                        HStack {
                            Text("Check Now")
                            Spacer()
                            if importer.isChecking { ProgressView() }
                        }
                    }
                    .disabled(importer.isChecking)
                    // The links themselves fold away under Check Now (requested
                    // 2026-12-07): with several links the list of identical
                    // vehicle names read as clutter in its own card.
                    DisclosureGroup(isExpanded: $showingLinks) {
                        ForEach(tokens) { token in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(token.vehicleName.isEmpty ? String(localized: "Vehicle") : token.vehicleName)
                                    .font(.headline)
                                Text("Shared \(token.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) { revoke(token) } label: {
                                    Label("Revoke", systemImage: "xmark.circle")
                                }
                                Button { reshare(token) } label: {
                                    Label("Link", systemImage: "square.and.arrow.up")
                                }
                                .tint(.blue)
                            }
                            .macContextMenu {
                                Button { reshare(token) } label: { Label("Link", systemImage: "square.and.arrow.up") }
                                Button(role: .destructive) { revoke(token) } label: { Label("Revoke", systemImage: "xmark.circle") }
                            }
                        }
                        Text("Revoking stops importing fill-ups from that link and turns off its notifications. Swipe left on a link to revoke or re-share it.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } label: {
                        HStack {
                            Text("Shared Links")
                            Spacer()
                            Text(tokens.count, format: .number)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Borrower Fill-Ups")
                } footer: {
                    Text("Fuel Log checks for new fill-ups when it opens, every 20 seconds for the first few minutes, every couple of minutes after that, and the moment a borrower submits one. With Review Before Adding on, each one waits for you to accept it; off, it goes straight into the log.")
                }
            }
        }
        .navigationTitle("Shared Vehicles")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $shareItem) { item in ActivityView(activityItems: [item.url]) }
        .familySharingPresentations(vehicleToManage: $vehicleToManage, showingJoinPrompt: $showingJoinPrompt, joinLinkText: $joinLinkText)
    }

    @ViewBuilder
    private var importStatusRow: some View {
        if let lastCheck = importer.lastCheck, let result = importer.lastResult {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: statusSymbol(for: result))
                    .foregroundStyle(statusColor(for: result))
                    .frame(width: 24)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    // Relative and live-updating, so a "Check Now" tap visibly
                    // resets it; an absolute time with no seconds looked
                    // frozen when the poll had run less than a minute before.
                    Text("Checked \(lastCheck, style: .relative) ago")
                    Text(statusText(for: result))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if let lastImport = importer.lastImport, case .nothingNew = result {
                        Group {
                            if lastImport.count == 1 {
                                Text("Last import: 1 fill-up, \(lastImport.date, style: .relative) ago")
                            } else {
                                Text("Last import: \(lastImport.count) fill-ups, \(lastImport.date, style: .relative) ago")
                            }
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                }
            }
        } else {
            HStack(spacing: 12) {
                Image(systemName: "clock")
                    .foregroundStyle(.secondary)
                    .frame(width: 24)
                Text("Not checked yet")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func statusSymbol(for result: SharedLoggingImporter.CheckResult) -> String {
        switch result {
        case .nothingNew: return "checkmark.circle"
        case .imported: return "checkmark.circle.fill"
        case .awaitingReview: return "person.crop.circle.badge.clock"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    private func statusColor(for result: SharedLoggingImporter.CheckResult) -> Color {
        switch result {
        case .nothingNew: return .secondary
        case .imported: return .green
        case .awaitingReview: return .accentColor
        case .failed: return .orange
        }
    }

    private func statusText(for result: SharedLoggingImporter.CheckResult) -> String {
        switch result {
        case .nothingNew: return String(localized: "No new fill-ups")
        case .imported(let count): return count == 1 ? String(localized: "1 fill-up imported") : String(localized: "\(count) fill-ups imported")
        case .awaitingReview(let count): return count == 1 ? String(localized: "1 fill-up waiting for review") : String(localized: "\(count) fill-ups waiting for review")
        case .failed(let message): return String(localized: "Check failed: \(message)")
        }
    }

    private func revoke(_ token: ShareToken) {
        SharedLoggingImporter.shared.removeSubscription(for: token.token)
        modelContext.delete(token)
        try? modelContext.save()
    }

    private func reshare(_ token: ShareToken) {
        guard let vehicle = vehicles.first(where: { $0.id == token.vehicleID }) else { return }
        // A link first shared before 2027.2.1 now brings in sealed fill-ups.
        SharedLoggingImporter.shared.registerSubscription(for: token.token)
        let descriptor = SharedVehicleDescriptor(
            token: token.token,
            vehicleID: vehicle.id,
            name: vehicle.name,
            make: vehicle.make,
            model: vehicle.model,
            year: vehicle.year,
            fuelTypeRaw: vehicle.fuelTypeRaw,
            fuelUnitRaw: vehicle.fuelUnitRaw,
            odometerUnitRaw: vehicle.odometerUnitRaw,
            currencyRaw: vehicle.currencyRaw,
            defaultGradeRaw: vehicle.fuelType == .electric ? nil : vehicle.defaultFuelGrade?.rawValue
        )
        shareItem = VehicleShareItem(url: descriptor.shareURL)
    }
}
