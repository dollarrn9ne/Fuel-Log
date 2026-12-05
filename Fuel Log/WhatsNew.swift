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

struct ReleaseNoteItem: Identifiable {
    let icon: String
    let color: Color
    let title: String
    let detail: String
    var id: String { title }
}

struct ReleaseNote: Identifiable {
    /// Matches MARKETING_VERSION exactly ("2027.1.1").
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
        ReleaseNote(version: "2027.1.1", year: 2026, month: 12, day: 4, items: [
            ReleaseNoteItem(icon: "app.badge", color: .purple, title: "App Icons", detail: "Pick from the Pin, Pump and Charger designs in six colours each, or the originals, in Settings › Appearance."),
            ReleaseNoteItem(icon: "gearshape.2.fill", color: .gray, title: "Settings, Reorganised", detail: "A short list of sections like the system Settings app, with Backup & Restore right up front."),
            ReleaseNoteItem(icon: "fuelpump.fill", color: .blue, title: "Fuel-Only Mode", detail: "Turn off Service Logging to hide everything about servicing and gain a second row of stats on the dashboard."),
            ReleaseNoteItem(icon: "gauge.with.dots.needle.67percent", color: .indigo, title: "Odometer on the Dashboard", detail: "Show your car's current odometer instead of the distance the app has tracked."),
            ReleaseNoteItem(icon: "centsign.circle.fill", color: .green, title: "Prices in Cents", detail: "Type pump prices the way they're posted in Australia and New Zealand, like 277.9."),
            ReleaseNoteItem(icon: "mappin.and.ellipse", color: .red, title: "Smarter Location Suggestions", detail: "Your nearest saved stations come first, and duplicates are merged."),
            ReleaseNoteItem(icon: "drop.fill", color: .orange, title: "Premium Diesel & Consumables", detail: "A Premium Diesel grade, plus Spare Fuel, Fluids and Spare Parts service types for long trips."),
            ReleaseNoteItem(icon: "wrench.and.screwdriver.fill", color: .brown, title: "Maintenance Due, Fixed", detail: "A new vehicle no longer shows Maintenance Due before its first interval is up."),
            ReleaseNoteItem(icon: "iphone.gen3", color: .teal, title: "iPhone Duo", detail: "Map buttons stay clear of the status cluster even with Now Playing showing, and the dashboard pill and icon column line up properly."),
        ]),
        ReleaseNote(version: "2026.10.23", year: 2026, month: 10, day: 23, items: [
            ReleaseNoteItem(icon: "bolt.fill", color: .orange, title: "Tiered & Seasonal Rate Plans", detail: "Home charging plans can step by usage tier or apply only in certain months, with a default plan per vehicle."),
            ReleaseNoteItem(icon: "drop.triangle.fill", color: .cyan, title: "AdBlue / DEF Refill Reminder", detail: "Fuel Log predicts when the tank will run low and reminds you ahead of time."),
            ReleaseNoteItem(icon: "map.fill", color: .green, title: "Stops Open in Apple Maps", detail: "Tap a stop's pop-up to open it in Maps, and recentre the map with one tap."),
            ReleaseNoteItem(icon: "square.and.arrow.down.fill", color: .blue, title: "Fuller CSV Export & Import", detail: "Each vehicle's own settings and every stop's coordinates travel with the file, and imported stops without a pin are looked up."),
            ReleaseNoteItem(icon: "exclamationmark.triangle.fill", color: .yellow, title: "Full Tank Check", detail: "Fill-ups marked full that are far smaller than usual are flagged."),
            ReleaseNoteItem(icon: "iphone.gen3", color: .teal, title: "iPhone Duo Polish", detail: "Book mode, Split View panes and the dashboard pill all fit the foldable's displays."),
        ]),
        ReleaseNote(version: "2026.10.21", year: 2026, month: 10, day: 21, items: [
            ReleaseNoteItem(icon: "bolt.car.fill", color: .green, title: "EV Charging Details", detail: "Charger type, battery percentage, duration, session fee and average kW on every charge."),
            ReleaseNoteItem(icon: "house.fill", color: .orange, title: "Home Charging Rate Plans", detail: "Fixed or peak/off-peak plans price your home charges automatically and sync across your devices."),
            ReleaseNoteItem(icon: "chart.xyaxis.line", color: .blue, title: "Charging Insights", detail: "Charging has its own section on the Charts screen."),
            ReleaseNoteItem(icon: "drop.triangle.fill", color: .cyan, title: "AdBlue / DEF Logging", detail: "Diesels can log top-ups and see consumption, cost per 1,000, and range left."),
            ReleaseNoteItem(icon: "calendar", color: .purple, title: "Monthly Recap Map", detail: "Service stops and a route line join the month's fuel stops."),
            ReleaseNoteItem(icon: "fuelpump.fill", color: .red, title: "Accurate MPG After Partial Fills", detail: "Per-log efficiency measures from the last full tank, so a top-up no longer skews it."),
        ]),
    ]
}

/// The welcome shown once after an update, and replayable from Settings.
struct WhatsNewView: View {
    let note: ReleaseNote
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    AppLogoIcon()
                        .frame(width: 96, height: 96)
                        .shadow(color: .black.opacity(0.2), radius: 15, x: 0, y: 8)
                        .padding(.top, 48)
                        .padding(.bottom, 20)
                    Text("What's New")
                        .font(.system(size: 36, weight: .heavy, design: .rounded))
                        .multilineTextAlignment(.center)
                    Text("Fuel Log \(note.version)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                        .padding(.bottom, 36)
                    VStack(alignment: .leading, spacing: 28) {
                        ForEach(note.items) { item in
                            FeatureRow(icon: item.icon, color: item.color, title: item.title, description: item.detail)
                        }
                    }
                    .padding(.horizontal, 32)
                    .centredContentColumn()
                    .padding(.bottom, 24)
                }
            }
            // The welcome slides in from the bottom edge; without an anchor
            // the list settled scrolled to its end during that transition
            // (seen on the simulator), so the first thing read was the last
            // row. Anchoring keeps it at the top through any resize.
            .defaultScrollAnchor(.top)
            Button(action: onContinue) {
                Text("Continue")
                    .font(.headline.weight(.bold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .padding(.horizontal, 24)
            .centredContentColumn()
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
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
                                .font(.system(size: 17, weight: .medium))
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
                    HStack {
                        Text("Version \(note.version)")
                        Spacer()
                        Text(note.date.formatted(date: .long, time: .omitted))
                    }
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
