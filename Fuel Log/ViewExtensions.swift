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

extension View {
    @ViewBuilder
    func applyLiquidGlassOrBackground(cornerRadius: CGFloat, fallbackColor: UIColor = .secondarySystemGroupedBackground, useGlass: Bool = true) -> some View {
        // Liquid Glass applies a vibrancy foreground treatment to its content, so
        // it only stays legible over content with contrast beneath it (e.g. a map
        // or a sheet material). On flat backgrounds the text washes out, so callers
        // there pass `useGlass: false` to get the solid card instead.
        if #available(iOS 26.0, *), useGlass {
            self.glassEffect(in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            self.background(Color(uiColor: fallbackColor), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }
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
