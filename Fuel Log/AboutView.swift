// xcode: set sdk=iOS

//
//  AboutView.swift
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
import MessageUI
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

// MARK: - About View
struct AboutView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.requestReview) private var requestReview
    @StateObject private var storeKit = StoreKitManager()
    @State private var showingSimulatorReviewNote = false
    @State private var showingProblemComposer = false
    @State private var showingMailUnavailable = false

    static let developerEmail = "imotosung@icloud.com"

    /// In-app composer when Mail is set up (it can carry the crash report);
    /// otherwise the mailto link, which the user's default mail app handles;
    /// and if nothing claims that either, an alert that copies the report.
    private func reportProblem() {
        if MFMailComposeViewController.canSendMail() {
            showingProblemComposer = true
            return
        }
        guard let url = ProblemReport.mailURL(to: Self.developerEmail) else { return }
        openURL(url) { accepted in
            if !accepted { showingMailUnavailable = true }
        }
    }

    private var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        return String(localized: "Version \(version)")
    }

    private var isErrorPresented: Binding<Bool> {
        Binding(get: { storeKit.errorMessage != nil }, set: { if !$0 { storeKit.errorMessage = nil } })
    }

    // A plain VStack rather than a List: a List is always a scroll view, and
    // this page's content is short enough to lay out statically on one
    // screen (including Duo's shorter outer display) without needing one.
    // The 4 action rows are grouped into a single card instead of a List
    // Section, so there's one section, not several.
    var body: some View {
        VStack(spacing: 16) {
            AppLogoIcon()
                .frame(width: 90, height: 90)
                .shadow(color: .black.opacity(0.15), radius: 10, x: 0, y: 5)

            Text("Fuel Log")
                .font(.title2.weight(.bold))

            VStack(spacing: 6) {
                Text("Jeremiah 29:11")
                    .foregroundStyle(.secondary)

                Text("Made in California, by a Ukrainian")
                    .foregroundStyle(.secondary)

                Text("No Subscription, Ever.")
                    .fontWeight(.bold)
                    .foregroundStyle(.primary)
            }
            .font(.subheadline)

            VStack(spacing: 0) {
                aboutRow(systemImage: "envelope.fill", title: "Email Developer") {
                    if let url = URL(string: "mailto:\(Self.developerEmail)") { openURL(url) }
                }
                Divider().padding(.leading, 56)

                aboutRow(systemImage: "exclamationmark.bubble.fill", title: "Report a Problem") {
                    reportProblem()
                }
                Divider().padding(.leading, 56)

                aboutRow(systemImage: "star.fill", title: "Rate and Review") {
                    #if targetEnvironment(simulator)
                    showingSimulatorReviewNote = true
                    #else
                    requestReview()
                    #endif
                }
                Divider().padding(.leading, 56)

                aboutRow(systemImage: "paperplane.fill", title: "Telegram Updates") {
                    if let url = URL(string: "https://t.me/+OaIw90MuUt9iYmI5") { openURL(url) }
                }
                Divider().padding(.leading, 56)

                Menu {
                    ForEach(SupportTier.allCases) { tier in
                        Button(storeKit.displayPrice(for: tier)) {
                            Task { await storeKit.purchase(tier) }
                        }
                    }
                } label: {
                    HStack(spacing: 16) {
                        Image(systemName: "heart.fill")
                            .foregroundStyle(storeKit.hasPurchasedSupport ? .pink : .blue)
                            .font(.title3)
                            .frame(width: 24)

                        VStack(alignment: .leading) {
                            Text("Support Developer")
                                .foregroundStyle(.primary)
                            Text(storeKit.hasPurchasedSupport
                                 ? LocalizedStringKey("Thank you for your support!")
                                 : LocalizedStringKey("Choose an amount to tip"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if storeKit.isPurchasing {
                            ProgressView()
                        } else {
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                // On the Mac a Menu is a native pop-up button that draws its
                // own compact title; plain keeps the row laid out like the
                // ones above it.
                .macPlainMenuButton()
                .disabled(storeKit.isPurchasing)
            }
            // Flat background, not Liquid Glass: this card sits over a plain
            // backdrop (no map/content with contrast behind it the way the
            // glass panels elsewhere in the app have), and every other
            // Settings section's own card is a Form row's flat system
            // background. Glass here read as visibly inconsistent once
            // seen side-by-side with those in the iPad/Duo split-view
            // detail pane, where switching between sections makes the
            // difference obvious in a way a standalone phone screen never
            // showed.
            .applyLiquidGlassOrBackground(cornerRadius: 14, fallbackColor: .secondarySystemGroupedBackground, useGlass: false)

            Spacer(minLength: 0)

            VStack(spacing: 6) {
                Text(verbatim: "@Motosung, \(Calendar.current.component(.year, from: .now))")
                Text(appVersion)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .padding(.bottom, 8)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("About Fuel Log")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Thank you for your support!", isPresented: $storeKit.purchaseCompleted) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Thank you for your support. Without you, this wouldn't be possible.")
        }
        .alert("Support Developer", isPresented: isErrorPresented) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(storeKit.errorMessage ?? "")
        }
        .sheet(isPresented: $showingProblemComposer) {
            ProblemReportComposer(address: Self.developerEmail)
                .ignoresSafeArea()
        }
        .alert("Mail Isn't Set Up", isPresented: $showingMailUnavailable) {
            Button("Copy Report") { UIPasteboard.general.string = ProblemReport.body(attachingCrashReport: false) }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Copy the report and email it to \(Self.developerEmail) from any mail app.")
        }
        .alert("Rating Is Only on Real Devices", isPresented: $showingSimulatorReviewNote) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("The App Store rating prompt doesn't appear in the Simulator. Run Fuel Log on a real iPhone to rate and review.")
        }
    }

    @ViewBuilder
    private func aboutRow(systemImage: String, title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: systemImage)
                    .foregroundStyle(.blue)
                    .font(.title3)
                    .frame(width: 24)

                Text(title)
                    .foregroundStyle(.primary)

                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}



// MARK: - Problem report

/// A pre-addressed email for reporting a problem. Crash logs never reach
/// the developer directly (Apple only forwards them from people who opted
/// into sharing analytics), so the body carries what the device knows -
/// app and OS version, model, language - and tells the person where iOS
/// keeps the crash log so they can attach it.
enum ProblemReport {
    static func mailURL(to address: String) -> URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = address
        components.queryItems = [
            URLQueryItem(name: "subject", value: String(localized: "Fuel Log Problem Report")),
            URLQueryItem(name: "body", value: body(attachingCrashReport: false))
        ]
        return components.url
    }

    /// The crash reports worth attaching: the newest one, if any.
    static var attachments: [URL] { CrashReportStore.shared.latestReport.map { [$0] } ?? [] }

    static func body(attachingCrashReport: Bool) -> String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        let device = UIDevice.current
        let language = Locale.current.identifier
        let intro = String(localized: "What happened?")
        let crashHint = attachingCrashReport
            ? String(localized: "The latest crash report is attached.")
            : String(localized: "If Fuel Log crashed, please attach the crash log from Settings › Privacy & Security › Analytics & Improvements › Analytics Data (files beginning with Fuel Log).")
        let diagnostics = [
            "Fuel Log \(version) (\(build))",
            "\(device.systemName) \(device.systemVersion)",
            modelIdentifier,
            language
        ].joined(separator: "\n")
        return "\(intro)\n\n\n\n\(crashHint)\n\n---\n\(diagnostics)"
    }

    /// "iPhone17,1"-style hardware identifier; more useful than the
    /// marketing name UIDevice offers, which is just "iPhone".
    private static var modelIdentifier: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        return withUnsafeBytes(of: &systemInfo.machine) { buffer in
            String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}

/// Apple Mail's compose sheet, pre-filled with the problem report and the
/// latest MetricKit crash report when there is one.
struct ProblemReportComposer: UIViewControllerRepresentable {
    let address: String
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: { dismiss() }) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let composer = MFMailComposeViewController()
        composer.mailComposeDelegate = context.coordinator
        composer.setToRecipients([address])
        composer.setSubject(String(localized: "Fuel Log Problem Report"))
        let attachments = ProblemReport.attachments
        composer.setMessageBody(ProblemReport.body(attachingCrashReport: !attachments.isEmpty), isHTML: false)
        for url in attachments {
            if let data = try? Data(contentsOf: url) {
                composer.addAttachmentData(data, mimeType: "application/json", fileName: url.lastPathComponent)
            }
        }
        return composer
    }

    func updateUIViewController(_ uiViewController: MFMailComposeViewController, context: Context) { }

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let dismiss: () -> Void
        init(dismiss: @escaping () -> Void) { self.dismiss = dismiss }
        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            dismiss()
        }
    }
}
