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
import CoreData
import FoundationModels
import FuelLogShared

@available(iOS 26.0, *)
@MainActor
@Observable
final class FuelLogAssistant {
    struct Message: Identifiable, Equatable, Codable {
        enum Role: String, Codable { case user, assistant }
        var id = UUID()
        let role: Role
        var text: String
    }

    /// A saved chat. The title is the first question.
    struct Conversation: Identifiable, Equatable, Codable {
        var id = UUID()
        var createdAt = Date()
        var updatedAt = Date()
        var messages: [Message]
        var title: String { messages.first(where: { $0.role == .user })?.text ?? "" }
    }

    /// One assistant for the whole app, so the transcript survives the chat
    /// sheet being rebuilt or re-presented.
    static let shared = FuelLogAssistant()

    private(set) var messages: [Message] = []
    private(set) var isResponding = false
    /// Previous chats, newest first (the open one included once it has an answer).
    private(set) var conversations: [Conversation] = []
    private var currentID: UUID?

    private static let storageKey = "assistantConversations"
    private static let keepCount = 50

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode([Conversation].self, from: data) {
            conversations = saved
        }
    }

    // MARK: Conversations

    /// Archives the open chat (already saved) and starts an empty one.
    func startNewConversation() {
        messages.removeAll()
        currentID = nil
    }

    func open(_ conversation: Conversation) {
        messages = conversation.messages
        currentID = conversation.id
    }

    func delete(_ conversation: Conversation) {
        conversations.removeAll { $0.id == conversation.id }
        if currentID == conversation.id { startNewConversation() }
        persist()
    }

    private func saveCurrent() {
        guard messages.contains(where: { $0.role == .assistant && !$0.text.isEmpty }) else { return }
        if let id = currentID, let index = conversations.firstIndex(where: { $0.id == id }) {
            conversations[index].messages = messages
            conversations[index].updatedAt = .now
            let updated = conversations.remove(at: index)
            conversations.insert(updated, at: 0)
        } else {
            let conversation = Conversation(messages: messages)
            currentID = conversation.id
            conversations.insert(conversation, at: 0)
        }
        if conversations.count > Self.keepCount { conversations.removeLast(conversations.count - Self.keepCount) }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(conversations) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    /// Keeps the model's answers tied to tool results: low temperature, and
    /// a cap so a verbose reply can't run away.
    private static let options = GenerationOptions(temperature: 0.2, maximumResponseTokens: 400)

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
        LanguageModelSession(tools: [VehiclesTool(), LogsTool(), TripsTool(), StatsTool(), AppInfoTool()], instructions: instructions())
    }

    /// Short by design: everything here costs context-window tokens.
    private static func instructions() -> String {
        var lines = [
            "You are the assistant inside Fuel Log, an app that tracks a person's vehicles: fuel fill-ups, EV charging sessions, service and maintenance records, AdBlue top-ups, maintenance schedules, odometer readings, trips, stations, home charging rate plans and shared borrower links.",
            "Every question about the person's data must be answered by calling a tool first; never answer from memory and never say something is not logged unless a tool returned that. Never invent numbers, dates, names or vehicles.",
            "Tools: vehicles (every detail, lifetime totals, maintenance status, AdBlue); logs (fill-ups, charges, services with date, station, type, sort and limit filters, plus totals for the matching set); trips (named journeys: longest, newest, most expensive); stats (month-by-month spend, economy, prices, distance, station rankings, yearly totals); appInfo (rate plans, shared links and pending borrower fill-ups, the running charging session, app version and what is new).",
            "If the tool result does not contain the figure asked for, say that the app does not have it; never estimate, round up from another number, or reuse a figure from a different question. Pick the tool by what is asked: distance driven in a period -> stats distanceByMonth or logs with that month; most or least expensive, cheapest, biggest, best or worst entry -> logs with the matching sort; anything per month or per year -> stats; trips only when the person says trip or journey.",
            "Be brief: one to three sentences of plain text, no markdown or lists unless the person asks for a list. Use the currency and units exactly as the tools return them.",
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
        Self.makeSession().prewarm()
    }

    /// Streams the answer into the transcript as it is generated. Every
    /// question runs in a fresh session: the on-device model has a small
    /// context window and, when earlier answers stay in it, it tends to reuse
    /// their numbers for unrelated questions. The previous exchange is passed
    /// along as text so follow-ups like "and in November?" still work.
    func ask(_ question: String) async {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isResponding else { return }
        let prompt = Self.prompt(for: trimmed, previous: messages)
        messages.append(Message(role: .user, text: trimmed))
        messages.append(Message(role: .assistant, text: ""))
        let index = messages.count - 1
        isResponding = true
        defer { isResponding = false }

        do {
            let stream = Self.makeSession().streamResponse(to: prompt, options: Self.options)
            for try await snapshot in stream {
                messages[index].text = snapshot.content
            }
            if messages[index].text.isEmpty {
                messages[index].text = String(localized: "I couldn't find an answer to that in your log.")
            }
        } catch {
            messages[index].text = Self.message(for: error)
        }
        saveCurrent()
    }

    /// The question, preceded by the last exchange for follow-ups.
    private static func prompt(for question: String, previous: [Message]) -> String {
        let pair = previous.suffix(2)
        guard pair.count == 2, let q = pair.first, let a = pair.last, q.role == .user, a.role == .assistant, !a.text.isEmpty else { return question }
        return "For context only, the previous question was: \(q.text)\nAnd the previous answer was: \(a.text)\n\nNew question: \(question)"
    }

    /// One-shot answer for Siri and Shortcuts: a fresh session, no streaming
    /// (streaming in the background risks the rate limiter).
    static func answer(_ question: String) async throws -> String {
        let response = try await makeSession().respond(to: question, options: options)
        return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Errors

    private static var tooMuchText: String { String(localized: "That question pulled in more of your log than I can read at once. Try narrowing it to one vehicle or period.") }
    private static var refusedText: String { String(localized: "Sorry, I can't help with that one. Try asking about your fuel, charging or service history.") }
    private static var busyText: String { String(localized: "Apple Intelligence is busy right now. Please try again in a moment.") }
    private static var languageText: String { String(localized: "Apple Intelligence doesn't support that language yet.") }

    static func message(for error: Error) -> String {
        // iOS 27 throws a type of its own; iOS 26 only knows the older one.
        if #available(iOS 27.0, *), let failure = error as? LanguageModelError {
            switch failure {
            case .contextSizeExceeded: return tooMuchText
            case .guardrailViolation, .refusal: return refusedText
            case .rateLimited: return busyText
            case .unsupportedLanguageOrLocale: return languageText
            default: break
            }
        }
        #if !targetEnvironment(macCatalyst)
        if let generation = error as? LanguageModelSession.GenerationError {
            switch generation {
            case .exceededContextWindowSize: return tooMuchText
            case .guardrailViolation, .refusal: return refusedText
            case .rateLimited: return busyText
            case .unsupportedLanguageOrLocale: return languageText
            default: break
            }
        }
        #endif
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
        let context = try FuelLogContainer.viewContext()
        let vehicles = try context.fetch(Vehicle.self)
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
//
// Five broad tools rather than one per question: the on-device model has a
// small context window (TN3193), so each tool takes filters and returns a
// compact text block. Everything the app stores is reachable from here.

@available(iOS 26.0, *)
private enum ToolText {
    static func money(_ value: Double, _ currency: String) -> String { value.formatted(.currency(code: currency)) }
    static func qty(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1))) }
    static func day(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }
    static func month(_ date: Date) -> String { date.formatted(.dateTime.year().month(.abbreviated)) }

    /// Fill-ups, charges and services for a vehicle inside an optional window.
    static func entries(of vehicle: Vehicle, in interval: DateInterval?) -> (fillUps: [FillUp], services: [ServiceRecord]) {
        func inside(_ date: Date) -> Bool { interval?.containsExclusive(date) ?? true }
        return ((vehicle.fillUps ?? []).filter { inside($0.date) }, (vehicle.services ?? []).filter { inside($0.date) })
    }
}

// MARK: Vehicles

@available(iOS 26.0, *)
struct VehiclesTool: Tool {
    let name = "vehicles"
    let description = "Every detail of the person's vehicles: make, model, year, fuel type, units, currency, VIN, tank or battery size, purchase info, odometer, lifetime totals and counts, average economy, each maintenance schedule with what is due, and AdBlue status."

    @Generable
    struct Arguments {
        @Guide(description: "Vehicle name as the person said it, or empty for every vehicle.")
        var vehicle: String
    }

    func call(arguments: Arguments) async throws -> String {
        try await MainActor.run {
            let garage = try AssistantGarage.load()
            guard !garage.vehicles.isEmpty else { return AssistantGarage.emptyGarage }
            let needle = arguments.vehicle.trimmingCharacters(in: .whitespacesAndNewlines)
            let targets = needle.isEmpty ? garage.vehicles : [garage.vehicle(named: needle)].compactMap { $0 }
            let archived = (try? FuelLogContainer.viewContext().fetch(Vehicle.self).filter(\.isArchived).count) ?? 0
            var blocks = targets.map { describe($0, isShown: $0.id == garage.selected?.id) }
            if archived > 0 { blocks.append("Plus \(archived) archived vehicle(s) not shown.") }
            return blocks.joined(separator: "\n\n")
        }
    }

    @MainActor
    private func describe(_ v: Vehicle, isShown: Bool) -> String {
        let cur = v.currencyRaw
        let dist = v.odometerUnit.displayName.lowercased()
        var lines: [String] = []
        let badge = [v.year.map(String.init), v.make, v.model].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        lines.append("\(v.name)\(badge.isEmpty ? "" : " (\(badge))")\(isShown ? ", currently shown on the dashboard" : ""): \(v.fuelType.displayName); fuel unit \(v.fuelUnit.displayName.lowercased()); distance in \(dist); economy in \(v.efficiencyUnit.displayName); currency \(cur).")
        var facts: [String] = []
        if let plate = v.licensePlate, !plate.isEmpty { facts.append("license plate \(plate)") }
        if let vin = v.vin, !vin.isEmpty { facts.append("VIN \(vin)") }
        if let tank = v.tankCapacity { facts.append(v.fuelType == .electric ? "battery \(ToolText.qty(tank)) kWh" : "tank \(ToolText.qty(tank)) \(v.fuelUnit.displayName.lowercased())") }
        if let battery = v.batteryCapacity { facts.append("battery \(ToolText.qty(battery)) kWh") }
        if let date = v.purchaseDate { facts.append("bought \(ToolText.day(date))") }
        if let price = v.purchasePrice { facts.append("purchase price \(ToolText.money(price, cur))") }
        if let value = v.currentValue { facts.append("current value \(ToolText.money(value, cur))") }
        if !facts.isEmpty { lines.append("Details: " + facts.joined(separator: "; ") + ".") }
        let year = ReportPeriod.thisYear.dateInterval()
        let costs = OwnershipCost(vehicle: v, interval: year, includesServices: ServiceLogging.isEnabled)
        if !(v.expenses ?? []).isEmpty {
            let parts = costs.items.map { "\($0.kind.title) \(ToolText.money($0.amount, cur))" }.joined(separator: ", ")
            lines.append("Total cost this year: \(ToolText.money(costs.total, cur)) (\(parts)).")
        }
        for budget in v.budgetProgresses() {
            let scope = budget.kind == .fuel ? "fuel" : "charging"
            let counts = budget.kind == .fuel ? "fuel fill-ups only" : "charging sessions only"
            lines.append("Monthly \(scope) budget \(ToolText.money(budget.budget, cur)): \(ToolText.money(budget.spent, cur)) spent so far this month, \(ToolText.money(abs(budget.remaining), cur)) \(budget.isOver ? "over" : "left") (\(counts), services excluded).")
        }
        lines.append(VehicleFacts.odometerText(for: v).map { "Odometer \($0); \(Int(v.totalDistanceLogged).formatted()) \(dist) tracked in the app." } ?? "No odometer reading logged.")
        let all = FuelSpendSummary(vehicle: v, interval: nil)
        let services = v.services ?? []
        lines.append("Lifetime: \(all.fillUpCount) fill-ups (\(ToolText.qty(all.fuelVolume)) \(v.fuelUnit.displayName.lowercased()), \(ToolText.money(all.fuelCost, cur))), \(all.chargeCount) charges (\(ToolText.qty(all.energyKWh)) kWh, \(ToolText.money(all.chargeCost, cur))), \(services.count) services (\(ToolText.money(v.totalServiceCost, cur))); total \(ToolText.money(all.totalCost + v.totalServiceCost, cur)).")
        lines.append(VehicleFacts.efficiencyText(for: v).map { "Average economy \($0) over full-tank fill-ups." } ?? "Not enough full-tank fill-ups to measure economy.")
        if let first = (v.fillUps ?? []).map(\.date).min(), let last = VehicleFacts.lastEntry(for: v) {
            lines.append("Log runs from \(ToolText.day(first)) to \(ToolText.day(last.date)).")
        }
        let statuses = v.maintenanceStatuses
        if statuses.isEmpty {
            lines.append("No maintenance schedules.")
        } else {
            let items = statuses.map { status -> String in
                var text = "\(status.schedule.name) (\(status.schedule.intervalDescription(odometerUnit: v.odometerUnit).lowercased()))"
                if status.isDue { text += ": due now" }
                else {
                    var parts: [String] = []
                    if let remaining = status.remainingDistance { parts.append("\(Int(remaining).formatted()) \(dist) left") }
                    if let due = status.dueDate { parts.append("due by \(ToolText.day(due))") }
                    text += parts.isEmpty ? "" : ": " + parts.joined(separator: ", ")
                }
                if let base = status.baseline { text += "; last done \(ToolText.day(base.date)) at \(Int(base.odometer).formatted()) \(dist)" }
                return text
            }
            lines.append("Maintenance: " + items.joined(separator: " | ") + ".")
        }
        if v.usesAdBlue {
            let insights = AdBlueInsights(vehicle: v)
            var text = "AdBlue/DEF: \(insights.topUps) top-ups, \(ToolText.qty(insights.totalVolume)) \(v.fuelUnit.displayName.lowercased()), \(ToolText.money(insights.totalCost, cur))"
            if let per = insights.consumptionPer1000 { text += "; uses \(ToolText.qty(per)) per 1,000 \(dist)" }
            if let left = insights.remainingVolume { text += "; about \(ToolText.qty(left)) left in the tank" }
            if let capacity = v.adBlueCapacity { text += "; tank \(ToolText.qty(capacity))" }
            lines.append(text + ".")
        }
        return lines.joined(separator: " ")
    }
}

// MARK: Logs

@available(iOS 26.0, *)
struct LogsTool: Tool {
    let name = "logs"
    let description = "Fill-ups, EV charges and service records with filters (vehicle, kind, period or month/year, station, service type, sort, limit). Returns totals for everything that matched, then the individual entries with date, odometer, amount, price, cost, station, notes and per-fill economy."

    @Generable
    enum Kind: String { case all, fuel, charge, service }

    @Generable
    enum Period: String { case any, thisMonth, lastMonth, last30Days, thisYear, lastYear }

    @Generable
    enum Sort: String { case newest, oldest, highestCost, lowestCost, largestVolume, highestPrice, lowestPrice, bestEconomy, worstEconomy, longestGap }

    @Generable
    struct Arguments {
        @Guide(description: "Vehicle name as the person said it, or empty for the vehicle currently shown.")
        var vehicle: String
        @Guide(description: "fuel = liquid fill-ups, charge = EV charging sessions, service = maintenance and AdBlue records, all = everything.")
        var kind: Kind
        @Guide(description: "Named period, or any when a specific month/year is given or no time limit applies.")
        var period: Period
        @Guide(description: "Month 1-12 to restrict to that month, otherwise 0.", .range(0...12))
        var month: Int
        @Guide(description: "Four-digit year to restrict to, otherwise 0.")
        var year: Int
        @Guide(description: "Only when the person names a station or place: part of its name. Otherwise leave it out.")
        var station: String?
        @Guide(description: "Only when the person names a kind of service (oil, tires, brakes, battery, AdBlue...). Otherwise leave it out.")
        var serviceType: String?
        @Guide(description: "Order of the entries returned.")
        var sort: Sort
        @Guide(description: "How many entries to list in detail; totals always cover every match.", .range(1...20))
        var limit: Int
    }

    func call(arguments: Arguments) async throws -> String {
        try await MainActor.run {
            let garage = try AssistantGarage.load()
            guard let v = garage.vehicle(named: arguments.vehicle) else { return AssistantGarage.emptyGarage }
            let cur = v.currencyRaw
            let dist = v.odometerUnit.displayName.lowercased()
            let unit = v.fuelUnit.displayName.lowercased()
            let interval: DateInterval?
            if arguments.month > 0 || arguments.year > 0 {
                interval = ReportWindow.resolve(period: .allTime, month: arguments.month, year: arguments.year).interval
            } else {
                interval = ReportPeriod(rawValue: arguments.period.rawValue)?.dateInterval()
            }
            var (fills, services) = ToolText.entries(of: v, in: interval)
            switch arguments.kind {
            case .fuel: fills = fills.filter { $0.unit != .kwh }; services = []
            case .charge: fills = fills.filter { $0.unit == .kwh }; services = []
            case .service: fills = []
            case .all: break
            }
            // Text filters are lenient: a filter that matches nothing is dropped
            // and reported, because the model sometimes fills them with words
            // from the question ("most expensive") rather than a real name.
            var notes: [String] = []
            let station = (arguments.station ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !station.isEmpty {
                let f2 = fills.filter { $0.location?.name.localizedCaseInsensitiveContains(station) ?? false }
                let s2 = services.filter { $0.location?.name.localizedCaseInsensitiveContains(station) ?? false }
                if f2.isEmpty && s2.isEmpty { notes.append("No station named like '\(station)'; showing all stations.") } else { fills = f2; services = s2 }
            }
            let type = (arguments.serviceType ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !type.isEmpty, !services.isEmpty {
                let s2 = services.filter { $0.type.displayName.localizedCaseInsensitiveContains(type) || $0.notes.localizedCaseInsensitiveContains(type) }
                if s2.isEmpty { notes.append("No service type like '\(type)'; showing all services.") } else { services = s2 }
            }
            guard !fills.isEmpty || !services.isEmpty else {
                return "Nothing logged for \(v.name)" + (interval.map { " between \(ToolText.day($0.start)) and \(ToolText.day($0.end))" } ?? "") + " of that kind."
            }

            // Totals over every match.
            let economies = v.segmentEfficiencies()
            let fuel = fills.filter { $0.unit != .kwh }, charges = fills.filter { $0.unit == .kwh }
            var totals: [String] = notes + ["Matched \(fills.count + services.count) entries for \(v.name)" + (interval.map { " between \(ToolText.day($0.start)) and \(ToolText.day($0.end))" } ?? "") + "."]
            if !fuel.isEmpty {
                let cost = fuel.map(\.totalCost).reduce(0, +), volume = fuel.map(\.volume).reduce(0, +)
                let avgPrice = volume > 0 ? cost / volume : 0
                var text = "Fuel: \(fuel.count) fill-ups, \(ToolText.qty(volume)) \(unit), \(ToolText.money(cost, cur)), average \(avgPrice.formatted(.currency(code: cur).precision(.fractionLength(2...3)))) per \(unit)"
                let measured = fuel.compactMap { economies[$0.id] }
                if !measured.isEmpty { text += ", average measured economy \((measured.reduce(0, +) / Double(measured.count)).formatted(.number.precision(.fractionLength(1)))) \(v.efficiencyUnit.displayName)" }
                let odos = fuel.compactMap(\.odometer)
                if let lo = odos.min(), let hi = odos.max(), hi > lo { text += ", \(Int(hi - lo).formatted()) \(dist) between first and last" }
                totals.append(text + ".")
            }
            if !charges.isEmpty {
                let cost = charges.map(\.totalCost).reduce(0, +), energy = charges.map(\.volume).reduce(0, +)
                totals.append("Charging: \(charges.count) sessions, \(ToolText.qty(energy)) kWh, \(ToolText.money(cost, cur))" + (energy > 0 ? ", average \((cost / energy).formatted(.currency(code: cur).precision(.fractionLength(2...3)))) per kWh" : "") + ".")
            }
            if !services.isEmpty {
                totals.append("Services: \(services.count), \(ToolText.money(services.map(\.cost).reduce(0, +), cur)).")
            }

            // Individual entries.
            enum Row { case fill(FillUp), service(ServiceRecord) }
            var rows: [Row] = fills.map(Row.fill) + services.map(Row.service)
            func date(_ r: Row) -> Date { switch r { case .fill(let f): return f.date; case .service(let s): return s.date } }
            func cost(_ r: Row) -> Double { switch r { case .fill(let f): return f.totalCost; case .service(let s): return s.cost } }
            func volume(_ r: Row) -> Double { if case .fill(let f) = r { return f.volume }; return 0 }
            func price(_ r: Row) -> Double { if case .fill(let f) = r { return f.pricePerUnit }; return 0 }
            func economy(_ r: Row) -> Double? { if case .fill(let f) = r { return economies[f.id] }; return nil }
            switch arguments.sort {
            case .newest: rows.sort { date($0) > date($1) }
            case .oldest: rows.sort { date($0) < date($1) }
            case .highestCost: rows.sort { cost($0) > cost($1) }
            case .lowestCost: rows.sort { cost($0) < cost($1) }
            case .largestVolume: rows.sort { volume($0) > volume($1) }
            case .highestPrice: rows.sort { price($0) > price($1) }
            case .lowestPrice: rows = rows.filter { price($0) > 0 }.sorted { price($0) < price($1) }
            case .bestEconomy: rows = rows.filter { economy($0) != nil }.sorted { economy($0)! > economy($1)! }
            case .worstEconomy: rows = rows.filter { economy($0) != nil }.sorted { economy($0)! < economy($1)! }
            case .longestGap:
                // Gap in days since the previous entry of the same vehicle.
                let sorted = rows.sorted { date($0) < date($1) }
                var gaps: [(Row, Int)] = []
                for (i, r) in sorted.enumerated() where i > 0 {
                    gaps.append((r, Calendar.current.dateComponents([.day], from: date(sorted[i - 1]), to: date(r)).day ?? 0))
                }
                rows = gaps.sorted { $0.1 > $1.1 }.map(\.0)
            }
            let lines = rows.prefix(arguments.limit).map { row -> String in
                switch row {
                case .fill(let f):
                    let isCharge = f.unit == .kwh
                    var line = "\(ToolText.day(f.date)): \(isCharge ? "charge" : "fill-up"), \(ToolText.qty(f.volume)) \(isCharge ? "kWh" : unit) at \(f.pricePerUnit.formatted(.currency(code: cur).precision(.fractionLength(2...3)))) each, total \(ToolText.money(f.totalCost, cur))"
                    if let o = f.odometer { line += ", odometer \(Int(o).formatted()) \(dist)" }
                    if let place = f.location?.name, !place.isEmpty { line += ", at \(place)" }
                    if let grade = f.effectiveGradeName, !isCharge { line += ", \(grade)" }
                    if isCharge, let charger = f.chargerType { line += ", \(charger.displayName)" }
                    if isCharge, let start = f.startSoC, let end = f.endSoC { line += ", \(Int(start))%→\(Int(end))%" }
                    if isCharge, let minutes = f.durationMinutes { line += ", \(FillUp.durationText(minutes: minutes))" }
                    if !f.isFullTank && !isCharge { line += ", partial fill" }
                    if let e = economies[f.id] { line += ", economy \(e.formatted(.number.precision(.fractionLength(1)))) \(v.efficiencyUnit.displayName)" }
                    if !f.notes.isEmpty { line += ", notes: \(f.notes)" }
                    return line
                case .service(let s):
                    var line = "\(ToolText.day(s.date)): service, \(s.type.displayName), \(ToolText.money(s.cost, cur)), odometer \(Int(s.odometer).formatted()) \(dist)"
                    if let vol = s.volume { line += ", \(ToolText.qty(vol)) \(unit)" }
                    if let place = s.location?.name, !place.isEmpty { line += ", at \(place)" }
                    if !s.notes.isEmpty { line += ", notes: \(s.notes)" }
                    return line
                }
            }
            return totals.joined(separator: " ") + "\nEntries (\(arguments.sort.rawValue), showing \(lines.count) of \(rows.count)):\n" + lines.joined(separator: "\n")
        }
    }
}

// MARK: Trips

@available(iOS 26.0, *)
struct TripsTool: Tool {
    let name = "trips"
    let description = "The person's logged trips (named journeys): dates, distance, category, what was spent on fuel and services during the trip, and trip fuel economy. Sort by newest, longest or most expensive, optionally within a month or year."

    @Generable
    enum Sort: String { case newest, longest, mostExpensive }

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
            let context = try FuelLogContainer.viewContext()
            let allTrips = try context.fetch(Trip.self)
            var trips = allTrips
            let needle = arguments.vehicle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !needle.isEmpty, let vehicle = garage.vehicle(named: needle) {
                trips = trips.filter { $0.vehicle?.id == vehicle.id }
            }
            if arguments.month > 0 || arguments.year > 0, let interval = ReportWindow.resolve(period: .allTime, month: arguments.month, year: arguments.year).interval {
                trips = trips.filter { $0.endDate >= interval.start && $0.startDate < interval.end }
            }
            guard !trips.isEmpty else {
                return allTrips.isEmpty ? "No trips are logged for any vehicle (the Trips screen is empty)." : "No trips matched; \(allTrips.count) trips exist in total."
            }

            // Same relevance rule as the trip screen: the vehicle's fill-ups and
            // services between the trip's dates (and odometer range when set).
            let fillUps = try context.fetch(FillUp.self)
            let services = try context.fetch(ServiceRecord.self)
            struct TripFacts { var cost = 0.0; var fuelVolume = 0.0; var odometers: [Double] = []; var dates: [Date] = []; var entries = 0 }
            func facts(of trip: Trip) -> TripFacts {
                var f = TripFacts()
                for fill in fillUps where trip.vehicle == nil || fill.vehicle?.id == trip.vehicle?.id {
                    guard fill.date >= trip.startDate, fill.date <= trip.endDate else { continue }
                    if let s = trip.startOdometer, let e = trip.endOdometer, let o = fill.odometer, !(o >= s && o <= e) { continue }
                    f.cost += fill.totalCost; f.fuelVolume += fill.volume(in: fill.vehicle?.fuelUnit ?? fill.unit); f.entries += 1; f.dates.append(fill.date)
                    if let o = fill.odometer { f.odometers.append(o) }
                }
                for service in services where trip.vehicle == nil || service.vehicle?.id == trip.vehicle?.id {
                    guard service.date >= trip.startDate, service.date <= trip.endDate else { continue }
                    if let s = trip.startOdometer, let e = trip.endOdometer, !(service.odometer >= s && service.odometer <= e) { continue }
                    f.cost += service.cost; f.entries += 1; f.odometers.append(service.odometer); f.dates.append(service.date)
                }
                return f
            }
            let all = Dictionary(uniqueKeysWithValues: trips.map { ($0.id, facts(of: $0)) })
            // Distance: the trip's own odometer span, else the span of the
            // readings logged inside it (same rule as the Trips screen).
            func distance(of trip: Trip) -> Double? {
                if let d = trip.distance { return d }
                guard let f = all[trip.id], let lo = f.odometers.min(), let hi = f.odometers.max(), hi > lo else { return nil }
                return hi - lo
            }
            switch arguments.sort {
            case .newest: trips.sort { $0.startDate > $1.startDate }
            case .longest: trips.sort { (distance(of: $0) ?? -1) > (distance(of: $1) ?? -1) }
            case .mostExpensive: trips.sort { (all[$0.id]?.cost ?? 0) > (all[$1.id]?.cost ?? 0) }
            }
            // Short labeled lines per trip: the on-device model misreads long
            // comma-joined sentences (it turned "74,350 miles ... 2024 to 2026"
            // into "4,000 miles in December 2024").
            let blocks = trips.prefix(arguments.limit).map { trip -> String in
                let vehicle = trip.vehicle
                let currency = vehicle?.currencyRaw ?? "USD"
                let distanceUnit = vehicle?.odometerUnit.displayName.lowercased() ?? "distance"
                // "Since Day One" trips are open-ended (distant past to distant
                // future); describe them by the entries they actually cover.
                let isOpenEnded = trip.startDate == .distantPast || trip.endDate == .distantFuture
                let logged = all[trip.id]?.dates ?? []
                let from = trip.startDate == .distantPast ? logged.min() : trip.startDate
                let to = trip.endDate == .distantFuture ? nil : trip.endDate
                var lines = ["Trip: \(trip.name.isEmpty ? "Unnamed trip" : trip.name)" + (isOpenEnded ? " (an all-time trip that covers the whole log and is still ongoing)" : "")]
                if let vehicle { lines.append("Vehicle: \(vehicle.name)") }
                if let from {
                    lines.append("From: \(ToolText.day(from))" + (trip.startDate == .distantPast ? " (first logged entry)" : ""))
                } else {
                    lines.append("From: nothing logged yet")
                }
                lines.append(to.map { "To: \(ToolText.day($0))" } ?? "To: present, still ongoing")
                if let from {
                    let end = to ?? .now
                    let days = max(1, (Calendar.current.dateComponents([.day], from: from, to: end).day ?? 0) + 1)
                    lines.append("Duration: \(days) days" + (to == nil ? " so far" : ""))
                }
                if let distance = distance(of: trip) {
                    lines.append("Distance: \(Int(distance).formatted()) \(distanceUnit)" + (trip.distance == nil ? " (from the odometer readings logged during the trip)" : ""))
                } else {
                    lines.append("Distance: unknown, no odometer readings")
                }
                if let category = trip.category?.name, !category.isEmpty { lines.append("Category: \(category)") }
                if let f = all[trip.id] {
                    lines.append("Spent during the trip: \(ToolText.money(f.cost, currency)) over \(f.entries) entries")
                    if let vehicle, let distance = distance(of: trip), distance > 0, f.fuelVolume > 0 {
                        let efficiency = EfficiencyConverter.convert(distance: distance, odometerUnit: vehicle.odometerUnit, volume: f.fuelVolume, fuelUnit: vehicle.fuelUnit, to: vehicle.efficiencyUnit)
                        lines.append("Trip economy: \(efficiency.formatted(.number.precision(.fractionLength(1)))) \(vehicle.efficiencyUnit.displayName)")
                    }
                }
                return lines.joined(separator: "\n")
            }
            return "Trips sorted \(arguments.sort.rawValue), \(trips.count) matched of \(allTrips.count) total:\n\n" + blocks.joined(separator: "\n\n")
        }
    }
}

// MARK: Stats

@available(iOS 26.0, *)
struct StatsTool: Tool {
    let name = "stats"
    let description = "Trends and rankings for a vehicle: spend, fuel economy, price per unit or distance month by month; station rankings by visits, spend and price; yearly totals; cost per distance."

    @Generable
    enum Metric: String { case spendByMonth, economyByMonth, priceByMonth, distanceByMonth, stations, yearly, costPerDistance }

    @Generable
    struct Arguments {
        @Guide(description: "Vehicle name as the person said it, or empty for the vehicle currently shown.")
        var vehicle: String
        @Guide(description: "Which breakdown to return.")
        var metric: Metric
        @Guide(description: "How many months back to cover for the monthly metrics.", .range(1...36))
        var monthsBack: Int
    }

    func call(arguments: Arguments) async throws -> String {
        try await MainActor.run {
            let garage = try AssistantGarage.load()
            guard let v = garage.vehicle(named: arguments.vehicle) else { return AssistantGarage.emptyGarage }
            let cur = v.currencyRaw, dist = v.odometerUnit.displayName.lowercased(), unit = v.fuelUnit.displayName.lowercased()
            let calendar = Calendar.current
            let fills = (v.fillUps ?? []).sorted(by: FillUp.isEarlier)
            let services = v.services ?? []
            let economies = v.segmentEfficiencies()

            func monthStarts() -> [Date] {
                guard let thisMonth = calendar.dateInterval(of: .month, for: .now)?.start else { return [] }
                return (0..<arguments.monthsBack).compactMap { calendar.date(byAdding: .month, value: -$0, to: thisMonth) }.reversed()
            }
            func inMonth(_ start: Date) -> ([FillUp], [ServiceRecord]) {
                guard let interval = calendar.dateInterval(of: .month, for: start) else { return ([], []) }
                return (fills.filter { interval.containsExclusive($0.date) }, services.filter { interval.containsExclusive($0.date) })
            }

            switch arguments.metric {
            case .spendByMonth:
                // The model is poor at sorting, so the ranking is pre-computed.
                var fuelByMonth: [(Date, Double)] = [], totalByMonth: [(Date, Double)] = []
                let rows = monthStarts().map { start -> String in
                    let (f, s) = inMonth(start)
                    let fuel = f.filter { $0.unit != .kwh }, charge = f.filter { $0.unit == .kwh }
                    let fuelCost = fuel.map(\.totalCost).reduce(0, +)
                    let total = f.map(\.totalCost).reduce(0, +) + s.map(\.cost).reduce(0, +)
                    fuelByMonth.append((start, fuelCost)); totalByMonth.append((start, total))
                    return "\(ToolText.month(start)): total \(ToolText.money(total, cur)) = fuel \(ToolText.money(fuelCost, cur)) (\(fuel.count) fill-ups, \(ToolText.qty(fuel.map(\.volume).reduce(0, +))) \(unit)) + charging \(ToolText.money(charge.map(\.totalCost).reduce(0, +), cur)) (\(charge.count)) + services \(ToolText.money(s.map(\.cost).reduce(0, +), cur)) (\(s.count))"
                }
                let rankedFuel = fuelByMonth.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.map { "\(ToolText.month($0.0)) \(ToolText.money($0.1, cur))" }
                let rankedTotal = totalByMonth.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.map { "\(ToolText.month($0.0)) \(ToolText.money($0.1, cur))" }
                let sum = totalByMonth.map(\.1).reduce(0, +)
                return "Spend by month for \(v.name) (chronological):\n" + rows.joined(separator: "\n")
                    + "\nRanked by fuel spend, highest first: " + (rankedFuel.isEmpty ? "none" : rankedFuel.joined(separator: "; "))
                    + "\nRanked by total spend, highest first: " + (rankedTotal.isEmpty ? "none" : rankedTotal.joined(separator: "; "))
                    + "\nSum of these months: \(ToolText.money(sum, cur))."
            case .economyByMonth:
                let rows = monthStarts().map { start -> String in
                    let measured = inMonth(start).0.compactMap { economies[$0.id] }
                    return measured.isEmpty ? "\(ToolText.month(start)): no full-tank measurement" : "\(ToolText.month(start)): \((measured.reduce(0, +) / Double(measured.count)).formatted(.number.precision(.fractionLength(1)))) \(v.efficiencyUnit.displayName) over \(measured.count) fill-ups (best \(measured.max()!.formatted(.number.precision(.fractionLength(1)))), worst \(measured.min()!.formatted(.number.precision(.fractionLength(1)))))"
                }
                let ranked = monthStarts().compactMap { start -> (Date, Double)? in
                    let m = inMonth(start).0.compactMap { economies[$0.id] }
                    return m.isEmpty ? nil : (start, m.reduce(0, +) / Double(m.count))
                }.sorted { $0.1 > $1.1 }.map { "\(ToolText.month($0.0)) \($0.1.formatted(.number.precision(.fractionLength(1))))" }
                return "Economy by month for \(v.name) (chronological):\n" + rows.joined(separator: "\n") + "\nRanked best to worst: " + (ranked.isEmpty ? "none" : ranked.joined(separator: "; "))
            case .priceByMonth:
                let rows = monthStarts().map { start -> String in
                    let fuel = inMonth(start).0.filter { $0.unit != .kwh }
                    guard !fuel.isEmpty else { return "\(ToolText.month(start)): no fill-ups" }
                    let prices = fuel.map { $0.pricePerUnit(in: v.fuelUnit) }
                    let volume = fuel.map(\.volume).reduce(0, +)
                    let weighted = volume > 0 ? fuel.map(\.totalCost).reduce(0, +) / volume : prices.reduce(0, +) / Double(prices.count)
                    return "\(ToolText.month(start)): average \(weighted.formatted(.currency(code: cur).precision(.fractionLength(2...3)))) per \(unit), lowest \(prices.min()!.formatted(.currency(code: cur).precision(.fractionLength(2...3)))), highest \(prices.max()!.formatted(.currency(code: cur).precision(.fractionLength(2...3))))"
                }
                let ranked = monthStarts().compactMap { start -> (Date, Double)? in
                    let fuel = inMonth(start).0.filter { $0.unit != .kwh }
                    let volume = fuel.map(\.volume).reduce(0, +)
                    return volume > 0 ? (start, fuel.map(\.totalCost).reduce(0, +) / volume) : nil
                }.sorted { $0.1 > $1.1 }.map { "\(ToolText.month($0.0)) \($0.1.formatted(.currency(code: cur).precision(.fractionLength(2...3))))" }
                return "Price per \(unit) by month for \(v.name) (chronological):\n" + rows.joined(separator: "\n") + "\nRanked most to least expensive: " + (ranked.isEmpty ? "none" : ranked.joined(separator: "; "))
            case .distanceByMonth:
                let rows = monthStarts().map { start -> String in
                    let (f, s) = inMonth(start)
                    let odos = f.compactMap(\.odometer) + s.map(\.odometer)
                    guard let lo = odos.min(), let hi = odos.max(), hi > lo else { return "\(ToolText.month(start)): not enough odometer readings" }
                    return "\(ToolText.month(start)): about \(Int(hi - lo).formatted()) \(dist) between first and last reading"
                }
                let ranked = monthStarts().compactMap { start -> (Date, Double)? in
                    let (f, sv) = inMonth(start)
                    let odos = f.compactMap(\.odometer) + sv.map(\.odometer)
                    guard let lo = odos.min(), let hi = odos.max(), hi > lo else { return nil }
                    return (start, hi - lo)
                }.sorted { $0.1 > $1.1 }.map { "\(ToolText.month($0.0)) \(Int($0.1).formatted()) \(dist)" }
                return "Distance by month for \(v.name) (between the month's first and last odometer readings, chronological):\n" + rows.joined(separator: "\n") + "\nRanked most to least driven: " + (ranked.isEmpty ? "none" : ranked.joined(separator: "; "))
            case .stations:
                var groups: [String: [FillUp]] = [:]
                for f in fills { groups[f.location?.name.isEmpty == false ? f.location!.name : "Unknown station", default: []].append(f) }
                let rows = groups.sorted { $0.value.count > $1.value.count }.prefix(15).map { name, list -> String in
                    let volume = list.map(\.volume).reduce(0, +), cost = list.map(\.totalCost).reduce(0, +)
                    let last = list.map(\.date).max()!
                    return "\(name): \(list.count) visits, \(ToolText.money(cost, cur)) total, average \((volume > 0 ? cost / volume : 0).formatted(.currency(code: cur).precision(.fractionLength(2...3)))) per unit, last visit \(ToolText.day(last))"
                }
                return rows.isEmpty ? "No fill-ups logged for \(v.name)." : "Stations for \(v.name) by visits:\n" + rows.joined(separator: "\n")
            case .yearly:
                let years = Set(fills.map { calendar.component(.year, from: $0.date) } + services.map { calendar.component(.year, from: $0.date) }).sorted()
                let rows = years.map { year -> String in
                    let f = fills.filter { calendar.component(.year, from: $0.date) == year }
                    let s = services.filter { calendar.component(.year, from: $0.date) == year }
                    let fuel = f.filter { $0.unit != .kwh }
                    let odos = f.compactMap(\.odometer) + s.map(\.odometer)
                    let distance = (odos.max() ?? 0) - (odos.min() ?? 0)
                    return "\(year): \(fuel.count) fill-ups, \(ToolText.qty(fuel.map(\.volume).reduce(0, +))) \(unit), fuel \(ToolText.money(fuel.map(\.totalCost).reduce(0, +), cur)), charging \(ToolText.money(f.filter { $0.unit == .kwh }.map(\.totalCost).reduce(0, +), cur)), services \(ToolText.money(s.map(\.cost).reduce(0, +), cur))" + (distance > 0 ? ", about \(Int(distance).formatted()) \(dist)" : "")
                }
                return rows.isEmpty ? "Nothing logged for \(v.name)." : "Yearly totals for \(v.name):\n" + rows.joined(separator: "\n")
            case .costPerDistance:
                let all = FuelSpendSummary(vehicle: v, interval: nil)
                let distance = v.totalDistanceLogged
                guard distance > 0 else { return "Not enough odometer readings for \(v.name) to work out cost per \(dist)." }
                let energy = all.totalCost / distance, everything = (all.totalCost + v.totalServiceCost) / distance
                return "\(v.name): \(ToolText.money(energy * 100, cur)) of fuel and charging per 100 \(dist) (\(ToolText.money(energy, cur)) per \(dist)); \(ToolText.money(everything * 100, cur)) per 100 \(dist) including services, over \(Int(distance).formatted()) \(dist) tracked."
            }
        }
    }
}

// MARK: App info

@available(iOS 26.0, *)
struct AppInfoTool: Tool {
    let name = "appInfo"
    let description = "Home charging rate plans, shared borrower links and pending borrower fill-ups awaiting review, the charging session running right now, and the app version with what is new."

    @Generable
    enum Topic: String { case all, ratePlans, sharing, charging, whatsNew }

    @Generable
    struct Arguments {
        @Guide(description: "Which area to describe, or all.")
        var topic: Topic
    }

    func call(arguments: Arguments) async throws -> String {
        try await MainActor.run {
            var blocks: [String] = []
            let garage = try? AssistantGarage.load()
            if arguments.topic == .all || arguments.topic == .ratePlans {
                let plans = RatePlanStore.load()
                if plans.isEmpty { blocks.append("No home charging rate plans.") }
                else {
                    let lines = plans.map { plan -> String in
                        var text = "\(plan.name): \(plan.summary)"
                        if plan.kind == .timeOfUse { text += ", off-peak \(RatePlan.timeText(minute: plan.offPeakStartMinute))–\(RatePlan.timeText(minute: plan.offPeakEndMinute))" + (plan.weekendsAllOffPeak ? " and all weekend" : "") }
                        if let s = plan.seasonStartMonth, let e = plan.seasonEndMonth { text += ", months \(s)–\(e) only" }
                        let defaults = (garage?.vehicles ?? []).filter { plan.isDefault(for: $0.id) }.map(\.name)
                        if !defaults.isEmpty { text += ", default for \(defaults.joined(separator: ", "))" }
                        return text
                    }
                    blocks.append("Rate plans:\n" + lines.joined(separator: "\n"))
                }
            }
            if arguments.topic == .all || arguments.topic == .sharing {
                let context = try FuelLogContainer.viewContext()
                let shares = try context.fetch(ShareToken.self).filter(\.isActive)
                let pending = SharedLoggingImporter.shared.pending
                var text = shares.isEmpty ? "No active share links." : "Active share links: " + shares.map { "\($0.vehicleName.isEmpty ? "vehicle" : $0.vehicleName) (shared \(ToolText.day($0.createdAt)))" }.joined(separator: "; ") + "."
                if !pending.isEmpty {
                    text += " Borrower fill-ups awaiting review: " + pending.map { p in
                        "\(ToolText.day(p.payload.date)) \(ToolText.qty(p.payload.volume)) \(FuelUnit(rawValue: p.payload.unitRaw)?.displayName.lowercased() ?? "units") at \(p.payload.locationName.isEmpty ? "unknown station" : p.payload.locationName)" + (p.payload.loggedBy.map { " by \($0)" } ?? "")
                    }.joined(separator: "; ") + "."
                }
                if let check = SharedLoggingImporter.shared.lastCheck { text += " Last checked \(check.formatted(.relative(presentation: .named)))." }
                blocks.append(text)
            }
            if arguments.topic == .all || arguments.topic == .charging {
                if let session = ChargingSessionCoordinator.shared.activeSession {
                    let estimate = session.estimate()
                    var text = "Charging now: \(session.vehicleName), started \(session.startDate.formatted(date: .omitted, time: .shortened)), \(FillUp.durationText(minutes: estimate.elapsedMinutes)) so far"
                    if let kWh = estimate.kWh { text += ", about \(ToolText.qty(kWh)) kWh" }
                    if let soc = estimate.stateOfCharge { text += ", about \(Int(soc))%" }
                    if let full = estimate.fullDate { text += ", full by \(full.formatted(date: .omitted, time: .shortened))" }
                    blocks.append(text + ".")
                } else if let pending = ChargingSessionCoordinator.shared.pendingLog {
                    blocks.append("A charging session for \(pending.vehicleName) ended and is waiting to be logged.")
                } else {
                    blocks.append("No charging session is running.")
                }
            }
            if arguments.topic == .all || arguments.topic == .whatsNew {
                let version = ReleaseNotes.currentVersion
                if let note = ReleaseNotes.current {
                    blocks.append("Fuel Log version \(version), released \(ToolText.day(note.date)). New in this version: " + note.items.map { "'\($0.title)' (\($0.detail))" }.joined(separator: "; ") + ".")
                } else {
                    blocks.append("Fuel Log version \(version).")
                }
            }
            return blocks.joined(separator: "\n\n")
        }
    }
}
