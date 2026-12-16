import WidgetKit
import SwiftUI
import ActivityKit
import AppIntents
import FuelLogShared

// MARK: - Charging session Live Activity

/// Lock Screen and Dynamic Island UI for an EV charging session: a live
/// elapsed timer, a time-to-full bar (when the power and battery are known),
/// and the app's latest energy / cost estimates. Tapping it opens the app to
/// finish the session.
struct ChargingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ChargingSessionAttributes.self) { context in
            lockScreenView(context)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(context.attributes.session.vehicleName, systemImage: "bolt.car.fill")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        statusText(context)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    elapsedText(context)
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        fullProgress(context)
                        HStack {
                            detailRow(context)
                            Spacer()
                            actionControl(context)
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: "bolt.fill").foregroundStyle(.green)
            } compactTrailing: {
                elapsedText(context)
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .frame(maxWidth: 60)
            } minimal: {
                Image(systemName: "bolt.fill").foregroundStyle(.green)
            }
            .widgetURL(ChargingSessionAttributes.finishURL)
        }
        .configurationDisplayName("Charging Session")
        .description("Shows elapsed time, estimated energy and cost while your vehicle charges.")
    }

    private func lockScreenView(_ context: ActivityViewContext<ChargingSessionAttributes>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(context.attributes.session.vehicleName, systemImage: "bolt.car.fill")
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                elapsedText(context)
                    .font(.headline.weight(.bold))
                    .monospacedDigit()
            }
            fullProgress(context)
            HStack {
                detailRow(context)
                Spacer()
                actionControl(context)
            }
        }
        .padding()
        .widgetURL(ChargingSessionAttributes.finishURL)
    }

    // MARK: Pieces

    /// Stop ends the session right here (a LiveActivityIntent, so the app
    /// is not brought forward); once finished, Log Charge opens the app to
    /// the prefilled charge.
    @ViewBuilder
    private func actionControl(_ context: ActivityViewContext<ChargingSessionAttributes>) -> some View {
        if context.state.isFinished {
            Link(destination: ChargingSessionAttributes.finishURL) {
                pill(Text("Log Charge"), tint: .green)
            }
        } else {
            Button(intent: StopChargingIntent()) {
                pill(Text("Stop"), tint: .red)
            }
            .buttonStyle(.plain)
        }
    }

    private func pill(_ text: Text, tint: Color) -> some View {
        text
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(tint.opacity(0.2), in: Capsule())
    }

    /// Live timer while charging; the final duration once finished.
    @ViewBuilder
    private func elapsedText(_ context: ActivityViewContext<ChargingSessionAttributes>) -> some View {
        let session = context.attributes.session
        if context.state.isFinished {
            Text(FillUp.durationText(minutes: session.estimate().elapsedMinutes))
        } else {
            Text(timerInterval: session.startDate...Date.distantFuture, countsDown: false)
        }
    }

    @ViewBuilder
    private func statusText(_ context: ActivityViewContext<ChargingSessionAttributes>) -> some View {
        if context.state.isFinished {
            Text("Charging finished")
        } else if let soc = context.state.estimatedSoC {
            Text("Charging · about \(Int(soc.rounded()))%")
        } else {
            Text("Charging")
        }
    }

    /// Bar that fills by itself up to the estimated full time.
    @ViewBuilder
    private func fullProgress(_ context: ActivityViewContext<ChargingSessionAttributes>) -> some View {
        let session = context.attributes.session
        if !context.state.isFinished, let full = ChargingEstimate.fullDate(for: session), full > session.startDate, full > .now {
            VStack(alignment: .leading, spacing: 2) {
                ProgressView(timerInterval: session.startDate...full, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(.green)
                Text("Full by \(full, style: .time)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func detailRow(_ context: ActivityViewContext<ChargingSessionAttributes>) -> some View {
        HStack(spacing: 12) {
            if let kWh = context.state.estimatedKWh {
                Label("\(kWh.formatted(.number.precision(.fractionLength(0...1)))) kWh", systemImage: "bolt.fill")
            }
            if let cost = context.state.estimatedCost {
                Label(WidgetFormatting.currency(cost, raw: context.attributes.session.currencyRaw), systemImage: "tag.fill")
            }
            if let charger = context.attributes.session.chargerType {
                Label(charger.displayName, systemImage: charger.systemImage)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
}
