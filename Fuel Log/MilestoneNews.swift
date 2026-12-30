import SwiftUI
import CoreData
import FuelLogShared

/// What to stamp when Milestones opens from the dashboard.
struct MilestoneStamping: Identifiable {
    let id = UUID()
    let ids: [String]
}

/// Watches one vehicle for milestones it has just reached. After a log is saved
/// the page opens by itself and stamps them; any that arrived another way (Siri,
/// CarPlay, a shared car, the update that brought Milestones) wait on a card.
struct MilestoneNews: ViewModifier {
    @ObservedObject var vehicle: Vehicle
    /// A log form is open.
    let isLogging: Bool
    @Binding var news: [Milestone]
    @Binding var stamping: MilestoneStamping?
    @AppStorage(Milestones.enabledKey) private var isEnabled = true

    /// More than this at once is a history, not a moment.
    static let mostToStamp = 3

    func body(content: Content) -> some View {
        content
            .onAppear(perform: refresh)
            #if DEBUG
            // `-DebugStampMilestones YES`: two reached ones land again, for checks.
            .task {
                guard UserDefaults.standard.bool(forKey: "DebugStampMilestones") else { return }
                try? await Task.sleep(for: .seconds(3))
                stamping = MilestoneStamping(ids: Milestones.all(for: vehicle).filter(\.isReached).prefix(2).map(\.id))
            }
            #endif
            .onChange(of: vehicle.objectID) { refresh() }
            .onChange(of: isEnabled) { refresh() }
            .onReceive(NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave)) { _ in if !isLogging { refresh() } }
            .onChange(of: isLogging) { wasLogging, isLogging in
                guard wasLogging, !isLogging else { return }
                let wasIntroduced = UserDefaults.standard.bool(forKey: MilestoneSeen.introducedKey)
                let known = Set(news.map(\.id))
                refresh()
                let fresh = news.filter { !known.contains($0.id) }
                // The very first page a new person sees may as well be a stamp.
                guard !fresh.isEmpty, known.isEmpty || wasIntroduced, fresh.count <= Self.mostToStamp else { return }
                Task {
                    // The form has to be gone before another sheet can open.
                    try? await Task.sleep(for: .seconds(0.6))
                    if !self.isLogging, stamping == nil { stamping = MilestoneStamping(ids: fresh.map(\.id)) }
                }
            }
    }

    private func refresh() {
        news = isEnabled && !vehicle.isArchived ? MilestoneSeen.new(Milestones.all(for: vehicle), for: vehicle) : []
    }
}

/// "17 milestones are waiting". Gone once opened or dismissed.
struct MilestoneNewsCard: View {
    let news: [Milestone]
    let vehicle: Vehicle
    let open: () -> Void
    let dismiss: () -> Void

    var body: some View {
        if let first = news.first {
            HStack(spacing: 12) {
                Button(action: open) {
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.seal.fill").font(.title2).foregroundStyle(Color.accentColor).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            if news.count == 1 {
                                Text("New Milestone").font(.subheadline.weight(.heavy))
                                Text(verbatim: MilestoneWording(milestone: first, vehicle: vehicle).title).font(.subheadline).foregroundStyle(.secondary)
                            } else {
                                Text("\(news.count) milestones are waiting").font(.subheadline.weight(.heavy))
                                Text("From the logs of \(vehicle.name)").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(.secondary).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
            .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 8)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }
}

/// Milestones on its own, opened from the dashboard.
struct MilestonesSheet: View {
    let vehicle: Vehicle
    let toStamp: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            MilestonesView(vehicle: vehicle, toStamp: toStamp)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
        }
    }
}
