//
//  PendingSubmissionsView.swift
//  Fuel Log
//
//  Borrower fill-ups waiting for the owner to accept or discard them. Reached
//  from the dashboard banner and from Settings > Shared Vehicles.
//

import SwiftUI
import CoreData
import FuelLogShared

struct PendingSubmissionsView: View {
    @Environment(\.dismiss) private var dismiss
    @FetchRequest(sortDescriptors: []) private var vehiclesResults: FetchedResults<Vehicle>
    private var vehicles: [Vehicle] { Array(vehiclesResults) }
    private var importer: SharedLoggingImporter { SharedLoggingImporter.shared }

    var body: some View {
        Group {
            if importer.pending.isEmpty {
                ContentUnavailableView(
                    "Nothing to Review",
                    systemImage: "checkmark.circle",
                    description: Text("Fill-ups logged through your share links will appear here for you to accept.")
                )
            } else {
                List {
                    ForEach(importer.pending) { item in
                        PendingSubmissionRow(item: item, vehicle: vehicles.first { $0.id == item.payload.vehicleID })
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) { importer.discard(item) } label: {
                                    Label("Discard", systemImage: "trash")
                                }
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                Button { importer.accept(item) } label: {
                                    Label("Accept", systemImage: "checkmark")
                                }
                                .tint(.green)
                            }
                            .macContextMenu {
                                Button { importer.accept(item) } label: { Label("Accept", systemImage: "checkmark") }
                                Button(role: .destructive) { importer.discard(item) } label: { Label("Discard", systemImage: "trash") }
                            }
                    }
                }
            }
        }
        .navigationTitle("Review Fill-Ups")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            if importer.pending.count > 1 {
                ToolbarItem(placement: .confirmationAction) { Button("Accept All") { importer.acceptAll() } }
            }
        }
    }
}

struct PendingSubmissionRow: View {
    let item: SharedLoggingImporter.PendingSubmission
    let vehicle: Vehicle?
    private var importer: SharedLoggingImporter { SharedLoggingImporter.shared }

    private var payload: FuelSubmissionPayload { item.payload }
    private var currencyCode: String { vehicle?.currencyRaw ?? Currency.usd.rawValue }
    private var unit: String { FuelUnit(rawValue: payload.unitRaw)?.displayName ?? payload.unitRaw }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(vehicle?.name ?? String(localized: "Vehicle")).font(.headline)
                    if let name = payload.loggedBy, !name.isEmpty {
                        Text("Logged by \(name)").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text((payload.volume * payload.pricePerUnit).formatted(.currency(code: currencyCode)))
                    .font(.title3.weight(.semibold))
            }
            VStack(alignment: .leading, spacing: 4) {
                detail("calendar", payload.date.formatted(date: .abbreviated, time: .shortened))
                if !payload.locationName.isEmpty { detail("mappin.and.ellipse", payload.locationName) }
                detail("fuelpump.fill", fillUpDetail)
                if let odo = payload.odometer {
                    detail("gauge.with.dots.needle.67percent", "\(odo.formatted(.number.precision(.fractionLength(0)))) \(odometerUnitName)")
                }
                if !payload.notes.isEmpty { detail("note.text", payload.notes) }
            }
            HStack(spacing: 12) {
                Button { importer.accept(item) } label: {
                    Label("Accept", systemImage: "checkmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button(role: .destructive) { importer.discard(item) } label: {
                    Label("Discard", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 6)
    }

    private var fillUpDetail: String {
        let vol = payload.volume.formatted(.number.precision(.fractionLength(0...2)))
        let price = payload.pricePerUnit.formatted(.currency(code: currencyCode))
        var text = String(localized: "\(vol) \(unit) at \(price)")
        if let raw = payload.gradeRaw {
            text += " · " + (FuelGrade(rawValue: raw)?.displayName ?? raw)
        }
        if !payload.isFullTank { text += " · " + String(localized: "partial") }
        return text
    }

    private var odometerUnitName: String {
        guard let raw = vehicle?.odometerUnitRaw else { return String(localized: "miles") }
        return OdometerUnit(rawValue: raw)?.displayName.lowercased() ?? raw.lowercased()
    }

    private func detail(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol).frame(width: 18).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(text).font(.subheadline)
        }
    }
}

/// Dashboard banner: borrower fill-ups are waiting. Styled like the
/// maintenance banner so it reads as something to act on.
struct BorrowerReviewBanner: View {
    let count: Int
    let firstName: String?
    /// The vehicles the fill-ups are for. The banner shows on every vehicle's
    /// dashboard, so it says which one it is about.
    var vehicleNames: [String] = []
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Image(systemName: "person.crop.circle.badge.clock").foregroundStyle(.white).font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(count) FILL-UPS TO REVIEW").font(.subheadline.weight(.heavy)).foregroundStyle(.white)
                    Text(subtitle).font(.body).foregroundStyle(.white.opacity(0.85))
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.white.opacity(0.8))
            }
            .padding()
            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(count) borrower fill-ups to review"))
        .accessibilityValue(Text(subtitle))
        .accessibilityAddTraits(.isButton)
    }

    private var subtitle: String {
        let named = firstName.flatMap { $0.isEmpty ? nil : $0 }
        switch (count, vehicleNames.count) {
        case (1, 1):
            let vehicle = vehicleNames[0]
            if let named { return String(localized: "\(named) logged a fill-up for \(vehicle). Tap to accept or discard it.") }
            return String(localized: "A borrower logged a fill-up for \(vehicle). Tap to accept or discard it.")
        case (1, _):
            if let named { return String(localized: "\(named) logged a fill-up. Tap to accept or discard it.") }
            return String(localized: "A borrower logged a fill-up. Tap to accept or discard it.")
        case (_, 1):
            return String(localized: "For \(vehicleNames[0]). Tap to accept or discard them.")
        case (_, 2...):
            return String(localized: "For more than one vehicle. Tap to accept or discard them.")
        default:
            return String(localized: "Tap to accept or discard them.")
        }
    }
}
