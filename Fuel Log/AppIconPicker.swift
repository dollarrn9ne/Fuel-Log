//
//  AppIconPicker.swift
//  Fuel Log
//
//  Settings > Appearance > App Icon: lets the user pick one of the app's
//  alternate icons.
//
//  Adding an icon needs no code: drop an `AppIcon-<Name>.appiconset` into
//  Assets.xcassets (1024pt PNG, optional dark/tinted variants, exactly like
//  the primary `AppIcon`). The app target has "Include All App Icon Assets"
//  on, so the asset catalog compiler registers every such set under
//  CFBundleIcons / CFBundleAlternateIcons in the built Info.plist, and this
//  file reads that list at runtime. The part after "AppIcon-" becomes the
//  title ("AppIcon-MidnightBlue" -> "Midnight Blue") unless `titleOverrides`
//  says otherwise. Icon Composer `.icon` files work too once their names are
//  listed in the "Alternate App Icon Sets" build setting.
//

import SwiftUI
import UIKit

/// One selectable app icon: the primary (`alternateName == nil`) or an
/// alternate registered in the bundle's Info.plist.
struct AppIconOption: Identifiable, Hashable {
    /// The name passed to `setAlternateIconName`; nil for the primary icon.
    let alternateName: String?
    let title: String

    var id: String { alternateName ?? "primary" }

    /// Friendlier titles than the asset name alone would give, keyed by the
    /// alternate icon's asset name.
    static let titleOverrides: [String: String] = [:]

    static let primaryTitle = "Classic"

    /// The primary icon plus every alternate the build registered, alternates
    /// sorted by name so the grid is stable between launches.
    static var all: [AppIconOption] {
        let primary = AppIconOption(alternateName: nil, title: primaryTitle)
        let alternates = Self.alternateIconsDictionary.keys.sorted().map {
            AppIconOption(alternateName: $0, title: titleOverrides[$0] ?? Self.title(fromAssetName: $0))
        }
        return [primary] + alternates
    }

    /// The option currently showing on the Home Screen.
    static var current: AppIconOption {
        let name = UIApplication.shared.alternateIconName
        return all.first { $0.alternateName == name } ?? AppIconOption(alternateName: name, title: name.map(title(fromAssetName:)) ?? primaryTitle)
    }

    /// "AppIcon-MidnightBlue" / "AppIcon-midnight_blue" -> "Midnight Blue".
    static func title(fromAssetName name: String) -> String {
        var base = name
        if base.lowercased().hasPrefix("appicon") { base = String(base.dropFirst("appicon".count)) }
        base = base.trimmingCharacters(in: CharacterSet(charactersIn: "-_ "))
        var words: [String] = []
        var currentWord = ""
        for character in base {
            if character == "-" || character == "_" || character == " " {
                if !currentWord.isEmpty { words.append(currentWord); currentWord = "" }
            } else if character.isUppercase, let last = currentWord.last, last.isLowercase {
                words.append(currentWord); currentWord = String(character)
            } else {
                currentWord.append(character)
            }
        }
        if !currentWord.isEmpty { words.append(currentWord) }
        let title = words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        return title.isEmpty ? name : title
    }

    /// A preview of the icon, from the loose icon files the asset catalog
    /// compiler writes into the bundle for every registered icon (that's how
    /// the system itself loads alternates). Nil only if the catalog entry is
    /// missing its images, in which case the tile shows a placeholder.
    var previewImage: UIImage? {
        let dictionary: [String: Any]?
        if let alternateName {
            dictionary = Self.alternateIconsDictionary[alternateName] as? [String: Any]
        } else {
            dictionary = Self.iconsDictionary?["CFBundlePrimaryIcon"] as? [String: Any]
        }
        let files = dictionary?["CFBundleIconFiles"] as? [String] ?? []
        // Last entry is the largest size listed.
        for file in files.reversed() {
            if let image = UIImage(named: file) { return image }
        }
        return nil
    }

    private static var iconsDictionary: [String: Any]? {
        Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any]
    }

    private static var alternateIconsDictionary: [String: Any] {
        iconsDictionary?["CFBundleAlternateIcons"] as? [String: Any] ?? [:]
    }
}

/// A rounded app-icon thumbnail, in the Home Screen's corner proportion.
struct AppIconThumbnail: View {
    let option: AppIconOption
    var size: CGFloat = 29

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous)
        Group {
            if let image = option.previewImage {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                shape.fill(.quaternary)
                    .overlay(Image(systemName: "app.dashed").font(.system(size: size * 0.45)).foregroundStyle(.secondary))
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.quaternary, lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}

/// The picker screen. `current` is owned by Settings so its App Icon row
/// shows the new choice as soon as this pops back.
struct AppIconPickerView: View {
    @Binding var current: AppIconOption

    private let options = AppIconOption.all
    /// False both on hardware that forbids icon changes and when the build
    /// declares no alternates at all (iOS reports the same flag for both), so
    /// it's only consulted once there's actually something to switch to.
    private let supportsAlternateIcons = UIApplication.shared.supportsAlternateIcons
    private var hasAlternates: Bool { options.count > 1 }
    private var canSwitch: Bool { hasAlternates && supportsAlternateIcons }
    @State private var errorMessage: String?
    @State private var isSwitching = false

    private let columns = [GridItem(.adaptive(minimum: 84, maximum: 110), spacing: 16, alignment: .top)]

    var body: some View {
        Form {
            Section {
                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(options) { option in iconTile(option) }
                }
                .padding(.vertical, 8)
            } footer: {
                if !hasAlternates {
                    Text("More icons are on the way.")
                } else if !supportsAlternateIcons {
                    Text("This device doesn't let apps change their icon.")
                } else {
                    Text("The Home Screen icon changes straight away; iOS shows a short confirmation.")
                }
            }
        }
        .navigationTitle("App Icon")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Couldn't Change Icon", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func iconTile(_ option: AppIconOption) -> some View {
        let isCurrent = option == current
        return Button { select(option) } label: {
            VStack(spacing: 8) {
                AppIconThumbnail(option: option, size: 64)
                    .overlay(alignment: .bottomTrailing) {
                        if isCurrent {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title3)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color.accentColor)
                                .offset(x: 6, y: 6)
                        }
                    }
                Text(option.title)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        // Left enabled with a lone icon: tapping the current one is a no-op,
        // and a disabled button would dim the artwork for no reason.
        .disabled(isSwitching || (hasAlternates && !supportsAlternateIcons))
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private func select(_ option: AppIconOption) {
        guard option != current else { return }
        isSwitching = true
        Task { @MainActor in
            defer { isSwitching = false }
            do {
                try await UIApplication.shared.setAlternateIconName(option.alternateName)
                current = option
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
