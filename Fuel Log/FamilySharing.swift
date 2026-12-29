//
//  FamilySharing.swift
//  Fuel Log
//
//  Sharing a vehicle with another iCloud user through CloudKit (CKShare), so
//  both see and edit the same fill-ups, services and trips. See
//  docs/family-sharing.md. This is separate from the App Clip relay
//  (ShareToken), which stays as it is.
//

import SwiftUI
import CoreData
import CloudKit
import UserNotifications
import os
@preconcurrency import FuelLogShared

/// Share state for the garage, kept in step with the Core Data stack.
@MainActor
@Observable
final class FamilySharing {
    static let shared = FamilySharing()

    /// Zone each vehicle, station and category currently lives in: nil for
    /// the private zone, a share's zone otherwise. Refreshed from Core Data.
    private(set) var zoneByObjectID: [NSManagedObjectID: CKRecordZone.ID] = [:]
    private(set) var shareByVehicleID: [NSManagedObjectID: CKShare] = [:]
    /// Last sharing failure, shown by whoever triggered it.
    var lastError: String?

    private var remoteChangeObserver: NSObjectProtocol?
    private var refreshTask: Task<Void, Never>?

    private init() {
        remoteChangeObserver = NotificationCenter.default.addObserver(forName: .NSPersistentStoreRemoteChange, object: nil, queue: nil) { _ in
            Task { @MainActor in FamilySharing.shared.scheduleRefresh() }
        }
        scheduleRefresh()
    }

    private var persistence: FuelLogPersistence? { try? FuelLogContainer.makePersistence().get() }
    var container: NSPersistentCloudKitContainer? { persistence?.container }

    // MARK: Lookups

    func share(for vehicle: Vehicle) -> CKShare? { shareByVehicleID[vehicle.objectID] }
    func isShared(_ vehicle: Vehicle) -> Bool { share(for: vehicle) != nil }

    /// True when this device's user created the share.
    func isOwner(of share: CKShare) -> Bool {
        share.currentUserParticipant?.role == .owner
    }

    /// The owner's display name for a vehicle shared with this user; nil when
    /// we are the owner. Never empty: a link-based share often carries no
    /// name components, so it falls back to the name the owner typed in
    /// Settings (carried on the share record), then the address, then "Owner".
    func ownerName(of vehicle: Vehicle) -> String? {
        guard let share = share(for: vehicle), !isOwner(of: share) else { return nil }
        return ownerName(in: share) ?? String(localized: "Owner")
    }

    private func ownerName(in share: CKShare) -> String? {
        if let name = formattedName(for: share.owner) { return name }
        if let typed = share[Self.ownerDisplayNameKey] as? String, !typed.trimmingCharacters(in: .whitespaces).isEmpty { return typed }
        if let handle = contactHandle(for: share.owner) { return handle }
        if let cached = fetchedOwnerNames[share.recordID], !cached.isEmpty { return cached }
        return nil
    }

    // MARK: Owner display name

    /// Custom field on the share record carrying the name the owner typed in
    /// Settings, for participants whose copy of the owner identity is nameless.
    static let ownerDisplayNameKey: CKRecord.FieldKey = "ownerDisplayName"
    /// UserDefaults key for that name on the owner's device.
    static let displayNameDefaultsKey = "familySharingDisplayName"

    var ownerDisplayName: String {
        UserDefaults.standard.string(forKey: Self.displayNameDefaultsKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// Shares this device owns whose record already carries the current name,
    /// so a refresh doesn't re-save a share that is up to date (or one whose
    /// save just failed).
    private var ownerNamePushed: [CKRecord.ID: String] = [:]

    /// Writes the typed name onto the owned share when it differs. Done as a
    /// separate save after the share exists, so the cosmetic field can never
    /// stand in the way of sharing itself; a failure is logged, not shown.
    private func syncOwnerDisplayName() {
        guard let share = ownedShare, let persistence, let store = persistence.privateStore else { return }
        let name = ownerDisplayName
        let onRecord = (share[Self.ownerDisplayNameKey] as? String) ?? ""
        guard name != onRecord, ownerNamePushed[share.recordID] != name else { return }
        ownerNamePushed[share.recordID] = name
        share[Self.ownerDisplayNameKey] = name.isEmpty ? nil : name as CKRecordValue
        persistence.container.persistUpdatedShare(share, in: store) { _, error in
            Task { @MainActor in
                if let error {
                    Logger(subsystem: Bundle.main.bundleIdentifier ?? "FuelLog", category: "FamilySharing")
                        .error("Owner name not saved on share: \(error.localizedDescription, privacy: .public)")
                } else {
                    self.scheduleRefresh()
                }
            }
        }
    }

    /// Everyone on the share except the current user.
    func otherParticipantNames(of share: CKShare) -> [String] {
        share.participants
            .filter { $0.userIdentity.userRecordID != share.currentUserParticipant?.userIdentity.userRecordID }
            .map { displayName(for: $0) ?? String(localized: "Participant") }
    }

    /// The display name of whoever on the share has this user record ID,
    /// owner included; nil when unknown or nameless.
    func participantName(withUserRecordID id: CKRecord.ID?, in share: CKShare) -> String? {
        guard let id else { return nil }
        if share.owner.userIdentity.userRecordID == id {
            return ownerName(in: share)
        }
        guard let participant = share.participants.first(where: { $0.userIdentity.userRecordID == id }) else { return nil }
        return displayName(for: participant)
    }

    /// Formatted name if CloudKit supplied one, otherwise the email or phone
    /// the participant was invited with; nil when nothing usable is present.
    private func displayName(for participant: CKShare.Participant) -> String? {
        formattedName(for: participant) ?? contactHandle(for: participant)
    }

    private func formattedName(for participant: CKShare.Participant) -> String? {
        let formatted = participant.userIdentity.nameComponents.map { PersonNameComponentsFormatter.localizedString(from: $0, style: .default) } ?? ""
        return formatted.trimmingCharacters(in: .whitespaces).isEmpty ? nil : formatted
    }

    private func contactHandle(for participant: CKShare.Participant) -> String? {
        let info = participant.userIdentity.lookupInfo
        if let email = info?.emailAddress, !email.isEmpty { return email }
        if let phone = info?.phoneNumber, !phone.isEmpty { return phone }
        return nil
    }

    /// Whether the current user may change this object (false for a
    /// read-only participant). Always true for the user's own data.
    func canEdit(_ object: NSManagedObject) -> Bool {
        guard let container, !object.objectID.isTemporaryID else { return true }
        return container.canUpdateRecord(forManagedObjectWith: object.objectID)
    }

    /// The share new vehicles join by default: the one this user owns. A
    /// family's cars, stations and categories then live in one zone.
    var ownedShare: CKShare? {
        shareByVehicleID.values.first { isOwner(of: $0) }
    }

    /// Vehicles that live in `share`.
    func vehicles(in share: CKShare, from all: [Vehicle]) -> [Vehicle] {
        all.filter { shareByVehicleID[$0.objectID]?.recordID.zoneID == share.recordID.zoneID }
    }

    /// Stations usable for a fill-up or service of `vehicle`: the ones in
    /// the same zone. A station from another zone would create a relationship
    /// across shares, which CloudKit mirroring rejects.
    func compatibleLocations(for vehicle: Vehicle, from all: [GasLocation]) -> [GasLocation] {
        let zone = zoneByObjectID[vehicle.objectID]
        return all.filter { zoneByObjectID[$0.objectID] == zone }
    }

    func compatibleCategories(for vehicle: Vehicle?, from all: [TripCategory]) -> [TripCategory] {
        let zone = vehicle.flatMap { zoneByObjectID[$0.objectID] }
        return all.filter { zoneByObjectID[$0.objectID] == zone }
    }

    // MARK: Refresh

    func scheduleRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    func refresh() {
        guard let persistence else { return }
        let context = persistence.viewContext
        var ids: [NSManagedObjectID] = []
        var vehicleIDs: Set<NSManagedObjectID> = []
        for vehicle in (try? context.fetch(Vehicle.self)) ?? [] { ids.append(vehicle.objectID); vehicleIDs.insert(vehicle.objectID) }
        for location in (try? context.fetch(GasLocation.self)) ?? [] { ids.append(location.objectID) }
        for category in (try? context.fetch(TripCategory.self)) ?? [] { ids.append(category.objectID) }
        guard let shares = try? persistence.container.fetchShares(matching: ids) else {
            zoneByObjectID = [:]; shareByVehicleID = [:]
            return
        }
        zoneByObjectID = shares.mapValues { $0.recordID.zoneID }
        shareByVehicleID = shares.filter { vehicleIDs.contains($0.key) }
        resolveMissingOwnerNames()
        syncOwnerDisplayName()
    }

    /// Fetches the server copy of each share we participate in whose local
    /// owner identity is nameless, and caches the owner's display name.
    private func resolveMissingOwnerNames() {
        for share in Set(shareByVehicleID.values.map(\.recordID)).compactMap({ id in shareByVehicleID.values.first { $0.recordID == id } }) {
            let id = share.recordID
            guard !isOwner(of: share), displayName(for: share.owner) == nil,
                  fetchedOwnerNames[id] == nil, !ownerLookupsInFlight.contains(id) else { continue }
            ownerLookupsInFlight.insert(id)
            let ownerRecordID = share.owner.userIdentity.userRecordID
            Task { @MainActor [weak self] in
                let container = CKContainer(identifier: SharedLogging.cloudKitContainerIdentifier)
                var name: String?
                // The server copy of the share sometimes has what the local one lacks…
                if let fetched = try? await container.sharedCloudDatabase.record(for: id) as? CKShare {
                    name = self?.displayName(for: fetched.owner)
                }
                // …otherwise ask CloudKit for the owner's identity directly, the
                // way UICloudSharingController fills in its participant list.
                if name == nil, let ownerRecordID,
                   let participant = try? await container.shareParticipant(forUserRecordID: ownerRecordID) {
                    name = self?.displayName(for: participant)
                }
                guard let self else { return }
                self.ownerLookupsInFlight.remove(id)
                // Cache misses too (as ""), so a nameless owner isn't re-fetched on every refresh.
                self.fetchedOwnerNames[id] = name ?? ""
            }
        }
    }

    /// 256-pt tile for the share's thumbnail: iOS shows it in the sharing
    /// sheet header and in Messages link previews instead of a blank document.
    static func shareThumbnailData() -> Data? {
        let size = CGSize(width: 256, height: 256)
        let configuration = UIImage.SymbolConfiguration(pointSize: 128, weight: .semibold)
        guard let symbol = UIImage(systemName: "car.fill", withConfiguration: configuration)?
                .withTintColor(.white, renderingMode: .alwaysOriginal) else { return nil }
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.systemBlue.setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 56).fill()
            let origin = CGPoint(x: (size.width - symbol.size.width) / 2, y: (size.height - symbol.size.height) / 2)
            symbol.draw(in: CGRect(origin: origin, size: symbol.size))
        }
        return image.pngData()
    }

    // MARK: Sharing

    /// Prepares a share for `vehicle`, for `UICloudSharingController`'s
    /// preparation handler: joins the share this user already owns, or
    /// creates a new one. Stations and categories the vehicle has in common
    /// with vehicles outside the share are cloned first (see
    /// `detachForeignReferences`).
    func prepareShare(for vehicle: Vehicle, completion: @escaping @MainActor (CKShare?, CKContainer?, Error?) -> Void) {
        guard let persistence else {
            completion(nil, nil, FamilySharingError.storeUnavailable)
            return
        }
        let context = persistence.viewContext
        let target = ownedShare
        let allVehicles = (try? context.fetch(Vehicle.self)) ?? []
        let companions = target.map { Set(vehicles(in: $0, from: allVehicles)) } ?? []
        Self.detachForeignReferences(of: vehicle, keeping: companions, in: context)
        do { try context.saveIfNeeded() } catch {
            completion(nil, nil, error)
            return
        }

        let vehicleName = vehicle.name
        persistence.container.share([vehicle], to: target) { _, share, ckContainer, error in
            Task { @MainActor in
                if let share, target == nil {
                    share[CKShare.SystemFieldKey.title] = String(localized: "Fuel Log: \(vehicleName)") as CKRecordValue
                    share[CKShare.SystemFieldKey.shareType] = "com.motosung.fuellog.vehicle" as CKRecordValue
                    if let thumbnail = Self.shareThumbnailData() {
                        share[CKShare.SystemFieldKey.thumbnailImageData] = thumbnail as CKRecordValue
                    }
                }
                if let error { self.lastError = error.localizedDescription }
                self.scheduleRefresh()
                completion(share, ckContainer, error)
            }
        }
    }

    /// Saves a share after the system sheet changed it, then re-reads state.
    func persist(_ share: CKShare) {
        guard let persistence, let store = persistence.privateStore else { return }
        persistence.container.persistUpdatedShare(share, in: store) { _, error in
            Task { @MainActor in
                if let error { self.lastError = error.localizedDescription }
                self.scheduleRefresh()
            }
        }
    }

    /// True while a pasted link is being resolved and accepted.
    var isJoining = false
    /// Failure of the last pasted-link join, shown by the Settings section
    /// (kept apart from `lastError` so the dashboard alert doesn't fire too).
    var joinError: String?
    /// Owner names fetched from CloudKit for shares whose local copy carries
    /// no identity (Core Data's CKShare often lacks name components; the
    /// server copy has them, as UICloudSharingController shows).
    private var fetchedOwnerNames: [CKRecord.ID: String] = [:]
    private var ownerLookupsInFlight: Set<CKRecord.ID> = []

    /// Accepts a share from a pasted iCloud link. iOS normally hands links to
    /// the scene delegate, but a user can also paste one here when that
    /// hand-off doesn't happen (links forwarded by text, simulators, Macs).
    func join(linkURL: URL) async {
        guard linkURL.host?.hasSuffix("icloud.com") == true, linkURL.path.hasPrefix("/share/") else {
            joinError = FamilySharingError.notASharingLink.localizedDescription
            return
        }
        isJoining = true
        defer { isJoining = false }
        do {
            let metadata = try await CKContainer(identifier: SharedLogging.cloudKitContainerIdentifier).shareMetadata(for: linkURL)
            try await accept(metadata)
        } catch {
            joinError = error.localizedDescription
        }
    }

    /// Accepts an invitation (from the scene delegate). The vehicle then
    /// arrives in the shared store and shows up through the normal fetches.
    func accept(_ metadata: CKShare.Metadata) {
        Task { @MainActor in
            do { try await accept(metadata) } catch { lastError = error.localizedDescription }
        }
    }

    /// Core acceptance: throws instead of reporting, so callers choose where
    /// the failure is shown.
    private func accept(_ metadata: CKShare.Metadata) async throws {
        guard let persistence, let sharedStore = persistence.sharedStore else {
            throw FamilySharingError.storeUnavailable
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            persistence.container.acceptShareInvitations(from: [metadata], into: sharedStore) { _, error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            }
        }
        scheduleRefresh()
    }

    /// Before `vehicle` moves into a share: any station or trip category it
    /// has in common with a vehicle that is NOT going to be in that share is
    /// cloned for `vehicle`, and its records repointed at the clone. Core Data
    /// moves the whole object graph into the share's zone and refuses
    /// relationships across zones, so a station shared by two cars in
    /// different zones is impossible. Returns the number of clones made.
    @discardableResult
    static func detachForeignReferences(of vehicle: Vehicle, keeping companions: Set<Vehicle>, in context: NSManagedObjectContext) -> Int {
        let allowed = companions.union([vehicle])
        var clones = 0

        func isForeign(_ owner: Vehicle?) -> Bool { owner.map { !allowed.contains($0) } ?? false }

        var locationClones: [GasLocation: GasLocation] = [:]
        func replacement(for location: GasLocation) -> GasLocation? {
            let usedElsewhere = (location.fillUps ?? []).contains { isForeign($0.vehicle) }
                || (location.services ?? []).contains { isForeign($0.vehicle) }
            guard usedElsewhere else { return nil }
            if let clone = locationClones[location] { return clone }
            let clone = GasLocation(name: location.name, latitude: location.latitude, longitude: location.longitude)
            context.insert(clone, alongside: vehicle)
            locationClones[location] = clone
            clones += 1
            return clone
        }
        for fillUp in vehicle.fillUps ?? [] {
            if let location = fillUp.location, let clone = replacement(for: location) { fillUp.location = clone }
        }
        for service in vehicle.services ?? [] {
            if let location = service.location, let clone = replacement(for: location) { service.location = clone }
        }

        var categoryClones: [TripCategory: TripCategory] = [:]
        for trip in vehicle.trips ?? [] {
            guard let category = trip.category else { continue }
            let usedElsewhere = (category.trips ?? []).contains { isForeign($0.vehicle) }
            guard usedElsewhere else { continue }
            if let clone = categoryClones[category] {
                trip.category = clone
            } else {
                let clone = TripCategory(name: category.name)
                clone.mileageRate = category.mileageRate
                clone.mileageRateUnitRaw = category.mileageRateUnitRaw
                context.insert(clone, alongside: vehicle)
                categoryClones[category] = clone
                clones += 1
                trip.category = clone
            }
        }
        return clones
    }
}

enum FamilySharingError: LocalizedError {
    case storeUnavailable
    case notASharingLink

    var errorDescription: String? {
        switch self {
        case .storeUnavailable: return String(localized: "Fuel Log's iCloud store isn't available right now.")
        case .notASharingLink: return String(localized: "That isn't an iCloud sharing link. It should start with https://www.icloud.com/share/.")
        }
    }
}

// MARK: - Starting a share (ShareLink)

/// What `ShareLink` hands the share sheet to start sharing a vehicle. Holds
/// only Sendable identity; the vehicle is looked up again on the main actor
/// when the system asks for the share.
struct VehicleShareTransfer: Transferable {
    let vehicleURI: URL
    let name: String

    @MainActor
    init(vehicle: Vehicle) {
        vehicleURI = vehicle.objectID.uriRepresentation()
        name = vehicle.name
    }

    static var transferRepresentation: some TransferRepresentation {
        CKShareTransferRepresentation { item in
            .prepareShare(container: CKContainer(identifier: SharedLogging.cloudKitContainerIdentifier), allowedSharingOptions: .standard) {
                try await FamilySharing.shared.makeShare(forVehicleAt: item.vehicleURI)
            }
        }
    }
}

extension FamilySharing {
    /// Async form of `prepareShare` for `CKShareTransferRepresentation`.
    func makeShare(forVehicleAt uri: URL) async throws -> CKShare {
        guard let persistence,
              let objectID = persistence.container.persistentStoreCoordinator.managedObjectID(forURIRepresentation: uri),
              let vehicle = try persistence.viewContext.existingObject(with: objectID) as? Vehicle else {
            throw FamilySharingError.storeUnavailable
        }
        return try await withCheckedThrowingContinuation { continuation in
            prepareShare(for: vehicle) { share, _, error in
                if let share {
                    continuation.resume(returning: share)
                } else {
                    continuation.resume(throwing: error ?? FamilySharingError.storeUnavailable)
                }
            }
        }
    }
}

/// "Share with Family..." for a vehicle that isn't shared yet: the system
/// share sheet with the collaboration header, which creates the share when
/// the user picks a recipient.
struct ShareWithFamilyLink<Label: View>: View {
    let vehicle: Vehicle
    @ViewBuilder let label: () -> Label

    var body: some View {
        // No preview image: an SF Symbol renders as a blank square in the collaboration header.
        ShareLink(item: VehicleShareTransfer(vehicle: vehicle), preview: SharePreview(Text("Fuel Log: \(vehicle.name)"))) {
            label()
        }
    }
}

// MARK: - Managing an existing share

/// The system share-management sheet for a vehicle that is already shared:
/// participants, permissions, stop sharing (owner) or leave (participant).
struct CloudSharingView: UIViewControllerRepresentable {
    let vehicle: Vehicle

    func makeCoordinator() -> Coordinator { Coordinator(vehicle: vehicle) }

    func makeUIViewController(context: Context) -> UIViewController {
        let sharing = FamilySharing.shared
        guard let share = sharing.share(for: vehicle) else {
            // Nothing to manage (the share went away underneath us): an empty
            // controller the sheet can dismiss.
            return UIHostingController(rootView: ContentUnavailableView("Not Shared", systemImage: "person.2.slash"))
        }
        let controller = UICloudSharingController(share: share, container: CKContainer(identifier: SharedLogging.cloudKitContainerIdentifier))
        controller.availablePermissions = [.allowPrivate, .allowReadOnly, .allowReadWrite]
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}

    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        let vehicle: Vehicle
        init(vehicle: Vehicle) { self.vehicle = vehicle }

        func itemTitle(for csc: UICloudSharingController) -> String? {
            String(localized: "Fuel Log: \(vehicle.name)")
        }

        func itemThumbnailData(for csc: UICloudSharingController) -> Data? {
            FamilySharing.shareThumbnailData()
        }

        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: any Error) {
            Task { @MainActor in FamilySharing.shared.lastError = error.localizedDescription }
        }

        func cloudSharingControllerDidSaveShare(_ csc: UICloudSharingController) {
            Task { @MainActor in
                if let share = csc.share { FamilySharing.shared.persist(share) } else { FamilySharing.shared.scheduleRefresh() }
            }
        }

        func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) {
            Task { @MainActor in FamilySharing.shared.scheduleRefresh() }
        }
    }
}

// MARK: - Settings section

/// Lists every vehicle with its family-sharing state; tapping a row opens the
/// system sheet to share, manage participants, stop sharing or leave.
struct FamilySharingSection: View {
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "name", ascending: true)], predicate: NSPredicate(format: "isArchived == NO"))
    private var vehicleResults: FetchedResults<Vehicle>
    private var vehicles: [Vehicle] { Array(vehicleResults) }
    // Presentation state is owned by the hosting list (see
    // `familySharingPresentations`): a `.sheet`/`.alert` attached to a
    // `Section` is applied to every row in it, so each vehicle row tried to
    // present the same sheet at once and SwiftUI's presentation wedged
    // ("Attempt to present … which is already presenting", Duo, 2026-12-09).
    @Binding var vehicleToManage: Vehicle?
    @Binding var showingJoinPrompt: Bool
    @Binding var joinLinkText: String
    /// What participants see as the owner's name; see FamilySharing.ownerDisplayName.
    @AppStorage(FamilySharing.displayNameDefaultsKey) private var displayName = ""

    var body: some View {
        let sharing = FamilySharing.shared
        // The "New Log Alerts" toggle lives in Settings > Notifications with
        // the other alert switches (moved 2026-12-16).
        Section {
            if vehicles.isEmpty {
                Text("Add a vehicle to share it with your family.")
                    .foregroundStyle(.secondary)
            }
            ForEach(vehicles) { vehicle in
                if sharing.isShared(vehicle) {
                    Button { vehicleToManage = vehicle } label: { row(for: vehicle, sharing: sharing) }
                } else {
                    ShareWithFamilyLink(vehicle: vehicle) { row(for: vehicle, sharing: sharing) }
                }
            }
            // Someone sent a link by text or mail and tapping it did nothing:
            // paste it here and accept the share from inside the app.
            Button {
                joinLinkText = UIPasteboard.general.url?.absoluteString ?? ""
                showingJoinPrompt = true
            } label: {
                HStack {
                    Label("Join a Shared Vehicle...", systemImage: "link.badge.plus")
                    if sharing.isJoining { Spacer(); ProgressView() }
                }
            }
            .disabled(sharing.isJoining)
        } header: {
            Text("Family Sharing")
        } footer: {
            Text("Share a vehicle with another iCloud user who has Fuel Log. You both see and edit its fill-ups, services and trips, live. Everything stays in iCloud; nothing goes through a third party.")
        }
        .onAppear { sharing.scheduleRefresh() }

        // iCloud gives participants of a link share no name for the owner,
        // only "Owner" or an address; this travels on the share record instead.
        Section {
            TextField("Your Name", text: $displayName)
                .textContentType(.name)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onChange(of: displayName) { _, _ in sharing.scheduleRefresh() }
        } footer: {
            Text("Shown to the people you share a vehicle with, since iCloud links don\u{2019}t always carry your name.")
        }
    }

    private func row(for vehicle: Vehicle, sharing: FamilySharing) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                // Concrete colours, not the hierarchical styles: inside a
                // Button label those resolve against the accent tint, which
                // painted the name and status dim blue (low contrast in dark).
                Text(vehicle.name).font(.headline).foregroundStyle(Color.primary)
                Text(statusText(for: vehicle, sharing: sharing))
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
            Spacer()
            Image(systemName: sharing.isShared(vehicle) ? "person.2.fill" : "person.2.badge.plus")
                .foregroundStyle(sharing.isShared(vehicle) ? Color.accentColor : .secondary)
        }
    }

    private func statusText(for vehicle: Vehicle, sharing: FamilySharing) -> String {
        guard let share = sharing.share(for: vehicle) else { return String(localized: "Not shared") }
        if let owner = sharing.ownerName(of: vehicle) {
            return String(localized: "Shared by \(owner)")
        }
        let others = sharing.otherParticipantNames(of: share)
        if others.isEmpty { return String(localized: "Shared, waiting for someone to join") }
        return String(localized: "Shared with \(others.formatted(.list(type: .and)))")
    }
}

// MARK: - Presentations for the Settings section

/// The sheet and alerts behind `FamilySharingSection`, attached once to the
/// list that hosts the section (never to the `Section` itself, see there).
struct FamilySharingPresentations: ViewModifier {
    @Binding var vehicleToManage: Vehicle?
    @Binding var showingJoinPrompt: Bool
    @Binding var joinLinkText: String

    func body(content: Content) -> some View {
        let sharing = FamilySharing.shared
        content
            .sheet(item: $vehicleToManage) { vehicle in
                CloudSharingView(vehicle: vehicle)
                    .ignoresSafeArea()
            }
            .alert("Join a Shared Vehicle", isPresented: $showingJoinPrompt) {
                TextField("https://www.icloud.com/share/...", text: $joinLinkText)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                Button("Join") {
                    let trimmed = joinLinkText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard let url = URL(string: trimmed) else {
                        sharing.joinError = FamilySharingError.notASharingLink.localizedDescription
                        return
                    }
                    Task { await sharing.join(linkURL: url) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Paste the iCloud link the owner sent you. The vehicle appears in your garage once the share is accepted.")
            }
            .alert("Couldn't Join", isPresented: Binding(get: { sharing.joinError != nil }, set: { if !$0 { sharing.joinError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(sharing.joinError ?? "")
            }
    }
}

extension View {
    func familySharingPresentations(vehicleToManage: Binding<Vehicle?>, showingJoinPrompt: Binding<Bool>, joinLinkText: Binding<String>) -> some View {
        modifier(FamilySharingPresentations(vehicleToManage: vehicleToManage, showingJoinPrompt: showingJoinPrompt, joinLinkText: joinLinkText))
    }
}
