import SwiftUI
import FuelLogShared

/// The paper and inks. Light is the passport from the drawings; dark is the
/// same page by night, with inks bright enough to read on it.
struct MilestonePalette {
    let isDark: Bool
    private func pick(_ light: UInt32, _ dark: UInt32) -> Color { Color(whatsNewHex: isDark ? dark : light) }
    var paper: Color { pick(0xF6EEDD, 0x25211B) }
    var waves: Color { Color(whatsNewHex: 0xC9A877, opacity: isDark ? 0.13 : 0.30) }
    var text: Color { pick(0x2A2114, 0xF3E9D4) }
    var secondary: Color { pick(0x5E5238, 0xC9BB9C) }
    var unreached: Color { pick(0x6E6656, 0xA89D86) }
    var frame: Color { Color(whatsNewHex: 0xC9A877, opacity: 0.7) }
    func ink(_ ink: MilestoneWording.Stamp.Ink) -> Color {
        switch ink {
        case .blue: return pick(0x1D4E9E, 0x8DB4F2)
        case .red: return pick(0xB02A33, 0xF0888C)
        case .green: return pick(0x1C6B45, 0x7CCBA0)
        case .purple: return pick(0x5B3391, 0xC0A0EC)
        case .brown: return pick(0x7B4A1B, 0xDDAA77)
        }
    }
    /// Before it dries.
    func wet(_ ink: MilestoneWording.Stamp.Ink) -> Color { self.ink(ink).mix(with: isDark ? .white : .black, by: 0.35) }
}

/// Fine wavy lines, as on a passport page.
struct MilestonePaper: View {
    let palette: MilestonePalette
    var body: some View {
        Canvas(opaque: true) { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(palette.paper))
            var lines = Path()
            for row in 0...Int(size.height / 36) + 1 {
                let base = CGFloat(row) * 36
                lines.move(to: CGPoint(x: 0, y: base))
                for x in stride(from: CGFloat(0), through: size.width + 4, by: 4) {
                    lines.addLine(to: CGPoint(x: x, y: base + sin(x / 34 + CGFloat(row) * 0.6) * 11))
                }
            }
            context.stroke(lines, with: .color(palette.waves), lineWidth: 1)
        }
        .accessibilityHidden(true)
    }
}

/// One milestone as an ink stamp, or as a dashed outline until it is reached.
struct MilestoneStamp: View {
    let stamp: MilestoneWording.Stamp
    let isReached: Bool
    let color: Color
    var scale: CGFloat = 1

    static let slot = CGSize(width: 172, height: 140)

    private var size: CGSize {
        switch stamp.outline {
        case .circle: return CGSize(width: 134, height: 134)
        case .box: return CGSize(width: 154, height: 100)
        case .oval: return CGSize(width: 166, height: 108)
        case .hexagon: return CGSize(width: 152, height: 136)
        }
    }

    /// Room for the middle line, which sits at the outline's widest part.
    private var textWidth: CGFloat { size.width * (stamp.outline == .box ? 0.86 : stamp.outline == .hexagon ? 0.74 : 0.78) }

    var body: some View {
        ZStack {
            Canvas { context, canvas in
                let rect = CGRect(origin: .zero, size: canvas).insetBy(dx: 2.5 * scale, dy: 2.5 * scale)
                context.stroke(outline(in: rect), with: .color(color), style: StrokeStyle(lineWidth: 3.2 * scale, dash: isReached ? [] : [6 * scale, 5 * scale]))
                guard isReached else { return }
                context.stroke(outline(in: rect.insetBy(dx: 6 * scale, dy: 6 * scale)), with: .color(color), lineWidth: 1.2 * scale)
                // Where the ink didn't take. Only on the outline: a speck in
                // the text turned a 0 into a 9.
                context.blendMode = .destinationOut
                var seed = UInt64(truncatingIfNeeded: stamp.icon.unicodeScalars.reduce(7) { $0 &* 31 &+ Int($1.value) })
                func random() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 33) / CGFloat(1 << 31) }
                for _ in 0..<150 {
                    let dot = random() * 2.6 * scale
                    context.fill(Path(ellipseIn: CGRect(x: random() * canvas.width, y: random() * canvas.height, width: dot, height: dot)), with: .color(.black.opacity(0.8)))
                }
            }
            VStack(spacing: 2 * scale) {
                small(stamp.top)
                Image(systemName: stamp.icon).font(.system(size: 20 * scale, weight: .semibold)).frame(height: 23 * scale)
                Text(verbatim: stamp.middle)
                    .font(.system(size: 19 * scale, weight: .black).width(.condensed)).fontDesign(.default)
                    .lineLimit(1).minimumScaleFactor(0.45)
                    .frame(maxWidth: textWidth * scale)
                if let bottom = stamp.bottom { small(bottom) }
            }
            .textCase(.uppercase)
            .foregroundStyle(color)
        }
        .frame(width: size.width * scale, height: size.height * scale)
        .rotationEffect(.degrees(stamp.angle))
        .frame(width: Self.slot.width * scale, height: Self.slot.height * scale)
        // A picture of a stamp: its size follows the page, not the text size.
        // The card behind it says all of this in real text.
        .dynamicTypeSize(.large)
    }

    private func small(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: 9.5 * scale, weight: .bold, design: .monospaced)).fontDesign(.monospaced)
            .lineLimit(1).minimumScaleFactor(0.5)
            .frame(maxWidth: textWidth * 0.78 * scale)
    }

    private func outline(in rect: CGRect) -> Path {
        switch stamp.outline {
        case .circle, .oval: return Path(ellipseIn: rect)
        case .box: return Path(roundedRect: rect, cornerRadius: 10 * scale)
        case .hexagon:
            var path = Path()
            path.addLines((0..<6).map { corner in
                let angle = Double(corner) * .pi / 3
                return CGPoint(x: rect.midX + cos(angle) * rect.width / 2, y: rect.midY + sin(angle) * rect.height / 2)
            })
            path.closeSubpath()
            return path
        }
    }
}

// MARK: - Pictures to share

/// The pictures people send. Always the light page, and never a place name.
struct MilestonePicture: View {
    enum Content { case one(Milestone), all([Milestone], of: Int) }
    let content: Content
    let vehicle: Vehicle
    private let palette = MilestonePalette(isDark: false)

    var body: some View {
        VStack(spacing: 0) {
            switch content {
            case .one(let milestone):
                let wording = MilestoneWording(milestone: milestone, vehicle: vehicle)
                Spacer(minLength: 0)
                MilestoneStamp(stamp: wording.stamp, isReached: true, color: palette.ink(wording.stamp.ink), scale: 1.95)
                Text(verbatim: wording.title).font(.system(size: 38, weight: .bold, design: .serif)).fontDesign(.serif).foregroundStyle(palette.text)
                    .lineLimit(1).minimumScaleFactor(0.5).padding(.top, 14)
                Text(verbatim: wording.detail).font(.system(size: 18, design: .serif)).fontDesign(.serif).foregroundStyle(palette.secondary)
                    .multilineTextAlignment(.center).padding(.top, 5)
                Text(verbatim: vehicle.name).font(.system(size: 15, weight: .semibold, design: .serif)).fontDesign(.serif).foregroundStyle(palette.secondary).lineLimit(1).padding(.top, 10)
                Spacer(minLength: 0)
            case .all(let reached, let total):
                Text(verbatim: vehicle.name).font(.system(size: 31, weight: .bold, design: .serif)).fontDesign(.serif).foregroundStyle(palette.text).lineLimit(1).minimumScaleFactor(0.5)
                Text("\(reached.count) of \(total) milestones").font(.system(size: 12, weight: .semibold, design: .monospaced)).fontDesign(.monospaced).textCase(.uppercase).foregroundStyle(palette.secondary).padding(.top, 2)
                Spacer(minLength: 14)
                VStack(spacing: 0) {
                    ForEach(Array(stride(from: 0, to: reached.count, by: 3)), id: \.self) { start in
                        HStack(spacing: 8) {
                            ForEach(reached[start..<min(start + 3, reached.count)]) { milestone in
                                let stamp = MilestoneWording(milestone: milestone, vehicle: vehicle).stamp
                                MilestoneStamp(stamp: stamp, isReached: true, color: palette.ink(stamp.ink), scale: 0.66)
                            }
                        }
                    }
                }
                Spacer(minLength: 14)
            }
            HStack(spacing: 9) {
                if let icon = Self.appIcon {
                    Image(uiImage: icon).resizable().frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                // The app's name isn't translated.
                Text(verbatim: "Fuel Log").font(.system(size: 17, weight: .semibold)).foregroundStyle(palette.secondary)
            }
        }
        .padding(38)
        .frame(width: 432, height: height)
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(palette.frame, lineWidth: 1.5).padding(18))
        .background(MilestonePaper(palette: palette))
    }

    private var height: CGFloat {
        guard case .all(let reached, _) = content else { return 560 }
        return max(432, 240 + CGFloat((reached.count + 2) / 3) * MilestoneStamp.slot.height * 0.66)
    }

    static var appIcon: UIImage? { UIImage(named: "AppLogo") }

    /// Rendered the same for everyone, whatever this device's text size.
    @MainActor
    static func render(_ content: Content, vehicle: Vehicle, locale: Locale, layoutDirection: LayoutDirection) -> Image? {
        let renderer = ImageRenderer(content: MilestonePicture(content: content, vehicle: vehicle)
            .environment(\.dynamicTypeSize, .large).environment(\.colorScheme, .light)
            .environment(\.locale, locale).environment(\.layoutDirection, layoutDirection))
        renderer.scale = 2.5
        return renderer.uiImage.map(Image.init(uiImage:))
    }
}
