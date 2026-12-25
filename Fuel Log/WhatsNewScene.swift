//
//  WhatsNewScene.swift
//  Fuel Log
//
//  The drawing behind the What's New road trip: sky, sun, hills, a small
//  map, the road, the car and its pins. Geometry comes from `WhatsNewRoad`;
//  this file only paints it.
//
//  The scroll content is ~3,300 pt tall, more than the largest texture some
//  devices allow, so the static scene is drawn in tiles of at most 800 pt,
//  each one drawing the same cached paths shifted up. The tiles never
//  redraw while scrolling; only the car, the gold dashes' mask and the pins
//  change per frame.
//

import SwiftUI

extension Color {
    /// `0xRRGGBB`.
    init(whatsNewHex hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

/// Every colour in the scene, for one appearance.
struct WhatsNewPalette: Equatable {
    let isDark: Bool

    private func pick(_ dark: UInt32, _ light: UInt32) -> Color {
        Color(whatsNewHex: isDark ? dark : light)
    }

    var skyTop: Color { pick(0x1B0736, 0x1F6DBD) }
    var skyBottom: Color { pick(0x5A1656, 0xFFD9B0) }
    var sunTop: Color { pick(0xFCBF49, 0xFFF0B8) }
    var sunBottom: Color { pick(0xEC5530, 0xFFB45E) }
    var sunStripes: Color { pick(0x4D134F, 0xF2AD70) }
    var sunGlow: Color { isDark ? Color(whatsNewHex: 0xFF7A3C, opacity: 0.5) : Color(whatsNewHex: 0xFFF0CF, opacity: 0.6) }
    /// The fuel pump silhouette from the app icon.
    var pump: Color { pick(0x0C0810, 0x1B2330) }
    var hillBack: Color { pick(0x35104C, 0x7FA9C9) }
    var hillFront: Color { pick(0x220C3F, 0x6F9F92) }
    var land: Color { pick(0x160B2E, 0xE9ECDC) }
    var streets: Color { pick(0x2A1D4C, 0xFFFFFF) }
    var mainRoad: Color { pick(0x3A2A64, 0xFFFFFF) }
    var mainRoadCasing: Color { pick(0x120926, 0xD3D6C2) }
    var parks: Color { pick(0x1A3B45, 0xC3E0AE) }
    var trees: Color { pick(0x28545A, 0x9CC98A) }
    var river: Color { pick(0x1F2F73, 0xA6CFEE) }
    var road: Color { pick(0x443A56, 0x5A5C66) }
    var laneDashes: Color { pick(0x8D84A3, 0xB9BAC2) }
    var roadEdges: Color { isDark ? Color(whatsNewHex: 0x8CEBFF, opacity: 0.55) : Color.white.opacity(0.75) }
    static let gold = Color(whatsNewHex: 0xF5C542)
    /// Plain fill for buttons and panels inside the glass cards (never glass on glass).
    var innerPanel: Color { isDark ? Color.white.opacity(0.13) : Color(red: 72 / 255, green: 84 / 255, blue: 120 / 255).opacity(0.11) }
}

/// The two road instances and where the column sits. A reference type so
/// the static scene can compare by `version` instead of by its paths.
final class WhatsNewGeometry {
    /// Road, car and stops, at column width.
    let road: WhatsNewRoad
    /// Land and map, at full width.
    let map: WhatsNewRoad
    /// The column's leading edge in the full-width scene.
    let columnX: CGFloat
    let fullWidth: CGFloat
    let height: CGFloat
    let cardMids: [CGFloat]
    let version: Int

    init(road: WhatsNewRoad, map: WhatsNewRoad, columnX: CGFloat, fullWidth: CGFloat, height: CGFloat, cardMids: [CGFloat], version: Int) {
        self.road = road
        self.map = map
        self.columnX = columnX
        self.fullWidth = fullWidth
        self.height = height
        self.cardMids = cardMids
        self.version = version
    }

    static let tileHeight: CGFloat = 800
    var tileCount: Int { max(1, Int((height / Self.tileHeight).rounded(.up))) }
    func tileTop(_ index: Int) -> CGFloat { CGFloat(index) * Self.tileHeight }
    func tileHeight(_ index: Int) -> CGFloat { min(Self.tileHeight, height - tileTop(index)) }

    /// The side roads from each stop out to the edge of the screen. Drawn
    /// from the road's own x so they always meet the pin, then carried on to
    /// the full width on wide screens.
    lazy var sideRoads: Path = {
        let tilt: CGFloat = -0.21
        let startX = columnX + WhatsNewRoad.laneX
        return Path { p in
            for mid in cardMids {
                p.move(to: CGPoint(x: startX, y: mid + 14))
                p.addLine(to: CGPoint(x: fullWidth + 20, y: mid + 14 + (fullWidth + 20 - startX) * tan(tilt)))
            }
        }
    }()
}

// MARK: - Static scene

/// Sky, sun, hills, map and road, in tiles. Equatable on the geometry's
/// version and the appearance so scrolling never redraws it.
struct WhatsNewStaticScene: View, Equatable {
    let geometry: WhatsNewGeometry
    let palette: WhatsNewPalette

    static func == (a: Self, b: Self) -> Bool {
        a.geometry.version == b.geometry.version && a.palette == b.palette
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<geometry.tileCount, id: \.self) { index in
                let top = geometry.tileTop(index)
                Canvas(rendersAsynchronously: false) { context, _ in
                    context.translateBy(x: 0, y: -top)
                    Self.draw(in: &context, geometry: geometry, palette: palette, visible: top...(top + WhatsNewGeometry.tileHeight))
                }
                .frame(width: geometry.fullWidth, height: geometry.tileHeight(index))
            }
        }
        .frame(width: geometry.fullWidth, height: geometry.height, alignment: .top)
        .accessibilityHidden(true)
    }

    /// The icon's fuel pump: `body` is the cabinet with its window (fill
    /// even-odd), `rest` the base plate and the hose. Coordinates are
    /// measured on the 1024 px icon artwork (a 4x crop starting at 170,130
    /// in 512 units) and scaled so the pump keeps the icon's size relative
    /// to the sun, with the cabinet centred on it and the base on the horizon.
    private static func pump(centreX: CGFloat) -> (body: Path, rest: Path) {
        var body = Path(roundedRect: CGRect(x: 120, y: 95, width: 452, height: 683), cornerRadius: 40, style: .continuous)
        body.addRoundedRect(in: CGRect(x: 187, y: 157, width: 323, height: 201), cornerSize: CGSize(width: 20, height: 20), style: .continuous)

        var rest = Path(roundedRect: CGRect(x: 78, y: 765, width: 544, height: 35), cornerRadius: 16, style: .continuous)
        // The hose: a thick arm out of the cabinet's right side that turns
        // down and ends rounded, leaving a slot between it and the cabinet.
        rest.move(to: CGPoint(x: 566, y: 268))
        rest.addCurve(to: CGPoint(x: 770, y: 470), control1: CGPoint(x: 684, y: 268), control2: CGPoint(x: 770, y: 344))
        rest.addLine(to: CGPoint(x: 770, y: 566))
        rest.addCurve(to: CGPoint(x: 725, y: 668), control1: CGPoint(x: 770, y: 626), control2: CGPoint(x: 756, y: 668))
        rest.addCurve(to: CGPoint(x: 680, y: 622), control1: CGPoint(x: 699, y: 668), control2: CGPoint(x: 680, y: 650))
        rest.addLine(to: CGPoint(x: 680, y: 470))
        rest.addCurve(to: CGPoint(x: 620, y: 405), control1: CGPoint(x: 680, y: 430), control2: CGPoint(x: 656, y: 405))
        rest.addLine(to: CGPoint(x: 566, y: 405))
        rest.closeSubpath()
        // The nozzle's shoulder, the small bump on the bend.
        rest.addRoundedRect(in: CGRect(x: 688, y: 330, width: 52, height: 44), cornerSize: CGSize(width: 14, height: 14), style: .continuous)

        let scale: CGFloat = (108.0 / 162.0) / 4
        let transform = CGAffineTransform(translationX: centreX - 346 * scale, y: 339 - 800 * scale).scaledBy(x: scale, y: scale)
        return (body.applying(transform), rest.applying(transform))
    }

    private static func draw(in context: inout GraphicsContext, geometry: WhatsNewGeometry, palette: WhatsNewPalette, visible: ClosedRange<CGFloat>) {
        let W = geometry.fullWidth
        let sunCentre = CGPoint(x: W / 2, y: 272)

        if visible.lowerBound < 460 {
            // 1. Sky.
            context.fill(Path(CGRect(x: 0, y: 0, width: W, height: 460)),
                         with: .linearGradient(Gradient(stops: [.init(color: palette.skyTop, location: 0.25),
                                                                .init(color: palette.skyBottom, location: 1)]),
                                               startPoint: .zero, endPoint: CGPoint(x: 0, y: 460)))
            if palette.isDark {
                let stars: [(CGFloat, CGFloat, CGFloat)] = [(0.08, 34, 1.3), (0.93, 46, 1.1), (0.18, 142, 1.0), (0.84, 128, 1.4),
                                                            (0.05, 214, 1.1), (0.69, 24, 0.9), (0.95, 236, 1.0)]
                for (x, y, r) in stars {
                    context.fill(Path(ellipseIn: CGRect(x: x * W - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(0.8)))
                }
            }

            // 2. Sun, with its glow and stripes.
            context.fill(Path(ellipseIn: CGRect(x: sunCentre.x - 210, y: sunCentre.y - 210, width: 420, height: 420)),
                         with: .radialGradient(Gradient(colors: [palette.sunGlow, palette.sunGlow.opacity(0)]),
                                               center: sunCentre, startRadius: 60, endRadius: 210))
            let sun = Path(ellipseIn: CGRect(x: sunCentre.x - 108, y: sunCentre.y - 108, width: 216, height: 216))
            context.fill(sun, with: .linearGradient(Gradient(colors: [palette.sunTop, palette.sunBottom]),
                                                    startPoint: CGPoint(x: 0, y: sunCentre.y - 108),
                                                    endPoint: CGPoint(x: 0, y: sunCentre.y + 108)))
            context.drawLayer { layer in
                layer.clip(to: sun)
                for (y, h) in [(272, 3), (287, 5), (304, 6), (322, 8)] as [(CGFloat, CGFloat)] {
                    layer.fill(Path(CGRect(x: 0, y: y, width: W, height: h)), with: .color(palette.sunStripes))
                }
            }

            // 3. Hills, crossing the sun between y 270 and 360.
            let k = W / 440
            let back = Path { p in
                p.move(to: CGPoint(x: 0, y: 344))
                p.addCurve(to: CGPoint(x: 230 * k, y: 334), control1: CGPoint(x: 70 * k, y: 330), control2: CGPoint(x: 150 * k, y: 326))
                p.addCurve(to: CGPoint(x: W, y: 338), control1: CGPoint(x: 310 * k, y: 342), control2: CGPoint(x: 380 * k, y: 326))
                p.addLine(to: CGPoint(x: W, y: 460)); p.addLine(to: CGPoint(x: 0, y: 460)); p.closeSubpath()
            }
            context.fill(back, with: .color(palette.hillBack))
            let front = Path { p in
                p.move(to: CGPoint(x: 0, y: 362))
                p.addCurve(to: CGPoint(x: 170 * k, y: 346), control1: CGPoint(x: 60 * k, y: 350), control2: CGPoint(x: 110 * k, y: 340))
                p.addCurve(to: CGPoint(x: W, y: 352), control1: CGPoint(x: 260 * k, y: 356), control2: CGPoint(x: 360 * k, y: 338))
                p.addLine(to: CGPoint(x: W, y: 460)); p.addLine(to: CGPoint(x: 0, y: 460)); p.closeSubpath()
            }
            context.fill(front, with: .color(palette.hillFront))

            // 3b. The fuel pump from the app icon, standing in front of the
            // sun on the horizon, traced from the icon artwork. The window
            // is cut out (even-odd), so the sun shows through it.
            let pump = Self.pump(centreX: sunCentre.x)
            context.fill(pump.body, with: .color(palette.pump), style: FillStyle(eoFill: true))
            context.fill(pump.rest, with: .color(palette.pump))
        }

        // 4. Land. Everything below is clipped to it, which is what makes
        // the road come over the hill instead of starting as a slab.
        let map = geometry.map
        context.fill(map.land, with: .color(palette.land))
        context.clip(to: map.land)

        // 5. The map.
        context.stroke(map.streets, with: .color(palette.streets), lineWidth: 3)
        context.fill(map.parks, with: .color(palette.parks))
        context.fill(map.trees, with: .color(palette.trees))
        context.stroke(map.river, with: .color(palette.river), style: StrokeStyle(lineWidth: 34, lineCap: .round, lineJoin: .round))
        context.stroke(geometry.sideRoads, with: .color(palette.mainRoadCasing), style: StrokeStyle(lineWidth: 10, lineCap: .round))
        context.stroke(geometry.sideRoads, with: .color(palette.mainRoad), style: StrokeStyle(lineWidth: 7.5, lineCap: .round))

        // 6. Haze, so the streets fade into the distance.
        if visible.lowerBound < 560 {
            context.fill(Path(CGRect(x: 0, y: 300, width: W, height: 260)),
                         with: .linearGradient(Gradient(stops: [.init(color: palette.land, location: 0),
                                                                .init(color: palette.land, location: 0.5),
                                                                .init(color: palette.land.opacity(0), location: 1)]),
                                               startPoint: CGPoint(x: 0, y: 300), endPoint: CGPoint(x: 0, y: 560)))
        }

        // 7. The road (the gold dashes are drawn per frame, see below).
        context.translateBy(x: geometry.columnX, y: 0)
        let road = geometry.road
        context.fill(road.road, with: .color(palette.road))
        context.fill(road.edges, with: .color(palette.roadEdges))
        context.fill(road.dashes, with: .color(palette.laneDashes))
    }
}

/// The lane dashes turned gold behind the car. Each tile is drawn once;
/// only its mask moves.
struct WhatsNewGoldDashes: View {
    let geometry: WhatsNewGeometry
    let carY: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<geometry.tileCount, id: \.self) { index in
                let top = geometry.tileTop(index)
                let shown = min(geometry.tileHeight(index), max(0, carY - top))
                GoldTile(geometry: geometry, index: index)
                    .equatable()
                    .mask(alignment: .top) {
                        Rectangle().frame(height: shown)
                    }
                    .opacity(shown > 0 ? 1 : 0)
            }
        }
        .frame(width: geometry.fullWidth, height: geometry.height, alignment: .top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private struct GoldTile: View, Equatable {
        let geometry: WhatsNewGeometry
        let index: Int

        static func == (a: Self, b: Self) -> Bool { a.geometry.version == b.geometry.version && a.index == b.index }

        var body: some View {
            let top = geometry.tileTop(index)
            Canvas(rendersAsynchronously: false) { context, _ in
                context.translateBy(x: 0, y: -top)
                context.clip(to: geometry.map.land)
                context.translateBy(x: geometry.columnX, y: 0)
                context.fill(geometry.road.dashes, with: .color(WhatsNewPalette.gold))
            }
            .frame(width: geometry.fullWidth, height: geometry.tileHeight(index))
        }
    }
}

// MARK: - Car

/// The little blue car, seen from above, facing down the road. About 25 × 44
/// at full scale; the caller rotates and scales it.
struct WhatsNewCar: View {
    /// 0 at a stop, 1 at the next.
    let fraction: CGFloat

    var body: some View {
        let f = fraction
        let brakes = f < 0.12 || f > 0.6
        let beam = min(1, f * (1 - f) * 5)
        ZStack {
            // Headlight beam, ahead of (below) the car.
            Ellipse()
                .fill(RadialGradient(colors: [Color(whatsNewHex: 0xFFF4D6, opacity: 0.55), .clear],
                                     center: .top, startRadius: 0, endRadius: 46))
                .frame(width: 40, height: 52)
                .offset(y: 44)
                .opacity(beam)

            // Shadow.
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(.black.opacity(0.35))
                .frame(width: 25, height: 44)
                .blur(radius: 2.5)
                .offset(x: 1.5, y: 2.5)

            // Tyres.
            ForEach(0..<4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(.black)
                    .frame(width: 4, height: 9)
                    .offset(x: (i % 2 == 0 ? -12 : 12), y: (i < 2 ? -12 : 12))
            }

            // Body.
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(LinearGradient(stops: [.init(color: Color(whatsNewHex: 0x0060D0), location: 0),
                                             .init(color: Color(whatsNewHex: 0x3F9DFF), location: 0.5),
                                             .init(color: Color(whatsNewHex: 0x0060D0), location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: 25, height: 44)

            // Rear window (top), roof, front window (bottom: the car faces down).
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Color(whatsNewHex: 0x0B1B33))
                .frame(width: 18, height: 6)
                .offset(y: -11)
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Color(whatsNewHex: 0x9FCBFF))
                .frame(width: 17, height: 12)
                .offset(y: 0.5)
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Color(whatsNewHex: 0x0B1B33))
                .frame(width: 19, height: 8)
                .offset(y: 11)

            // Headlights (front) and brake lights (rear).
            HStack(spacing: 11) {
                Capsule().fill(Color(whatsNewHex: 0xFFF1C9)).frame(width: 5, height: 3)
                Capsule().fill(Color(whatsNewHex: 0xFFF1C9)).frame(width: 5, height: 3)
            }
            .offset(y: 20.5)
            HStack(spacing: 11) {
                Capsule().fill(Color(whatsNewHex: 0xFF3B30)).frame(width: 5, height: 2.5)
                Capsule().fill(Color(whatsNewHex: 0xFF3B30)).frame(width: 5, height: 2.5)
            }
            .offset(y: -20.5)
            .opacity(brakes ? 1 : 0.25)
            .shadow(color: Color(whatsNewHex: 0xFF3B30).opacity(brakes ? 0.9 : 0), radius: 3)
        }
        .frame(width: 25, height: 44)
        .accessibilityHidden(true)
    }
}

// MARK: - Pin

/// A stop's marker beside the road: grey until the car reaches it, then the
/// feature's colour; once passed it shrinks into a small dot on the road.
struct WhatsNewPin: View {
    let symbol: String
    let color: Color
    let reached: Bool
    let scale: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(reached ? color : Color(whatsNewHex: 0x77727F))
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .opacity(scale > 0.6 ? 1 : 0)
        }
        .frame(width: 36, height: 36)
        .overlay { Circle().strokeBorder(.white, lineWidth: 2.5) }
        .scaleEffect(scale)
        .accessibilityHidden(true)
    }
}
