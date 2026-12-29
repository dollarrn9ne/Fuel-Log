//
//  MileageRatesView.swift
//  Fuel Log
//
//  What a mile or kilometer of each kind of trip is worth, for a tax return
//  or an employer's claim. Opened from the tax report.
//

import SwiftUI
import CoreData
import FuelLogShared

struct MileageRatesView: View {
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "name", ascending: true)])
    private var categories: FetchedResults<TripCategory>

    /// One row per name: a car shared with someone keeps its own copy of a
    /// category, which would show up here as a duplicate.
    private var groups: [(name: String, categories: [TripCategory])] {
        Dictionary(grouping: categories, by: \.name)
            .map { (name: $0.key, categories: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        Form {
            if groups.isEmpty {
                Text("No trip categories yet. Open Trips once to get the usual ones.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(groups, id: \.name) { group in
                Section(group.name) { MileageRateFields(categories: group.categories) }
            }
            Section {} footer: {
                Text("Use the rate your tax office or employer publishes. Reports use it for every trip, so set the right one before making a report for another year. Leave it empty for trips you don't claim.")
            }
        }
        .navigationTitle("Mileage Rates")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct MileageRateFields: View {
    let categories: [TripCategory]
    @Environment(\.managedObjectContext) private var modelContext
    @State private var rateText: String
    @State private var unit: OdometerUnit

    init(categories: [TripCategory]) {
        self.categories = categories
        let source = categories.first { $0.mileageRate != nil } ?? categories.first
        _rateText = State(initialValue: source?.mileageRate.map { $0.formatted(.number.grouping(.never).precision(.fractionLength(0...4))) } ?? "")
        let regional: OdometerUnit = Locale.current.measurementSystem == .metric ? .kilometers : .miles
        _unit = State(initialValue: source?.mileageRate == nil ? regional : source?.mileageRateUnit ?? regional)
    }

    var body: some View {
        FormTextField(title: "Rate", placeholder: "0.00", text: $rateText, keyboardType: .decimalPad)
            .onChange(of: rateText) { save() }
        Picker("Per", selection: $unit) {
            Text("Mile").tag(OdometerUnit.miles)
            Text("Kilometer").tag(OdometerUnit.kilometers)
        }
        .onChange(of: unit) { save() }
    }

    private func save() {
        let rate = Double(rateText.decimalNormalized).flatMap { $0 > 0 ? $0 : nil }
        for category in categories {
            category.mileageRate = rate
            category.mileageRateUnitRaw = rate == nil ? nil : unit.rawValue
        }
        try? modelContext.save()
    }
}
