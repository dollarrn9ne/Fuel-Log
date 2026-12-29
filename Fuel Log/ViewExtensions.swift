// xcode: set sdk=iOS

//
//  ViewExtensions.swift
//  Fuel Log
//
//  Created by Denis Yeremuk on 3/12/26.
//

import SwiftUI
import CoreData
import Charts
import CoreLocation
import MapKit
import PhotosUI
import StoreKit
import UniformTypeIdentifiers
import Combine
#if canImport(UIKit)
import UIKit
#endif
import UserNotifications
@preconcurrency import Vision
import VisionKit
import AppIntents
import LocalAuthentication
import FuelLogShared

/// What a translucent surface falls back to when glass isn't drawn: a
/// solid colour (cards) or the system material (round floating controls).
enum GlassFallback {
    case color(UIColor)
    case material
}

/// The app's one translucent surface, so the accessibility settings the
/// system doesn't apply to custom chrome are honoured in one place (see
/// docs/design-checklist.md §9): Reduce Transparency swaps glass and
/// material for a solid fill, and both it and Increase Contrast add a
/// defined border - under Reduce Transparency the solid fills can land on
/// a panel of the same colour (seen 2026-12-17: the header icons and the
/// search field vanished into the sheet), so the edge carries the shape.
struct GlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    let fallback: GlassFallback
    let useGlass: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        surface(content)
            .overlay {
                if contrast == .increased || reduceTransparency {
                    shape.strokeBorder(Color.primary.opacity(0.35), lineWidth: 1)
                }
            }
    }

    @ViewBuilder
    private func surface(_ content: Content) -> some View {
        if reduceTransparency {
            content.background(solidColor, in: shape)
        } else if #available(iOS 26.0, *), useGlass {
            content.glassEffect(.regular, in: shape)
        } else {
            switch fallback {
            case .color(let color): content.background(Color(uiColor: color), in: shape)
            case .material: content.background(.regularMaterial, in: shape)
            }
        }
    }

    private var solidColor: Color {
        switch fallback {
        case .color(let color): return Color(uiColor: color)
        case .material: return Color(uiColor: .secondarySystemGroupedBackground)
        }
    }
}

extension View {
    /// A card: Liquid Glass where available, else a solid rounded fill.
    /// Liquid Glass applies a vibrancy foreground treatment to its content, so
    /// it only stays legible over content with contrast beneath it (e.g. a map
    /// or a sheet material). On flat backgrounds the text washes out, so callers
    /// there pass `useGlass: false` to get the solid card instead.
    func applyLiquidGlassOrBackground(cornerRadius: CGFloat, fallbackColor: UIColor = .secondarySystemGroupedBackground, useGlass: Bool = true) -> some View {
        modifier(GlassSurface(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), fallback: .color(fallbackColor), useGlass: useGlass))
    }

    /// The round face of a floating control (map buttons, quick icons,
    /// close buttons): glass where available, the system material before
    /// that. Size the content first; the circle takes the content's frame.
    func glassCircle() -> some View {
        modifier(GlassSurface(shape: Circle(), fallback: .material, useGlass: true))
    }
}

// MARK: - Press feedback

/// Touch-down feedback for the custom buttons (pills, round glass
/// controls, card rows): the label scales to 0.97 and dims a little the
/// instant it is pressed, 100 ms ease-out, and comes back the same way on
/// release (docs/design-checklist.md §9). Opacity only under Reduce
/// Motion. Unlike the default style it adds no tint, so `.plain` call
/// sites move over without their foreground colours changing.
struct PressFeedbackButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressFeedbackButtonStyle {
    static var pressFeedback: PressFeedbackButtonStyle { PressFeedbackButtonStyle() }
}

extension View {
    /// Caps a centred column of content so it doesn't stretch the full width of a
    /// roomy window. Buttons spanning ~1900pt on an iPad read as a phone layout
    /// blown up, and a capsule that wide stops looking like a button at all.
    ///
    /// Harmless on iPhone, where the window is narrower than the cap anyway.
    ///
    /// Caps, then expands again. The second frame matters: capping alone made the
    /// parent shrink to its widest child, since the full-width button was the only
    /// thing keeping it greedy - which left the background as a narrow column with
    /// bare window either side. Expanding after the cap keeps the container
    /// full-width and centres the capped content inside it.
    func centredContentColumn(maxWidth: CGFloat = 460) -> some View {
        frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
    }
}

extension View {
    /// Sheets default to a small form size on iPad, which crops a long form part
    /// way down and leaves it looking cramped and boxed in. Page sizing gives it
    /// room to breathe.
    ///
    /// No effect on iPhone, where a sheet fills the width regardless.
    ///
    /// - Parameter duoLeadingWidth: The side panel layouts only - Duo's inner
    ///   display and an iPad in landscape (`nil` everywhere else, which keeps
    ///   the normal centred sheet). Docks the sheet to the
    ///   leading edge and caps its width at this value, in both fully-open
    ///   and book-mode poses - the app's own side panel always occupies the
    ///   trailing half (against the hinge in book mode), so the data-entry
    ///   sheet takes the other, leading half instead of covering it or
    ///   spilling across the hinge. Requested directly: data-input sheets
    ///   should occupy a definite side of the screen on Duo, not float
    ///   centered over the map the way they do on a real iPad.
    func roomySheetOnPad(duoLeadingWidth: CGFloat? = nil) -> some View {
        presentationSizing(.page.fitted(horizontal: duoLeadingWidth != nil, vertical: false))
            .modifier(DuoSheetPlacement(leadingWidth: duoLeadingWidth))
    }
}

/// Bridges `View.presentationPlacement(_:)` (iOS 27.0+) the same way
/// `HingeTracker` bridges `onHingeChange` - callers pass a plain
/// `CGFloat?` instead of needing the real `PresentationPlacement` type,
/// which isn't available pre-27.0 (this app's deployment target is 26.2).
/// A no-op on older OSes and when `leadingWidth` is `nil`: the sheet keeps
/// its default, centred placement and `.page`'s own width.
///
/// The explicit `.frame(width:)` is what actually caps the presentation's
/// width - `.presentationSizing(.fitted)` only proposes `nil` so the
/// content's own frame decides the size, per Apple's own documented
/// pattern for fixed-size sheets. `.page`'s default horizontal sizing
/// otherwise sizes well past this fixed-width content, which bled across
/// the hinge/panel boundary on-device.
private struct DuoSheetPlacement: ViewModifier {
    let leadingWidth: CGFloat?

    func body(content: Content) -> some View {
        if #available(iOS 27.0, *), let leadingWidth {
            content
                .frame(width: leadingWidth)
                .presentationPlacement(.leading)
        } else {
            content
        }
    }
}

// MARK: - Price entry in cents

/// Australia and New Zealand quote pump prices in cents (277.9, meaning
/// $2.779/L). With this on, the fill-up form's price field is typed and
/// shown in cents and converted on the way in and out; everything stored
/// and displayed elsewhere stays in currency units. User request. Settings
/// > Appearance.
enum PriceEntry {
    static let centsKey = "priceEntryInCents"
}

// MARK: - Service logging feature flag

/// Whether the app shows anything to do with servicing: the Service quick
/// action, the Service Logs tab, maintenance-due alerts and reminders, the
/// service report, the Home Screen / Siri / menu entry points. User request
/// (App Store feedback): a fuel-only owner was "always greeted with a big red
/// icon" about an oil change they'll never log here. Off hides, never
/// deletes - every ServiceRecord stays, and flipping it back on restores
/// everything. Settings > Appearance.
///
/// AdBlue / DEF refills are stored as services (see the AdBlue feature
/// notes), so turning this off also hides AdBlue logging; Settings warns
/// before letting a garage with an AdBlue vehicle do that.
enum ServiceLogging {
    static let storageKey = "serviceLoggingEnabled"
    /// For non-view code (reminders, widget snapshot, App Intents, the app
    /// delegate's quick actions). Views read the same key via @AppStorage.
    static var isEnabled: Bool { UserDefaults.standard.object(forKey: storageKey) as? Bool ?? true }
}

extension Double {
    var odometerString: String {
        if self == self.rounded() {
            return String(Int(self))
        }
        return String(self)
    }
}

// MARK: - Reduce Motion

/// Honours the Reduce Motion setting for the app's own animations: with it on,
/// state changes under this modifier apply without motion. System-driven
/// presentations (sheets, menus, navigation) already respect the setting.
struct ReduceMotionRespecting: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transaction { transaction in
            if reduceMotion { transaction.animation = nil }
        }
    }
}

extension View {
    /// Apply once at the root of a scene.
    func respectingReduceMotion() -> some View { modifier(ReduceMotionRespecting()) }
}

// MARK: - Haptics

/// The few haptics the app adds itself, tied to the user's own actions.
/// Native controls supply their own; these mark the moments a form commits.
extension Color {
    /// Orange and green that keep white large text at 3:1 or better (the
    /// system shades sit near 2.2:1). Used for the dashboard action pills.
    static let accessibleOrange = Color(red: 0.86, green: 0.46, blue: 0)
    static let accessibleGreen = Color(red: 0.18, green: 0.62, blue: 0.29)
    /// Warning text that reads on grouped backgrounds in light mode (system
    /// orange is about 2.2:1 on white) while staying system orange in dark.
    static let warningText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemOrange : UIColor(red: 0.70, green: 0.35, blue: 0, alpha: 1)
    })
}

enum Haptics {
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

extension View {
    /// Removes a view in the Mac (Mac Catalyst) build, for controls that need
    /// iPhone or iPad hardware, like the document camera. The Mac keeps the
    /// photo picker and drag-and-drop paths next to them.
    @ViewBuilder
    func iPhoneOnly() -> some View {
        #if targetEnvironment(macCatalyst)
        EmptyView()
        #else
        self
        #endif
    }

    /// Mac build only: draws a `Menu` with its own SwiftUI label instead of
    /// the Mac's bordered pop-up button. The pop-up button sizes itself to
    /// its full title and never shrinks, so a long vehicle name pushed the
    /// dashboard header wider than the side panel and off the window.
    /// A tooltip for an icon-only control on the Mac, where the pointer can
    /// rest on it. Left off elsewhere: on iOS `help` becomes a VoiceOver
    /// hint and would change what these buttons announce.
    @ViewBuilder
    func macHelp(_ text: LocalizedStringKey) -> some View {
        #if targetEnvironment(macCatalyst)
        help(text)
        #else
        self
        #endif
    }

    @ViewBuilder
    func macPlainMenuButton() -> some View {
        #if targetEnvironment(macCatalyst)
        buttonStyle(.plain)
        #else
        self
        #endif
    }

    /// Mac build only: a context menu carrying a row's swipe actions. Swiping
    /// a row needs a trackpad or a finger, so with a mouse these actions would
    /// be out of reach; a secondary click (or touch and hold on a touch
    /// display) opens the menu instead. iPhone and iPad keep their swipes and
    /// are left unchanged.
    @ViewBuilder
    func macContextMenu<MenuItems: View>(@ViewBuilder _ menuItems: () -> MenuItems) -> some View {
        #if targetEnvironment(macCatalyst)
        contextMenu(menuItems: menuItems)
        #else
        self
        #endif
    }
}

/// Whether the app is running as a Mac app. A runtime check rather than
/// `#if targetEnvironment(macCatalyst)` where the two branches hold different
/// user-facing text: both strings then compile on every platform, so the
/// String Catalog keeps them however the project was last built.
enum MacWording {
    static let isMac = ProcessInfo.processInfo.isMacCatalystApp
}

// MARK: - Form Title

// MARK: - Duo in right-to-left languages

extension EnvironmentValues {
    /// The reading direction for text and forms, set only where the layout
    /// around them is pinned left to right (see `DuoFixedColumnLayout`).
    @Entry var contentLayoutDirection: LayoutDirection? = nil
}

/// Duo's clock and camera column is on the physical right in every language,
/// and the dashboard docks its panel and buttons to it as "trailing". In a
/// right-to-left language trailing is the left, so the panel went to the far
/// side and the buttons landed on top of it. While that column is there, the
/// dashboard's arrangement is laid out left to right and only its content
/// (`contentLayoutDirection`) keeps the language's own direction.
struct DuoFixedColumnLayout: ViewModifier {
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var hasRightColumn = false

    func body(content: Content) -> some View {
        let isPinned = layoutDirection == .rightToLeft && hasRightColumn
        content
            .environment(\.layoutDirection, isPinned ? .leftToRight : layoutDirection)
            .environment(\.contentLayoutDirection, isPinned ? layoutDirection : nil)
            // Read outside the override: here "leading" is the right edge. A
            // regular iPhone's landscape inset stays well under 70.
            .onGeometryChange(for: Bool.self) { proxy in
                proxy.safeAreaInsets.leading > 70
            } action: { hasRightColumn = $0 }
    }
}

extension View {
    /// Inline navigation title for a form that has Cancel and Save in its
    /// toolbar. Longer languages (German, Russian, French) lose a one-line
    /// title to an ellipsis between those wider buttons, so when one line
    /// does not fit the title wraps onto two. A title that fits on one line
    /// (English) looks exactly as the system draws it.
    func formTitle(_ title: Text) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    ViewThatFits(in: .horizontal) {
                        title.font(.headline).lineLimit(1)
                        title.font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityAddTraits(.isHeader)
                }
            }
    }
}
