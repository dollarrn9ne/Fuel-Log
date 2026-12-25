//
//  WelcomeRoadView.swift
//  Fuel Log
//
//  The pages a new user sees first: the What's New road scene (sky, sun,
//  hills, map and road), with a short list as pins along the road. The
//  car comes over the hill once and drives past them. `SplashScreenView`
//  shows it twice: what the app does, then why it asks for location.
//
//  The scene is the same drawing What's New uses (`WhatsNewStaticScene`),
//  shown at three-quarter size so the list starts higher on the page.
//

import SwiftUI

/// One point on a welcome page, shown as a pin on the road with a card beside it.
struct WelcomeFeature: Identifiable {
    let id: Int
    let symbol: String
    let color: Color
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
}

struct WelcomeRoadView: View {
    let title: LocalizedStringKey
    let features: [WelcomeFeature]
    /// Small print under the cards.
    var footnote: LocalizedStringKey?
    /// A quieter second button under Continue.
    var secondaryTitle: LocalizedStringKey?
    var onSecondary: () -> Void = {}
    /// Both buttons stop responding (a system prompt is on screen).
    var isBusy = false
    let onContinue: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// Keeps the 40pt look at the default text size and grows with it.
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 40

    /// Measured card frames, in the scene's coordinates (points on screen).
    @State private var frames: [Int: CGRect] = [:]
    @State private var columnHeight: CGFloat = 0
    @State private var geometry: WhatsNewGeometry?
    /// Where the car is, in the drawing's own units (see `scale`).
    @State private var carY: CGFloat = WelcomeRoadView.hillTop
    /// Where the car stops, just below the last pin.
    @State private var parkedY: CGFloat = WelcomeRoadView.hillTop
    @State private var hasArrived = false

    private static let space = "welcomeScene"
    /// The drawing is laid out for a tall scrolling page; at this size the
    /// sky and hills take about a third of a phone screen.
    private static let scale: CGFloat = 0.75
    /// Just past the crest, where the road first shows.
    private static let hillTop: CGFloat = 338
    /// Where the first card starts, in the drawing's units: the road has
    /// reached its lane by then.
    private static let firstCardTop: CGFloat = 476

    private var palette: WhatsNewPalette { WhatsNewPalette(isDark: colorScheme == .dark) }

    var body: some View {
        GeometryReader { proxy in
            // Read the safe area here, outside the part that ignores it
            // (inside, the insets come back as zero).
            let insets = proxy.safeAreaInsets
            let fullWidth = proxy.size.width + insets.leading + insets.trailing
            let fullHeight = proxy.size.height + insets.top + insets.bottom
            let available = max(0, fullWidth - insets.leading - insets.trailing)
            let columnWidth = min(460, available)
            let columnX = insets.leading + (available - columnWidth) / 2
            // Moves the whole scene down so the title clears the status bar
            // and still sits above the sun.
            let topShift = max(0, insets.top - 12)
            let key = LayoutKey(frames: frames, columnHeight: columnHeight, width: fullWidth,
                                columnWidth: columnWidth, columnX: columnX,
                                viewport: fullHeight - topShift)

            ZStack(alignment: .bottom) {
                ScrollView {
                    ZStack(alignment: .topLeading) {
                        if let geometry {
                            WhatsNewStaticScene(geometry: geometry, palette: palette)
                                .equatable()
                                .scaleEffect(Self.scale, anchor: .topLeading)
                                .frame(width: geometry.fullWidth * Self.scale,
                                       height: geometry.height * Self.scale, alignment: .topLeading)
                        }
                        columnContent
                            .frame(width: columnWidth)
                            .offset(x: columnX)
                        header
                            .frame(width: available)
                            .offset(x: insets.leading)
                        if let geometry {
                            WelcomeTravelLayer(geometry: geometry, scale: Self.scale, carY: carY,
                                               start: Self.hillTop, end: parkedY,
                                               pins: features.map { .init(symbol: $0.symbol, color: $0.color) })
                        }
                    }
                    // The road and map never mirror, and neither does where
                    // the cards sit beside the road; each card takes the real
                    // layout direction itself (see `columnContent`).
                    .environment(\.layoutDirection, .leftToRight)
                    .frame(width: fullWidth, alignment: .topLeading)
                    .coordinateSpace(.named(Self.space))
                    .padding(.top, topShift)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)

                continueBar(bottomInset: insets.bottom, columnWidth: min(available, 520))
            }
            .background {
                VStack(spacing: 0) {
                    palette.skyTop
                    palette.land
                }
            }
            .onChange(of: key) { _, key in rebuild(key) }
            .onAppear { rebuild(key) }
            .ignoresSafeArea()
        }
        .task(id: geometry != nil) { await drive() }
    }

    // MARK: Content

    private var header: some View {
        Text(title)
            .font(.system(size: titleSize, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.5)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity)
            .frame(height: 100)
            .padding(.top, 18)
            .padding(.horizontal, 20)
    }

    /// Space for the sky and hills, then one card per feature, then room
    /// for the Continue button.
    private var columnContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Color.clear.frame(height: Self.firstCardTop * Self.scale - 10)
            ForEach(features) { feature in
                WelcomeFeatureCard(feature: feature)
                    .environment(\.layoutDirection, layoutDirection)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { frame in
                        frames[feature.id] = frame
                    }
                    .padding(.leading, 56)
                    .padding(.trailing, 16)
            }
            if let footnote {
                // On its own card: straight on the map, small print loses
                // too much contrast to the streets and river behind it.
                Text(footnote)
                    .font(.footnote)
                    .foregroundStyle(.primary.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .modifier(GlassSurface(shape: RoundedRectangle(cornerRadius: 22, style: .continuous), fallback: .material, useGlass: true))
                    .environment(\.layoutDirection, layoutDirection)
                    .padding(.leading, 56)
                    .padding(.trailing, 16)
            }
            // Room for the buttons and their fade, with the parked car
            // clear of both.
            Color.clear.frame(height: secondaryTitle == nil ? 180 : 224)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            columnHeight = height
        }
    }

    private func continueBar(bottomInset: CGFloat, columnWidth: CGFloat) -> some View {
        let secondaryHeight: CGFloat = secondaryTitle == nil ? 0 : 44
        return VStack(spacing: 2) {
            Button(action: onContinue) {
                Text("Continue")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .modifier(WhatsNewContinueSurface(reduceTransparency: reduceTransparency))
            if let secondaryTitle {
                Button(action: onSecondary) {
                    Text(secondaryTitle)
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.primary)
            }
        }
        .disabled(isBusy)
        .frame(maxWidth: columnWidth)
        .padding(.horizontal, 24)
        .padding(.bottom, max(bottomInset, 12) + 4)
        .frame(maxWidth: .infinity)
        // Content fades into the land behind the buttons, so no sliver of
        // text shows below them.
        .background(alignment: .bottom) {
            let buttonZone = 54 + secondaryHeight + max(bottomInset, 12) + 4
            VStack(spacing: 0) {
                LinearGradient(colors: [palette.land.opacity(0), palette.land], startPoint: .top, endPoint: .bottom)
                    .frame(height: 36)
                palette.land.frame(height: buttonZone)
            }
            .allowsHitTesting(false)
        }
    }

    // MARK: Geometry

    private struct LayoutKey: Equatable {
        let frames: [Int: CGRect]
        let columnHeight, width, columnWidth, columnX, viewport: CGFloat
    }

    /// Builds the road and map once every card has been measured. Sizes
    /// are divided by `scale` because the drawing is shown scaled down.
    private func rebuild(_ key: LayoutKey) {
        guard key.columnWidth > 0, key.columnHeight > 0,
              features.allSatisfy({ key.frames[$0.id] != nil }) else { return }
        let scale = Self.scale
        let height = max(key.viewport, key.columnHeight) / scale
        let cards = features.compactMap { key.frames[$0.id] }
            .map { WhatsNewRoad.Card(top: $0.minY / scale, height: $0.height / scale) }
        // No final bend here: the road carries on off the bottom of the page.
        let end = WhatsNewRoad.Card(top: height + 400, height: 0)
        let road = WhatsNewRoad(width: key.columnWidth / scale, height: height, viewport: key.viewport / scale, cards: cards, end: end)
        let map = WhatsNewRoad(width: key.width / scale, height: height, viewport: key.viewport / scale, cards: cards, end: end)
        geometry = WhatsNewGeometry(road: road, map: map, columnX: key.columnX / scale, fullWidth: key.width / scale,
                                    height: height, cardMids: cards.map(\.mid), version: (geometry?.version ?? 0) + 1)
        parkedY = (cards.last.map { $0.top + $0.height } ?? Self.firstCardTop) + 56
        if hasArrived { carY = parkedY }
    }

    /// The car's one drive down the road. With Reduce Motion it is simply
    /// parked at the end, with every pin already lit.
    private func drive() async {
        guard geometry != nil, !hasArrived else { return }
        if reduceMotion {
            carY = parkedY
            hasArrived = true
            return
        }
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled else { return }
        withAnimation(.easeInOut(duration: 3.2)) { carY = parkedY }
        try? await Task.sleep(for: .seconds(3.3))
        hasArrived = true
    }
}

// MARK: - Feature card

private struct WelcomeFeatureCard: View {
    let feature: WelcomeFeature

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(feature.title)
                .font(.headline)
            Text(feature.detail)
                .font(.subheadline)
                .foregroundStyle(.primary.opacity(0.8))
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(GlassSurface(shape: RoundedRectangle(cornerRadius: 22, style: .continuous), fallback: .material, useGlass: true))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Car and pins

/// The gold lane dashes, the pins and the car. Animatable on the car's
/// position so one `withAnimation` drives it along the road's curve.
private struct WelcomeTravelLayer: View, Animatable {
    struct PinStyle { let symbol: String; let color: Color }

    let geometry: WhatsNewGeometry
    let scale: CGFloat
    /// In the drawing's units.
    var carY: CGFloat
    let start, end: CGFloat
    let pins: [PinStyle]

    var animatableData: CGFloat {
        get { carY }
        set { carY = newValue }
    }

    var body: some View {
        let road = geometry.road
        let spot = road.spot(atY: carY)
        let angle = Angle(radians: atan2(spot.tangent.dy, spot.tangent.dx)) - .degrees(90)
        let progress = end > start ? min(1, max(0, (carY - start) / (end - start))) : 1
        ZStack(alignment: .topLeading) {
            WhatsNewGoldDashes(geometry: geometry, carY: carY)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: geometry.fullWidth * scale, height: geometry.height * scale, alignment: .topLeading)
            // Pins keep their full size (they are the features' icons) and
            // sit on the road beside each card.
            ForEach(Array(pins.enumerated()), id: \.offset) { index, pin in
                if geometry.cardMids.indices.contains(index) {
                    let mid = geometry.cardMids[index]
                    let reached = carY >= mid - 8
                    WhatsNewPin(symbol: pin.symbol, color: pin.color, reached: reached, scale: 1)
                        .animation(.easeOut(duration: 0.25), value: reached)
                        .position(x: (geometry.columnX + road.spot(atY: mid).x) * scale, y: mid * scale)
                }
            }
            WhatsNewCar(fraction: progress)
                .rotationEffect(angle)
                .scaleEffect(max(0.05, spot.width / WhatsNewRoad.roadWidth) * scale)
                .position(x: (geometry.columnX + spot.x) * scale, y: spot.y * scale)
        }
        .frame(width: geometry.fullWidth * scale, height: geometry.height * scale, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension WelcomeFeature {
    /// What the app does (the first page).
    static let appFeatures: [WelcomeFeature] = [
        .init(id: 0, symbol: "fuelpump.fill", color: Color(whatsNewHex: 0x0A7CFF),
              title: "Fuel and Efficiency",
              detail: "Log every fill-up and see your economy and costs over time."),
        .init(id: 1, symbol: "bolt.fill", color: Color(whatsNewHex: 0x2FA84F),
              title: "EV Charging",
              detail: "Track charging sessions, plans and what each one costs."),
        .init(id: 2, symbol: "wrench.and.screwdriver.fill", color: Color(whatsNewHex: 0xE8801A),
              title: "Maintenance",
              detail: "Service history, documents and reminders in one place."),
        .init(id: 3, symbol: "map.fill", color: Color(whatsNewHex: 0x12989E),
              title: "Trips",
              detail: "Record trips and estimate what a drive will cost."),
        .init(id: 4, symbol: "person.2.fill", color: Color(whatsNewHex: 0xD8437A),
              title: "Family Sharing",
              detail: "Share a vehicle so everyone's fill-ups land in one log."),
        .init(id: 5, symbol: "applewatch", color: Color(whatsNewHex: 0x6A58DE),
              title: "Always at Hand",
              detail: "Widgets, Apple Watch and Siri keep your numbers a glance away.")
    ]

    /// Why the app asks for location (the second page).
    static let locationReasons: [WelcomeFeature] = [
        .init(id: 0, symbol: "mappin.and.ellipse", color: Color(whatsNewHex: 0x0A7CFF),
              title: "Nearby Stations",
              detail: "Pick from the stations and service centers around you when you log."),
        .init(id: 1, symbol: "clock.arrow.circlepath", color: Color(whatsNewHex: 0xE8801A),
              title: "Places You've Been",
              detail: "Back at a station you've used before? Fuel Log fills it in for you."),
        .init(id: 2, symbol: "map.fill", color: Color(whatsNewHex: 0x12989E),
              title: "Trips",
              detail: "Mark where a trip starts and where it ends.")
    ]
}
