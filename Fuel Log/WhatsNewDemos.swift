//
//  WhatsNewDemos.swift
//  Fuel Log
//
//  Live mini-demos for the What's New cards (requested directly, in place
//  of screenshots or GIFs): small pieces of the real UI running on sample
//  data, so they follow the person's language, light/dark mode and text
//  size. Each loops only while its card is on screen, and holds a single
//  representative frame under Reduce Motion. Decorative: the card's title
//  and detail say the same thing, so the demos are hidden from VoiceOver.
//

import SwiftUI

/// Which demo a release-note item shows in its picture area.
enum WhatsNewDemo {
    case familySharing, watch, budgets, hydrogen, documents, settingsSync
    case interactiveWidgets, carbon, mapPins, languages
}

/// Drives a demo: `step` counts up every `interval` while the card is
/// current and motion is allowed; demos derive their frame from it.
struct WhatsNewDemoView: View {
    let demo: WhatsNewDemo
    let color: Color
    let isCurrent: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = 0

    /// Every demo is laid out at this size and scaled to fit the picture
    /// area, which ranges from about 120 pt (Duo's outer display) upward.
    private static let designSize = CGSize(width: 260, height: 160)

    var body: some View {
        GeometryReader { proxy in
            let scale = min(1.5, min(proxy.size.width / Self.designSize.width, proxy.size.height / Self.designSize.height))
            content
                .frame(width: Self.designSize.width, height: Self.designSize.height)
                .scaleEffect(scale)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .padding(12)
        .accessibilityHidden(true)
        .task(id: isCurrent && !reduceMotion) {
            guard isCurrent, !reduceMotion else { step = reduceMotion ? Self.restingStep(for: demo) : 0; return }
            step = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.6))
                guard !Task.isCancelled else { break }
                withAnimation(.snappy(duration: 0.45)) { step += 1 }
            }
        }
    }

    /// The single frame shown under Reduce Motion: the one that tells the
    /// story best (budgets open, sync arrived, and so on).
    private static func restingStep(for demo: WhatsNewDemo) -> Int {
        switch demo {
        case .settingsSync: return 2
        case .budgets, .familySharing, .interactiveWidgets: return 1
        default: return 0
        }
    }

    @ViewBuilder
    private var content: some View {
        switch demo {
        case .familySharing: FamilySharingDemo(step: step, color: color)
        case .watch: WatchDemo(step: step, color: color)
        case .budgets: BudgetsDemo(step: step)
        case .hydrogen: HydrogenDemo(step: step, color: color)
        case .documents: DocumentsDemo(step: step, color: color)
        case .settingsSync: SettingsSyncDemo(step: step, color: color)
        case .interactiveWidgets: WidgetDemo(step: step)
        case .carbon: CarbonDemo(step: step, color: color)
        case .mapPins: MapPinsDemo(step: step)
        case .languages: LanguagesDemo(step: step, color: color)
        }
    }
}

// MARK: - Shared bits

/// Sample money in the person's own currency.
private func demoMoney(_ amount: Double) -> String {
    amount.formatted(.currency(code: Locale.current.currency?.identifier ?? "USD").precision(.fractionLength(0)))
}

private struct DemoPanel<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .padding(12)
            .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            // Content that animates in (the budget amounts) can land before
            // the panel has grown; keep it inside the card meanwhile.
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.08), radius: 6, y: 3)
    }
}

// MARK: - Demos

/// The dashboard's slim budget bars, opening to the amounts and closing.
private struct BudgetsDemo: View {
    let step: Int
    private var isOpen: Bool { step % 2 == 1 }

    var body: some View {
        DemoPanel {
            VStack(alignment: .leading, spacing: isOpen ? 10 : 8) {
                row(icon: "fuelpump.fill", tint: .green, fraction: 0.62, spent: 186, budget: 300)
                row(icon: "bolt.fill", tint: .orange, fraction: 0.9, spent: 54, budget: 60)
            }
            .frame(width: 220)
        }
    }

    private func row(icon: String, tint: Color, fraction: Double, spent: Double, budget: Double) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if isOpen {
                HStack {
                    Text(verbatim: demoMoney(spent)).font(.caption.weight(.semibold))
                    Spacer()
                    Text(verbatim: demoMoney(budget)).font(.caption).foregroundStyle(.secondary)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
            HStack(spacing: 8) {
                Image(systemName: icon).font(.caption).foregroundStyle(tint).frame(width: 16)
                BudgetBar(fraction: fraction, tint: tint)
            }
        }
    }
}

/// Map stops cycling through the three pin styles.
private struct MapPinsDemo: View {
    let step: Int
    private let stops: [(Color, String, CGPoint)] = [
        (.red, "fuelpump.fill", CGPoint(x: 60, y: 70)),
        (.green, "bolt.fill", CGPoint(x: 140, y: 45)),
        (.orange, "wrench.and.screwdriver.fill", CGPoint(x: 205, y: 95)),
    ]

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.green.opacity(0.12))
            Path { path in
                path.move(to: CGPoint(x: 0, y: 120)); path.addCurve(to: CGPoint(x: 260, y: 60), control1: CGPoint(x: 90, y: 40), control2: CGPoint(x: 170, y: 150))
            }
            .stroke(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 8, lineCap: .round))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            ForEach(Array(stops.enumerated()), id: \.offset) { _, stop in
                pin(color: stop.0, glyph: stop.1)
                    .position(stop.2)
            }
        }
    }

    @ViewBuilder
    private func pin(color: Color, glyph: String) -> some View {
        switch step % 3 {
        case 0:
            Image(systemName: glyph).font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                .frame(width: 30, height: 30).background(color, in: Circle())
                .overlay(Circle().stroke(.white, lineWidth: 2))
                .transition(.scale.combined(with: .opacity))
        case 1:
            Image(systemName: "mappin.circle.fill").font(.system(size: 34)).foregroundStyle(.white, color)
                .offset(y: -10)
                .transition(.scale.combined(with: .opacity))
        default:
            Image(systemName: "mappin").font(.system(size: 30, weight: .semibold)).foregroundStyle(color)
                .offset(y: -12)
                .transition(.scale.combined(with: .opacity))
        }
    }
}

/// Monthly CO₂ bars growing in.
private struct CarbonDemo: View {
    let step: Int
    let color: Color
    private let values: [Double] = [0.55, 0.7, 0.45, 0.8, 0.6, 0.38]

    var body: some View {
        DemoPanel {
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                    // Each pass re-grows the bars from a slightly different mix.
                    let shown = step % 2 == 0 ? value : values[(index + 2) % values.count]
                    Capsule().fill(color.gradient)
                        .frame(width: 18, height: 100 * shown)
                }
            }
            .frame(width: 200, height: 100, alignment: .bottom)
        }
    }
}

/// A setting switched on one phone arriving on another through iCloud.
private struct SettingsSyncDemo: View {
    let step: Int
    let color: Color
    /// 0: both off; 1: switched on here; 2: arrived on the other phone.
    private var phase: Int { step % 3 }

    var body: some View {
        HStack(spacing: 14) {
            device(on: phase >= 1)
            VStack(spacing: 6) {
                Image(systemName: "icloud.fill").font(.system(size: 30)).foregroundStyle(color)
                Image(systemName: "arrow.right").font(.headline).foregroundStyle(.secondary)
                    .opacity(phase >= 1 ? 1 : 0.25)
            }
            device(on: phase == 2)
        }
    }

    private func device(on: Bool) -> some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke(Color.secondary.opacity(0.5), lineWidth: 3)
            .frame(width: 70, height: 130)
            .overlay {
                Toggle("", isOn: .constant(on))
                    .labelsHidden()
                    .tint(color)
                    .allowsHitTesting(false)
            }
    }
}

/// A charging widget whose Stop / Start button flips the session.
private struct WidgetDemo: View {
    let step: Int
    private var charging: Bool { step % 2 == 1 }

    var body: some View {
        RoundedRectangle(cornerRadius: 26, style: .continuous)
            .fill(Color(uiColor: .systemBackground))
            .shadow(color: .black.opacity(0.1), radius: 8, y: 4)
            .frame(width: 150, height: 150)
            .overlay {
                VStack(spacing: 12) {
                    Image(systemName: charging ? "bolt.car.fill" : "car.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(charging ? .green : .secondary)
                        .contentTransition(.symbolEffect(.replace))
                    Image(systemName: charging ? "stop.fill" : "play.fill")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 96, height: 34)
                        .background(charging ? Color.red : Color.green, in: Capsule())
                        .contentTransition(.symbolEffect(.replace))
                }
            }
    }
}

/// Two people around one car, with a new log passing between them.
private struct FamilySharingDemo: View {
    let step: Int
    let color: Color

    var body: some View {
        HStack(spacing: 18) {
            Image(systemName: "person.crop.circle.fill").font(.system(size: 46)).foregroundStyle(color)
            ZStack {
                Image(systemName: "car.fill").font(.system(size: 40)).foregroundStyle(.secondary)
                Image(systemName: "fuelpump.circle.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(.white, .red)
                    .offset(x: step % 2 == 1 ? 58 : -58, y: -34)
            }
            .frame(width: 110)
            Image(systemName: "person.crop.circle.fill").font(.system(size: 46)).foregroundStyle(.green)
                .overlay(alignment: .topTrailing) {
                    if step % 2 == 1 {
                        Image(systemName: "bell.badge.fill").font(.system(size: 18))
                            .foregroundStyle(.red, .primary)
                            .offset(x: 8, y: -8)
                            .transition(.scale)
                    }
                }
        }
    }
}

/// A watch face with the economy ring filling.
private struct WatchDemo: View {
    let step: Int
    let color: Color
    private var fill: Double { [0.35, 0.72, 0.55][step % 3] }

    var body: some View {
        RoundedRectangle(cornerRadius: 34, style: .continuous)
            .fill(Color.black)
            .frame(width: 120, height: 145)
            .overlay {
                ZStack {
                    Circle().stroke(color.opacity(0.25), lineWidth: 10)
                    Circle().trim(from: 0, to: fill)
                        .stroke(color, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "fuelpump.fill").font(.title2).foregroundStyle(.white)
                }
                .frame(width: 80, height: 80)
            }
            .overlay(alignment: .trailing) {
                Capsule().fill(Color.gray).frame(width: 6, height: 26).offset(x: 5)
            }
    }
}

/// Hydrogen's efficiency units, and a range extender's charge-then-fuel.
private struct HydrogenDemo: View {
    let step: Int
    let color: Color
    private let units = ["mi/kg", "km/kg", "kg/100 km"]

    var body: some View {
        HStack(spacing: 16) {
            DemoPanel {
                VStack(spacing: 6) {
                    Image(systemName: "h.circle.fill").font(.system(size: 36)).foregroundStyle(color)
                    // A push, not a cross-fade: fading one unit into another
                    // smeared the letters together mid-change. The clip sits on
                    // a fixed container so both labels are cut at the line's
                    // edges instead of carrying their own clip with them.
                    ZStack {
                        Text(verbatim: units[step % units.count])
                            .font(.headline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .id(step % units.count)
                            .transition(.push(from: .bottom))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 22)
                    .clipped()
                }
                .frame(width: 84, height: 80)
            }
            DemoPanel {
                VStack(spacing: 8) {
                    Image(systemName: "bolt.fill").font(.system(size: 26))
                        .foregroundStyle(step % 2 == 0 ? .green : .secondary.opacity(0.4))
                    Image(systemName: "fuelpump.fill").font(.system(size: 26))
                        .foregroundStyle(step % 2 == 1 ? .orange : .secondary.opacity(0.4))
                }
                .frame(width: 84, height: 80)
            }
        }
    }
}

/// A document card with its expiry badge ticking down to a reminder.
private struct DocumentsDemo: View {
    let step: Int
    let color: Color
    private var days: Int { [30, 14, 7][step % 3] }

    var body: some View {
        DemoPanel {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 8).fill(color.opacity(0.25))
                    .frame(width: 56, height: 70)
                    .overlay(Image(systemName: "doc.text.fill").font(.title).foregroundStyle(color))
                VStack(alignment: .leading, spacing: 6) {
                    Capsule().fill(Color.primary.opacity(0.7)).frame(width: 90, height: 8)
                    Capsule().fill(Color.secondary.opacity(0.4)).frame(width: 70, height: 8)
                    HStack(spacing: 4) {
                        Image(systemName: "bell.fill")
                        Text(verbatim: days.formatted())
                            .contentTransition(.numericText(countsDown: true))
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(days <= 7 ? .red : .orange)
                }
            }
        }
    }
}

/// The four new languages, each in its own script.
private struct LanguagesDemo: View {
    let step: Int
    let color: Color
    private let names = ["العربية", "Kiswahili", "Afrikaans", "አማርኛ"]

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "globe").font(.system(size: 44)).foregroundStyle(color)
                .symbolEffect(.pulse, value: step)
            Text(verbatim: names[step % names.count])
                .font(.title2.weight(.bold))
                .id(step % names.count)
                .transition(.push(from: .bottom))
        }
    }
}
