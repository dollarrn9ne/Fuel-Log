import SwiftUI

/// Geometry for the What's New road and map. Pure maths, no views: give it
/// the measured cards and it returns finished paths plus the car's stops.
struct WhatsNewRoad {
    struct Card { let top, height: CGFloat; var mid: CGFloat { top + height / 2 } }
    struct Spot { let x, y, width: CGFloat; let tangent: CGVector }
    private struct Node { var x, y, w: CGFloat; var s: CGFloat = 0 }

    static let laneX: CGFloat = 36, roadWidth: CGFloat = 34

    let width, height: CGFloat
    let road, edges, dashes, land, streets, mainRoads, parks, trees, river: Path
    /// Scroll offsets that centre each stop, and the car's y at each one.
    let scrollStops, carStops: [CGFloat]
    private let nodes: [Node]

    /// `cards` are the feature cards in order; `end` is the thank-you card.
    /// All values are in scroll-content coordinates.
    init(width: CGFloat, height: CGFloat, viewport: CGFloat, cards: [Card], end: Card) {
        self.width = width; self.height = height
        let W = Self.roadWidth, X = Self.laneX, k = width / 440

        // One continuous centre line, so there is no seam or kink.
        // The pump keeps its size at every width, so the far end is shifted to
        // come over the hill about 41 pt right of centre, at the pump's foot.
        let far = 41 - 46 * k
        var pts: [Node] = []
        for i in 0...240 {
            let u = CGFloat(i) / 240
            let p = Self.bezier(CGPoint(x: 238 * k + far, y: 328), CGPoint(x: 372 * k + far, y: 362), CGPoint(x: X, y: 376), CGPoint(x: X, y: 528), u)
            pts.append(Node(x: p.x, y: p.y, w: 3 + (W - 3) * u * u * (3 - 2 * u)))
        }
        let turn = end.top - 176
        pts.append(Node(x: X, y: turn, w: W))
        for i in 1...160 {
            let p = Self.bezier(CGPoint(x: X, y: turn), CGPoint(x: X, y: turn + 104), CGPoint(x: width / 2, y: turn + 44), CGPoint(x: width / 2, y: end.top), CGFloat(i) / 160)
            pts.append(Node(x: p.x, y: p.y, w: W))
        }
        for i in pts.indices.dropFirst() { pts[i].s = pts[i - 1].s + hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y) }
        nodes = pts

        road = Self.band(pts, 0.5, -0.5)
        var edge = Self.band(pts, 0.46, 0.425)
        edge.addPath(Self.band(pts, -0.425, -0.46))
        edges = edge

        var dash = Path(), v: CGFloat = 6
        while v < pts[pts.count - 1].s - 40 {
            let scale = max(0.12, Self.spot(pts, at: v, by: \.s).width / W)
            let q = [0, 0.5, 1].map { Self.spot(pts, at: v + 14 * scale * $0, by: \.s) }
            let side: (CGFloat) -> [CGPoint] = { z in q.map { CGPoint(x: $0.x + $0.tangent.dy * $0.width * 0.045 * z, y: $0.y - $0.tangent.dx * $0.width * 0.045 * z * Self.flatten($0.y)) } }
            dash.addLines(side(1) + side(-1).reversed()); dash.closeSubpath()
            v += 27 * scale
        }
        dashes = dash

        land = Path { p in
            p.move(to: CGPoint(x: 0, y: 392))
            p.addCurve(to: CGPoint(x: 262 * k, y: 340), control1: CGPoint(x: 90 * k, y: 352), control2: CGPoint(x: 190 * k, y: 334))
            p.addCurve(to: CGPoint(x: width, y: 356), control1: CGPoint(x: 330 * k, y: 346), control2: CGPoint(x: 390 * k, y: 362))
            p.addLine(to: CGPoint(x: width, y: height)); p.addLine(to: CGPoint(x: 0, y: height)); p.closeSubpath()
        }

        // The map: a tilted grid, parks filling whole blocks, one river that
        // crosses the open ground between cards, where it can be seen.
        let tilt: CGFloat = -0.21, C = cos(tilt), S = sin(tilt), U: CGFloat = 124, V: CGFloat = 96
        let at: (CGFloat, CGFloat) -> CGPoint = { CGPoint(x: $0 * C - $1 * S, y: $0 * S + $1 * C) }
        let reach = width + 960
        streets = Path { p in
            for j in Int(400 / V)...Int(((height + 0.27 * width) / V).rounded(.up)) { p.move(to: at(-900, CGFloat(j) * V)); p.addLine(to: at(reach, CGFloat(j) * V)) }
            for i in (Int((400 * S / U).rounded(.down)) - Int((height * 0.22 / U).rounded(.up)) - 2)...Int((width * 1.1 / U).rounded(.up) + 4) {
                p.move(to: at(CGFloat(i) * U, 380)); p.addLine(to: at(CGFloat(i) * U, height + 200))
            }
        }
        mainRoads = Path { p in
            for c in cards { p.move(to: CGPoint(x: X, y: c.mid + 14)); p.addLine(to: CGPoint(x: width + 20, y: c.mid + 14 + (width - 16) * tan(tilt))) }
        }
        let gaps = cards.enumerated().map { i, c in (c.top + c.height + (i + 1 < cards.count ? cards[i + 1].top : end.top - 60)) / 2 }
        river = Path { p in
            guard let first = cards.first else { return }
            let bends = [CGPoint(x: width + 40, y: first.top - 6)] + gaps.enumerated().map { CGPoint(x: ($0 % 2 == 1 ? 338 : 172) * k, y: $1) } + [CGPoint(x: width + 60, y: height - 60)]
            p.move(to: bends[0])
            for i in 1..<bends.count {
                let a = bends[i - 1], b = bends[i], m = (b.y - a.y) / 2
                p.addCurve(to: b, control1: CGPoint(x: a.x - (i == 1 ? 90 : 0), y: a.y + m), control2: CGPoint(x: b.x, y: b.y - m))
            }
        }
        var park = Path(), tree = Path()
        for (i, y) in gaps.dropLast().enumerated() {
            let x: CGFloat = (i % 2 == 1 ? 160 : 350) * k
            let u = ((x * C + y * S) / U - 0.5).rounded() * U, v = ((-x * S + y * C) / V - 1).rounded() * V
            park.addLines([at(u, v), at(u + U, v), at(u + U, v + 2 * V), at(u, v + 2 * V)]); park.closeSubpath()
            for q in 0..<20 {
                let c = at(u + 12 + CGFloat((q * 47) % Int(U - 24)), v + 12 + CGFloat((q * 29) % Int(2 * V - 24))), r = 2.4 + CGFloat(q % 3) * 0.7
                tree.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            }
        }
        parks = park; trees = tree

        let limit = max(0, height - viewport), centre = (viewport - 70) / 2
        scrollStops = [0] + (cards + [end]).map { min(limit, max(0, $0.mid - centre)) }
        carStops = [462] + cards.map { $0.mid - 12 } + [end.top - 84]
    }

    /// Car y for a (smoothed) scroll offset: eases out of one stop and into the next.
    func carY(at offset: CGFloat) -> CGFloat {
        let i = segment(offset), f = fraction(offset)
        return carStops[i] + (carStops[i + 1] - carStops[i]) * f * f * f * (f * (f * 6 - 15) + 10)
    }
    /// 0 at a stop, 1 at the next one.
    func fraction(_ offset: CGFloat) -> CGFloat {
        let i = segment(offset), d = scrollStops[i + 1] - scrollStops[i]
        return min(1, max(0, (offset - scrollStops[i]) / (d == 0 ? 1 : d)))
    }
    func spot(atY y: CGFloat) -> Spot { Self.spot(nodes, at: y, by: \.y) }

    private func segment(_ offset: CGFloat) -> Int {
        var i = 0
        while i < scrollStops.count - 2, offset >= scrollStops[i + 1] { i += 1 }
        return i
    }
    /// Far away the ground is seen edge-on, so the road's width flattens there.
    private static func flatten(_ y: CGFloat) -> CGFloat { let u = min(1, max(0, (y - 336) / 150)); return 0.26 + 0.74 * u * u * (3 - 2 * u) }
    private static func bezier(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, _ u: CGFloat) -> CGPoint {
        let v = 1 - u, p = v * v * v, q = 3 * v * v * u, r = 3 * v * u * u, s = u * u * u
        return CGPoint(x: p * a.x + q * b.x + r * c.x + s * d.x, y: p * a.y + q * b.y + r * c.y + s * d.y)
    }
    private static func spot(_ n: [Node], at value: CGFloat, by key: KeyPath<Node, CGFloat>) -> Spot {
        var a = 0, b = n.count - 1
        while b - a > 1 { let m = (a + b) / 2; if n[m][keyPath: key] < value { a = m } else { b = m } }
        let p = n[a], q = n[b], d = q[keyPath: key] - p[keyPath: key]
        let u = min(1, max(0, (value - p[keyPath: key]) / (d == 0 ? 1 : d)))
        let dx = q.x - p.x, dy = q.y - p.y, l = max(hypot(dx, dy), 0.0001)
        return Spot(x: p.x + dx * u, y: p.y + dy * u, width: p.w + (q.w - p.w) * u, tangent: CGVector(dx: dx / l, dy: dy / l))
    }
    private static func band(_ n: [Node], _ a: CGFloat, _ b: CGFloat) -> Path {
        func side(_ z: CGFloat) -> [CGPoint] {
            n.indices.map { i in
                let p = n[max(0, i - 1)], q = n[min(n.count - 1, i + 1)], l = max(hypot(q.x - p.x, q.y - p.y), 0.0001)
                return CGPoint(x: n[i].x + (q.y - p.y) / l * n[i].w * z, y: n[i].y - (q.x - p.x) / l * n[i].w * z * flatten(n[i].y))
            }
        }
        return Path { $0.addLines(side(a) + side(b).reversed()); $0.closeSubpath() }
    }
}
