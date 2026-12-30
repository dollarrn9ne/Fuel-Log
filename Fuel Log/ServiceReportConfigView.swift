import SwiftUI
import UIKit
import UniformTypeIdentifiers
import FuelLogShared

struct ServiceReportConfigView: View {
    @Environment(\.dismiss) private var dismiss
    var vehicles: [Vehicle]

    @State private var selectedVehicleID: UUID? = nil
    @State private var timeframe: TaxTimeframe = .allTime
    @State private var selectedYear: Int = Calendar.current.component(.year, from: Date())
    @State private var selectedMonth: Int = Calendar.current.component(.month, from: Date())
    @State private var startDate: Date = Date()
    @State private var endDate: Date = Date()

    @State private var exportFormat: TaxExportFormat = .csv

    @State private var isExporting = false
    @State private var showFileExporter = false
    @State private var reportDocument: ReportDocument?
    @State private var reportContentType: UTType = .commaSeparatedText
    @State private var exportFilename = "ServiceReport"

    @State private var showSuccessOverlay = false

    var availableYears: [Int] {
        var years = Set<Int>()
        let calendar = Calendar.current
        for v in vehicles {
            for s in v.services ?? [] { years.insert(calendar.component(.year, from: s.date)) }
        }
        let filtered = years.filter { $0 > 1900 }
        if filtered.isEmpty { return [Calendar.current.component(.year, from: Date())] }
        return Array(filtered).sorted(by: >)
    }

    var body: some View {
        Form {
            Section("Vehicle Selection") {
                Picker("Vehicle", selection: $selectedVehicleID) {
                    Text("All Vehicles").tag(nil as UUID?)
                    ForEach(vehicles) { v in
                        Text(v.name).tag(v.id as UUID?)
                    }
                }
            }

            Section("Timeframe") {
                Picker("Timeframe", selection: $timeframe) {
                    ForEach(TaxTimeframe.allCases) { tf in
                        Text(tf.displayName).tag(tf)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.vertical, 4)

                if timeframe == .year || timeframe == .month {
                    Picker("Year", selection: $selectedYear) {
                        ForEach(availableYears, id: \.self) { year in
                            Text(String(year)).tag(year)
                        }
                    }
                }

                if timeframe == .month {
                    Picker("Month", selection: $selectedMonth) {
                        ForEach(1...12, id: \.self) { month in
                            Text(Calendar.current.monthSymbols[month - 1]).tag(month)
                        }
                    }
                }

                if timeframe == .custom {
                    DatePicker("Start Date", selection: $startDate, displayedComponents: .date)
                    DatePicker("End Date", selection: $endDate, displayedComponents: .date)
                }
            }

            Section("Export Format") {
                Picker("Format", selection: $exportFormat) {
                    ForEach(TaxExportFormat.allCases) { format in
                        Text(format.rawValue).tag(format)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section {
                Button(action: { Task { await generateReport() } }) {
                    HStack {
                        Spacer()
                        if isExporting {
                            ProgressView().padding(.trailing, 8)
                            Text("Generating...")
                        } else {
                            Text("Generate Report")
                                .font(.headline.weight(.bold))
                        }
                        Spacer()
                    }
                }
                .disabled(isExporting)
            }
        }
        .navigationTitle("Service Report")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
        }
        .fileExporter(isPresented: $showFileExporter, document: reportDocument, contentType: reportContentType, defaultFilename: exportFilename) { result in
            if case .success = result {
                withAnimation { showSuccessOverlay = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                    withAnimation { showSuccessOverlay = false }
                    dismiss()
                }
            }
        }
        .onAppear {
            if let maxYear = availableYears.first {
                selectedYear = maxYear
            }
        }
        .overlay {
            if showSuccessOverlay {
                SuccessOverlay(title: "Saved Successfully!")
            }
        }
    }

    @MainActor private func generateReport() async {
        isExporting = true

        let vehicleName = selectedVehicleID != nil ? (vehicles.first { $0.id == selectedVehicleID }?.name.replacingOccurrences(of: " ", with: "") ?? "Vehicle") : "AllVehicles"
        switch timeframe {
        case .allTime: exportFilename = "\(vehicleName)_ServiceReport_AllTime"
        case .year: exportFilename = "\(vehicleName)_ServiceReport_\(selectedYear)"
        case .month: exportFilename = "\(vehicleName)_ServiceReport_\(selectedYear)_\(selectedMonth)"
        case .custom: exportFilename = "\(vehicleName)_ServiceReport_Custom"
        }

        try? await Task.sleep(nanoseconds: 100_000_000)

        let calendar = Calendar.current
        let selected = vehicles.first { $0.id == selectedVehicleID }
        let targetVehicles = selected.map { [$0] } ?? vehicles
        let vehicleLabel = selected?.name ?? String(localized: "All Vehicles")
        let records = ReportWriter.serviceRecords(for: targetVehicles) { shouldInclude($0, calendar: calendar) }

        try? await Task.sleep(nanoseconds: 200_000_000)

        switch exportFormat {
        case .csv:
            reportContentType = .commaSeparatedText
            reportDocument = ReportDocument(data: Data(ReportWriter.serviceCSV(records).utf8))
        case .pdf:
            reportContentType = .pdf
            let timeframeLabel = timeframeLabelText
            reportDocument = ReportDocument(data: ReportWriter.servicePDF(records, vehicleLabel: vehicleLabel, timeframeLabel: timeframeLabel, currencyCode: targetVehicles.first?.currencyRaw ?? "USD"))
        }

        isExporting = false
        showFileExporter = true
    }

    private var timeframeLabelText: String {
        switch timeframe {
        case .allTime: return String(localized: "All Time")
        case .year: return String(selectedYear)
        case .month: return "\(Calendar.current.monthSymbols[selectedMonth - 1]) \(selectedYear)"
        case .custom: return "\(startDate.formatted(date: .abbreviated, time: .omitted)) - \(endDate.formatted(date: .abbreviated, time: .omitted))"
        }
    }

    private func shouldInclude(_ date: Date, calendar: Calendar) -> Bool {
        switch timeframe {
        case .allTime:
            return true
        case .year:
            return calendar.component(.year, from: date) == selectedYear
        case .month:
            return calendar.component(.year, from: date) == selectedYear && calendar.component(.month, from: date) == selectedMonth
        case .custom:
            let start = calendar.startOfDay(for: startDate)
            let end = calendar.date(bySettingHour: 23, minute: 59, second: 59, of: endDate) ?? endDate
            return date >= start && date <= end
        }
    }
}
