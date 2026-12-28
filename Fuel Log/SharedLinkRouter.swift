import SwiftUI
import Combine
import FuelLogShared

// MARK: - Shared Link Router
//
// A "share for logging" link normally opens the App Clip. Once the full app
// is installed, iOS opens the app instead, so the app shows the same borrower
// form. ContentView parses the link and parks it here; whichever view is able
// to present a sheet at that moment (ContentView, or the dashboard's sheet
// content on iPhone) shows the form and clears it.
@MainActor
final class SharedLinkRouter: ObservableObject {
    static let shared = SharedLinkRouter()

    /// The borrowed vehicle a link asked to log for.
    struct Link: Identifiable {
        let descriptor: SharedVehicleDescriptor
        var id: UUID { descriptor.token }
    }

    @Published var pending: Link?
}
