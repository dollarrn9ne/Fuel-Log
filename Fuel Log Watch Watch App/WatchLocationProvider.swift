//
//  WatchLocationProvider.swift
//  Fuel Log Watch Watch App
//
//  One location fix for Quick Log. Asks for When In Use access the first
//  time, takes the best reading it gets within a few seconds and stops, so
//  GPS isn't left running on the wrist.
//

import CoreLocation
import Observation

@MainActor
@Observable
final class WatchLocationProvider {
    enum State: Equatable {
        case idle
        case locating
        case located
        /// Denied, restricted, or no fix before the timeout.
        case unavailable
    }

    private(set) var state: State = .idle
    private(set) var location: CLLocation?

    /// Good enough to tell one forecourt from the next.
    private static let targetAccuracy: CLLocationAccuracy = 50
    private static let timeout: Duration = .seconds(15)

    private var task: Task<Void, Never>?

    func locate() {
        guard task == nil, state != .located else { return }
        state = .locating
        let task = Task { [weak self] in
            let session = CLServiceSession(authorization: .whenInUse)
            defer { session.invalidate() }
            do {
                for try await update in CLLocationUpdate.liveUpdates() {
                    guard let self else { return }
                    if update.authorizationDenied || update.authorizationDeniedGlobally || update.authorizationRestricted {
                        break
                    }
                    if let reading = update.location, reading.horizontalAccuracy >= 0 {
                        if let best = self.location, best.horizontalAccuracy <= reading.horizontalAccuracy {
                            // Keep the better reading.
                        } else {
                            self.location = reading
                            self.state = .located
                        }
                        if reading.horizontalAccuracy <= Self.targetAccuracy { break }
                    }
                }
            } catch {
                // Falls through to the unavailable check below.
            }
            guard let self else { return }
            if self.location == nil { self.state = .unavailable }
            self.task = nil
        }
        self.task = task
        // Stop waiting after the timeout; whatever reading arrived is kept.
        // Cancels this request only: cancelling `self.task` hit whatever
        // request was current by then, cutting a newer one short.
        Task {
            try? await Task.sleep(for: Self.timeout)
            task.cancel()
        }
    }

    func stop() {
        task?.cancel()
    }
}
