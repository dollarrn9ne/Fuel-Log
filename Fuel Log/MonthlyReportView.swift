// xcode: set sdk=iOS

//
//  MonthlyReportView.swift
//  Fuel Log
//

import SwiftUI
import CoreData
import Charts
import CoreLocation
import MapKit
import PhotosUI
import StoreKit
import UniformTypeIdentifiers
import Combine
#if canImport(UIKit)
import UIKit
#endif
import UserNotifications
@preconcurrency import Vision
import VisionKit
import AppIntents
import LocalAuthentication
import FuelLogShared

// MARK: - Date Helper

extension Date {
    var monthIdentifier: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM"
        return formatter.string(from: self)
    }

    var monthTitle: String {
        formatted(.dateTime.month(.wide).year())
    }
}

// MARK: - Monthly Report Model

struct MonthlyReport: Identifiable {
    let id = UUID()
    let date: Date

    var title: String { date.monthTitle }
}

// MARK: - Monthly Report View

struct MonthlyReportView: View {
    let month: Date
    @ObservedObject var vehicle: Vehicle
    var isModal: Bool = false

    @Environment(\.dismiss) private var dismiss
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "date", ascending: true)]) private var allFillUpsResults: FetchedResults<FillUp>
    private var allFillUps: [FillUp] { Array(allFillUpsResults) }
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "date", ascending: true)]) private var allServicesResults: FetchedResults<ServiceRecord>
    private var allServices: [ServiceRecord] { Array(allServicesResults) }
    /// See `ServiceLogging`: off drops the service cost stat and service stops
    /// from this report.
    @AppStorage(ServiceLogging.storageKey) private var serviceLoggingEnabled: Bool = true

    private var startOfMonth: Date {
        Calendar.current.dateInterval(of: .month, for: month)?.start ?? month
    }

    private var startOfNextMonth: Date {
        Calendar.current.date(byAdding: .month, value: 1, to: startOfMonth) ?? month
    }

    private var monthFillUps: [FillUp] {
        allFillUps.filter { $0.vehicle?.id == vehicle.id && $0.date >= startOfMonth && $0.date < startOfNextMonth }.sorted { $0.date < $1.date }
    }

    private var monthServices: [ServiceRecord] {
        allServices.filter { $0.vehicle?.id == vehicle.id && $0.date >= startOfMonth && $0.date < startOfNextMonth }.sorted { $0.date < $1.date }
    }

    private var milesDriven: Double? {
        let odos = monthFillUps.compactMap(\.odometer) + monthServices.compactMap(\.odometer)
        guard let minO = odos.min(), let maxO = odos.max(), maxO > minO else { return nil }
        return maxO - minO
    }

    private var totalFuelCost: Double { monthFillUps.map(\.totalCost).reduce(0, +) }
    private var totalVolume: Double { monthFillUps.map(\.volume).reduce(0, +) }
    private var expenseCost: Double { vehicle.expenseCost(in: DateInterval(start: startOfMonth, end: startOfNextMonth)) }
    private var serviceCost: Double { monthServices.map(\.cost).reduce(0, +) }

    private var avgPricePerUnit: Double? {
        totalVolume > 0 ? totalFuelCost / totalVolume : nil
    }

    private var currencyCode: String { vehicle.currencyRaw }

    private var fuelUnitName: String {
        monthFillUps.first?.unit.displayName ?? String(localized: "units")
    }

    private var distanceUnitName: String {
        milesDriven.map { vehicle.odometerUnit.word(for: $0) } ?? vehicle.odometerUnit.displayName.asInlineUnit
    }

    /// Every stop this month that has a saved place - fuel or charging, and now
    /// services too - in date order, so the route line reads like the trip log's.
    private var mapEvents: [VehicleEvent] {
        let fuel = monthFillUps.filter { ($0.location?.latitude ?? 0) != 0 }.map(VehicleEvent.fillUp)
        let service = serviceLoggingEnabled ? monthServices.filter { ($0.location?.latitude ?? 0) != 0 }.map(VehicleEvent.service) : []
        return (fuel + service).sorted { $0.date < $1.date }
    }

    /// How many of the month's stops (fuel and service) have no saved place.
    private var stopsWithoutLocation: Int {
        (monthFillUps.count + monthServices.count) - mapEvents.count
    }

    private var hasMap: Bool { !mapEvents.isEmpty }
    private var hasActivity: Bool { !monthFillUps.isEmpty || !monthServices.isEmpty }

    var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Here's how \(month.monthTitle) went.")
                        .font(.title3.weight(.heavy))

                    if hasMap {
                        // A route through the month's stops in date order, like the trip log.
                        FlightPathMap(events: mapEvents, showLines: mapEvents.count > 1, mapStyle: .standard, bottomPadding: 0, selectedItemID: .constant(nil), position: .constant(.automatic), minDistance: 1500, reservesRoomForAnnotationLabels: true)
                            .frame(height: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .shadow(color: .black.opacity(0.1), radius: 6, y: 2)
                        if stopsWithoutLocation > 0 {
                            Text("\(stopsWithoutLocation) stops have no saved location, so they aren't on the map.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else if hasActivity {
                        // Imported logs and quick entries often have no place saved, which
                        // used to hide the map with no explanation.
                        HStack(spacing: 12) {
                            Image(systemName: "map")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                            Text("Add a location to your fuel and service logs and this month's stops will appear on a map here.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    HStack(spacing: 12) {
                        FlightyStatBox(value: milesDriven.map { "\(Int($0).formatted())" } ?? "-", unit: distanceUnitName, alignment: .leading)
                        FlightyStatBox(value: "\(monthFillUps.count)", unit: String(localized: "fuel stops"), alignment: .center)
                        FlightyStatBox(value: totalFuelCost > 0 ? totalFuelCost.formatted(.currency(code: currencyCode)) : "-", unit: String(localized: "fuel cost"), alignment: .trailing)
                    }

                    HStack(spacing: 12) {
                        FlightyStatBox(value: totalVolume > 0 ? String(format: "%.1f", locale: .current, totalVolume) : "-", unit: fuelUnitName, alignment: .leading)
                        FlightyStatBox(value: avgPricePerUnit.map { String(format: "%.2f", locale: .current, $0) } ?? "-", unit: String(localized: "avg price"), alignment: .center)
                        // Service hidden: an empty box keeps the other two in place.
                        FlightyStatBox(value: serviceLoggingEnabled ? (serviceCost > 0 ? serviceCost.formatted(.currency(code: currencyCode)) : "-") : "", unit: serviceLoggingEnabled ? String(localized: "service cost") : "", alignment: .trailing)
                    }

                    // Parking, insurance and the like, and what the month came
                    // to; left out while there are none.
                    if expenseCost > 0 {
                        HStack(spacing: 12) {
                            FlightyStatBox(value: expenseCost.formatted(.currency(code: currencyCode)), unit: String(localized: "expenses"), alignment: .leading)
                            FlightyStatBox(value: (totalFuelCost + (serviceLoggingEnabled ? serviceCost : 0) + expenseCost).formatted(.currency(code: currencyCode)), unit: String(localized: "in total"), alignment: .trailing)
                        }
                    }

                    if !monthFillUps.isEmpty {
                        Text("FUEL STOPS").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                        ForEach(monthFillUps) { fillUp in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(fillUp.location?.name.isEmpty == false ? fillUp.location!.name : String(localized: "Fuel Station"))
                                        .font(.headline.weight(.bold))
                                    Text([fillUp.date.formatted(date: .abbreviated, time: .omitted), fillUp.effectiveGradeName]
                                        .compactMap { $0 }
                                        .joined(separator: " • "))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(String(format: "%.1f %@", locale: .current, fillUp.volume, fillUp.unit.displayName))
                                        .font(.subheadline.weight(.bold))
                                    Text(fillUp.totalCost.formatted(.currency(code: currencyCode)))
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(12)
                            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }
                .padding()
            }
        }
        .navigationTitle(month.monthTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isModal {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .overlay {
            if !hasActivity {
                ContentUnavailableView("No Activity", systemImage: "calendar.badge.exclamationmark", description: Text("No fuel or service logs for \(month.monthTitle)."))
            }
        }
    }
}

// MARK: - All Monthly Reports

struct MonthlyReportsView: View {
    @ObservedObject var vehicle: Vehicle
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "date", ascending: false)]) private var allFillUpsResults: FetchedResults<FillUp>
    private var allFillUps: [FillUp] { Array(allFillUpsResults) }
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "date", ascending: false)]) private var allServicesResults: FetchedResults<ServiceRecord>
    private var allServices: [ServiceRecord] { Array(allServicesResults) }

    private var monthsWithData: [MonthlyReport] {
        var seen = Set<String>()
        var months: [MonthlyReport] = []
        let calendar = Calendar.current
        let dates = allFillUps.filter { $0.vehicle?.id == vehicle.id }.map(\.date)
            + allServices.filter { $0.vehicle?.id == vehicle.id }.map(\.date)
        for date in dates.sorted(by: >) {
            let key = date.monthIdentifier
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            if let start = calendar.dateInterval(of: .month, for: date)?.start {
                months.append(MonthlyReport(date: start))
            }
        }
        return months
    }

    var body: some View {
        Group {
            if monthsWithData.isEmpty {
                ContentUnavailableView("No Reports Yet", systemImage: "clock.arrow.circlepath", description: Text("Your monthly reports will appear here after you log fuel or services."))
            } else {
                List {
                    Section {
                        NavigationLink(destination: YearReviewView(vehicle: vehicle)) {
                            Label("Year in Review", systemImage: "sparkles.rectangle.stack")
                        }
                    }
                    Section("Monthly Reports") {
                        ForEach(monthsWithData) { report in
                            NavigationLink(destination: MonthlyReportView(month: report.date, vehicle: vehicle)) {
                                Label(report.title, systemImage: "calendar")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Monthly Reports")
        .navigationBarTitleDisplayMode(.inline)
    }
}
