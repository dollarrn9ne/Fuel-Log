//
//  Fuel_Log_Watch_WidgetsBundle.swift
//  Fuel Log Watch Widgets
//
//  Watch face complications. They read the snapshot the watch app writes
//  (WatchComplicationSnapshot) and the watch's charging session, never the
//  Core Data store, so they stay cheap to render.
//

import WidgetKit
import SwiftUI

@main
struct FuelLogWatchWidgetsBundle: WidgetBundle {
    var body: some Widget {
        SummaryComplication()
        EconomyComplication()
        ServiceComplication()
        ChargingComplication()
    }
}
