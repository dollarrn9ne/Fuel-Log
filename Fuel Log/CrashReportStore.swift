//
//  CrashReportStore.swift
//  Fuel Log
//
//  Keeps MetricKit's crash diagnostics on disk so Report a Problem can
//  attach the latest one. MetricKit hands a crash payload to the app on
//  the launch after the crash; nothing is sent anywhere by itself.
//

import Foundation
import MetricKit

final class CrashReportStore: NSObject, MXMetricManagerSubscriber {
    static let shared = CrashReportStore()

    /// How many reports to keep; older ones are pruned on each delivery.
    private let keepCount = 5

    private override init() { super.init() }

    /// Call once at launch. MetricKit replays payloads delivered while the
    /// app was not subscribed, so a crash on the previous run arrives here.
    func start() {
        MXMetricManager.shared.add(self)
    }

    /// Newest first.
    var reports: [URL] {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }
        return files
            .filter { $0.pathExtension == "json" }
            .sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da > db
            }
    }

    var latestReport: URL? { reports.first }

    // MARK: MXMetricManagerSubscriber

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let stamp = ISO8601DateFormatter()
        stamp.formatOptions = [.withFullDate, .withTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
        for payload in payloads {
            // Crashes and hangs are what a person would write in about; CPU
            // and disk-write diagnostics are noise for a problem report.
            let crashes = payload.crashDiagnostics?.count ?? 0
            let hangs = payload.hangDiagnostics?.count ?? 0
            guard crashes + hangs > 0 else { continue }
            let kind = crashes > 0 ? "crash" : "hang"
            let name = "FuelLog-\(kind)-\(stamp.string(from: payload.timeStampEnd).replacingOccurrences(of: ":", with: "-")).json"
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? payload.jsonRepresentation().write(to: directory.appendingPathComponent(name), options: .atomic)
        }
        prune()
    }

    func didReceive(_ payloads: [MXMetricPayload]) { }

    // MARK: Storage

    private var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("CrashReports", isDirectory: true)
    }

    private func prune() {
        for stale in reports.dropFirst(keepCount) {
            try? FileManager.default.removeItem(at: stale)
        }
    }
}
