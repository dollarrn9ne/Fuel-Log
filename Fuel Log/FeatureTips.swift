//
//  FeatureTips.swift
//  Fuel Log
//
//  TipKit hints for three features people don't find on their own: the
//  Ask Fuel Log assistant, sharing a vehicle with family, and the receipt
//  scanner on the fill-up form. Tips wait for a returning user (launch
//  counts) so the first-run welcome (WhatsNew) keeps the first impression,
//  and the system shows at most one new tip a day.
//

import SwiftUI
import TipKit

enum FeatureTips {
    /// Donated once per process from the dashboard: how many times the app
    /// has been opened, so tips hold off until the person has settled in.
    static let appOpened = Tips.Event(id: "appOpened")
    /// Donated when the fill-up form opens for fuel (not a charge, not an edit).
    static let fuelFormOpened = Tips.Event(id: "fuelFormOpened")

    private static var donatedLaunch = false

    /// Load and configure TipKit. Once per launch, from the App's init.
    static func configure() {
        #if DEBUG
        // `-ShowAllTips` surfaces every tip for a simulator check; `-ResetTips`
        // clears the datastore so rules can be exercised from scratch.
        if CommandLine.arguments.contains("-ResetTips") { try? Tips.resetDatastore() }
        if CommandLine.arguments.contains("-ShowAllTips") { Tips.showAllTipsForTesting() }
        // The ordered group never gets past the first tip under -ShowAllTips
        // (test overrides keep it on screen), so one flag per later tip.
        if CommandLine.arguments.contains("-ShowShareTip") { Tips.showTipsForTesting([ShareWithFamilyTip.self]) }
        #endif
        do {
            try Tips.configure([.displayFrequency(.daily)])
        } catch {
            // Tips are a nicety; the app runs the same without them.
        }
        if #available(iOS 26.0, *) {
            AskFuelLogTip.assistantAvailable = FuelLogAssistant.isAvailable
        }
    }

    /// Counts the launch, once, however many times the dashboard reappears.
    static func noteAppOpened() {
        guard !donatedLaunch else { return }
        donatedLaunch = true
        appOpened.sendDonation()
    }
}

/// The on-device assistant, reachable from Settings. Only where the model
/// exists, and only once the person has opened the app a few times.
struct AskFuelLogTip: Tip {
    @Parameter static var assistantAvailable: Bool = false

    var title: Text { Text("Ask Fuel Log") }
    var message: Text? {
        Text("Ask about your fuel, charging and service history in plain language, like \"How much did I spend on fuel in November?\" Answers come from your own log and stay on this device.")
    }
    var image: Image? { Image(systemName: "apple.intelligence") }
    var actions: [Action] { Action(id: "ask", title: String(localized: "Ask a Question")) }
    var rules: [Rule] {
        #Rule(Self.$assistantAvailable) { $0 == true }
        #Rule(FeatureTips.appOpened) { $0.donations.count >= 3 }
    }
    var options: [any Option] { MaxDisplayCount(3) }
}

/// Family sharing, managed from Settings > Shared Vehicles. Hidden once any
/// vehicle is shared, and waits a little longer than the assistant tip.
struct ShareWithFamilyTip: Tip {
    @Parameter static var hasSharedVehicle: Bool = false

    var title: Text { Text("Share with Family") }
    var message: Text? {
        Text("Share a vehicle with another iCloud user who has Fuel Log. You both see and edit its fill-ups, services and trips, live, and everything stays in iCloud.")
    }
    var image: Image? { Image(systemName: "person.2.fill") }
    var actions: [Action] { Action(id: "open", title: String(localized: "Open Shared Vehicles")) }
    var rules: [Rule] {
        #Rule(Self.$hasSharedVehicle) { $0 == false }
        #Rule(FeatureTips.appOpened) { $0.donations.count >= 5 }
    }
    var options: [any Option] { MaxDisplayCount(3) }
}

/// The receipt scanner at the top of the fuel form. Shows from the second
/// fuel fill-up on, so the very first entry isn't crowded.
struct ScanReceiptTip: Tip {
    var title: Text { Text("Scan the Receipt") }
    var message: Text? {
        Text("Point the camera at the fuel receipt and the volume, price and total fill themselves in.")
    }
    var image: Image? { Image(systemName: "doc.viewfinder") }
    var rules: [Rule] {
        #Rule(FeatureTips.fuelFormOpened) { $0.donations.count >= 2 }
    }
    var options: [any Option] { MaxDisplayCount(3) }
}
