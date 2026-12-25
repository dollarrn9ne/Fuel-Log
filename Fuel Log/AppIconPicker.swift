//
//  AppIconPicker.swift
//  Fuel Log
//
//  Settings > Appearance > App Icon: lets the user pick one of the app's
//  alternate icons, grouped by design (Pin, Pump, Charger and the flat
//  Counter, Meter, Receipt and Price sets) with a tile per
//  colour. Each colour is a single icon whose Dark, Clear and Tinted looks
//  follow the Home Screen appearance - the icon set carries the light and
//  dark artwork plus the design's shared greyscale for tinting.
//
//  Adding an icon needs no code. Drop an `AppIcon-<Design>-<Colour>.appiconset`
//  into Assets.xcassets (light as "any", dark and tinted appearances) and,
//  for the picker / About / splash preview, an
//  `AppIconPreview-<Design>-<Colour>.imageset` (light + dark). The app target
//  has "Include All App Icon Assets" on, so the asset catalog compiler
//  registers every such set under CFBundleIcons / CFBundleAlternateIcons in
//  the built Info.plist, and this file reads that list at runtime. A set
//  named `AppIcon-<Name>` with no design part lands in its own group.
//

import SwiftUI
import UIKit
import Observation

/// One selectable app icon: the primary (`alternateName == nil`) or an
/// alternate registered in the bundle's Info.plist.
struct AppIconOption: Identifiable, Hashable {
    /// The name passed to `setAlternateIconName`; nil for the primary icon.
    let alternateName: String?
    /// The design the icon belongs to ("Pin"; "Original" for the primary).
    let family: String?
    /// What the tile says: the colour ("Cloud"), or "Original".
    let title: String

    var id: String { alternateName ?? "primary" }

    /// The built-in icon: the third version of the original artwork (the
    /// layered `AppIcon.icon` Icon Composer file), shown under the "Original"
    /// heading next to V1 and V2 (alternates, since the primary can only be
    /// one icon).
    static let primary = AppIconOption(alternateName: nil, family: "Original", title: "V3")

    /// Designs in the order the picker shows them; anything else follows
    /// alphabetically.
    static let familyOrder = ["Original", "Counter", "Meter", "Receipt", "Price", "Pin", "Pump", "Charger"]

    /// The family name as shown to the person. `family` itself stays the
    /// untranslated asset-name key.
    static func displayName(forFamily family: String) -> String {
        switch family {
        case "Original": return String(localized: "Original")
        case "Pin": return String(localized: "Pin")
        case "Pump": return String(localized: "Pump")
        case "Charger": return String(localized: "Charger")
        case "Counter": return String(localized: "Counter", comment: "App icon design: a fuel pump's price counter")
        case "Meter": return String(localized: "Meter", comment: "App icon design: a fuel pump's price meter with large digits")
        case "Receipt": return String(localized: "Receipt", comment: "App icon design: a fuel receipt")
        case "Price": return String(localized: "Price", comment: "App icon design: a fuel receipt showing the price")
        default: return family
        }
    }

    /// Friendlier titles than the asset name alone would give, keyed by the
    /// alternate icon's full asset name.
    static let titleOverrides: [String: String] = [:]

    /// The primary icon plus every alternate the build registered.
    static var all: [AppIconOption] {
        [primary] + alternateIconsDictionary.keys.sorted().map { AppIconOption(assetName: $0) }
    }

    /// Every icon grouped by design, in `familyOrder`, titles alphabetical -
    /// the primary sits in its "Original" group alongside any alternates
    /// named `AppIcon-Original-…`.
    static var families: [(name: String, options: [AppIconOption])] {
        let names = Set(all.map { $0.family ?? "" })
        let ordered = familyOrder.filter(names.contains) + names.subtracting(familyOrder).sorted()
        return ordered.map { name in
            (name, all.filter { ($0.family ?? "") == name }.sorted { $0.title < $1.title })
        }
    }

    /// The option currently showing on the Home Screen.
    static var current: AppIconOption {
        guard let name = UIApplication.shared.alternateIconName else { return primary }
        return all.first { $0.alternateName == name } ?? AppIconOption(assetName: name)
    }

    /// "AppIcon-Pin-Cloud" -> family "Pin", title "Cloud";
    /// "AppIcon-MidnightBlue" -> no family, title "Midnight Blue".
    init(assetName: String) {
        alternateName = assetName
        var parts = assetName.split(separator: "-").map(String.init)
        if parts.first?.lowercased() == "appicon" { parts.removeFirst() }
        if let override = Self.titleOverrides[assetName] {
            family = parts.count > 1 ? parts.first : nil
            title = override
        } else if parts.count > 1 {
            family = parts.first
            title = Self.words(parts.dropFirst().joined(separator: " "))
        } else {
            family = nil
            title = Self.words(parts.first ?? assetName)
        }

    }

    private init(alternateName: String?, family: String?, title: String) {
        self.alternateName = alternateName; self.family = family; self.title = title
    }

    /// "MidnightBlue" / "midnight_blue" -> "Midnight Blue".
    static func words(_ raw: String) -> String {
        var words: [String] = []
        var current = ""
        for character in raw {
            if character == "-" || character == "_" || character == " " {
                if !current.isEmpty { words.append(current); current = "" }
            } else if character.isUppercase, let last = current.last, last.isLowercase {
                words.append(current); current = String(character)
            } else {
                current.append(character)
            }
        }
        if !current.isEmpty { words.append(current) }
        let title = words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        return title.isEmpty ? raw : title
    }

    /// The image set that previews this icon (light + dark variants, so it
    /// follows the current appearance): "AppLogo" for the primary, else the
    /// `AppIconPreview-...` set matching the icon's asset name.
    var previewAssetName: String {
        guard let alternateName else { return "AppLogo" }
        return alternateName.replacingOccurrences(of: "AppIcon-", with: "AppIconPreview-")
    }

    /// Whether a preview image set exists in the bundle; otherwise previews
    /// fall back to the loose icon file the compiler writes for every
    /// registered icon.
    var hasPreviewAsset: Bool { UIImage(named: previewAssetName) != nil }

    var fallbackPreviewImage: UIImage? {
        let dictionary: [String: Any]?
        if let alternateName {
            dictionary = Self.alternateIconsDictionary[alternateName] as? [String: Any]
        } else {
            dictionary = Self.iconsDictionary?["CFBundlePrimaryIcon"] as? [String: Any]
        }
        let files = dictionary?["CFBundleIconFiles"] as? [String] ?? []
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

/// The selected icon, observable app-wide so the Settings row, the About
/// page, the splash and the lock screen all show the icon the user actually
/// has on the Home Screen (requested directly).
@Observable @MainActor
final class AppIconState {
    static let shared = AppIconState()

    private(set) var current: AppIconOption = AppIconOption.current

    /// Switches the Home Screen icon and, on success, what the app shows.
    func select(_ option: AppIconOption) async throws {
        try await UIApplication.shared.setAlternateIconName(option.alternateName)
        current = option
    }
}

/// The app's icon as a rounded square, following the user's selection.
/// Used by the picker tiles and, via `AppLogoIcon`, everywhere the app
/// shows its own icon.
struct AppIconThumbnail: View {
    let option: AppIconOption
    var size: CGFloat = 29

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous)
        Group {
            if option.hasPreviewAsset {
                Image(option.previewAssetName).resizable().scaledToFill()
            } else if let image = option.fallbackPreviewImage {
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

/// The picker screen: the Original on its own, then one group per design.
struct AppIconPickerView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let families = AppIconOption.families
    /// False both on hardware that forbids icon changes and when the build
    /// declares no alternates at all (iOS reports the same flag for both), so
    /// it's only consulted once there's actually something to switch to.
    private let supportsAlternateIcons = UIApplication.shared.supportsAlternateIcons
    private var hasAlternates: Bool { AppIconOption.all.count > 1 }
    @State private var errorMessage: String?
    @State private var isSwitching = false

    private let columns = [GridItem(.adaptive(minimum: 84, maximum: 110), spacing: 16, alignment: .top)]

    /// One line above the icons (requested directly, pared down from a
    /// two-sentence footer).
    private var introduction: String {
        if !hasAlternates { return String(localized: "More icons are on the way.") }
        if !supportsAlternateIcons { return String(localized: "This device doesn't let apps change their icon.") }
        return String(localized: "Dark, Clear and Tinted looks follow your Home Screen appearance.")
    }

    var body: some View {
        Form {
            // A header-only section: the text sits above the first card,
            // aligned with the cards' content edge like the design headings.
            Section {
                EmptyView()
            } header: {
                Text(introduction)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .textCase(nil)
                    // Kept to one line (requested directly); shrinks a little
                    // on narrow displays rather than wrapping - except at
                    // accessibility text sizes, where it wraps instead of
                    // being cut off.
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                    .minimumScaleFactor(0.75)
            }
            ForEach(families, id: \.name) { family in
                Section(AppIconOption.displayName(forFamily: family.name)) {
                    LazyVGrid(columns: columns, spacing: 20) {
                        ForEach(family.options) { option in iconTile(option) }
                    }
                    .padding(.vertical, 8)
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
        let isCurrent = option == AppIconState.shared.current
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
                                .accessibilityHidden(true)
                        }
                    }
                Text(option.title)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity)
            // A plain button only hit-tests its drawn content, so without this
            // the Original tile - alone in its card and reported by
            // accessibility as the whole card - ignored taps beside the art.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Left enabled with a lone icon: tapping the current one is a no-op,
        // and a disabled button would dim the artwork for no reason.
        .disabled(isSwitching || (hasAlternates && !supportsAlternateIcons))
        // One element per tile: the thumbnail, title and checkmark would
        // otherwise each be read, with the checkmark announcing "Selected"
        // a second time.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(option.family.map { Text("\(AppIconOption.displayName(forFamily: $0)) \(option.title)") } ?? Text(verbatim: option.title))
        // `.ignore` makes a fresh element, so the button trait must be
        // restated along with the selection state.
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : [.isButton])
    }

    private func select(_ option: AppIconOption) {
        guard option != AppIconState.shared.current else { return }
        isSwitching = true
        Task { @MainActor in
            defer { isSwitching = false }
            do {
                try await AppIconState.shared.select(option)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
