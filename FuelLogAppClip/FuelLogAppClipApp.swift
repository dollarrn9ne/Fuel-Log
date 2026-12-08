import SwiftUI
import CoreData
import FuelLogShared

@main
struct FuelLogAppClipApp: App {
    /// Local store only: the clip has no iCloud account access and relays
    /// fill-ups through the Worker instead.
    var persistenceResult: Result<FuelLogPersistence, Error> = FuelLogContainer.makePersistence(mode: .localOnly)

    var body: some Scene {
        WindowGroup {
            switch persistenceResult {
            case .success(let persistence):
                AppClipRootView()
                    .environment(\.managedObjectContext, persistence.viewContext)
            case .failure(let error):
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 48))
                        .foregroundColor(.red)
                    Text("Unable to Load")
                        .font(.title3.bold())
                    Text(error.localizedDescription)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                .padding()
            }
        }
    }
}
