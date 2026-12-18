//
//  WhatsNew.swift
//  Fuel Log
//
//  Release notes, in one place, feeding two screens: the "What's New"
//  welcome shown once after an update (ContentView), and the history in
//  Settings > What's New. Add a `ReleaseNote` at the top of `ReleaseNotes.all`
//  for each release; the welcome appears for the entry matching the bundle's
//  version, so a release without notes shows nothing.
//

import SwiftUI
import StoreKit

struct ReleaseNoteItem: Identifiable {
    let icon: String
    let color: Color
    let title: String
    let detail: String
    var id: String { title }
}

struct ReleaseNote: Identifiable {
    /// Matches MARKETING_VERSION exactly ("2026.12.24").
    let version: String
    let date: Date
    let items: [ReleaseNoteItem]
    var id: String { version }

    init(version: String, year: Int, month: Int, day: Int, items: [ReleaseNoteItem]) {
        self.version = version
        self.date = Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day)) ?? .now
        self.items = items
    }
}

enum ReleaseNotes {
    /// The running app's version, as it appears in About.
    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    /// Notes for the running version, if any were written.
    static var current: ReleaseNote? { all.first { $0.version == currentVersion } }

    /// Newest first.
    static let all: [ReleaseNote] = [
        ReleaseNote(version: "2027.1.1", year: 2027, month: 1, day: 1, items: [
            ReleaseNoteItem(icon: "person.2.fill", color: .blue, title: String(localized: "Family Sharing"), detail: String(localized: "Share a vehicle with another iCloud user who has Fuel Log. You both see and edit its fill-ups, services and trips, live, and nothing leaves iCloud. Start from Settings › Shared Vehicles; the owner can make it read-only, stop sharing, or add more cars to the same share.")),
            ReleaseNoteItem(icon: "applewatch", color: .teal, title: String(localized: "Apple Watch"), detail: String(localized: "Your fuel economy, this month's spend, the next service and a running charge, on your wrist. Log a fill-up, a charge or a service from the watch, with the station picked from where you are, and add complications to any watch face.")),
            ReleaseNoteItem(icon: "h.circle.fill", color: .indigo, title: String(localized: "Hydrogen & Range Extenders"), detail: String(localized: "Add a hydrogen fuel-cell car, logged in kilograms with mi/kg, km/kg or kg/100 km, or a range extender like the BMW i3 REx that charges first and takes petrol when its generator runs. Charging and fuel economy never mix.")),
            ReleaseNoteItem(icon: "chart.pie.fill", color: .green, title: String(localized: "Fuel & Charging Budgets"), detail: String(localized: "Set a monthly budget per vehicle, separately for fuel and for charging, and watch it fill on the dashboard, in a widget and on the watch. Optional alerts at 90 % and when you go over.")),
            ReleaseNoteItem(icon: "doc.text.fill", color: .orange, title: String(localized: "Document Reminders"), detail: String(localized: "Keep insurance, registration and inspection documents with their expiry dates and a photo of each. Fuel Log reminds you before one lapses.")),
            ReleaseNoteItem(icon: "hand.tap.fill", color: .indigo, title: String(localized: "Interactive Widgets"), detail: String(localized: "Start or stop a charge and log a service straight from the widgets, without opening the app.")),
            ReleaseNoteItem(icon: "leaf.fill", color: .mint, title: String(localized: "CO₂ Estimate"), detail: String(localized: "Trends & Charts estimates the CO₂ behind your fuel and charging, month by month, with a grid intensity you can set for your region.")),
            ReleaseNoteItem(icon: "sparkles", color: .purple, title: String(localized: "Siri Suggestions"), detail: String(localized: "Siri learns when you open a vehicle or start a charge and can suggest it next time, and the Maintenance and Charging widgets move up the Smart Stack when they matter.")),
            ReleaseNoteItem(icon: "bell.badge.fill", color: .red, title: String(localized: "New Log Alerts"), detail: String(localized: "Get a notification when someone you share a vehicle with logs a fill-up or a service.")),
            ReleaseNoteItem(icon: "mappin.and.ellipse", color: .pink, title: String(localized: "Map Pins & Stops"), detail: String(localized: "Choose how many stops the map shows and a pin style: circles, markers or the classic pins, with red for fuel, green for charging and orange for service.")),
            ReleaseNoteItem(icon: "envelope.fill", color: .gray, title: String(localized: "Report a Problem"), detail: String(localized: "Report a Problem in About sends the developer an email with the app and device details, and attaches the latest crash report when there is one.")),
            ReleaseNoteItem(icon: "globe", color: .cyan, title: String(localized: "Four New Languages"), detail: String(localized: "Fuel Log now also speaks Arabic, Swahili, Afrikaans and Amharic, and every other language had a native-speaker review.")),
            ReleaseNoteItem(icon: "link", color: .green, title: String(localized: "Shared Links, Tidied"), detail: String(localized: "Borrower share links now sit under Check Now in Shared Vehicles, out of the way until you need them.")),
        ]),
        ReleaseNote(version: "2026.12.24", year: 2026, month: 12, day: 6, items: [
            ReleaseNoteItem(icon: "apple.intelligence", color: .indigo, title: String(localized: "Ask Fuel Log"), detail: String(localized: "Ask about your fuel, charging and service history in plain language, like \"How much did I spend on fuel in November?\" Answers come from your own log and stay on your device, with Apple Intelligence.")),
            ReleaseNoteItem(icon: "waveform", color: .pink, title: String(localized: "Siri Knows Your Garage"), detail: String(localized: "Ask Siri how much you spent, your fuel economy, your last fill-up or whether maintenance is due; log a charge by voice, and open a vehicle by name. Siri can find your vehicles even when you describe them loosely.")),
            ReleaseNoteItem(icon: "bolt.car.fill", color: .green, title: String(localized: "Charging Live Activity"), detail: String(localized: "Start a charging session and follow it on the Lock Screen and in the Dynamic Island: elapsed time, when the battery will be full, estimated kWh and cost. Finish it there and the charge is ready to log.")),
            ReleaseNoteItem(icon: "doc.text.viewfinder", color: .orange, title: String(localized: "Smarter Receipt Scanning"), detail: String(localized: "On devices with Apple Intelligence, a scanned receipt fills in the total, volume, price and station name more reliably.")),
            ReleaseNoteItem(icon: "globe", color: .blue, title: String(localized: "Six New Languages"), detail: String(localized: "Fuel Log now speaks Spanish, German, French, Brazilian Portuguese, Ukrainian and Russian, including widgets, Siri and the App Clip.")),
            ReleaseNoteItem(icon: "accessibility", color: .cyan, title: String(localized: "Accessibility"), detail: String(localized: "Every button has a VoiceOver label, rows read as one item, and the dashboard scales with your text size.")),
            ReleaseNoteItem(icon: "app.badge", color: .purple, title: String(localized: "App Icons"), detail: String(localized: "Pick from the Pin, Pump and Charger designs in six colors each, or the originals, in Settings › Appearance.")),
            ReleaseNoteItem(icon: "gearshape.2.fill", color: .gray, title: String(localized: "Settings, Reorganized"), detail: String(localized: "A short list of sections like the system Settings app, with Backup & Restore right up front.")),
            ReleaseNoteItem(icon: "fuelpump.fill", color: .blue, title: String(localized: "Fuel-Only Mode"), detail: String(localized: "Turn off Service Logging to hide everything about servicing and gain a second row of stats on the dashboard.")),
            ReleaseNoteItem(icon: "gauge.with.dots.needle.67percent", color: .indigo, title: String(localized: "Odometer on the Dashboard"), detail: String(localized: "Show your car's current odometer instead of the distance the app has tracked.")),
            ReleaseNoteItem(icon: "centsign.circle.fill", color: .green, title: String(localized: "Prices in Cents"), detail: String(localized: "Type pump prices the way they're posted in Australia and New Zealand, like 277.9.")),
            ReleaseNoteItem(icon: "mappin.and.ellipse", color: .red, title: String(localized: "Smarter Location Suggestions"), detail: String(localized: "Your nearest saved stations come first, and duplicates are merged.")),
            ReleaseNoteItem(icon: "drop.fill", color: .orange, title: String(localized: "Premium Diesel & Consumables"), detail: String(localized: "A Premium Diesel grade, plus Spare Fuel, Fluids and Spare Parts service types for long trips.")),
            ReleaseNoteItem(icon: "wrench.and.screwdriver.fill", color: .brown, title: String(localized: "Maintenance Due, Fixed"), detail: String(localized: "A new vehicle no longer shows Maintenance Due before its first interval is up.")),
            ReleaseNoteItem(icon: "calendar.badge.clock", color: .orange, title: String(localized: "More Maintenance Schedules"), detail: String(localized: "Add schedules for tires, brakes or inspections alongside the oil-change interval. Each resets when you log that service, and the dashboard says which is due.")),
            ReleaseNoteItem(icon: "person.2.fill", color: .green, title: String(localized: "Shared Fill-Ups, Reviewed"), detail: String(localized: "Fill-ups a borrower logs through your share link now reach your account with the grade, who logged it and a map pin, and wait for you to accept them. Shared Vehicles shows when Fuel Log last checked.")),
            ReleaseNoteItem(icon: "iphone.gen3", color: .teal, title: String(localized: "iPhone Duo"), detail: String(localized: "Map buttons stay clear of the status cluster even with Now Playing showing, and the dashboard pill and icon column line up properly.")),
        ]),
        ReleaseNote(version: "2026.10.23", year: 2026, month: 10, day: 23, items: [
            ReleaseNoteItem(icon: "bolt.fill", color: .orange, title: String(localized: "Tiered & Seasonal Rate Plans"), detail: String(localized: "Home charging plans can step by usage tier or apply only in certain months, with a default plan per vehicle.")),
            ReleaseNoteItem(icon: "drop.triangle.fill", color: .cyan, title: String(localized: "AdBlue / DEF Refill Reminder"), detail: String(localized: "Fuel Log predicts when the tank will run low and reminds you ahead of time.")),
            ReleaseNoteItem(icon: "map.fill", color: .green, title: String(localized: "Stops Open in Apple Maps"), detail: String(localized: "Tap a stop's pop-up to open it in Maps, and recenter the map with one tap.")),
            ReleaseNoteItem(icon: "square.and.arrow.down.fill", color: .blue, title: String(localized: "Fuller CSV Export & Import"), detail: String(localized: "Each vehicle's own settings and every stop's coordinates travel with the file, and imported stops without a pin are looked up.")),
            ReleaseNoteItem(icon: "exclamationmark.triangle.fill", color: .yellow, title: String(localized: "Full Tank Check"), detail: String(localized: "Fill-ups marked full that are far smaller than usual are flagged.")),
            ReleaseNoteItem(icon: "iphone.gen3", color: .teal, title: String(localized: "iPhone Duo Polish"), detail: String(localized: "Book mode, Split View panes and the dashboard pill all fit the foldable's displays.")),
        ]),
        ReleaseNote(version: "2026.10.21", year: 2026, month: 10, day: 21, items: [
            ReleaseNoteItem(icon: "bolt.car.fill", color: .green, title: String(localized: "EV Charging Details"), detail: String(localized: "Charger type, battery percentage, duration, session fee and average kW on every charge.")),
            ReleaseNoteItem(icon: "house.fill", color: .orange, title: String(localized: "Home Charging Rate Plans"), detail: String(localized: "Fixed or peak/off-peak plans price your home charges automatically and sync across your devices.")),
            ReleaseNoteItem(icon: "chart.xyaxis.line", color: .blue, title: String(localized: "Charging Insights"), detail: String(localized: "Charging has its own section on the Charts screen.")),
            ReleaseNoteItem(icon: "drop.triangle.fill", color: .cyan, title: String(localized: "AdBlue / DEF Logging"), detail: String(localized: "Diesels can log top-ups and see consumption, cost per 1,000, and range left.")),
            ReleaseNoteItem(icon: "calendar", color: .purple, title: String(localized: "Monthly Recap Map"), detail: String(localized: "Service stops and a route line join the month's fuel stops.")),
            ReleaseNoteItem(icon: "fuelpump.fill", color: .red, title: String(localized: "Accurate MPG After Partial Fills"), detail: String(localized: "Per-log efficiency measures from the last full tank, so a top-up no longer skews it.")),
        ]),
        ReleaseNote(version: "2026.10.20", year: 2026, month: 10, day: 10, items: [
            ReleaseNoteItem(icon: "square.and.arrow.down.fill", color: .blue, title: String(localized: "Fuelly Import Fixed"), detail: String(localized: "CSV exports from Fuelly's current format import cleanly again.")),
        ]),
        ReleaseNote(version: "2026.10.19", year: 2026, month: 10, day: 9, items: [
            ReleaseNoteItem(icon: "iphone.gen3", color: .teal, title: String(localized: "Ready for iPhone Duo"), detail: String(localized: "Layouts and orientations adapt to the foldable's inner and outer displays.")),
            ReleaseNoteItem(icon: "rectangle.portrait.lefthalf.inset.filled", color: .indigo, title: String(localized: "Book Mode"), detail: String(localized: "Half-open, the side panel slides to the hinge and the map takes the other page.")),
            ReleaseNoteItem(icon: "rectangle.split.2x1.fill", color: .purple, title: String(localized: "Split View Panes"), detail: String(localized: "In Split View the dashboard takes the leading pane, with Trips in its own column.")),
            ReleaseNoteItem(icon: "camera.metering.center.weighted", color: .orange, title: String(localized: "Clear of the Camera Cluster"), detail: String(localized: "Map controls and the dashboard card keep out from under the outer display's status cluster.")),
            ReleaseNoteItem(icon: "rectangle.compress.vertical", color: .blue, title: String(localized: "Simpler Dashboard Pill"), detail: String(localized: "Two heights on the Duo, with the map buttons moving into a side column when the pill is up.")),
        ]),
        ReleaseNote(version: "2026.9.18", year: 2026, month: 9, day: 16, items: [
            ReleaseNoteItem(icon: "person.2.fill", color: .green, title: String(localized: "App Clip Shared Logging Fixed"), detail: String(localized: "Fill-ups submitted through the App Clip reach the vehicle's owner again.")),
            ReleaseNoteItem(icon: "lock.fill", color: .gray, title: String(localized: "Lock Screen Fix"), detail: String(localized: "The app lock behaves correctly when returning to Fuel Log.")),
        ]),
        ReleaseNote(version: "2026.9.17", year: 2026, month: 9, day: 15, items: [
            ReleaseNoteItem(icon: "icloud.fill", color: .cyan, title: String(localized: "Backup & Restore"), detail: String(localized: "Keep a full backup in iCloud or export one as a file, and restore it on a new device.")),
            ReleaseNoteItem(icon: "ipad.landscape", color: .indigo, title: String(localized: "Made for iPad"), detail: String(localized: "The dashboard sits beside the map in wide windows, Settings gets a sidebar, and Trends & Charts fill the screen.")),
            ReleaseNoteItem(icon: "person.2.fill", color: .green, title: String(localized: "Borrow-a-Car Shared Logging"), detail: String(localized: "Share a vehicle link so a borrower can log fill-ups from an App Clip without installing the app.")),
            ReleaseNoteItem(icon: "square.grid.2x2.fill", color: .purple, title: String(localized: "Widgets Everywhere"), detail: String(localized: "Lock Screen, StandBy and Control Center widgets alongside the Home Screen ones.")),
            ReleaseNoteItem(icon: "fuelpump.fill", color: .orange, title: String(localized: "Fuel Grades"), detail: String(localized: "Track the grade on each fill-up, including Flex-Fuel and custom grades, with a default per vehicle.")),
            ReleaseNoteItem(icon: "map.fill", color: .red, title: String(localized: "Better Map"), detail: String(localized: "Zoom controls, a compass and scale bar, pins that stay on screen, and hand-typed stations get a pin.")),
            ReleaseNoteItem(icon: "photo.on.rectangle", color: .blue, title: String(localized: "Receipts & CSV Drag and Drop"), detail: String(localized: "Attach receipts from your photo library, and drop CSV files or receipts straight onto the app.")),
            ReleaseNoteItem(icon: "externaldrive.fill.badge.checkmark", color: .gray, title: String(localized: "Safer Restores"), detail: String(localized: "A snapshot is taken before a restore replaces your data, and offered back if the restore didn't finish.")),
            ReleaseNoteItem(icon: "magnifyingglass", color: .teal, title: String(localized: "Richer Log Search"), detail: String(localized: "Search logs by date, mileage and everything else on the row.")),
            ReleaseNoteItem(icon: "calendar", color: .pink, title: String(localized: "Monthly Reports & Live Activity"), detail: String(localized: "A recap of each month's fuel and servicing, exportable service and tax reports, and a Live Activity while you fill up.")),
            ReleaseNoteItem(icon: "bolt.car.fill", color: .green, title: String(localized: "Plug-In Hybrids & Charger Networks"), detail: String(localized: "A PHEV vehicle type, and Tesla Supercharger, Electrify America and fast-charger stops for EVs.")),
        ]),
        ReleaseNote(version: "1.4", year: 2026, month: 6, day: 6, items: [
            ReleaseNoteItem(icon: "calendar.badge.clock", color: .blue, title: String(localized: "Charts by Timeframe"), detail: String(localized: "Trends & Charts can be narrowed to a period instead of always showing all time.")),
            ReleaseNoteItem(icon: "minus.circle.fill", color: .gray, title: String(localized: "Fuel Passport Retired"), detail: String(localized: "The passport card and monthly recap were removed to make room for the reports that followed.")),
        ]),
        ReleaseNote(version: "1.3", year: 2026, month: 5, day: 1, items: [
            ReleaseNoteItem(icon: "faceid", color: .green, title: String(localized: "App Lock Fixed"), detail: String(localized: "Face ID and Touch ID now prompt properly; the lock could fail to appear in 1.2.")),
        ]),
        ReleaseNote(version: "1.2", year: 2026, month: 4, day: 21, items: [
            ReleaseNoteItem(icon: "chart.xyaxis.line", color: .blue, title: String(localized: "Trends & Charts"), detail: String(localized: "Efficiency and fuel cost history for each vehicle, once two fill-ups are logged.")),
            ReleaseNoteItem(icon: "doc.text.viewfinder", color: .orange, title: String(localized: "Scan Receipts"), detail: String(localized: "Point the camera at a receipt to fill in the price, volume and total, all on device.")),
            ReleaseNoteItem(icon: "mic.fill", color: .purple, title: String(localized: "Siri & Shortcuts"), detail: String(localized: "Log a fill-up or an oil change by voice, or from the Shortcuts app.")),
            ReleaseNoteItem(icon: "lock.fill", color: .green, title: String(localized: "App Lock"), detail: String(localized: "Protect your logs behind Face ID, Touch ID or your passcode.")),
            ReleaseNoteItem(icon: "bell.badge.fill", color: .red, title: String(localized: "Smart Reminders"), detail: String(localized: "Notifications when a vehicle approaches its next service interval.")),
            ReleaseNoteItem(icon: "doc.plaintext.fill", color: .gray, title: String(localized: "Tax Report Export"), detail: String(localized: "A CSV of trips, mileage and expenses for tax time, with cross-border and foreign-currency options.")),
        ]),
        ReleaseNote(version: "1.1", year: 2026, month: 4, day: 10, items: [
            ReleaseNoteItem(icon: "dollarsign.circle.fill", color: .green, title: String(localized: "Choose Your Currency"), detail: String(localized: "Prices and totals show in the currency you pick in Settings.")),
            ReleaseNoteItem(icon: "keyboard", color: .gray, title: String(localized: "Quicker Fill-Up Entry"), detail: String(localized: "The fill-up form moves focus between fields so you can type straight through.")),
        ]),
        ReleaseNote(version: "1.0", year: 2026, month: 4, day: 9, items: [
            ReleaseNoteItem(icon: "sparkles", color: .yellow, title: String(localized: "Welcome to Fuel Log"), detail: String(localized: "A map of your stops, a dashboard of stats, and fuel and service logs for every vehicle. No subscription, ever.")),
            ReleaseNoteItem(icon: "fuelpump.fill", color: .orange, title: String(localized: "Fuel & Efficiency"), detail: String(localized: "Log fill-ups and watch efficiency over time in MPG, L/100 km or km/L, for gasoline, diesel and electric vehicles.")),
            ReleaseNoteItem(icon: "wrench.and.screwdriver.fill", color: .brown, title: String(localized: "Service History"), detail: String(localized: "Keep every oil change, tire rotation and inspection, with reminders when an interval is due.")),
            ReleaseNoteItem(icon: "car.fill", color: .blue, title: String(localized: "Road Trips"), detail: String(localized: "Record trips by category, track start and end points, and estimate costs with the Trip Cost Calculator.")),
            ReleaseNoteItem(icon: "mappin.and.ellipse", color: .red, title: String(localized: "Places Remembered"), detail: String(localized: "Nearby stations are suggested when you log, and previous locations are filled in for you.")),
            ReleaseNoteItem(icon: "calendar", color: .pink, title: String(localized: "Monthly Recap"), detail: String(localized: "How far you drove each month, compared with marathons, the Grand Canyon and the length of Route 66.")),
            ReleaseNoteItem(icon: "square.and.arrow.down.fill", color: .gray, title: String(localized: "CSV Import & Export"), detail: String(localized: "Bring logs in from other fuel apps and export yours any time, with archived vehicles kept separately.")),
        ]),
    ]
}

/// The welcome shown once after an update, and replayable from Settings.
///
/// Three layouts, picked from the size on offer rather than the device:
/// - compact (iPhone, Duo's outer display, an iPad sheet): header above a
///   single column of rows, Continue pinned below;
/// - wide and tall (iPad portrait, Duo unfolded in portrait): the same, but
///   the rows run in two columns so they don't leave margins empty;
/// - wide and short (iPad landscape, Duo unfolded in landscape): header and
///   Continue in a left column, rows scrolling on the right, since there's
///   no height to stack them.
///
/// On Duo's closed outer display the status cluster reserves a trailing
/// column for the whole height, which left this screen squeezed left of
/// centre with a blank strip down the right (seen on device). Nothing here
/// sits beside the cluster - the icon and title are centred and the rows
/// start well below it even with Now Playing showing - so the screen
/// extends through that inset. Same >70pt test as the rest of the app, so
/// a regular iPhone's landscape Dynamic Island inset leaves it alone.
struct WhatsNewView: View {
    let note: ReleaseNote
    /// True only for the welcome that appears by itself after an update.
    /// It adds the rate-and-tip card under the notes; the replay from
    /// Settings leaves it out, so nobody is asked twice.
    var showsThanks = false
    let onContinue: () -> Void
    /// 36pt at the default text size, growing with the user's setting.
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 36

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width > 700
            let short = proxy.size.width > proxy.size.height
            Group {
                if wide && short {
                    sideBySide(width: proxy.size.width)
                } else {
                    stacked(columns: wide ? 2 : 1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea(.container, edges: proxy.safeAreaInsets.trailing > 70 ? .trailing : [])
        }
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
    }

    /// The header stays put and only the rows scroll. Besides reading like
    /// the system's own What's New sheets, this is what keeps the rows out
    /// of the status cluster on Duo's outer display: with the trailing inset
    /// released, a scrolling header let rows ride up under the cluster
    /// (seen on the simulator), whereas a fixed header holds the scroll
    /// region below it - and below the cluster even when Now Playing grows it.
    private func stacked(columns: Int) -> some View {
        VStack(spacing: 0) {
            header
                .padding(.top, 48)
                .padding(.bottom, 28)
            ScrollView {
                Group {
                    if columns == 1 {
                        VStack(alignment: .leading, spacing: 28) { rows }
                            .padding(.horizontal, 32)
                            .centredContentColumn()
                    } else {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 40, alignment: .topLeading), count: columns), alignment: .leading, spacing: 28) { rows }
                            .padding(.horizontal, 32)
                            .centredContentColumn(maxWidth: 900)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            // The welcome slides in from the bottom edge; without an anchor
            // the list settled scrolled to its end during that transition
            // (seen on the simulator), so the first thing read was the last
            // row. Anchoring keeps it at the top through any resize.
            .defaultScrollAnchor(.top)
            continueButton
                .centredContentColumn()
                .padding(.top, 8)
        }
        .padding(.bottom, 12)
    }

    private func sideBySide(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                Spacer()
                header
                Spacer()
                continueButton
            }
            .frame(width: max(320, width * 0.38))
            .padding(.bottom, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 28) { rows }
                    .padding(.horizontal, 32)
                    .padding(.vertical, 36)
            }
            .defaultScrollAnchor(.top)
            .frame(maxWidth: .infinity)
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
            AppLogoIcon()
                .frame(width: 96, height: 96)
                .shadow(color: .black.opacity(0.2), radius: 15, x: 0, y: 8)
                .padding(.bottom, 20)
            Text("What's New")
                .font(.system(size: titleSize, weight: .heavy, design: .rounded))
                .multilineTextAlignment(.center)
            Text("Fuel Log \(note.version)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 4)
        }
    }

    @ViewBuilder
    private var rows: some View {
        ForEach(note.items) { item in
            FeatureRow(icon: item.icon, color: item.color, verbatimTitle: item.title, verbatimDescription: item.detail)
        }
        if showsThanks {
            ThanksCard()
                .padding(.top, 8)
        }
    }

    private var continueButton: some View {
        Button(action: onContinue) {
            Text("Continue")
                .font(.headline.weight(.bold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(.horizontal, 24)
    }
}

/// Settings › What's New: every release's notes, newest first, with a way
/// to see the welcome screen again.
struct WhatsNewHistoryView: View {
    @State private var replaying: ReleaseNote?

    var body: some View {
        Form {
            ForEach(ReleaseNotes.all) { note in
                Section {
                    ForEach(note.items) { item in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: item.icon)
                                .font(.body.weight(.medium))
                                .foregroundStyle(item.color)
                                .frame(width: 29, height: 29)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title).font(.body.weight(.semibold))
                                Text(item.detail).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    if note.version == ReleaseNotes.currentVersion {
                        Button("Show Welcome Screen") { replaying = note }
                    }
                } header: {
                    Text("Version \(note.version)")
                }
            }
        }
        .navigationTitle("What's New")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $replaying) { note in
            WhatsNewView(note: note) { replaying = nil }
        }
    }
}

/// "Enjoying Fuel Log?": a rating request and the tip menu, shown once per
/// release at the foot of the first-run What's New.
private struct ThanksCard: View {
    @Environment(\.requestReview) private var requestReview
    @StateObject private var storeKit = StoreKitManager()
    @State private var showingSimulatorReviewNote = false

    private var isErrorPresented: Binding<Bool> {
        Binding(get: { storeKit.errorMessage != nil }, set: { if !$0 { storeKit.errorMessage = nil } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Enjoying Fuel Log?")
                .font(.headline.weight(.bold))
            Text("A rating on the App Store helps other drivers find it, and a tip helps keep the lights on.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button {
                    #if targetEnvironment(simulator)
                    showingSimulatorReviewNote = true
                    #else
                    requestReview()
                    #endif
                } label: {
                    Label("Rate Fuel Log", systemImage: "star.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Menu {
                    ForEach(SupportTier.allCases) { tier in
                        Button(storeKit.displayPrice(for: tier)) {
                            Task { await storeKit.purchase(tier) }
                        }
                    }
                } label: {
                    // Two Labels, not a ternary: a ternary title bypasses the String Catalog.
                    Group {
                        if storeKit.hasPurchasedSupport {
                            Label("Tip Again", systemImage: "heart.fill")
                        } else {
                            Label("Leave a Tip", systemImage: "heart.fill")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.pink)
                .disabled(storeKit.isPurchasing)
            }
            .font(.subheadline.weight(.semibold))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .alert("Thank you for your support!", isPresented: $storeKit.purchaseCompleted) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Thank you for your support. Without you, this wouldn't be possible.")
        }
        .alert("Support Developer", isPresented: isErrorPresented) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(storeKit.errorMessage ?? "")
        }
        .alert("Rating Is Only on Real Devices", isPresented: $showingSimulatorReviewNote) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("The App Store rating prompt doesn't appear in the Simulator. Run Fuel Log on a real iPhone to rate and review.")
        }
    }
}
