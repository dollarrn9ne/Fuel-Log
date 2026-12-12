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
    /// Keeps the 40pt look at the default text size and grows with it.
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 40
    @State private var currentStep = 0
    @StateObject private var locationManager = CurrentLocationManager()

    var body: some View {
        ZStack {
            if currentStep == 0 {
                welcomeView
                    .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)))
            } else {
                locationView
                    .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)))
            }
        }
        .animation(.spring(response: 0.6, dampingFraction: 0.9), value: currentStep)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
    }
    
    private var welcomeView: some View {
        VStack {
            Spacer()
            AppLogoIcon()
                .frame(width: 120, height: 120)
                .shadow(color: .black.opacity(0.2), radius: 15, x: 0, y: 8)
                .padding(.bottom, 24)
            Text("Welcome to\nFuel Log")
                .font(.system(size: titleSize, weight: .heavy, design: .rounded))
                .multilineTextAlignment(.center)
                .padding(.bottom, 48)
            VStack(alignment: .leading, spacing: 32) {
                FeatureRow(icon: "fuelpump.fill", color: .blue, title: "Track Fuel & Efficiency", description: "Easily log your fill-ups and monitor your vehicle's fuel efficiency over time.")
                FeatureRow(icon: "wrench.and.screwdriver.fill", color: .orange, title: "Maintenance Logs", description: "Keep a detailed history of services.")
                FeatureRow(icon: "map.fill", color: .green, title: "Trip Tracking", description: "Record trips, categorize them, and calculate expected costs on the go.")
            }.padding(.horizontal, 32).centredContentColumn()
            Spacer()
            Button {
                currentStep = 1
            } label: {
                Text("Continue")
                    .font(.headline.weight(.bold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .padding(.horizontal, 24)
            .centredContentColumn()
            .padding(.bottom, 40)
        }
    }
    
    private var locationView: some View {
        VStack {
            Spacer()
            Image(systemName: "location.circle.fill")
                .resizable()
                .scaledToFit()
                .accessibilityHidden(true)
                .frame(width: 120, height: 120)
                .foregroundStyle(.blue, Color.blue.opacity(0.2))
                .shadow(color: .blue.opacity(0.3), radius: 15, x: 0, y: 8)
                .padding(.bottom, 24)
            Text("Location Services")
                .font(.system(size: titleSize, weight: .heavy, design: .rounded))
                .multilineTextAlignment(.center)
                .padding(.bottom, 48)
            VStack(alignment: .leading, spacing: 32) {
                FeatureRow(icon: "mappin.and.ellipse", color: .blue, title: "Nearby Stations", description: "Find nearby gas and service centers to easily log fill-ups and maintenance.")
                FeatureRow(icon: "clock.arrow.circlepath", color: .orange, title: "Locate Previous Data", description: "Automatically remember and auto-fill previous locations when logging.")
                FeatureRow(icon: "map.fill", color: .green, title: "Trip Tracking", description: "Effortlessly track your starting and ending coordinates for road trips.")
            }.padding(.horizontal, 32).centredContentColumn()
            Spacer()
            Button {
                locationManager.requestLocation()
                hasSeenSplash = true
            } label: {
                Text("Continue")
                    .font(.headline.weight(.bold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .padding(.horizontal, 24)
            .centredContentColumn()
            .padding(.bottom, 40)
        }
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

