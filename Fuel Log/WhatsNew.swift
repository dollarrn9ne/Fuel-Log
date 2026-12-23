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
    /// A live mini-demo for the What's New card; the icon is used when nil.
    var demo: WhatsNewDemo? = nil
    /// Gets its own stop on the road. The rest are listed under "Also in this update".
    var isStop = false
    /// Shorter text for the welcome screen; `detail` is used when nil.
    var summary: String? = nil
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
            ReleaseNoteItem(icon: "person.2.fill", color: Color(red: 0x0A/255, green: 0x7A/255, blue: 0xFF/255), title: String(localized: "Family Sharing"), detail: String(localized: "Share a vehicle with another iCloud user who has Fuel Log. You both see and edit its fill-ups, services and trips, live, and nothing leaves iCloud. Start from Settings › Shared Vehicles, and get a notification when they log something."), demo: .familySharing, isStop: true, summary: String(localized: "Share a vehicle and you both see and edit its fill-ups, services and trips, live. Nothing leaves iCloud.")),
            ReleaseNoteItem(icon: "applewatch", color: Color(red: 0x15/255, green: 0x92/255, blue: 0xA8/255), title: String(localized: "Apple Watch"), detail: String(localized: "Your fuel economy, this month's spend, the next service and a running charge, on your wrist. Log a fill-up, a charge or a service from the watch, with the station picked from where you are, and add complications to any watch face."), demo: .watch, isStop: true, summary: String(localized: "Economy, spend and the next service on your wrist. Log a fill-up, charge or service right from the watch.")),
            ReleaseNoteItem(icon: "chart.pie.fill", color: Color(red: 0x24/255, green: 0x8A/255, blue: 0x3D/255), title: String(localized: "Fuel & Charging Budgets"), detail: String(localized: "Set a monthly budget per vehicle, separately for fuel and for charging. Slim bars on the dashboard open to the amounts with a tap, and the widget and watch show it too. Optional alerts at 90 % and when you go over."), demo: .budgets, isStop: true, summary: String(localized: "Set a monthly budget per vehicle. Tap the bars to open the amounts, with optional alerts at 90% and when you go over.")),
            ReleaseNoteItem(icon: "h.circle.fill", color: Color(red: 0x5E/255, green: 0x5C/255, blue: 0xE6/255), title: String(localized: "Hydrogen & Range Extenders"), detail: String(localized: "Add a hydrogen fuel-cell car, logged in kilograms with mi/kg, km/kg or kg/100 km, or a range extender like the BMW i3 REx that charges first and takes petrol when its generator runs. Charging and fuel economy never mix."), demo: .hydrogen, isStop: true, summary: String(localized: "Log a fuel-cell car in kilograms, or a range extender that charges first and takes petrol later. The two never mix.")),
            ReleaseNoteItem(icon: "doc.text.fill", color: Color(red: 0xC9/255, green: 0x6A/255, blue: 0x00/255), title: String(localized: "Document Reminders"), detail: String(localized: "Keep insurance, registration and inspection documents with their expiry dates and a photo of each. Fuel Log reminds you before one lapses."), demo: .documents, isStop: true, summary: String(localized: "Keep insurance, registration and inspection papers with a photo of each, and hear about it before one lapses.")),
            ReleaseNoteItem(icon: "icloud.fill", color: .cyan, title: String(localized: "Settings Follow You"), detail: String(localized: "Your theme, map style, alerts and other preferences carry over to your other devices through iCloud, and come back with a local backup."), demo: .settingsSync),
            ReleaseNoteItem(icon: "hand.tap.fill", color: .indigo, title: String(localized: "Interactive Widgets"), detail: String(localized: "Start or stop a charge and log a service straight from the widgets, without opening the app."), demo: .interactiveWidgets),
            ReleaseNoteItem(icon: "leaf.fill", color: .mint, title: String(localized: "CO₂ Estimate"), detail: String(localized: "Trends & Charts estimates the CO₂ behind your fuel and charging, month by month, with a grid intensity you can set for your region."), demo: .carbon),
            ReleaseNoteItem(icon: "sparkles", color: .purple, title: String(localized: "Siri Suggestions"), detail: String(localized: "Siri learns when you open a vehicle or start a charge and can suggest it next time, and the Maintenance and Charging widgets move up the Smart Stack when they matter.")),
            ReleaseNoteItem(icon: "mappin.and.ellipse", color: .pink, title: String(localized: "Map Pins & Stops"), detail: String(localized: "Choose how many stops the map shows and a pin style: circles, markers or the classic pins, with red for fuel, green for charging and orange for service."), demo: .mapPins),
            ReleaseNoteItem(icon: "globe", color: .cyan, title: String(localized: "Four New Languages"), detail: String(localized: "Fuel Log now also speaks Arabic, Swahili, Afrikaans and Amharic, and every other language had a native-speaker review."), demo: .languages),
            ReleaseNoteItem(icon: "envelope.fill", color: .gray, title: String(localized: "Report a Problem"), detail: String(localized: "Report a Problem in About sends the developer an email with the app and device details, and attaches the latest crash report when there is one.")),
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

/// The welcome shown once after an update, and replayable from Settings:
/// one card per feature, swiped sideways (requested directly, instead of a
/// long list where the fixed header left room for only two or three rows).
/// Next steps through the cards and becomes Continue on the last one; Skip
/// closes it from anywhere. Both the first-run welcome and the Settings
/// replay end on the rate-and-tip card (the replay used to leave it out,
/// which hid it from anyone who missed the first run - requested directly).
///
/// Everything respects the safe area, so on Duo's closed outer display the
/// cards sit left of the status cluster's reserved column rather than
/// under it, whatever height Now Playing gives the cluster.
struct WhatsNewView: View {
    let note: ReleaseNote
    var showsThanks = false
    let onContinue: () -> Void
    @State private var page = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var pageCount: Int { note.items.count + (showsThanks ? 1 : 0) }
    private var isLastPage: Bool { page >= pageCount - 1 }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            pager
            PageDots(count: pageCount, current: $page)
                .padding(.top, 14)
                .padding(.bottom, 16)
            nextButton
                .centredContentColumn()
        }
        .padding(.bottom, 12)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
    }

    private var topBar: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("What's New")
                    .font(.largeTitle.weight(.heavy))
                    .fontDesign(.rounded)
                    .accessibilityAddTraits(.isHeader)
                Text("Fuel Log \(note.version)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if !isLastPage {
                Button("Skip", action: onContinue)
                    .font(.body.weight(.semibold))
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 16)
    }

    private var pager: some View {
        TabView(selection: $page) {
            ForEach(Array(note.items.enumerated()), id: \.element.id) { index, item in
                WhatsNewCard(item: item, isCurrent: page == index)
                    .tag(index)
            }
            if showsThanks {
                ThanksCard(isCurrent: page == note.items.count)
                    .tag(note.items.count)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
    }

    private var nextButton: some View {
        Button {
            if isLastPage {
                onContinue()
            } else {
                withAnimation(reduceMotion ? nil : .snappy) { page += 1 }
            }
        } label: {
            // Two Texts, not a ternary: a ternary title bypasses the String Catalog.
            Group {
                if isLastPage { Text("Continue") } else { Text("Next") }
            }
            .font(.headline.weight(.bold))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding()
            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.pressFeedback)
        .padding(.horizontal, 24)
    }
}

/// One feature: a picture area on top, then the title and the detail.
private struct WhatsNewCard: View {
    let item: ReleaseNoteItem
    let isCurrent: Bool

    var body: some View {
        WhatsNewCardShell(icon: item.icon, color: item.color, demo: item.demo, isCurrent: isCurrent,
                          title: Text(verbatim: item.title), detail: Text(verbatim: item.detail)) {
            EmptyView()
        }
    }
}

/// The card every page shares: a picture area that takes whatever height
/// the text leaves (a tall iPhone gets a big picture instead of an empty
/// card bottom; Duo's outer display keeps room for the words), then title,
/// detail and optional buttons. At large text sizes the card scrolls.
private struct WhatsNewCardShell<Footer: View>: View {
    let icon: String
    let color: Color
    var demo: WhatsNewDemo? = nil
    let isCurrent: Bool
    let title: Text
    let detail: Text
    @ViewBuilder let footer: Footer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var symbolSize: CGFloat = 72
    @ScaledMetric(relativeTo: .largeTitle) private var heroMinHeight: CGFloat = 120

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 20) {
                    hero
                    VStack(spacing: 8) {
                        title.font(.title2.weight(.bold))
                        detail.font(.body).foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)
                    .accessibilityElement(children: .combine)
                    footer
                }
                .padding(18)
                .padding(.bottom, 6)
                .frame(minHeight: proxy.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
            .softScrollEdges()
        }
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .padding(.horizontal, 20)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
    }

    /// A large symbol on a wash of the card's colour. Decorative: the title
    /// says the same thing.
    private var hero: some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(color.opacity(0.14))
            .frame(minHeight: heroMinHeight, maxHeight: .infinity)
            .overlay {
                if let demo {
                    WhatsNewDemoView(demo: demo, color: color, isCurrent: isCurrent)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: symbolSize, weight: .semibold))
                        .foregroundStyle(color)
                        .symbolEffect(.bounce, value: reduceMotion ? false : isCurrent)
                }
            }
            .accessibilityHidden(true)
    }
}

/// Page indicator under the cards: the current page is a short bar. Reads
/// as "Page 2 of 12" and can be swiped up or down with VoiceOver.
private struct PageDots: View {
    let count: Int
    @Binding var current: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 7) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? Color.primary : Color.secondary.opacity(0.35))
                    .frame(width: index == current ? 18 : 7, height: 7)
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: current)
        .accessibilityElement()
        .accessibilityLabel(Text("Page \(current + 1) of \(count)"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: current = min(current + 1, count - 1)
            case .decrement: current = max(current - 1, 0)
            @unknown default: break
            }
        }
    }
}

private extension View {
    /// Text fades under the card's edges instead of being sliced mid-line.
    @ViewBuilder
    func softScrollEdges() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.soft, for: .vertical)
        } else {
            self
        }
    }
}

/// Settings › What's New: every release's notes, newest first, with a way
/// to see the welcome screen again.
struct WhatsNewHistoryView: View {
    @State private var replaying: ReleaseNote?

    var body: some View {
        Form {
            // First, so it doesn't sit under the whole release's list.
            if let current = ReleaseNotes.current {
                Section {
                    Button("Show Welcome Screen") { replaying = current }
                }
            }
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
                } header: {
                    Text("Version \(note.version)")
                }
            }
        }
        .navigationTitle("What's New")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $replaying) { note in
            WhatsNewView(note: note, showsThanks: true) { replaying = nil }
        }
    }
}

/// "Enjoying Fuel Log?": a rating request and the tip menu, shown once per
/// release at the foot of the first-run What's New.
private struct ThanksCard: View {
    let isCurrent: Bool
    @Environment(\.requestReview) private var requestReview
    @StateObject private var storeKit = StoreKitManager()
    @State private var showingSimulatorReviewNote = false

    private var isErrorPresented: Binding<Bool> {
        Binding(get: { storeKit.errorMessage != nil }, set: { if !$0 { storeKit.errorMessage = nil } })
    }

    var body: some View {
        WhatsNewCardShell(icon: "heart.fill", color: .pink, isCurrent: isCurrent,
                          title: Text("Enjoying Fuel Log?"),
                          detail: Text("A rating on the App Store helps other drivers find it, and a tip helps keep the lights on.")) {
            // Stacked, full width: side by side, "Rate Fuel Log" wrapped on
            // Duo's outer display and the pair no longer matched.
            VStack(spacing: 10) {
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
            .font(.body.weight(.semibold))
            .controlSize(.large)
        }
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
