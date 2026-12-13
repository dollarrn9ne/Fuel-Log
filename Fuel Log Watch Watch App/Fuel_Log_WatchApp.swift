//
//  Fuel_Log_WatchApp.swift
//  Fuel Log Watch Watch App
//
//  The watch opens its own copy of the Core Data store, mirrored to the same
//  CloudKit container as the iPhone app. The watch cannot read the phone's
//  app group, so iCloud is what keeps the two in step.
//

import SwiftUI
import CoreData
import FuelLogShared

@main
struct FuelLogWatchApp: App {
    /// The context every screen reads, or nil when the store failed to open.
    private let context: NSManagedObjectContext?

    init() {
        #if DEBUG
        if WatchDemoData.isRequested {
            context = WatchDemoData.makeContext()
            return
        }
        #endif
        context = try? FuelLogContainer.makePersistence(mode: .cloud).get().viewContext
    }

    var body: some Scene {
        WindowGroup {
            if let context {
                WatchRootView()
                    .environment(\.managedObjectContext, context)
            } else {
                ContentUnavailableView(
                    "Fuel Log Can't Open Your Data",
                    systemImage: "exclamationmark.icloud",
                    description: Text("Check that this watch is signed in to iCloud, then open Fuel Log again.")
                )
            }
        }
    }
}
