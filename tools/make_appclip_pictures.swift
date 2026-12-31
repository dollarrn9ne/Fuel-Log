// The three App Clip card pictures offered for 2027.2.1 (1800x1200, no text):
// A at the pump, B borrowed key, C stamps.
//   swift tools/make_appclip_pictures.swift "Fuel Log/AppIcon.icon/Assets/0-pump.png" <out folder>
import AppKit
let W = 1800.0, H = 1200.0
func c(_ h: UInt32, _ a: Double = 1) -> CGColor { CGColor(srgbRed: Double(h >> 16 & 255)/255, green: Double(h >> 8 & 255)/255, blue: Double(h & 255)/255, alpha: a) }
func P(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
let pumpSrc: CGImage = {
    let i = NSImage(contentsOfFile: CommandLine.arguments[1])!; return i.cgImage(forProposedRect: nil, context: nil, hints: nil)! }()
// The pump's own box inside the icon layer.
let pump: CGImage = {
    let w = pumpSrc.width, h = pumpSrc.height
    let g = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w*4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    g.draw(pumpSrc, in: CGRect(x: 0, y: 0, width: w, height: h))
    let d = g.data!.assumingMemoryBound(to: UInt8.self); var x0 = w, x1 = 0, y0 = h, y1 = 0
    for y in 0..<h { for x in 0..<w where d[(y*w+x)*4+3] > 60 { x0 = min(x0,x); x1 = max(x1,x); y0 = min(y0,y); y1 = max(y1,y) } }
    return pumpSrc.cropping(to: CGRect(x: x0, y: y0, width: x1-x0+1, height: Int(Double(y1-y0+1)*0.982)))! }()
func grad(_ g: CGContext, _ a: CGColor, _ b: CGColor, _ y0: Double, _ y1: Double) {
    g.drawLinearGradient(CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [a, b] as CFArray, locations: [0, 1])!, start: P(0, y0), end: P(0, y1), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]) }
func drawPump(_ g: CGContext, _ r: CGRect, tint: CGColor? = nil) {
    g.saveGState(); g.translateBy(x: r.minX, y: r.maxY); g.scaleBy(x: 1, y: -1); let q = CGRect(x: 0, y: 0, width: r.width, height: r.height)
    if let tint { g.beginTransparencyLayer(auxiliaryInfo: nil); g.draw(pump, in: q); g.setBlendMode(.sourceIn); g.setFillColor(tint); g.fill(q); g.endTransparencyLayer() } else { g.draw(pump, in: q) }
    g.restoreGState() }
func dusk(_ g: CGContext, sun: CGPoint, radius: Double, horizon: Double) {
    grad(g, c(0x2C1147), c(0x5A1A52), 0, horizon)
    g.saveGState(); g.drawRadialGradient(CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [c(0xFF7A3C, 0.55), c(0xFF7A3C, 0)] as CFArray, locations: [0,1])!, startCenter: sun, startRadius: radius*0.7, endCenter: sun, endRadius: radius*1.6, options: []); g.restoreGState()
    g.saveGState(); g.addEllipse(in: CGRect(x: sun.x-radius, y: sun.y-radius, width: radius*2, height: radius*2)); g.clip()
    grad(g, c(0xF9CE4C), c(0xE5602B), sun.y-radius, horizon)
    var y = sun.y + radius*0.22, h = 9.0
    while y < horizon { g.setFillColor(c(0x4A164F)); g.fill(CGRect(x: 0, y: y, width: W, height: h)); y += radius*0.105; h += 2.2 }
    g.restoreGState() }
/// Faces left; the ground is y, the back end x + 900*s.
func car(_ g: CGContext, x: Double, ground: Double, s: Double, stamp: CGColor? = nil) {
    g.saveGState(); g.translateBy(x: x, y: ground); g.scaleBy(x: s, y: s)
    if stamp == nil {
    g.setFillColor(c(0x05020C, 0.55)); g.fillEllipse(in: CGRect(x: -10, y: -16, width: 930, height: 40))
    }
    let b = CGMutablePath()
    b.move(to: P(40, -48)); b.addCurve(to: P(6, -120), control1: P(8, -52), control2: P(0, -84))
    b.addCurve(to: P(70, -188), control1: P(8, -158), control2: P(26, -178))
    b.addCurve(to: P(262, -222), control1: P(130, -206), control2: P(200, -214))
    b.addCurve(to: P(470, -330), control1: P(330, -276), control2: P(390, -326))
    b.addCurve(to: P(730, -262), control1: P(580, -338), control2: P(660, -308))
    b.addCurve(to: P(862, -218), control1: P(780, -232), control2: P(820, -226))
    b.addCurve(to: P(896, -150), control1: P(888, -212), control2: P(898, -184))
    b.addCurve(to: P(868, -48), control1: P(898, -90), control2: P(894, -52)); b.closeSubpath()
    if let stamp { g.addPath(b); g.setFillColor(stamp); g.fillPath() } else {
    g.saveGState(); g.addPath(b); g.clip(); grad(g, c(0xF4F1FF), c(0x7E6BB8), -330, -60)
    g.setFillColor(c(0x3B2A6B, 0.55)); g.fill(CGRect(x: 0, y: -92, width: 900, height: 60))
    g.setStrokeColor(c(0xFFFFFF, 0.75)); g.setLineWidth(5); g.move(to: P(60, -168)); g.addCurve(to: P(880, -178), control1: P(300, -196), control2: P(640, -192)); g.strokePath()
    g.restoreGState()
    }
    let glass = CGMutablePath(); glass.move(to: P(300, -222)); glass.addCurve(to: P(470, -308), control1: P(352, -266), control2: P(400, -304))
    glass.addCurve(to: P(700, -254), control1: P(570, -314), control2: P(640, -294)); glass.addLine(to: P(724, -226)); glass.addCurve(to: P(300, -222), control1: P(600, -216), control2: P(420, -214)); glass.closeSubpath()
    if let stamp {
        let paper = c(0xF7EDD9)
        g.addPath(glass); g.setFillColor(paper); g.fillPath(); g.setFillColor(stamp); g.fill(CGRect(x: 506, y: -322, width: 24, height: 110))
        for wx in [186.0, 716.0] { g.setFillColor(paper); g.fillEllipse(in: CGRect(x: wx-86, y: -148, width: 172, height: 172)); g.setFillColor(stamp); g.fillEllipse(in: CGRect(x: wx-68, y: -130, width: 136, height: 136)); g.setFillColor(paper); g.fillEllipse(in: CGRect(x: wx-30, y: -92, width: 60, height: 60)) }
        g.restoreGState(); return
    }
    g.saveGState(); g.addPath(glass); g.clip(); grad(g, c(0x2B1650), c(0x7B2F63), -308, -216)
    g.setFillColor(c(0xFFFFFF, 0.16)); g.move(to: P(360, -210)); g.addLine(to: P(440, -320)); g.addLine(to: P(480, -320)); g.addLine(to: P(400, -210)); g.fillPath(); g.restoreGState()
    g.setFillColor(c(0xD9D2F0)); g.fill(CGRect(x: 510, y: -316, width: 15, height: 98))
    g.setStrokeColor(c(0x54438C, 0.7)); g.setLineWidth(4); g.move(to: P(518, -216)); g.addLine(to: P(522, -84)); g.strokePath()
    g.setFillColor(c(0x54438C)); g.addPath(CGPath(roundedRect: CGRect(x: 560, y: -182, width: 46, height: 11), cornerWidth: 5, cornerHeight: 5, transform: nil)); g.addPath(CGPath(roundedRect: CGRect(x: 346, y: -180, width: 46, height: 11), cornerWidth: 5, cornerHeight: 5, transform: nil)); g.fillPath()
    g.setFillColor(c(0xFFE9A6)); g.addPath(CGPath(roundedRect: CGRect(x: 22, y: -166, width: 62, height: 26), cornerWidth: 13, cornerHeight: 13, transform: nil)); g.fillPath()
    g.setFillColor(c(0xFF3B3B)); g.addPath(CGPath(roundedRect: CGRect(x: 850, y: -196, width: 42, height: 26), cornerWidth: 9, cornerHeight: 9, transform: nil)); g.fillPath()
    g.setFillColor(c(0x54438C)); g.fillEllipse(in: CGRect(x: 776, y: -196, width: 38, height: 38)); g.setFillColor(c(0x1A0B33)); g.fillEllipse(in: CGRect(x: 784, y: -188, width: 22, height: 22))
    for wx in [186.0, 716.0] {
        g.setFillColor(c(0x140826)); g.fillEllipse(in: CGRect(x: wx-84, y: -146, width: 168, height: 168)); g.setFillColor(c(0x0B0514)); g.fillEllipse(in: CGRect(x: wx-70, y: -132, width: 140, height: 140))
        g.setFillColor(c(0xCFC8E8)); g.fillEllipse(in: CGRect(x: wx-42, y: -104, width: 84, height: 84)); g.setFillColor(c(0x4B3C80)); for k in 0..<5 { let a = Double(k) * 2 * .pi / 5 - .pi/2; g.fillEllipse(in: CGRect(x: wx+cos(a)*25-9, y: -62+sin(a)*25-9, width: 18, height: 18)) }
    }
    g.restoreGState() }
func save(_ name: String, _ body: (CGContext) -> Void) {
    let g = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    g.translateBy(x: 0, y: H); g.scaleBy(x: 1, y: -1); body(g)
    try! NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2] + "/\(name).png")) }
save("A") { g in
    let hz = 830.0; dusk(g, sun: P(960, 560), radius: 440, horizon: hz)
    g.setFillColor(c(0x220C3F)); g.move(to: P(0, hz)); g.addCurve(to: P(620, hz-60), control1: P(160, hz-150), control2: P(420, hz-120)); g.addCurve(to: P(1800, hz-90), control1: P(1050, hz+40), control2: P(1500, hz-190)); g.addLine(to: P(1800, hz+10)); g.addLine(to: P(0, hz+10)); g.fillPath()
    g.saveGState(); g.clip(to: CGRect(x: 0, y: hz, width: W, height: H-hz)); grad(g, c(0x43203C), c(0x1A0E2C), hz, H); g.restoreGState()
    g.setFillColor(c(0x6FF2FC)); g.fill(CGRect(x: 0, y: hz, width: W, height: 9)); g.setFillColor(c(0xA64FC8)); g.fill(CGRect(x: 0, y: hz+20, width: W, height: 5))
    g.setFillColor(c(0xEBCB46)); for k in 0..<7 { g.addPath(CGPath(roundedRect: CGRect(x: 40 + Double(k)*270, y: 1092, width: 150, height: 16), cornerWidth: 8, cornerHeight: 8, transform: nil)) }; g.fillPath()
    let ph = 480.0, pw = ph * Double(pump.width) / Double(pump.height); drawPump(g, CGRect(x: 1190, y: 950-ph, width: pw, height: ph))
    car(g, x: 250, ground: 962, s: 1.0) }
save("B") { g in
    dusk(g, sun: P(900, 620), radius: 500, horizon: 1200)
    // Ring, key and tag.
    g.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: c(0x12041F, 0.6))
    func fob() { g.saveGState(); g.translateBy(x: 650, y: 690); g.rotate(by: 0.32)
        let blade = CGMutablePath(); blade.addRoundedRect(in: CGRect(x: -48, y: 180, width: 96, height: 330), cornerWidth: 26, cornerHeight: 26); g.setFillColor(c(0xD8D5E6)); g.addPath(blade); g.fillPath(); g.setShadow(offset: .zero, blur: 0, color: nil)
        g.setStrokeColor(c(0x8E88AD)); g.setLineWidth(12); g.setLineCap(.round); g.move(to: P(0, 240)); g.addCurve(to: P(6, 470), control1: P(34, 310), control2: P(-34, 390)); g.strokePath()
        let r = CGPath(roundedRect: CGRect(x: -160, y: -260, width: 320, height: 480), cornerWidth: 130, cornerHeight: 130, transform: nil)
        g.saveGState(); g.addPath(r); g.clip(); grad(g, c(0x3A2467), c(0x150823), -260, 220); g.restoreGState(); g.addPath(r); g.setStrokeColor(c(0x8A6BD0, 0.8)); g.setLineWidth(7); g.strokePath()
        for (k, col) in [0x6FF2FC, 0xEBCB46, 0xE5602B].enumerated() { g.setFillColor(c(0x24123F)); g.fillEllipse(in: CGRect(x: -58, y: -130 + Double(k)*118, width: 116, height: 96)); g.setFillColor(c(UInt32(col))); g.fillEllipse(in: CGRect(x: -17, y: -99 + Double(k)*118, width: 34, height: 34)) }
        g.setFillColor(c(0x0B0514)); g.fillEllipse(in: CGRect(x: -30, y: -238, width: 60, height: 60)); g.restoreGState() }
    fob()
    g.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: c(0x12041F, 0.6))
    g.saveGState(); g.translateBy(x: 1130, y: 690); g.rotate(by: -0.2)
    let tag = CGMutablePath(); tag.move(to: P(-90, -330)); tag.addLine(to: P(90, -330)); tag.addQuadCurve(to: P(128, -312), control: P(114, -330)); tag.addLine(to: P(222, -196)); tag.addQuadCurve(to: P(236, -160), control: P(236, -180)); tag.addLine(to: P(236, 300)); tag.addQuadCurve(to: P(196, 340), control: P(236, 340)); tag.addLine(to: P(-196, 340)); tag.addQuadCurve(to: P(-236, 300), control: P(-236, 340)); tag.addLine(to: P(-236, -160)); tag.addQuadCurve(to: P(-222, -196), control: P(-236, -180)); tag.addLine(to: P(-128, -312)); tag.addQuadCurve(to: P(-90, -330), control: P(-114, -330)); tag.closeSubpath()
    tag.addEllipse(in: CGRect(x: -34, y: -286, width: 68, height: 68))
    g.setFillColor(c(0xFBF1DC)); g.addPath(tag); g.fillPath(using: .evenOdd); g.setShadow(offset: .zero, blur: 0, color: nil)
    g.setStrokeColor(c(0xE5602B)); g.setLineWidth(12); g.addEllipse(in: CGRect(x: -48, y: -300, width: 96, height: 96)); g.strokePath()
    let ph = 380.0, pw = ph * Double(pump.width) / Double(pump.height); drawPump(g, CGRect(x: -pw/2+18, y: -100, width: pw, height: ph), tint: c(0x2C1147)); g.restoreGState()
    g.setStrokeColor(c(0xE9E6F5)); g.setLineWidth(20); g.addEllipse(in: CGRect(x: 694, y: 210, width: 390, height: 390)); g.strokePath(); g.setStrokeColor(c(0x8E88AD)); g.setLineWidth(5); g.addEllipse(in: CGRect(x: 705, y: 221, width: 368, height: 368)); g.strokePath() }
save("C") { g in
    g.setFillColor(c(0xF7EDD9)); g.fill(CGRect(x: 0, y: 0, width: W, height: H)); g.setStrokeColor(c(0xE3BFA8, 0.8)); g.setLineWidth(4)
    for k in 0..<12 { let y = Double(k)*112 - 20; g.move(to: P(-20, y)); var x = -20.0; while x < W { g.addCurve(to: P(x+400, y), control1: P(x+130, y-62), control2: P(x+270, y+62)); x += 400 }; g.strokePath() }
    func stamp(_ at: CGPoint, _ r: Double, _ rot: Double, _ col: CGColor, _ art: () -> Void) { g.saveGState(); g.translateBy(x: at.x, y: at.y); g.rotate(by: rot); g.setStrokeColor(col); g.setLineWidth(20); g.strokeEllipse(in: CGRect(x: -r, y: -r, width: 2*r, height: 2*r)); g.setLineWidth(8); g.strokeEllipse(in: CGRect(x: -r+34, y: -r+34, width: 2*r-68, height: 2*r-68)); art(); g.restoreGState() }
    let red = c(0xB3282D), blue = c(0x1F4FA3)
    stamp(P(1000, 600), 450, -0.12, blue) { let ph = 500.0, pw = ph*Double(pump.width)/Double(pump.height); drawPump(g, CGRect(x: -pw/2+22, y: -250, width: pw, height: ph), tint: blue) }
    g.saveGState(); g.translateBy(x: 385, y: 800); g.rotate(by: 0.14); g.setStrokeColor(red); g.setLineWidth(16); g.stroke(CGRect(x: -290, y: -180, width: 580, height: 360)); g.setLineWidth(6); g.stroke(CGRect(x: -264, y: -154, width: 528, height: 308))
    car(g, x: -216, ground: 84, s: 0.48, stamp: red); g.restoreGState() }
