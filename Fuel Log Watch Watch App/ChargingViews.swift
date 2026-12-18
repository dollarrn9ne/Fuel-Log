//
//  ChargingViews.swift
//  Fuel Log Watch Watch App
//
//  Start a charging session, watch it fill on a ring, then finish and log it.
//  The estimates (kWh, battery level, cost, full time) come from the shared
//  ChargingEstimate, the same maths as the iPhone's Live Activity.
//

import SwiftUI
import CoreData
import WatchKit
import FuelLogShared

// MARK: - Start

struct StartChargingView: View {
    @ObservedObject var vehicle: Vehicle
    @Environment(\.dismiss) private var dismiss
    @State private var store = WatchChargingStore.shared

    @State private var chargerType: ChargerType
    @State private var powerKW: Double
    @State private var batteryLevel: Double = 20
    @State private var pricePerKWh: Double

    init(vehicle: Vehicle) {
        self.vehicle = vehicle
        let lastCharge = (vehicle.fillUps ?? [])
            .filter { $0.unit == .kwh && $0.volume > 0 }
            .max { $0.date < $1.date }
        let type = lastCharge?.chargerType ?? .home
        _chargerType = State(initialValue: type)
        _powerKW = State(initialValue: WatchChargingStore.typicalPowerKW(for: type))
        _pricePerKWh = State(initialValue: ((lastCharge?.pricePerUnit ?? 0.15) * 100).rounded() / 100)
        if let lastEnd = lastCharge?.endSoC {
            // Most people plug in at a similar level; start near the last one.
            _batteryLevel = State(initialValue: max(5, min(90, (lastCharge?.startSoC ?? lastEnd) .rounded())))
        }
    }

    private var hasBattery: Bool { WatchChargingStore.batteryCapacity(of: vehicle) != nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                NavigationLink {
                    ChargerTypePicker(selection: $chargerType)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: chargerType.systemImage)
                            .foregroundStyle(.green)
                            .frame(width: 22)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Charger")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Text(chargerType.displayName)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .modifier(FormRowStyle())
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.plain)

                CrownNumberField(title: "Power", unitLabel: "kW", value: $powerKW, step: 0.1, range: 1...350, fractionDigits: 1)
                if hasBattery {
                    CrownNumberField(title: "Battery Now", unitLabel: "%", value: $batteryLevel, step: 1, range: 0...99, fractionDigits: 0, focusesOnAppear: true)
                }
                CrownNumberField(title: "Price", unitLabel: "/kWh", value: $pricePerKWh, step: 0.01, range: 0...500, fractionDigits: 2)

                if !hasBattery {
                    Text("Add the battery size on iPhone to see the charge level and when it'll be full.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                }

                Button {
                    store.start(
                        vehicle: vehicle,
                        chargerType: chargerType,
                        powerKW: powerKW,
                        startSoC: hasBattery ? batteryLevel : nil,
                        pricePerKWh: pricePerKWh
                    )
                    WKInterfaceDevice.current().play(.start)
                    dismiss()
                } label: {
                    Label("Start", systemImage: "bolt.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(.green)
                .padding(.top, 4)
            }
        }
        .navigationTitle("Start Charging")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: chargerType) { _, type in
            powerKW = WatchChargingStore.typicalPowerKW(for: type)
        }
    }
}

// MARK: - Session

/// The running session, or the finished one waiting to be logged.
struct ChargingSessionView: View {
    @ObservedObject var vehicle: Vehicle
    @Environment(\.dismiss) private var dismiss
    @State private var store = WatchChargingStore.shared
    @State private var confirmsStop = false

    var body: some View {
        if let session = store.active, session.vehicleID == vehicle.id {
            running(session)
        } else if let finished = store.pending, finished.vehicleID == vehicle.id {
            QuickLogView(
                vehicle: vehicle,
                mode: .charge,
                session: finished,
                onSaved: { store.clearPending() },
                onDiscard: { store.clearPending() }
            )
        } else {
            ContentUnavailableView("Not Charging", systemImage: "bolt.slash")
        }
    }

    private func running(_ session: ChargingSession) -> some View {
        ScrollView {
            VStack(spacing: 8) {
                // Estimates move about a percent a minute at home power, so
                // refreshing every 10 s keeps the ring smooth enough.
                TimelineView(.periodic(from: session.startDate, by: 10)) { context in
                    let estimate = session.estimate(at: context.date)
                    VStack(spacing: 6) {
                        ChargeRing(session: session, estimate: estimate)
                        estimateLine(estimate, currency: session.currencyRaw)
                    }
                }

                Button {
                    store.finish()
                    WKInterfaceDevice.current().play(.stop)
                } label: {
                    Text("Finish & Log")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(.green)

                Button("Cancel Session", role: .destructive) {
                    confirmsStop = true
                }
                .buttonStyle(.borderless)
                .font(.footnote)
            }
        }
        .navigationTitle("Charging")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Cancel this session?", isPresented: $confirmsStop, titleVisibility: .visible) {
            Button("Cancel Session", role: .destructive) {
                store.cancel()
                dismiss()
            }
            Button("Keep Charging", role: .cancel) {}
        } message: {
            Text("Nothing is logged.")
        }
    }

    /// "≈ 5.8 kWh · $0.93 · full 9:40 PM"
    private func estimateLine(_ estimate: ChargingEstimate, currency: String) -> some View {
        var parts: [String] = []
        if let kWh = estimate.kWh {
            parts.append("≈ " + kWh.formatted(.number.precision(.fractionLength(1))) + " " + String(localized: "kWh"))
        }
        if let cost = estimate.cost {
            parts.append(cost.formatted(.currency(code: currency)))
        }
        if let full = estimate.fullDate, full > .now {
            parts.append(String(localized: "full \(full.formatted(date: .omitted, time: .shortened))"))
        }
        return Text(parts.joined(separator: " · "))
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .monospacedDigit()
    }
}

/// Battery level on a green ring, with the elapsed time underneath. Without a
/// battery size the ring tracks progress to the full time instead, or stays
/// empty and just shows the timer.
private struct ChargeRing: View {
    let session: ChargingSession
    let estimate: ChargingEstimate

    @ScaledMetric(relativeTo: .title) private var diameter: CGFloat = 110

    private var progress: Double {
        if let soc = estimate.stateOfCharge { return soc / 100 }
        if let full = estimate.fullDate {
            let total = full.timeIntervalSince(session.startDate)
            return total > 0 ? min(1, Date.now.timeIntervalSince(session.startDate) / total) : 0
        }
        return 0
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.green.opacity(0.2), lineWidth: 10)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Color.green, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                if let soc = estimate.stateOfCharge {
                    Text("\(Int(soc.rounded()))%")
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .monospacedDigit()
                }
                Text(session.startDate, style: .timer)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .frame(width: diameter, height: diameter)
        .padding(.top, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Charging")
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: Text {
        let elapsed = Duration.seconds(Date.now.timeIntervalSince(session.startDate))
            .formatted(.units(allowed: [.hours, .minutes], width: .wide))
        if let soc = estimate.stateOfCharge {
            return Text("\(Int(soc.rounded())) percent, \(elapsed)")
        }
        return Text(elapsed)
    }
}
