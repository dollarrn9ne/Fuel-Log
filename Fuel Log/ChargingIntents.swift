//
//  ChargingIntents.swift
//  Fuel Log
//
//  The intents behind the Stop / Start buttons on the Charging widget and
//  the charging Live Activity. This file is compiled into BOTH the app and
//  the widget extension (see the project's membership exceptions): the
//  extension needs the types to build its buttons, and LiveActivityIntents
//  always perform in the app's process, which is the one that owns the
//  coordinator and the Live Activity. The extension's copy of perform()
//  therefore never runs; it reaches the coordinator through the bridge
//  below, so this file links only FuelLogShared.
//

import AppIntents
import Foundation
import FuelLogShared

/// Hooks the app installs at launch (Fuel_LogApp.init) so the intents can
/// drive ChargingSessionCoordinator without the widget target linking it.
@MainActor
enum ChargingIntentBridge {
    /// Starts a home charging session for the vehicle with this id.
    static var start: ((UUID) throws -> Void)?
    /// Ends the running session; returns false when nothing was charging.
    static var stop: (() -> Bool)?
}

/// Ends the running charging session in place, leaving the charge ready to
/// log the next time the app opens (or when the finished activity is tapped).
struct StopChargingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop Charging"
    static let description = IntentDescription("Ends the running charging session and keeps the charge ready to log.")
    /// Button-only: Siri and Shortcuts use Charging Session instead.
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        if let stop = ChargingIntentBridge.stop {
            _ = stop()
        } else if var session = ChargingSessionStore.loadActive() {
            // Bridge not installed (should not happen in the app process):
            // at least move the session on so the state stays consistent.
            session.endDate = .now
            ChargingSessionStore.clearActive()
            ChargingSessionStore.savePending(session)
        }
        return .result()
    }
}

/// Starts a home charging session with the usual home charger power, the
/// one-tap case the widget covers. Anything else (public charger, custom
/// power, starting charge) goes through the app's Start Charging sheet.
struct StartHomeChargingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Charging at Home"
    static let description = IntentDescription("Starts a home charging session for a vehicle, with the usual home charger power.")
    static let isDiscoverable = false

    /// Widgets do not resolve parameters, so the button passes the id directly.
    @Parameter(title: "Vehicle")
    var vehicleID: String

    init() {}

    init(vehicleID: UUID) {
        self.vehicleID = vehicleID.uuidString
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: vehicleID), let start = ChargingIntentBridge.start else { return .result() }
        try start(id)
        return .result()
    }
}
