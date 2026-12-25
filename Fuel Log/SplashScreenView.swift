// xcode: set sdk=iOS

//
//  SplashScreenView.swift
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

// MARK: - App Logo
/// The app's own icon, wherever the app shows it (About, splash, lock
/// screen). Follows the user's App Icon choice (requested directly), via
/// the preview image set for the selected icon - "AppLogo" for the Original.
struct AppLogoIcon: View {
    var body: some View {
        Image(AppIconState.shared.current.previewAssetName)
            .resizable()
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            // Decorative wherever it appears: a title names the app next to it.
            .accessibilityHidden(true)
    }
}

// MARK: - Splash Screen
struct SplashScreenView: View {
    @Binding var hasSeenSplash: Bool
    @State private var currentStep = 0
    @State private var isAskingForLocation = false
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var locationManager = CurrentLocationManager()

    var body: some View {
        ZStack {
            // Both pages share the road scene, so they cross-fade in place
            // instead of sliding.
            if currentStep == 0 {
                WelcomeRoadView(title: "Welcome to\nFuel Log", features: WelcomeFeature.appFeatures) {
                    currentStep = 1
                }
                .transition(.opacity)
            } else {
                WelcomeRoadView(title: "Use Your\nLocation", features: WelcomeFeature.locationReasons,
                                footnote: "Fuel Log only uses your location while the app is open. You can change this in Settings at any time.",
                                secondaryTitle: "Not Now", onSecondary: { hasSeenSplash = true },
                                isBusy: isAskingForLocation) {
                    askForLocation()
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: currentStep)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        // The system prompt makes the app inactive while it is up. Coming
        // back without an answer (it can be dismissed by leaving the app)
        // must not leave the page with its buttons switched off.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, isAskingForLocation else { return }
            if locationManager.needsAuthorizationPrompt {
                isAskingForLocation = false
            } else {
                hasSeenSplash = true
            }
        }
    }

    /// Asks for location and keeps this page up until the system prompt has
    /// been answered, so the prompt appears over the page that explains it.
    private func askForLocation() {
        guard locationManager.needsAuthorizationPrompt else {
            // Already answered (allowed or denied) on an earlier launch.
            locationManager.requestLocation()
            hasSeenSplash = true
            return
        }
        isAskingForLocation = true
        locationManager.onAuthorizationDecided = { hasSeenSplash = true }
        locationManager.requestLocation()
    }
}

struct FeatureRow: View {
    let icon: String
    let color: Color
    private let title: Text
    private let description: Text
    @ScaledMetric(relativeTo: .title) private var iconSize: CGFloat = 36
    @ScaledMetric(relativeTo: .title) private var iconColumn: CGFloat = 44

    /// Literal titles go through the String Catalog.
    init(icon: String, color: Color, title: LocalizedStringKey, description: LocalizedStringKey) {
        self.icon = icon; self.color = color
        self.title = Text(title); self.description = Text(description)
    }

    /// For text that is already localized (the What's New notes).
    init(icon: String, color: Color, verbatimTitle: String, verbatimDescription: String) {
        self.icon = icon; self.color = color
        self.title = Text(verbatim: verbatimTitle); self.description = Text(verbatim: verbatimDescription)
    }

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: icon).font(.system(size: iconSize)).foregroundColor(color).frame(width: iconColumn).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) { title.font(.headline.weight(.bold)); description.font(.subheadline).foregroundColor(.secondary) }
        }
    }
}

