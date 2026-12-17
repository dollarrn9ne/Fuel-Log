# Family Sharing (CKShare) — Design & Migration Plan

Lets the owner share a whole vehicle with another iCloud user who has the full
app. Both see and edit the same fill-ups, services and trips, live, through
CloudKit. This is different from [Shared Logging](shared-logging.md), the
one-way App Clip relay for borrowers, which stays as it is.

Branch: `feature/family-sharing`. Target: feature-complete before 2027-01-01.

## Why Core Data

SwiftData's `ModelConfiguration.CloudKitDatabase` only offers `.private`,
`.automatic` and `.none` (still true in the iOS 27.2 SDK). CKShare support lives
in `NSPersistentCloudKitContainer` (`share(_:to:)`, `fetchShares(in:)`,
`acceptShareInvitations(from:into:)`, a `.shared` database scope). So the
persistence layer moves from SwiftData to Core Data. The SwiftUI views, the
model classes' names and computed helpers, the widget snapshot, the Cloudflare
Worker and the App Clip relay are unchanged.

Nothing leaves the device/iCloud: the stores are the same local SQLite files,
mirrored to the same private CloudKit container; shared vehicles live in the
owner's private database and are exposed to participants through the shared
database. No third-party server is involved.

### Evidence that the store carries over (2026-12-07)

`CoreDataModelParityTests` showed, on a simulator holding the Prius data:

- `NSManagedObjectModel.makeManagedObjectModel(for: FuelLogContainer.sharedSchema)`
  produces 7 entities whose version hashes equal the `NSStoreModelVersionHashes`
  in the on-disk `default.store` metadata, and
  `isConfiguration(withName:compatibleWithStoreMetadata:)` is `true`.
- The hand-written `FuelLogManagedObjectModel` reproduces those hashes, so the
  store opens with Core Data with migration disabled. A copy of the live store
  read back through Core Data: 1 vehicle (Prius Prime 2.0), 167 fill-ups,
  12 services, 1 trip, 79 locations, 3 trip categories, 1 share token. The
  counts are saved as a `store-counts.txt` attachment on
  `liveStoreOpensWithoutMigration()` in the test result bundle.
- SwiftData's store is a plain Core Data SQLite store (history tracking on, no
  SwiftData-specific metadata), and CloudKit record types are already the
  `CD_<Entity>` types Core Data mirroring uses. No CloudKit schema change is
  needed for the migration itself; sharing uses the built-in `cloudkit.share`
  type.

The store path is the App Group's `Library/Application Support/default.store`.

## Architecture

```
FuelLogShared
  FuelLogManagedObjectModel   programmatic NSManagedObjectModel (one per process)
  FuelLogPersistence          NSPersistentCloudKitContainer: default.store (.private)
                              + shared.store (.shared); .localOnly for the App Clip;
                              .inMemory for tests/previews
  FuelLogModels               Vehicle, FillUp, … become NSManagedObject subclasses
                              with the SAME property names, inits and computed helpers
App
  @Environment(\.managedObjectContext) var modelContext   (variable name kept)
  @FetchRequest replaces @Query; NSPredicate replaces #Predicate
  FuelLogSharing              share / accept / participants / stop (phase 3)
```

Programmatic model rather than an `.xcdatamodeld`: it is checked against the
SwiftData-derived model by a unit test, needs no SwiftPM resource handling, and
future schema changes are a code edit plus a lightweight migration.

### Keeping the call sites

| SwiftData today | Core Data | Notes |
|---|---|---|
| `@Environment(\.modelContext) var modelContext` (14) | `@Environment(\.managedObjectContext) var modelContext` | `insert`, `delete`, `save` have the same names on `NSManagedObjectContext`. |
| `Vehicle(name:…)` then `modelContext.insert(v)` (46) | unchanged | Convenience inits create the object with `insertInto: nil`; `insert` adds it. New children must also be assigned to the parent's store (`context.assign(child, to: parent.objectID.persistentStore)`); a helper `insert(_:alongside:)` does both. |
| `modelContext.fetch(FetchDescriptor<T>(…))` (21) + `fetchCount` (4) | `modelContext.fetch(T.self, predicate:, sort:)` helper | 12 files. |
| `@Query(sort: \.name) var vehicles: [Vehicle]` (22) | `@FetchRequest(sortDescriptors:) var vehicles: FetchedResults<Vehicle>` | Wrap in `Array()` where an array is required. |
| `#Predicate` (3) | `NSPredicate` | |
| `vehicle.fillUps ?? []`, `fillUps?.append` | unchanged | Relationships are exposed as `[FillUp]?` computed properties over the NSSet storage (`fillUpsSet`). |
| `@Transient` computed properties | plain computed properties | |
| views holding `let vehicle: Vehicle` (42) | `@ObservedObject var vehicle: Vehicle` where the view shows live data | SwiftData tracked property reads automatically; Core Data needs `ObservableObject` observation or the row will not refresh. Sweep file by file. |
| `ModelContainer(for:… isStoredInMemoryOnly:)` (tests, previews, clip preview) | `FuelLogPersistence(mode: .inMemory)` | |

The widget never opens the store (it reads the App Group snapshot), so the
widget target is untouched.

### Sharing rules

1. **Unit of sharing is a Vehicle, default container is one family share.**
   `share(_:to:)` moves the whole object graph into the share's zone: the
   vehicle, its fill-ups, services, trips and the `GasLocation`s /
   `TripCategory`s they point at. Sharing a second vehicle adds it to the
   existing share by default (`share(_:to: existingShare)`), so a family's
   cars, stations and categories all live in one zone and no cloning is
   needed. A separate share is an explicit choice ("share with someone else").
2. **No cross-share relationships.** A `GasLocation` or `TripCategory` used by
   a shared vehicle and an unshared one would be a relationship across zones,
   which `NSPersistentCloudKitContainer` rejects. Before sharing, locations and
   categories referenced from other vehicles are cloned, and the shared
   vehicle's records are repointed at the clones. Afterwards, pickers for a
   vehicle only offer locations/categories already in that vehicle's share
   (same zone) plus "new".
3. **New objects go to the vehicle's store.** On a participant's device the
   shared vehicle lives in `shared.store`; a fill-up inserted without
   `assign(_:to:)` would land in `default.store` and fail to relate. Every
   insert of a child object goes through the `insert(_:alongside:)` helper.
4. **Permissions.** The owner picks read-only or read/write in the system
   sheet. Editing UI checks `canUpdateRecord(forManagedObjectWith:)` /
   `canDeleteRecord` and disables itself for read-only participants.
5. **Lifecycle.** Owner deletes vehicle → gone for everyone. Owner stops
   sharing → participants lose it. Participant leaves → their shared store
   copy is deleted by Core Data. Owner's own data never leaves the private
   database.
6. **Relay sharing coexists.** `ShareToken` and the App Clip flow are
   independent; a vehicle can have both.

### UI

- Vehicle menu → "Share with Family…" is a `ShareLink` whose item is a
  `CKShareTransferRepresentation` (`VehicleShareTransfer`); the system share
  sheet creates the share through `FamilySharing.makeShare` when a recipient
  is picked. (`UICloudSharingController(preparationHandler:)` is deprecated
  since iOS 17.) Once shared, the menu item becomes "Family Sharing…" (owner)
  or "Shared by <name>" (participant) and opens
  `UICloudSharingController(share:container:)` to manage participants, change
  permissions, stop sharing or leave. `fetchShares(matching:)` over all
  vehicles, stations and categories (refreshed on remote-change
  notifications) drives the labels and the zone filters.
- Accepting: `SceneDelegate.windowScene(_:userDidAcceptCloudKitShareWith:)` →
  `acceptShareInvitations(from:into: sharedStore)`; the vehicle then appears
  through the normal fetch requests.
- `Info.plist` gains `CKSharingSupported = true`.
- Settings → Shared Vehicles starts with a "Family Sharing" section listing
  every vehicle with its state (not shared / shared with … / shared by …);
  rows share or manage exactly like the menu.
- Read-only participants: the Fuel and Service buttons are disabled when
  `canUpdateRecord(forManagedObjectWith:)` says no.

## Phases

| # | Work | Status |
|---|---|---|
| 1 | Programmatic model, persistence stack, parity tests, this doc | done 2026-12-07 (not wired into the app) |
| 2 | Port models to `NSManagedObject`; swap the app, App Clip, tests, intents, assistant, backup/CSV, widget-snapshot updater to the Core Data stack; app behaves identically; verify Prius data on the simulator | done 2026-12-07 (simulator: dashboard, 177 logs, trips, share link all load; Duo not yet run) |
| 3 | Sharing: shared store, share/accept/manage/stop, cloning of locations & categories, store assignment, permission gating, Settings section, What's New entry | done 2026-12-07 (`FamilySharing.swift`); What's New + ten-language strings 2026-12-08 |
| 4 | Real-device test: owner on the Duo, participant on a simulator or device signed into a **different** Apple ID; TestFlight for a family member | done 2026-12-09: Duo (7 vehicles, store opened unchanged) as owner, iPhone 18 Pro Max simulator signed into a second Apple ID as participant. Share created from the vehicle menu, accepted on the participant, full history arrived in ~5 s, fill-ups synced both ways in ~2 min, manage sheets work on both sides. TestFlight family-member run still open. |

### Phase 4 findings (2026-12-09)

- **Share links don't reach the app on a simulator.** `simctl openurl` on an icloud.com/share link launches the system ShareBear helper, which never hands off. Settings now has **Join a Shared Vehicle…**: paste the link, `CKContainer.shareMetadata(for:)`, then the normal accept path. Real devices hand links to the scene delegate, but the entry also covers links forwarded by text or Mac.
- **Never attach `.sheet`/`.alert` to a `Section`.** SwiftUI applies them to every row, so the Duo's seven vehicle rows all tried to present `CloudSharingView` at once and the UI wedged (console: three "Attempt to present … which is already presenting"). Presentations now live on `SharedLinksView`'s `List` via `familySharingPresentations`.
- **Debug builds use the Development iCloud environment.** The Duo's store carried a Production change token, so CloudKit reset its token and re-exported everything to Development on first launch (expected; local data untouched). The participant simulator's debug build also talks to Development, so the pair matched. A TestFlight/App Store build will use Production.
- **Owner identity is nameless on link-based shares.** `share.owner.userIdentity.nameComponents` is empty locally and on the server copy; `shareParticipant(forUserRecordID:)` returns nothing either on this account. `ownerName(of:)` falls back to the name the owner typed under Settings › Shared Vehicles › Your Name (custom field `ownerDisplayName` on the share record, saved separately after the share exists so it can never block sharing; 2026-12-16), then email, phone, then "Owner"; the CloudKit lookup stays in place (cached, misses included) for accounts where CloudKit does supply a name. Apple's own sharing sheet resolves the name through contacts, which apps can't.
- **Thumbnail.** New shares carry a `thumbnailImageData` tile (car symbol) and the manage sheet supplies the same through `itemThumbnailData(for:)`, so the sheet header no longer shows a blank document.
- Follow-ups: the borrower importer issues a public-database modify every 20 s while the app is open (pre-existing, investigate); App Store listing text for the four new languages.

Phase 2 is the big one; it is mechanical but touches ~30 files and should be
its own session with a clean build and a simulator run before committing.

## Risks & open questions

- **Second Apple ID for testing.** CKShare cannot be exercised with one
  account. Plan: Duo as owner, a simulator signed into a second iCloud account
  as participant (`xcrun simctl openurl` with the share URL triggers
  acceptance). Needs a second Apple ID.
- **Self-heal.** `FuelLogContainer` wipes a corrupt local store once per
  install when iCloud is reachable. The same guard rails move to
  `FuelLogPersistence`.
- **Observation sweep.** Missing `@ObservedObject` shows up as stale rows, not
  compile errors; test the dashboard, timeline and charts after edits.
- **Deleted objects read nil.** After a delete is saved, Core Data returns nil
  for every attribute, and SwiftUI still compares the old rows while a list
  animates. Non-optional String / Date / UUID properties therefore read
  through `stringValue/dateValue/uuidValue(forKey:)` with defaults instead of
  `@NSManaged` (crash seen 2026-12-07 in `VehicleEvent.id`). Those properties
  are not `@objc`, so fetch sorting uses `NSSortDescriptor(key:)`, never key
  paths.
- **Related objects must share a context.** `FillUp(vehicle:location:)` joins
  the vehicle's context and pulls in a context-less location
  (`adoptRelated`), mirroring SwiftData's auto-insert. Phase 3 adds
  `assign(_:to:)` for the shared store.
- **Zone limits.** Each share is a CloudKit zone; fine for a family's handful
  of cars.
- **Production schema.** Sharing adds no record fields. If phase 3 ends up
  adding any attribute, deploy Development → Production before release as for
  `CD_vin` and `CD_maintenanceSchedulesJSON`.
