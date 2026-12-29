// xcode: set sdk=iOS

//
//  ReusableComponents.swift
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

// MARK: - Reusable UI Components
struct FormTextField: View {
    let title: LocalizedStringKey
    let placeholder: LocalizedStringKey
    @Binding var text: String
    var keyboardType: UIKeyboardType = .default

    var body: some View {
        HStack {
            Text(title)
            TextField(placeholder, text: $text)
                .multilineTextAlignment(.trailing)
                .keyboardType(keyboardType)
        }
    }
}

struct LocationField: View {
    let title: LocalizedStringKey
    let placeholder: LocalizedStringKey
    @Binding var text: String
    let onMapTap: () -> Void
    
    var body: some View {
        HStack {
            Text(title)
            TextField(placeholder, text: $text)
                .multilineTextAlignment(.trailing)
            Button(action: onMapTap) {
                Image(systemName: "map.fill").foregroundColor(.accentColor)
            }
            .accessibilityLabel("Choose on Map")
        }
    }
}

struct ProgressOverlay: View {
    let title: LocalizedStringKey
    let progress: Double
    
    var body: some View {
        ZStack {
            Color.black.opacity(0.4).ignoresSafeArea()
            VStack(spacing: 16) {
                Text(title).font(.headline)
                ProgressView(value: progress, total: 1.0).progressViewStyle(.linear)
                    .accessibilityLabel(title)
                Text(progress, format: .percent.precision(.fractionLength(0))).font(.subheadline).accessibilityHidden(true)
            }
            .padding(24)
            .background(Color(uiColor: .systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(40)
        }
    }
}

struct SuccessOverlay: View {
    let title: LocalizedStringKey
    
    var body: some View {
        ZStack {
            Color.black.opacity(0.4).ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 50))
                    .foregroundStyle(.green)
                    .accessibilityHidden(true)
                Text(title).font(.headline)
            }
            .accessibilityElement(children: .combine)
            .padding(32)
            .background(Color(uiColor: .systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(radius: 10)
        }
    }
}

struct SelectedEventCard: View {
    let event: VehicleEvent
    let onTap: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: event.icon).foregroundStyle(event.color)
                Text(event.title).font(.headline)
                Spacer()
                Image(systemName: "chevron.forward").font(.caption.weight(.bold)).foregroundColor(.secondary)
            }
            HStack {
                Text(event.date, style: .date)
                Spacer()
                Text(event.cost, format: .currency(code: event.vehicle?.currencyRaw ?? "USD")).fontWeight(.bold)
            }
            .font(.body).foregroundStyle(.secondary)
        }
        .padding()
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding()
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .accessibilityAddTraits(.isButton)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens this log")
    }
}


