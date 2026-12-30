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
        ReleaseNote(version: "2027.2.1", year: 2027, month: 2, day: 1, items: [
            ReleaseNoteItem(icon: "macbook", color: Color(red: 0x0A/255, green: 0x7A/255, blue: 0xFF/255), title: String(localized: "Fuel Log on Your Mac"), detail: String(localized: "The whole app in its own Mac window, with menus, keyboard shortcuts and widgets. Your vehicles and logs arrive through iCloud, just like on your iPhone and iPad."), isStop: true, summary: String(localized: "The whole app in its own Mac window, with menus, shortcuts and widgets. Your log arrives through iCloud.")),
            ReleaseNoteItem(icon: "steeringwheel", color: Color(red: 0x15/255, green: 0x92/255, blue: 0xA8/255), title: String(localized: "Fuel Log in CarPlay"), detail: String(localized: "Find fuel stations and chargers near you with what you last paid there, get directions, and log a fill-up or a charge without typing. In the US and Canada, chargers also show their plugs and power."), isStop: true, summary: String(localized: "Find stations and chargers near you with what you last paid there, and log a fill-up or a charge without typing.")),
            ReleaseNoteItem(icon: "creditcard.fill", color: Color(red: 0xC9/255, green: 0x6A/255, blue: 0x00/255), title: String(localized: "What Your Car Really Costs"), detail: String(localized: "Log parking, tolls, insurance and other expenses, and let monthly or yearly ones repeat by themselves. Settings › Expenses & Documents adds them to fuel, services and the value your car loses, for one total and a cost per mile or kilometer."), isStop: true, summary: String(localized: "Log parking, tolls and insurance, once or repeating. See one total with fuel, services and the value your car loses.")),
            ReleaseNoteItem(icon: "checkmark.seal.fill", color: Color(red: 0x5E/255, green: 0x5C/255, blue: 0xE6/255), title: String(localized: "Milestones"), detail: String(localized: "Every vehicle collects stamps for what it has reached: 100,000 miles, its best tank, a full year of logs and more. They come from the logs you already have, so some may be waiting. Turn the pages, tap a stamp, share it. Find them in Trips."), isStop: true, summary: String(localized: "Your vehicle collects stamps for what it has reached, from the logs you already have. Some may be waiting for you.")),
            ReleaseNoteItem(icon: "link", color: Color(red: 0x24/255, green: 0x8A/255, blue: 0x3D/255), title: String(localized: "Borrower Links Open in the App"), detail: String(localized: "If another Fuel Log user shares a link with you while you borrow their vehicle, the fill-up form now opens right in your app. Enter any two of volume, price and total, and Fuel Log works out the third."), isStop: true, summary: String(localized: "If another Fuel Log user shares a link with you while you borrow their vehicle, the fill-up form now opens right in your app.")),
            ReleaseNoteItem(icon: "calendar", color: .red, title: String(localized: "Year in Review"), detail: String(localized: "Your distance, spending and economy for any year, compared with another one month by month. Share the summary as a picture. Find it in Trips.")),
            ReleaseNoteItem(icon: "bell.badge.fill", color: .orange, title: String(localized: "Recap and Milestone Alerts"), detail: String(localized: "If you like, get a notification when your monthly recap is ready, and one for milestones you didn't see land, like those logged with Siri or in CarPlay. Both are off until you turn them on in Settings › Notifications.")),
            ReleaseNoteItem(icon: "fuelpump.fill", color: .green, title: String(localized: "LPG, Natural Gas and Two Tanks"), detail: String(localized: "Log LPG and CNG, also in kilograms or cubic meters. A car with a second tank asks which one you filled, and each fuel gets its own economy.")),
            ReleaseNoteItem(icon: "circle.circle.fill", color: .gray, title: String(localized: "Tire Sets"), detail: String(localized: "Keep summer and winter tires in Settings › Maintenance Schedules. Record a swap, and Fuel Log counts how far each set has gone.")),
            ReleaseNoteItem(icon: "gauge.with.dots.needle.50percent", color: .indigo, title: String(localized: "Smarter Odometer"), detail: String(localized: "Enter the trip meter instead of the odometer, mark a fill-up you missed so it can't skew your economy, or tell Fuel Log that the odometer was replaced.")),
            ReleaseNoteItem(icon: "dollarsign.arrow.circlepath", color: .purple, title: String(localized: "A Trip Calculator for Every Car"), detail: String(localized: "The trip cost calculator now fills in your own economy and latest price, and works for electric, plug-in, hydrogen and gas-powered cars, in any unit.")),
            ReleaseNoteItem(icon: "road.lanes", color: .teal, title: String(localized: "Mileage Rates"), detail: String(localized: "Set a rate per mile or kilometer for business and other trips, and the tax report works out what they are worth.")),
            ReleaseNoteItem(icon: "doc.text.fill", color: .brown, title: String(localized: "PDFs With Your Logs"), detail: String(localized: "Attach a PDF invoice or policy to a fill-up, service, expense or document. License plates have a place in the vehicle details too.")),
            ReleaseNoteItem(icon: "car.fill", color: .indigo, title: String(localized: "Quicker Vehicle Setup"), detail: String(localized: "Adding a vehicle starts with the essentials, and the rest waits under More Details. With an empty garage, you can also restore a backup or join a shared vehicle straight away.")),
            ReleaseNoteItem(icon: "square.and.arrow.up.fill", color: .mint, title: String(localized: "Fuller Exports"), detail: String(localized: "The CSV now carries tires, documents, trips and replaced odometers too, and the tax and service reports keep each vehicle's own currency and unit.")),
            ReleaseNoteItem(icon: "door.garage.closed", color: .blue, title: String(localized: "Garage in Settings"), detail: String(localized: "Add, edit, archive or delete vehicles in Settings › Garage. The vehicle menu on the dashboard now only switches vehicles, and charging sessions start from the Charge button.")),
            ReleaseNoteItem(icon: "app.badge", color: .orange, title: String(localized: "A New App Icon"), detail: String(localized: "The fuel pump is redrawn in layers of glass, on the iPhone, iPad, Mac and Apple Watch. Twenty flat designs join the picker too: Counter, Meter, Receipt and Price, in five colors each. The earlier icons are still in Settings › Appearance.")),
            ReleaseNoteItem(icon: "road.lanes", color: .blue, title: String(localized: "New Welcome Screens"), detail: String(localized: "The welcome and What's New screens are now a road trip: scroll, and a little blue car drives from stop to stop.")),
            ReleaseNoteItem(icon: "checklist", color: .teal, title: String(localized: "Clearer Fill-Up Reviews"), detail: String(localized: "The banner for fill-ups waiting for your review now names the vehicle they are for.")),
            ReleaseNoteItem(icon: "globe", color: .cyan, title: String(localized: "Better in Every Language"), detail: String(localized: "Trips in the fuel logs say miles again when your vehicle uses miles, instead of km. Long form titles are no longer cut off, and the first-launch screens are translated into all ten languages.")),
        ]),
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
/// a road trip. One vertical scene - a sunset, a road coming over the hill
/// and a small car that drives down it as the person scrolls, stopping at
/// each feature when its card is centred. The road ends at the app icon.
///
/// The cards and road sit in a column inside the side safe areas, so on
/// Duo's closed outer display nothing lands under the status cluster.
struct WhatsNewView: View {
    let note: ReleaseNote
    var showsThanks = false
    let onContinue: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 48

    /// Measured card frames in scene coordinates; the last one is the end card.
    @State private var frames: [Int: CGRect] = [:]
    @State private var geometry: WhatsNewGeometry?
    @State private var follower = WhatsNewFollower()
    @State private var position = ScrollPosition(edge: .top)
    /// The stop the scroll last settled on; a swipe moves at most one away.
    @State private var anchor = 0
    @State private var isScrolling = false
    @State private var openRow: String?
    /// The stop to hold while a list row opens or closes and the layout
    /// settles; without it the nearest stop can flip mid-animation (the last
    /// two stops are close together) and the scroll jumps.
    @State private var pinnedStop: Int?
    @State private var unpinTask: Task<Void, Never>?

    private static let space = "whatsNewScene"

    /// Items that get their own stop. A release that marks none uses its first five.
    private var stops: [ReleaseNoteItem] {
        let marked = note.items.filter(\.isStop)
        return marked.isEmpty ? Array(note.items.prefix(5)) : marked
    }

    private var others: [ReleaseNoteItem] {
        let stopIDs = Set(stops.map(\.id))
        return note.items.filter { !stopIDs.contains($0.id) }
    }

    /// Stop cards in order: the features, then the "Also in this update" list.
    private var cardCount: Int { stops.count + (others.isEmpty ? 0 : 1) }

    private var palette: WhatsNewPalette { WhatsNewPalette(isDark: colorScheme == .dark) }

    var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let fullWidth = proxy.size.width
            let available = max(0, fullWidth - insets.leading - insets.trailing)
            let columnWidth = min(460, available)
            let columnX = insets.leading + (available - columnWidth) / 2
            let topShift = max(0, insets.top - 52)

            ZStack(alignment: .bottom) {
                scroller(fullWidth: fullWidth, columnX: columnX, columnWidth: columnWidth,
                         viewport: proxy.size.height, topShift: topShift,
                         header: CGRect(x: insets.leading, y: 0, width: available, height: 0))
                continueBar(bottomInset: insets.bottom, columnWidth: min(available, 520))
            }
            .background {
                VStack(spacing: 0) {
                    palette.skyTop
                    palette.land
                }
            }
        }
        .ignoresSafeArea()
    }

    // MARK: Scrolling scene

    private func scroller(fullWidth: CGFloat, columnX: CGFloat, columnWidth: CGFloat, viewport: CGFloat, topShift: CGFloat, header: CGRect) -> some View {
        let offsets = geometry.map { scrollOffsets($0, topShift: topShift, viewport: viewport) } ?? []
        let tooTall = frames.values.contains { $0.height > viewport - 70 }
        return ScrollView {
            ZStack(alignment: .topLeading) {
                if let geometry {
                    WhatsNewStaticScene(geometry: geometry, palette: palette)
                        .equatable()
                }
                columnContent
                    .frame(width: columnWidth)
                    .offset(x: columnX)
                headerText
                    .frame(width: header.width)
                    .offset(x: header.minX)
                if let geometry {
                    WhatsNewMovingLayer(geometry: geometry, follower: follower, topShift: topShift,
                                        pins: pinStyles, reduceMotion: reduceMotion)
                }
            }
            // The road and map never mirror, and neither does where the cards
            // sit beside the road; only each card's own content does (the cards
            // take the real layout direction in `columnContent`).
            .environment(\.layoutDirection, .leftToRight)
            .frame(width: fullWidth, alignment: .topLeading)
            .coordinateSpace(.named(Self.space))
            .padding(.top, topShift)
        }
        .scrollIndicators(.hidden)
        .scrollPosition($position)
        .scrollTargetBehavior(WhatsNewSnap(stops: offsets, anchor: anchor, enabled: !tooTall && !offsets.isEmpty && pinnedStop == nil))
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, offset in
            follower.follow(offset, immediately: reduceMotion)
        }
        .onScrollPhaseChange { _, phase, context in
            isScrolling = phase != .idle
            if phase == .idle, pinnedStop == nil, let geometry {
                // Fresh offsets: the ones captured by this closure can be a layout behind.
                let current = scrollOffsets(geometry, topShift: topShift, viewport: viewport)
                let y = context.geometry.contentOffset.y
                anchor = current.indices.min { abs(current[$0] - y) < abs(current[$1] - y) } ?? anchor
            }
        }
        .onChange(of: LayoutKey(frames: frames, width: fullWidth, column: columnWidth, viewport: viewport)) { _, key in
            rebuild(key: key, columnX: columnX, topShift: topShift)
        }
        .onAppear {
            follower.configure(topShift: topShift)
            rebuild(key: LayoutKey(frames: frames, width: fullWidth, column: columnWidth, viewport: viewport), columnX: columnX, topShift: topShift)
        }
    }

    private var headerText: some View {
        VStack(spacing: 4) {
            Text("What's New")
                .font(.system(size: titleSize, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityAddTraits(.isHeader)
            Text("Fuel Log \(note.version)")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.white)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
        .padding(.top, 56)
        .padding(.horizontal, 20)
    }

    /// Header space, the stop cards 88 apart, then the end card 194 below
    /// the last stop to leave room for the road's final bend.
    private var columnContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 508)
            ForEach(Array(stops.enumerated()), id: \.element.id) { index, item in
                WhatsNewStopCard(item: item, arrived: follower.arrivedStop > index, reduceMotion: reduceMotion, palette: palette)
                    .environment(\.layoutDirection, layoutDirection)
                    .measured(index, in: Self.space, into: $frames)
                    .padding(.leading, 72)
                    .padding(.trailing, 20)
                    .padding(.top, index == 0 ? 0 : 88)
            }
            if !others.isEmpty {
                WhatsNewAlsoCard(items: others, openRow: $openRow, reduceMotion: reduceMotion, palette: palette, willToggle: holdCurrentStop)
                    .environment(\.layoutDirection, layoutDirection)
                    .measured(stops.count, in: Self.space, into: $frames)
                    .padding(.leading, 72)
                    .padding(.trailing, 20)
                    .padding(.top, 88)
            }
            Group {
                if showsThanks {
                    ThanksCard(palette: palette)
                } else {
                    WhatsNewEndCard(version: note.version)
                }
            }
            .environment(\.layoutDirection, layoutDirection)
            .measured(cardCount, in: Self.space, into: $frames)
            .padding(.horizontal, 20)
            .padding(.top, 194 - 42)
            Color.clear.frame(height: 118)
        }
    }

    private var pinStyles: [WhatsNewMovingLayer.PinStyle] {
        stops.map { .init(symbol: $0.icon, color: $0.color) }
            + (others.isEmpty ? [] : [.init(symbol: "plus", color: Color(whatsNewHex: 0x636368))])
    }

    // MARK: Continue

    private func continueBar(bottomInset: CGFloat, columnWidth: CGFloat) -> some View {
        Button(action: onContinue) {
            Text("Continue")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 54)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .modifier(WhatsNewContinueSurface(reduceTransparency: reduceTransparency))
        .frame(maxWidth: columnWidth)
        .padding(.horizontal, 24)
        .padding(.bottom, max(bottomInset, 12) + 4)
        .frame(maxWidth: .infinity)
        // Content fades into the land behind the button, so no sliver of
        // text shows below it.
        .background(alignment: .bottom) {
            let buttonZone = 54 + max(bottomInset, 12) + 4
            VStack(spacing: 0) {
                LinearGradient(colors: [palette.land.opacity(0), palette.land], startPoint: .top, endPoint: .bottom)
                    .frame(height: max(40, 150 - 54))
                palette.land.frame(height: buttonZone)
            }
            .allowsHitTesting(false)
        }
    }

    /// Called just before a list row opens or closes. Holds the current stop
    /// and switches snapping off until the layout has settled: the snapping
    /// behaviour would otherwise read the small correction that keeps the car
    /// at its stop as a swipe past it, and carry on to the next stop.
    private func holdCurrentStop() {
        pinnedStop = anchor
        unpinTask?.cancel()
        unpinTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { pinnedStop = nil }
        }
    }

    // MARK: Geometry

    struct LayoutKey: Equatable {
        let frames: [Int: CGRect]
        let width, column, viewport: CGFloat
    }

    /// Scroll offsets for each stop, in the scroll view's own coordinates
    /// (the scene starts `topShift` down).
    private func scrollOffsets(_ geometry: WhatsNewGeometry, topShift: CGFloat, viewport: CGFloat) -> [CGFloat] {
        let limit = max(0, geometry.height + topShift - viewport)
        return geometry.road.scrollStops.enumerated().map { index, stop in
            index == 0 ? 0 : min(limit, stop + topShift)
        }
    }

    private func rebuild(key: LayoutKey, columnX: CGFloat, topShift: CGFloat) {
        guard key.column > 0, (0...cardCount).allSatisfy({ key.frames[$0] != nil }) else { return }
        let cards = (0..<cardCount).compactMap { key.frames[$0] }.map { WhatsNewRoad.Card(top: $0.minY, height: $0.height) }
        guard let endFrame = key.frames[cardCount] else { return }
        let end = WhatsNewRoad.Card(top: endFrame.minY, height: endFrame.height)
        let height = endFrame.maxY + 118
        let hadGeometry = geometry != nil
        let road = WhatsNewRoad(width: key.column, height: height, viewport: key.viewport, cards: cards, end: end)
        let map = WhatsNewRoad(width: key.width, height: height, viewport: key.viewport, cards: cards, end: end)
        let built = WhatsNewGeometry(road: road, map: map, columnX: columnX, fullWidth: key.width, height: height,
                                     cardMids: cards.map(\.mid), version: (geometry?.version ?? 0) + 1)
        geometry = built
        follower.configure(road: road, topShift: topShift)

        // A card changed height (a list row opened): keep the car at its stop.
        if hadGeometry, let stop = pinnedStop ?? (isScrolling ? nil : anchor) {
            let offsets = scrollOffsets(built, topShift: topShift, viewport: key.viewport)
            if offsets.indices.contains(stop) {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { position.scrollTo(y: offsets[stop]) }
                follower.follow(offsets[stop], immediately: true)
            }
        }
    }
}

// MARK: - Measuring

private extension View {
    func measured(_ index: Int, in space: String, into frames: Binding<[Int: CGRect]>) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .named(space)) } action: { frame in
            frames.wrappedValue[index] = frame
        }
    }
}

// MARK: - Snapping

/// Each swipe moves one stop at most, however fast, and settles exactly on it.
private struct WhatsNewSnap: ScrollTargetBehavior {
    let stops: [CGFloat]
    let anchor: Int
    let enabled: Bool

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard enabled, !stops.isEmpty else { return }
        let from = min(max(anchor, 0), stops.count - 1)
        let natural = target.rect.minY
        var next = from
        if natural > stops[from] + 2 { next = min(from + 1, stops.count - 1) }
        else if natural < stops[from] - 2 { next = max(from - 1, 0) }
        target.rect.origin.y = stops[next]
    }
}

// MARK: - Following the scroll

/// The car's smoothed scroll offset. Only `moving` and `arrivedStop` are
/// observed, so the rest of the screen doesn't re-render every frame.
@Observable @MainActor
final class WhatsNewFollower {
    /// True while the smoothed offset is catching up; drives the frame updates.
    private(set) var moving = false
    /// Stops the car has reached (1 = the first feature). Changes rarely.
    private(set) var arrivedStop = 0

    @ObservationIgnored private(set) var smoothed: CGFloat = 0
    @ObservationIgnored private var target: CGFloat = 0
    @ObservationIgnored private var lastTime: Date?
    @ObservationIgnored private var road: WhatsNewRoad?
    @ObservationIgnored private(set) var topShift: CGFloat = 0

    func configure(topShift: CGFloat) { self.topShift = topShift }

    func configure(road: WhatsNewRoad, topShift: CGFloat) {
        self.road = road
        self.topShift = topShift
        updateArrived()
    }

    func follow(_ offset: CGFloat, immediately: Bool) {
        target = offset
        if immediately {
            smoothed = offset
            lastTime = nil
            moving = false
            updateArrived()
        } else if abs(target - smoothed) > 0.4 {
            moving = true
        }
    }

    /// Moves the smoothed offset toward the target by 1 - e^(-dt / 0.13).
    /// Called from the frame timeline; settling is published on the next turn
    /// of the run loop, never during the view update.
    func advance(to now: Date) -> CGFloat {
        let dt = lastTime.map { min(0.1, max(0, now.timeIntervalSince($0))) } ?? (1.0 / 60)
        lastTime = now
        smoothed += (target - smoothed) * (1 - exp(-CGFloat(dt) / 0.130))
        if abs(target - smoothed) < 0.4 {
            smoothed = target
            lastTime = nil
            Task { @MainActor in
                if abs(self.target - self.smoothed) < 0.4 { self.moving = false }
                self.updateArrived()
            }
        } else {
            let before = arrivedStop
            if stopsReached() != before { Task { @MainActor in self.updateArrived() } }
        }
        return smoothed
    }

    /// Road-space offset (the scene starts `topShift` down the scroll content).
    var roadOffset: CGFloat { smoothed - topShift }

    private func stopsReached() -> Int {
        guard let road else { return 0 }
        let y = road.carY(at: roadOffset)
        return road.carStops.dropFirst().filter { y >= $0 - 8 }.count
    }

    private func updateArrived() {
        let reached = stopsReached()
        if reached != arrivedStop { arrivedStop = reached }
    }
}

// MARK: - Car, pins and gold dashes

/// Everything that changes per frame: the gold dashes behind the car, the
/// pins and the car itself.
private struct WhatsNewMovingLayer: View {
    struct PinStyle { let symbol: String; let color: Color }

    let geometry: WhatsNewGeometry
    let follower: WhatsNewFollower
    let topShift: CGFloat
    let pins: [PinStyle]
    let reduceMotion: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !follower.moving)) { timeline in
            let smoothed = follower.moving ? follower.advance(to: timeline.date) : follower.smoothed
            frame(offset: smoothed - topShift)
        }
        .frame(width: geometry.fullWidth, height: geometry.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func frame(offset: CGFloat) -> some View {
        let road = geometry.road
        let carY = road.carY(at: offset)
        let fraction = road.fraction(offset)
        let spot = road.spot(atY: carY)
        let angle = Angle(radians: atan2(spot.tangent.dy, spot.tangent.dx)) - .degrees(90)
        return ZStack(alignment: .topLeading) {
            WhatsNewGoldDashes(geometry: geometry, carY: carY)
            ForEach(Array(pins.enumerated()), id: \.offset) { index, pin in
                if geometry.cardMids.indices.contains(index), road.carStops.indices.contains(index + 1) {
                    let stopY = road.carStops[index + 1]
                    let passed = min(1, max(0, (carY - stopY) / 34))
                    WhatsNewPin(symbol: pin.symbol, color: pin.color, reached: carY >= stopY - 8, scale: 1 - 0.62 * passed)
                        .position(x: geometry.columnX + WhatsNewRoad.laneX, y: geometry.cardMids[index] + 14 + 18)
                }
            }
            WhatsNewCar(fraction: fraction)
                .rotationEffect(angle)
                .scaleEffect(max(0.05, spot.width / WhatsNewRoad.roadWidth))
                .position(x: geometry.columnX + spot.x, y: spot.y)
        }
        .frame(width: geometry.fullWidth, height: geometry.height, alignment: .topLeading)
    }
}

// MARK: - Cards

/// Liquid Glass on iOS 26 and later, the regular material before, solid
/// under Reduce Transparency (all handled by `GlassSurface`).
private extension View {
    func whatsNewCard() -> some View {
        modifier(GlassSurface(shape: RoundedRectangle(cornerRadius: 36, style: .continuous), fallback: .material, useGlass: true))
    }
}

/// Also used by the first-launch welcome (`WelcomeRoadView`).
struct WhatsNewContinueSurface: ViewModifier {
    let reduceTransparency: Bool
    private let blue = Color(whatsNewHex: 0x0062D6)

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            content.glassEffect(.regular.tint(blue).interactive(), in: Capsule())
        } else {
            content.background(blue, in: Capsule())
        }
    }
}

/// Plain fill for panels and buttons inside a card (never glass on glass).
private struct InnerPanel: ViewModifier {
    let palette: WhatsNewPalette
    var radius: CGFloat = 18
    func body(content: Content) -> some View {
        content.background(palette.innerPanel, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// One feature: its demo, then the title and the short summary.
private struct WhatsNewStopCard: View {
    let item: ReleaseNoteItem
    let arrived: Bool
    let reduceMotion: Bool
    let palette: WhatsNewPalette
    @ScaledMetric(relativeTo: .largeTitle) private var symbolSize: CGFloat = 72

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            demo
                .frame(maxWidth: .infinity)
                .accessibilityHidden(item.demo == nil)
            Text(verbatim: item.title)
                .font(.title2.weight(.bold))
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 16)
            Text(verbatim: item.summary ?? item.detail)
                .font(.callout)
                .foregroundStyle(.primary.opacity(0.8))
                .padding(.top, 5)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .whatsNewCard()
    }

    @ViewBuilder
    private var demo: some View {
        switch item.demo {
        case .familySharing: FamilyDemo(arrived: arrived, reduceMotion: reduceMotion, palette: palette)
        case .watch: WatchFaceDemo(arrived: arrived, reduceMotion: reduceMotion)
        case .budgets: BudgetBarsDemo(reduceMotion: reduceMotion, palette: palette)
        case .hydrogen: HydrogenUnitsDemo(palette: palette)
        case .documents: DocumentsListDemo(palette: palette)
        default:
            Image(systemName: item.icon)
                .font(.system(size: symbolSize, weight: .semibold))
                .foregroundStyle(item.color)
                .frame(minHeight: 120)
                .accessibilityHidden(true)
        }
    }
}

/// Sample money in the person's own currency.
private func whatsNewMoney(_ amount: Double) -> String {
    amount.formatted(.currency(code: Locale.current.currency?.identifier ?? "USD").precision(.fractionLength(0)))
}

/// Sample figures follow the region: gallons and MPG where those are used,
/// litres and L/100km elsewhere, in the reader's own digits.
private var whatsNewUsesUSUnits: Bool { Locale.current.measurementSystem == .us }

private var whatsNewSampleVolume: String {
    let volume = whatsNewUsesUSUnits
        ? Measurement(value: 11.2, unit: UnitVolume.gallons)
        : Measurement(value: 42.4, unit: UnitVolume.liters)
    return volume.formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                         numberFormatStyle: .number.precision(.fractionLength(1))))
}

private struct FamilyDemo: View {
    let arrived: Bool
    let reduceMotion: Bool
    let palette: WhatsNewPalette
    @State private var sends = 0
    @State private var showing = true
    @ScaledMetric(relativeTo: .subheadline) private var avatarSize: CGFloat = 48

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ZStack(alignment: .top) {
                if showing {
                    HStack(spacing: 10) {
                        Image(AppIconState.shared.current.previewAssetName)
                            .resizable()
                            .frame(width: 34, height: 34)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Sam logged a fill-up").font(.subheadline.weight(.semibold))
                            Text("Family car, \(whatsNewSampleVolume) at Costco").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .modifier(InnerPanel(palette: palette))
                    .id(sends)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                }
            }
            .frame(minHeight: 64, alignment: .top)
            .clipped()
            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { people; Spacer(minLength: 8); logButton }
                VStack(alignment: .leading, spacing: 10) { HStack(spacing: 8) { people }; logButton }
            }
        }
        .frame(minHeight: 212)
    }

    @ViewBuilder
    private var people: some View {
        person("You", Color(whatsNewHex: 0x0068D6))
        person("Sam", Color(whatsNewHex: 0x1D7F3A))
    }

    private var logButton: some View {
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { showing = false }
                    sends += 1
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3).delay(0.15)) { showing = true }
                } label: {
                    Text("Log as Sam")
                        .font(.subheadline.weight(.semibold))
                        .fixedSize()
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .modifier(InnerPanel(palette: palette, radius: 22))
                }
                .buttonStyle(.plain)
    }

    private func person(_ name: LocalizedStringKey, _ color: Color) -> some View {
        Text(name)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: min(avatarSize, 84), height: min(avatarSize, 84))
            .background(color, in: Circle())
    }
}

private struct WatchFaceDemo: View {
    let arrived: Bool
    let reduceMotion: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 40, style: .continuous)
                .fill(.black)
                .overlay {
                    RoundedRectangle(cornerRadius: 40, style: .continuous)
                        .strokeBorder(Color(white: 0.28), lineWidth: 5)
                }
                .overlay(alignment: .trailing) {
                    Capsule().fill(Color(white: 0.3)).frame(width: 6, height: 30).offset(x: 6, y: -24)
                }
            VStack(spacing: 10) {
                ZStack {
                    Circle().stroke(Color(whatsNewHex: 0x40C8E0, opacity: 0.2), lineWidth: 11)
                    Circle()
                        .trim(from: 0, to: arrived ? 0.72 : 0)
                        .stroke(Color(whatsNewHex: 0x40C8E0), style: StrokeStyle(lineWidth: 11, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.6), value: arrived)
                    VStack(spacing: 0) {
                        Text(whatsNewUsesUSUnits ? 53.5 : 4.4, format: .number.precision(.fractionLength(1)))
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                        if whatsNewUsesUSUnits {
                            Text("MPG").font(.caption2.weight(.semibold))
                        } else {
                            Text("L/100km").font(.caption2.weight(.semibold))
                        }
                    }
                    .foregroundStyle(.white)
                }
                .frame(width: 112, height: 112)
                Text("\(whatsNewMoney(142)) this month")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
            }
            .padding(.vertical, 18)
        }
        .frame(width: 176, height: 210)
        .frame(minHeight: 220)
        .environment(\.colorScheme, .dark)
        // A watch is an object, not text: the crown stays on its right side.
        .environment(\.layoutDirection, .leftToRight)
    }
}

private struct BudgetBarsDemo: View {
    let reduceMotion: Bool
    let palette: WhatsNewPalette
    @State private var open = true

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { open.toggle() }
        } label: {
            VStack(spacing: 16) {
                bar(spent: 186, of: 300, color: .green, fuel: true)
                bar(spent: 54, of: 60, color: .orange, fuel: false)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 176)
            .modifier(InnerPanel(palette: palette))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Fuel & Charging Budgets"))
    }

    private func bar(spent: Double, of budget: Double, color: Color, fuel: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if open {
                HStack {
                    Group {
                        if fuel { Text("\(whatsNewMoney(spent)) fuel") } else { Text("\(whatsNewMoney(spent)) charging") }
                    }
                    .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("of \(whatsNewMoney(budget))").font(.subheadline).foregroundStyle(.secondary)
                }
                .transition(.opacity)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.25))
                    Capsule().fill(color).frame(width: proxy.size.width * spent / budget)
                }
            }
            .frame(height: 8)
        }
    }
}

private struct HydrogenUnitsDemo: View {
    let palette: WhatsNewPalette
    @State private var unit = 0
    @ScaledMetric(relativeTo: .largeTitle) private var figureSize: CGFloat = 52

    private var value: Double { [62.0, 99.8, 1.0][unit] }

    var body: some View {
        VStack(spacing: 14) {
            Text(value, format: .number.precision(.fractionLength(1)))
                .font(.system(size: figureSize, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .contentTransition(.numericText(value: value))
            Picker("Unit", selection: $unit) {
                Text(verbatim: "mi/kg").tag(0)
                Text(verbatim: "km/kg").tag(1)
                Text(verbatim: "kg/100 km").tag(2)
            }
            .pickerStyle(.segmented)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 176)
        .modifier(InnerPanel(palette: palette))
    }
}

private struct DocumentsListDemo: View {
    let palette: WhatsNewPalette

    var body: some View {
        VStack(spacing: 0) {
            // The same wording the real documents list uses: a countdown when
            // one is close, the date while there is time.
            row(Text("Insurance"), Text("Expires in \(14) days"), urgent: true)
            Divider()
            row(Text("Registration"), Text("Expires \(Self.sampleDate(months: 5))"), urgent: false)
            Divider()
            row(Text("Inspection"), Text("Expires \(Self.sampleDate(months: 9))"), urgent: false)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 176)
        .modifier(InnerPanel(palette: palette))
    }

    private static func sampleDate(months: Int) -> String {
        let date = Calendar.current.date(byAdding: .month, value: months, to: .now) ?? .now
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    /// Expiry under the name, as in the real list, so every row has the same
    /// shape however long the language makes the line.
    private func row(_ title: Text, _ expiry: Text, urgent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            title.font(.subheadline.weight(.semibold))
            expiry.font(.footnote).foregroundStyle(urgent ? Color.orange : .secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .padding(.vertical, 4)
    }
}

/// Every item that isn't a stop: title and chevron, opening to its detail.
/// One row open at a time.
private struct WhatsNewAlsoCard: View {
    let items: [ReleaseNoteItem]
    @Binding var openRow: String?
    let reduceMotion: Bool
    let palette: WhatsNewPalette
    let willToggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Also in this update")
                .font(.title2.weight(.bold))
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 6)
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { Divider() }
                row(item)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .whatsNewCard()
    }

    private func row(_ item: ReleaseNoteItem) -> some View {
        let isOpen = openRow == item.id
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                willToggle()
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { openRow = isOpen ? nil : item.id }
            } label: {
                HStack {
                    Text(verbatim: item.title)
                        .font(.body.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 45)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? Text("Expanded") : Text("Collapsed"))
            if isOpen {
                Text(verbatim: item.detail)
                    .font(.subheadline)
                    .foregroundStyle(.primary.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 10)
                    .transition(.opacity)
            }
        }
    }
}

/// The road's end when there's no thank-you card: the icon and the version.
private struct WhatsNewEndCard: View {
    let version: String

    var body: some View {
        VStack(spacing: 10) {
            Text("Fuel Log \(version)")
                .font(.headline)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 42 + 16)
        .padding(.bottom, 24)
        .padding(.horizontal, 20)
        .whatsNewCard()
        .overlay(alignment: .top) { WhatsNewIcon().offset(y: -42) }
        .padding(.top, 42)
    }
}

/// The selected app icon, 84 pt with its own corner radius.
private struct WhatsNewIcon: View {
    var body: some View {
        Image(AppIconState.shared.current.previewAssetName)
            .resizable()
            .frame(width: 84, height: 84)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
            .accessibilityHidden(true)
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
        // As large as it was after the update: a sheet over the Settings sheet
        // is a small box on the Mac and iPad.
        .fullScreenCover(item: $replaying) { note in
            WhatsNewView(note: note, showsThanks: true) { replaying = nil }
        }
    }
}

/// "Enjoying Fuel Log?": a rating request and the tip menu, where the road
/// ends at the app icon.
private struct ThanksCard: View {
    let palette: WhatsNewPalette
    @Environment(\.requestReview) private var requestReview
    @StateObject private var storeKit = StoreKitManager()
    @State private var showingSimulatorReviewNote = false

    private var isErrorPresented: Binding<Bool> {
        Binding(get: { storeKit.errorMessage != nil }, set: { if !$0 { storeKit.errorMessage = nil } })
    }

    var body: some View {
        VStack(spacing: 6) {
            Text("Enjoying Fuel Log?")
                .font(.title2.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            Text("A rating on the App Store helps other drivers find it, and a tip helps keep the lights on.")
                .font(.callout)
                .foregroundStyle(.primary.opacity(0.8))
            // Side by side, stacked when they don't fit.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { rateButton; tipMenu }
                VStack(spacing: 10) { rateButton; tipMenu }
            }
            .padding(.top, 14)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 42 + 14)
        .padding([.horizontal, .bottom], 20)
        .frame(maxWidth: .infinity)
        .whatsNewCard()
        .overlay(alignment: .top) { WhatsNewIcon().offset(y: -42) }
        .padding(.top, 42)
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

    private var rateButton: some View {
        Button {
            #if targetEnvironment(simulator)
            showingSimulatorReviewNote = true
            #else
            requestReview()
            #endif
        } label: {
            pill(Text("Rate Fuel Log"))
        }
        .buttonStyle(.plain)
    }

    private var tipMenu: some View {
        Menu {
            ForEach(SupportTier.allCases) { tier in
                Button(storeKit.displayPrice(for: tier)) {
                    Task { await storeKit.purchase(tier) }
                }
            }
        } label: {
            // Two Texts, not a ternary: a ternary title bypasses the String Catalog.
            Group {
                if storeKit.hasPurchasedSupport {
                    pill(Text("Tip Again"))
                } else {
                    pill(Text("Leave a Tip"))
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(storeKit.isPurchasing)
    }

    private func pill(_ title: Text) -> some View {
        title
            .font(.body.weight(.semibold))
            .lineLimit(2)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 50)
            .modifier(InnerPanel(palette: palette, radius: 25))
    }
}
