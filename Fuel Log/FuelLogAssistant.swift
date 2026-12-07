//
//  FuelLogAssistant.swift
//  Fuel Log
//
//  On-device assistant built on the Foundation Models framework (Apple
//  Intelligence). Answers questions like "how much did I spend on fuel in
//  November?" by calling tools that read the garage, so every number comes
//  from the log, never from the model's imagination. Powers the Ask Fuel Log
//  screen and the Ask Fuel Log Siri intent.
//

import Foundation
import SwiftData
import FoundationModels
import FuelLogShared

@available(iOS 26.0, *)
@MainActor
@Observable
final class FuelLogAssistant {
    struct Message: Identifiable, Equatable {
        enum Role { case user, assistant }
        let id = UUID()
        let role: Role
        var text: String
    }

    private(set) var messages: [Message] = []
    private(set) var isResponding = false
    private var session: LanguageModelSession

    init() {
        session = Self.makeSession()
    }

    // MARK: Availability

    static var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    /// Why the assistant can't run right now, or nil when it can.
    static var unavailableMessage: String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(.deviceNotEligible):
            return String(localized: "This device doesn't support Apple Intelligence.")
        case .unavailable(.appleIntelligenceNotEnabled):
            return String(localized: "Turn on Apple Intelligence in Settings to ask Fuel Log questions.")
        case .unavailable(.modelNotReady):
            return String(localized: "Apple Intelligence is still getting ready. Try again in a little while.")
        case .unavailable:
            return String(localized: "Apple Intelligence isn't available right now.")
        }
    }

    /// Starter questions shown before the first message.
    static var suggestedQuestions: [String] {
        [
            String(localized: "How much did I spend on fuel last month?"),
            String(localized: "What's my average fuel economy?"),
            String(localized: "When is my next service due?"),
            String(localized: "Show my last three fill-ups.")
        ]
    }

    // MARK: Session

    private static func makeSession() -> LanguageModelSession {
        LanguageModelSession(tools: [FuelSpendTool(), RecentEntriesTool(), VehicleStatusTool(), TripsTool()], instructions: instructions())
    }

    /// Short by design: everything here costs context-window tokens.
    private static func instructions() -> String {
        var lines = [
            "You are the assistant inside Fuel Log, an app that tracks a person's vehicles: fuel fill-ups, EV charging sessions, service records, maintenance schedules, odometer readings and trips (named journeys with a start and end date, a distance and a category).",
            "Answer only from the tools' results. Never invent numbers, dates or vehicles. If a tool reports nothing logged, say so plainly.",
            "Be brief: one to three sentences of plain text, no markdown or lists. Use the currency and units exactly as the tools return them.",
            "For anything about maintenance, service due or the next service, use the vehicle status tool: it knows the maintenance schedule. Use the recent entries tool only to list past fill-ups, charges or services. For anything about trips, journeys, road trips or the longest or latest trip, use the trips tool.",
            "Reply in the language the question is asked in.",
            "Today is \(Date.now.formatted(date: .complete, time: .omitted))."
        ]
        if let garage = try? AssistantGarage.load() {
            let list = garage.vehicles.map { vehicle -> String in
                let badge = [vehicle.year.map(String.init), vehicle.make, vehicle.model].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
                return "\(vehicle.name)" + (badge.isEmpty ? "" : " (\(badge))") + ", \(vehicle.fuelType.displayName), \(vehicle.fuelUnit.displayName.lowercased()), \(vehicle.currencyRaw)"
            }
            if !list.isEmpty {
                lines.append("The person's vehicles: " + list.joined(separator: "; ") + ".")
            }
            if let current = garage.selected {
                lines.append("The vehicle currently shown is \(current.name). When a question names no vehicle, use it.")
            }
        }
        return lines.joined(separator: "\n")
    }

    func prewarm() {
        session.prewarm()
    }

    /// Clears the conversation (and the model's context) so a long chat
    /// can't run into the context-window limit.
    func reset() {
        messages.removeAll()
        session = Self.makeSession()
    }

    /// Streams the answer into the transcript as it is generated.
    func ask(_ question: String) async {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isResponding else { return }
        messages.append(Message(role: .user, text: trimmed))
        messages.append(Message(role: .assistant, text: ""))
        let index = messages.count - 1
        isResponding = true
        defer { isResponding = false }

        do {
            let stream = session.streamResponse(to: trimmed)
            for try await snapshot in stream {
                messages[index].text = snapshot.content
            }
            if messages[index].text.isEmpty {
                messages[index].text = String(localized: "I couldn't find an answer to that in your log.")
            }
        } catch {
            messages[index].text = Self.message(for: error)
            if Self.isContextExhausted(error) {
                // The transcript is full; start fresh so the next question works.
                session = Self.makeSession()
            }
        }
    }

    /// One-shot answer for Siri and Shortcuts: a fresh session, no streaming
    /// (streaming in the background risks the rate limiter).
    static func answer(_ question: String) async throws -> String {
        let session = makeSession()
        let response = try await session.respond(to: question)
        return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Errors

    private static func isContextExhausted(_ error: Error) -> Bool {
        if case .exceededContextWindowSize = error as? LanguageModelSession.GenerationError { return true }
        return false
    }

    static func message(for error: Error) -> String {
        if let generation = error as? LanguageModelSession.GenerationError {
            switch generation {
            case .exceededContextWindowSize:
                return String(localized: "This conversation got too long for me to follow. I've started a new one, so please ask again.")
            case .guardrailViolation, .refusal:
                return String(localized: "Sorry, I can't help with that one. Try asking about your fuel, charging or service history.")
            case .rateLimited:
                return String(localized: "Apple Intelligence is busy right now. Please try again in a moment.")
            case .unsupportedLanguageOrLocale:
                return String(localized: "Apple Intelligence doesn't support that language yet.")
            default:
                break
            }
        }
        return String(localized: "Something went wrong while answering. Please try again.")
    }
}

// MARK: - Garage access shared by the tools

/// Snapshot of the vehicles the tools can talk about. Tools run off the main
/// actor; every SwiftData read happens inside `MainActor.run`.
@available(iOS 26.0, *)
@MainActor
struct AssistantGarage {
    let vehicles: [Vehicle]
    let selected: Vehicle?

    static func load() throws -> AssistantGarage {
        let context = try FuelLogContainer.makeContainer().get().mainContext
        let vehicles = try context.fetch(FetchDescriptor<Vehicle>())
            .filter { !$0.isArchived }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let selectedID = UUID(uuidString: UserDefaults.standard.string(forKey: "lastSelectedVehicleID") ?? "")
        let selected = vehicles.first { $0.id == selectedID } ?? vehicles.first
        return AssistantGarage(vehicles: vehicles, selected: selected)
    }

    /// The vehicle a question refers to: a name/make/model match, else the
    /// one on screen. Returns nil only for an empty garage.
    func vehicle(named name: String?) -> Vehicle? {
        let needle = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !needle.isEmpty {
            if let exact = vehicles.first(where: { $0.name.caseInsensitiveCompare(needle) == .orderedSame }) { return exact }
            if let partial = vehicles.first(where: { vehicle in
                [vehicle.name, vehicle.make, vehicle.model, "\(vehicle.make) \(vehicle.model)"].contains { $0.localizedCaseInsensitiveContains(needle) || needle.localizedCaseInsensitiveContains($0) && !$0.isEmpty }
            }) { return partial }
        }
        return selected
    }

    static let emptyGarage = "No vehicles are set up in Fuel Log yet."
}

// MARK: - Tools

@available(iOS 26.0, *)
struct FuelSpendTool: Tool {
    let name = "fuelSpend"
    let description = "Money spent on fuel and EV charging for a vehicle over a period, with fill-up counts and volumes."

    @Generable
    enum Period: String {
        case thisMonth, lastMonth, last30Days, thisYear, lastYear, allTime
    }

    @Generable
    struct Arguments {
        @Guide(description: "Vehicle name as the person said it, or empty for the vehicle currently shown.")
        var vehicle: String
        @Guide(description: "Named period, used when no specific month or year is asked about.")
        var period: Period
        @Guide(description: "Month number 1-12 when the question names a month, otherwise 0.", .range(0...12))
        var month: Int
        @Guide(description: "Four-digit year when the question names one, otherwise 0.")
        var year: Int
    }

    func call(arguments: Arguments) async throws -> String {
        try await MainActor.run {
            let garage = try AssistantGarage.load()
            guard let vehicle = garage.vehicle(named: arguments.vehicle) else { return AssistantGarage.emptyGarage }
            let period = ReportPeriod(rawValue: arguments.period.rawValue) ?? .thisMonth
            let window = ReportWindow.resolve(period: period, month: arguments.month, year: arguments.year)
            let summary = FuelSpendSummary(vehicle: vehicle, interval: window.interval)
            let currency = vehicle.currencyRaw
            var parts = ["Vehicle: \(vehicle.name). Period: \(window.label)."]
            if summary.entryCount == 0 {
                parts.append("Nothing logged in this period.")
            }
            if summary.fillUpCount > 0 {
                parts.append("Fuel: \(summary.fuelCost.formatted(.currency(code: currency))) across \(summary.fillUpCount) fill-ups, \(VehicleFacts.volume(summary.fuelVolume)) \(vehicle.fuelUnit.displayName.lowercased()).")
            }
            if summary.chargeCount > 0 {
                parts.append("Charging: \(summary.chargeCost.formatted(.currency(code: currency))) across \(summary.chargeCount) sessions, \(VehicleFacts.volume(summary.energyKWh)) kWh.")
            }
            if summary.fillUpCount > 0 && summary.chargeCount > 0 {
                parts.append("Total: \(summary.totalCost.formatted(.currency(code: currency))).")
            }
            return parts.joined(separator: " ")
        }
    }
}

@available(iOS 26.0, *)
struct RecentEntriesTool: Tool {
    let name = "recentEntries"
    let description = "The most recent fill-ups, charges and services for a vehicle, newest first, with date, odometer, amount, price and station."

    @Generable
    struct Arguments {
        @Guide(description: "Vehicle name as the person said it, or empty for the vehicle currently shown.")
        var vehicle: String
        @Guide(description: "How many entries to return.", .range(1...10))
        var limit: Int
        @Guide(description: "true for service and maintenance records instead of fill-ups and charges.")
        var services: Bool
    }

    func call(arguments: Arguments) async throws -> String {
        try await MainActor.run {
            let garage = try AssistantGarage.load()
            guard let vehicle = garage.vehicle(named: arguments.vehicle) else { return AssistantGarage.emptyGarage }
            let currency = vehicle.currencyRaw
            let distanceUnit = vehicle.odometerUnit.displayName.lowercased()
            if arguments.services {
                let records = (vehicle.services ?? []).sorted { $0.date > $1.date }.prefix(arguments.limit)
                guard !records.isEmpty else { return "No services logged for \(vehicle.name)." }
                let lines = records.map { record in
                    var line = "\(record.date.formatted(date: .abbreviated, time: .omitted)): \(record.type.displayName), \(record.cost.formatted(.currency(code: currency))), odometer \(Int(record.odometer).formatted()) \(distanceUnit)"
                    if let place = record.location?.name, !place.isEmpty { line += ", at \(place)" }
                    if !record.notes.isEmpty { line += ", notes: \(record.notes)" }
                    return line
                }
                return "Services for \(vehicle.name), newest first:\n" + lines.joined(separator: "\n")
            }
            let entries = (vehicle.fillUps ?? []).sorted { $0.date > $1.date }.prefix(arguments.limit)
            guard !entries.isEmpty else { return "No fill-ups or charges logged for \(vehicle.name)." }
            let lines = entries.map { entry in
                let kind = entry.unit == .kwh ? "charge" : "fill-up"
                let amount = entry.unit == .kwh ? "\(VehicleFacts.volume(entry.volume)) kWh" : "\(VehicleFacts.volume(entry.volume)) \(vehicle.fuelUnit.displayName.lowercased())"
                var line = "\(entry.date.formatted(date: .abbreviated, time: .omitted)): \(kind), \(amount) at \(entry.pricePerUnit.formatted(.currency(code: currency))) each, total \(entry.totalCost.formatted(.currency(code: currency)))"
                if let odometer = entry.odometer { line += ", odometer \(Int(odometer).formatted()) \(distanceUnit)" }
                if let place = entry.location?.name, !place.isEmpty { line += ", at \(place)" }
                if !entry.isFullTank && entry.unit != .kwh { line += ", partial fill" }
                return line
            }
            return "Entries for \(vehicle.name), newest first:\n" + lines.joined(separator: "\n")
        }
    }
}

@available(iOS 26.0, *)
struct VehicleStatusTool: Tool {
    let name = "vehicleStatus"
    let description = "A vehicle's odometer, average fuel economy, which maintenance is due or coming up next, and lifetime totals."

    @Generable
    struct Arguments {
        @Guide(description: "Vehicle name as the person said it, or empty for the vehicle currently shown.")
        var vehicle: String
    }

    func call(arguments: Arguments) async throws -> String {
        try await MainActor.run {
            let garage = try AssistantGarage.load()
            guard let vehicle = garage.vehicle(named: arguments.vehicle) else { return AssistantGarage.emptyGarage }
            let currency = vehicle.currencyRaw
            var parts = ["Vehicle: \(vehicle.name), \(vehicle.fuelType.displayName)."]
            parts.append(VehicleFacts.odometerText(for: vehicle).map { "Odometer: \($0)." } ?? "No odometer reading logged.")
            parts.append(VehicleFacts.efficiencyText(for: vehicle).map { "Average economy: \($0)." } ?? "Not enough full-tank fill-ups to measure economy.")
            parts.append("Maintenance: \(VehicleFacts.maintenanceSentence(for: vehicle))")
            let all = FuelSpendSummary(vehicle: vehicle, interval: nil)
            parts.append("Lifetime: \(all.fillUpCount) fill-ups and \(all.chargeCount) charges costing \(all.totalCost.formatted(.currency(code: currency))); services \(vehicle.totalServiceCost.formatted(.currency(code: currency))); \(Int(vehicle.totalDistanceLogged).formatted()) \(vehicle.odometerUnit.displayName.lowercased()) tracked.")
            if let last = VehicleFacts.lastEntry(for: vehicle) {
                parts.append("Last entry: \(last.date.formatted(date: .abbreviated, time: .omitted)).")
            }
            return parts.joined(separator: " ")
        }
    }
}

@available(iOS 26.0, *)
struct TripsTool: Tool {
    let name = "trips"
    let description = "The person's logged trips: name, dates, distance, category, what was spent on fuel and services during the trip, and trip fuel economy. Can return the longest, the most recent, or the most expensive trips, optionally within a month or year."

    @Generable
    enum Sort: String {
        case newest, longest, mostExpensive
    }

    @Generable
    struct Arguments {
        @Guide(description: "Vehicle name as the person said it, or empty for trips of every vehicle.")
        var vehicle: String
        @Guide(description: "Order: newest first, longest distance first, or highest cost first.")
        var sort: Sort
        @Guide(description: "How many trips to return.", .range(1...15))
        var limit: Int
        @Guide(description: "Month number 1-12 to restrict to trips in that month, otherwise 0.", .range(0...12))
        var month: Int
        @Guide(description: "Four-digit year to restrict to, otherwise 0.")
        var year: Int
    }

    func call(arguments: Arguments) async throws -> String {
        try await MainActor.run {
            let garage = try AssistantGarage.load()
            let context = try FuelLogContainer.makeContainer().get().mainContext
            var trips = try context.fetch(FetchDescriptor<Trip>())
            let needle = arguments.vehicle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !needle.isEmpty, let vehicle = garage.vehicle(named: needle) {
                trips = trips.filter { $0.vehicle?.id == vehicle.id }
            }
            if arguments.month > 0 || arguments.year > 0 {
                let window = ReportWindow.resolve(period: .allTime, month: arguments.month, year: arguments.year)
                if let interval = window.interval {
                    trips = trips.filter { $0.endDate >= interval.start && $0.startDate < interval.end }
                }
            }
            guard !trips.isEmpty else { return "No trips are logged." }

            // Same relevance rule as the trip screen: the vehicle's fill-ups and
            // services between the trip's dates (and odometer range when set).
            let fillUps = try context.fetch(FetchDescriptor<FillUp>())
            let services = try context.fetch(FetchDescriptor<ServiceRecord>())
            func cost(of trip: Trip) -> (cost: Double, fuelVolume: Double) {
                var total = 0.0, volume = 0.0
                for fill in fillUps where fill.vehicle?.id == trip.vehicle?.id || trip.vehicle == nil {
                    guard fill.date >= trip.startDate, fill.date <= trip.endDate else { continue }
                    if let s = trip.startOdometer, let e = trip.endOdometer, let o = fill.odometer, !(o >= s && o <= e) { continue }
                    total += fill.totalCost; volume += fill.volume
                }
                for service in services where service.vehicle?.id == trip.vehicle?.id || trip.vehicle == nil {
                    guard service.date >= trip.startDate, service.date <= trip.endDate else { continue }
                    if let s = trip.startOdometer, let e = trip.endOdometer, !(service.odometer >= s && service.odometer <= e) { continue }
                    total += service.cost
                }
                return (total, volume)
            }
            let costs = Dictionary(uniqueKeysWithValues: trips.map { ($0.id, cost(of: $0)) })
            switch arguments.sort {
            case .newest: trips.sort { $0.startDate > $1.startDate }
            case .longest: trips.sort { ($0.distance ?? -1) > ($1.distance ?? -1) }
            case .mostExpensive: trips.sort { (costs[$0.id]?.cost ?? 0) > (costs[$1.id]?.cost ?? 0) }
            }
            let lines = trips.prefix(arguments.limit).map { trip -> String in
                let vehicle = trip.vehicle
                let currency = vehicle?.currencyRaw ?? "USD"
                let distanceUnit = vehicle?.odometerUnit.displayName.lowercased() ?? "distance"
                let dates = trip.startDate.formatted(date: .abbreviated, time: .omitted) + " to " + trip.endDate.formatted(date: .abbreviated, time: .omitted)
                var line = "\(trip.name.isEmpty ? "Unnamed trip" : trip.name): \(dates)"
                if let vehicle { line += ", \(vehicle.name)" }
                if let distance = trip.distance { line += ", \(Int(distance).formatted()) \(distanceUnit)" } else { line += ", distance not recorded" }
                if let category = trip.category?.name, !category.isEmpty { line += ", category \(category)" }
                if let c = costs[trip.id] {
                    line += ", spent \(c.cost.formatted(.currency(code: currency))) during the trip"
                    if let vehicle, let distance = trip.distance, distance > 0, c.fuelVolume > 0 {
                        let efficiency = EfficiencyConverter.convert(distance: distance, odometerUnit: vehicle.odometerUnit, volume: c.fuelVolume, fuelUnit: vehicle.fuelUnit, to: vehicle.efficiencyUnit)
                        line += ", trip economy \(efficiency.formatted(.number.precision(.fractionLength(1)))) \(vehicle.efficiencyUnit.displayName)"
                    }
                }
                return line
            }
            let order: String
            switch arguments.sort {
            case .newest: order = "newest first"
            case .longest: order = "longest first"
            case .mostExpensive: order = "most expensive first"
            }
            return "Trips (\(order), \(trips.count) total):\n" + lines.joined(separator: "\n")
        }
    }
}
