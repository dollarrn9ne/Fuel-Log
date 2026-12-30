//
//  MilestonesView.swift
//  Fuel Log
//
//  A vehicle's milestones as stamps on the pages of a passport. Pages turn
//  under the finger; on a wide screen two lie side by side. Tapping a stamp
//  opens its card. At accessibility text sizes the pages become a plain list.
//

import SwiftUI
import AudioToolbox
import CoreData
import FuelLogShared

/// What the pages show and which stamp is landing. The pages live in their own
/// hosting controllers inside the page curl, so they read it from here.
@MainActor @Observable
final class MilestoneBook {
    var pages: [[Milestone]] = []
    var reachedCount = 0
    var total = 0
    /// The page shown, or the left one of a pair.
    var page = 0
    var isSpread = false
    var insets = EdgeInsets()

    /// Reached but not stamped yet: these still show their empty outline.
    var waiting: [String] = []
    var landing: String?
    var hasLanded = false
    var bump = false
    /// Counts landings, for the haptic.
    var hits = 0
    var opened: Milestone?

    func load(_ all: [Milestone]) {
        pages = Milestones.pages(all)
        reachedCount = all.filter(\.isReached).count
        total = all.count
    }

    var pagesShown: Int { isSpread ? 2 : 1 }
    var canGoBack: Bool { page > 0 }
    var canGoForward: Bool { page + pagesShown < pages.count }
    func turn(_ step: Int) { show(page + step * pagesShown) }
    func show(_ number: Int) {
        let target = isSpread ? number - number % 2 : number
        if target >= 0, target < pages.count { page = target }
    }
    func pageNumber(of id: String) -> Int? { pages.firstIndex { $0.contains { $0.id == id } } }
    func milestone(_ id: String) -> Milestone? { pages.joined().first { $0.id == id } }
}

struct MilestonesView: View {
    @ObservedObject var vehicle: Vehicle
    /// Milestones to stamp on opening, oldest first.
    var toStamp: [String] = []

    @State private var book = MilestoneBook()
    @State private var card: Milestone?
    @State private var sharePicture: Image?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.locale) private var locale

    private var palette: MilestonePalette { MilestonePalette(isDark: colorScheme == .dark) }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize { list } else { pager }
        }
        .navigationTitle("Milestones")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // The page itself carries the title, except in the list.
            if !typeSize.isAccessibilitySize { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) } }
            if let sharePicture {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: sharePicture, preview: SharePreview(Text("Milestones"), image: sharePicture)) { Label("Share All", systemImage: "square.and.arrow.up") }
                }
            }
        }
        .toolbarBackground(.hidden, for: .navigationBar)
        // Over the page, which mustn't move under a stamp that just landed.
        .overlay(alignment: .bottom) { if let card { landedCard(card) } }
        .sheet(item: $book.opened) { MilestoneCard(milestone: $0, vehicle: vehicle) }
        .sensoryFeedback(.impact(weight: .heavy), trigger: book.hits)
        .onAppear(perform: load)
        .onReceive(NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave)) { _ in load() }
        .task { await stampAll() }
        #if DEBUG
        // `-DebugTurnPages YES`: turns forward twice and back, for the Mac,
        // where nothing can click the buttons for a check.
        .task {
            guard UserDefaults.standard.bool(forKey: "DebugTurnPages") else { return }
            for step in [1, 1, -1] { try? await Task.sleep(for: .seconds(4)); book.turn(step) }
            // Impatient tapping, each turn before the last one has ended.
            try? await Task.sleep(for: .seconds(3))
            for step in [-1, 1, 1, -1, 1, -1, -1, 1] { try? await Task.sleep(for: .milliseconds(180)); book.turn(step) }
        }
        #endif
        .task(id: book.reachedCount) {
            let reached = book.pages.joined().filter(\.isReached)
            sharePicture = reached.isEmpty ? nil : MilestonePicture.render(.all(reached, of: book.total), vehicle: vehicle, locale: locale, layoutDirection: layoutDirection)
        }
    }

    private func load() {
        let all = Milestones.all(for: vehicle)
        book.load(all)
        MilestoneSeen.markSeen(all, for: vehicle)
    }

    // MARK: Pages

    private var pager: some View {
        GeometryReader { proxy in
            let isSpread = proxy.size.width >= 700 && proxy.size.width > proxy.size.height * 0.9
            Group {
                if reduceMotion {
                    FadingMilestonePages(book: book, vehicle: vehicle)
                } else if MacWording.isMac {
                    // The page curl leaves streaks on a Mac.
                    SlidingMilestonePages(book: book, vehicle: vehicle)
                } else {
                    MilestonePageCurl(book: book, vehicle: vehicle, isSpread: isSpread, isRightToLeft: layoutDirection == .rightToLeft)
                        // The spine is fixed when the pages are made.
                        .id("\(isSpread) \(layoutDirection == .rightToLeft)")
                }
            }
            // Not under an iPad's sidebar, which would hide part of the left page.
            .ignoresSafeArea(edges: [.vertical, .trailing])
            .onChange(of: isSpread, initial: true) { book.isSpread = isSpread; book.show(book.page) }
            .onChange(of: proxy.safeAreaInsets, initial: true) { _, insets in book.insets = insets }
        }
        .background(palette.paper.ignoresSafeArea())
    }

    // MARK: List, for very large text

    private var list: some View {
        List {
            Section {
                ForEach(Array(book.pages.joined())) { milestone in
                    let wording = MilestoneWording(milestone: milestone, vehicle: vehicle)
                    Button { book.opened = milestone } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Label { Text(verbatim: wording.title).font(.headline) } icon: {
                                Image(systemName: milestone.isReached ? "checkmark.seal.fill" : "circle.dashed")
                                    .foregroundStyle(milestone.isReached ? palette.ink(.green) : Color.secondary)
                            }
                            Text(verbatim: wording.accessibilityValue).foregroundStyle(.secondary)
                        }
                        .foregroundStyle(Color.primary)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text("\(book.reachedCount) of \(book.total) milestones")
            }
        }
    }

    // MARK: Stamping

    /// Turns to each new milestone and stamps it in place. A tap on the page
    /// opens its card as usual; nothing here blocks the screen.
    private func stampAll() async {
        let new = toStamp.filter { book.milestone($0)?.isReached == true }
        guard !new.isEmpty else { return }
        if let first = new.first, let page = book.pageNumber(of: first) { book.show(page) }
        guard !typeSize.isAccessibilitySize else { card = new.first.flatMap(book.milestone); return }
        book.waiting = new
        try? await Task.sleep(for: .seconds(0.9))
        for id in new {
            guard !Task.isCancelled else { return }
            if card != nil {
                withAnimation(reduceMotion ? nil : .default) { card = nil }
                try? await Task.sleep(for: .seconds(0.4))
            }
            if let page = book.pageNumber(of: id), page < book.page || page >= book.page + book.pagesShown {
                book.show(page)
                try? await Task.sleep(for: .seconds(1.2))
            }
            await stamp(id)
            withAnimation(reduceMotion ? nil : .spring(duration: 0.5)) { card = book.milestone(id) }
            if id != new.last { try? await Task.sleep(for: .seconds(2.2)) }
        }
    }

    private func stamp(_ id: String) async {
        guard !reduceMotion else { book.waiting.removeAll { $0 == id }; book.hits += 1; return }
        book.hasLanded = false
        book.landing = id
        // One pass of the run loop, so the ink exists above the page before it falls.
        try? await Task.sleep(for: .milliseconds(30))
        withAnimation(.timingCurve(0.6, 0, 0.9, 0.5, duration: 0.2)) { book.hasLanded = true }
        try? await Task.sleep(for: .milliseconds(200))
        book.waiting.removeAll { $0 == id }
        book.hits += 1
        MilestoneSound.play()
        withAnimation(.easeOut(duration: 0.05)) { book.bump = true }
        try? await Task.sleep(for: .milliseconds(50))
        withAnimation(.spring(duration: 0.35, bounce: 0.35)) { book.bump = false }
        withAnimation(.easeInOut(duration: 0.9)) { book.landing = nil }
        try? await Task.sleep(for: .milliseconds(350))
    }

    private func landedCard(_ milestone: Milestone) -> some View {
        let wording = MilestoneWording(milestone: milestone, vehicle: vehicle)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: wording.title).font(.title2.weight(.bold))
                    Text(verbatim: wording.detail).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 12)
                Button { withAnimation(reduceMotion ? nil : .default) { card = nil } } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).frame(width: 32, height: 32).background(.fill.tertiary, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            ShareMilestoneButton(milestone: milestone, vehicle: vehicle)
        }
        .padding(22)
        .frame(maxWidth: 480)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 34, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 22, y: 8)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
    }
}

/// A short knock, silent when the phone is.
@MainActor
enum MilestoneSound {
    private static let id: SystemSoundID = {
        guard let url = Bundle.main.url(forResource: "milestone-stamp", withExtension: "caf") else { return 0 }
        var id: SystemSoundID = 0
        AudioServicesCreateSystemSoundID(url as CFURL, &id)
        return id
    }()
    static func play() { if id != 0 { AudioServicesPlaySystemSound(id) } }
}

// MARK: - One page

struct MilestonePage: View {
    let book: MilestoneBook
    let number: Int
    @ObservedObject var vehicle: Vehicle
    @Environment(\.colorScheme) private var colorScheme

    private var palette: MilestonePalette { MilestonePalette(isDark: colorScheme == .dark) }

    var body: some View {
        GeometryReader { proxy in
            let content = proxy.size
            let isWide = content.width > content.height * 1.1
            let columns = isWide ? 4 : 2
            let milestones = number < book.pages.count ? book.pages[number] : []
            VStack(spacing: 0) {
                header
                if !milestones.isEmpty {
                    GeometryReader { grid in
                        let rows = CGFloat(Milestones.perPage / columns)
                        let cell = CGSize(width: grid.size.width / CGFloat(columns), height: grid.size.height / rows)
                        let scale = max(0.45, min(1.9, min(cell.width / MilestoneStamp.slot.width, cell.height / MilestoneStamp.slot.height)))
                        ForEach(Array(milestones.enumerated()), id: \.element.id) { index, milestone in
                            stampButton(milestone, scale: scale)
                                .position(x: cell.width * (CGFloat(index % columns) + 0.5), y: cell.height * (CGFloat(index / columns) + 0.5))
                        }
                    }
                } else {
                    Spacer()
                }
                footer
            }
            .padding(.top, book.insets.top)
            .padding(.bottom, max(book.insets.bottom, 12))
            .padding(.trailing, isTrailingPage ? book.insets.trailing : 0)
        }
        .background(MilestonePaper(palette: palette))
        .overlay(alignment: number % 2 == 0 ? .trailing : .leading) {
            // The fold between two pages.
            if book.isSpread {
                LinearGradient(colors: [.black.opacity(0.13), .clear], startPoint: number % 2 == 0 ? .trailing : .leading, endPoint: number % 2 == 0 ? .leading : .trailing)
                    .frame(width: 34).allowsHitTesting(false)
            }
        }
        .scaleEffect(book.bump ? 0.988 : 1)
        .ignoresSafeArea()
    }

    private var isLeadingPage: Bool { !book.isSpread || number % 2 == 0 }
    private var isTrailingPage: Bool { !book.isSpread || number % 2 == 1 }

    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            // The second page of a pair doesn't repeat it.
            Group {
                Text("Milestones").font(.system(.largeTitle, design: .serif, weight: .bold)).fontDesign(.serif).foregroundStyle(palette.text)
                Text("\(vehicle.name)  •  \(book.reachedCount) of \(book.total)")
                    .font(.system(.footnote, design: .monospaced, weight: .semibold)).fontDesign(.monospaced).textCase(.uppercase).foregroundStyle(palette.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            .opacity(isLeadingPage ? 1 : 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityHidden(!isLeadingPage)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.bottom, 6)
    }

    private var footer: some View {
        HStack(spacing: 4) {
            turnButton(-1, "chevron.backward", Text("Previous Page"), isShown: book.canGoBack && isLeadingPage)
            if number < book.pages.count {
                Text("Page \(number + 1) of \(book.pages.count)").font(.system(.footnote, design: .serif, weight: .medium)).fontDesign(.serif).foregroundStyle(palette.secondary)
            }
            turnButton(1, "chevron.forward", Text("Next Page"), isShown: book.canGoForward && isTrailingPage)
        }
        .frame(maxWidth: .infinity)
    }

    private func turnButton(_ step: Int, _ icon: String, _ label: Text, isShown: Bool) -> some View {
        Button { book.turn(step) } label: {
            Image(systemName: icon).font(.footnote.weight(.semibold)).foregroundStyle(palette.secondary).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .opacity(isShown ? 1 : 0)
        .disabled(!isShown)
        .accessibilityHidden(!isShown)
    }

    @ViewBuilder
    private func stampButton(_ milestone: Milestone, scale: CGFloat) -> some View {
        let wording = MilestoneWording(milestone: milestone, vehicle: vehicle)
        let stamp = wording.stamp
        let isWaiting = book.waiting.contains(milestone.id)
        let isInked = milestone.isReached && !isWaiting
        Button { book.opened = milestone } label: {
            ZStack {
                MilestoneStamp(stamp: stamp, isReached: isInked, color: isInked ? palette.ink(stamp.ink) : palette.unreached, scale: scale)
                if book.landing == milestone.id {
                    MilestoneStamp(stamp: stamp, isReached: true, color: palette.wet(stamp.ink), scale: scale)
                        .scaleEffect(book.hasLanded ? 1 : 1.9)
                        .blur(radius: book.hasLanded ? 0 : 5)
                        .opacity(book.hasLanded ? 1 : 0)
                        .transition(.asymmetric(insertion: .identity, removal: .opacity))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(StampPress())
        .hoverEffect(.lift)
        .zIndex(book.landing == milestone.id ? 1 : 0)
        .accessibilityLabel(Text(verbatim: wording.title))
        .accessibilityValue(Text(verbatim: wording.accessibilityValue))
    }

    private struct StampPress: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.scaleEffect(configuration.isPressed ? 0.93 : 1).animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

// MARK: - Turning pages

/// The system's own page curl: it follows the finger and turns like paper.
private struct MilestonePageCurl: UIViewControllerRepresentable {
    let book: MilestoneBook
    let vehicle: Vehicle
    let isSpread: Bool
    let isRightToLeft: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        // Read the way the language does: bound at the right for Arabic.
        let spine: UIPageViewController.SpineLocation = isSpread ? .mid : isRightToLeft ? .max : .min
        let controller = UIPageViewController(transitionStyle: .pageCurl, navigationOrientation: .horizontal, options: [.spineLocation: NSNumber(value: spine.rawValue)])
        controller.isDoubleSided = isSpread
        controller.dataSource = context.coordinator
        controller.delegate = context.coordinator
        // Its tap at the edges turns the page, right where the stamps are.
        for recognizer in controller.gestureRecognizers where recognizer is UITapGestureRecognizer { recognizer.isEnabled = false }
        context.coordinator.show(book.page, in: controller, animated: false)
        return controller
    }

    func updateUIViewController(_ controller: UIPageViewController, context: Context) {
        context.coordinator.parent = self
        _ = book.pages.count
        // Read here, so that turning a page updates this view.
        if context.coordinator.shown != book.page { context.coordinator.catchUp(controller) }
    }

    @MainActor
    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: MilestonePageCurl
        var shown = -1
        /// A turn is under way. Starting another one before it ends leaves the
        /// pager blank, so the next waits (see `catchUp`).
        private var isTurning = false
        private var controllers: [Int: UIViewController] = [:]

        init(_ parent: MilestonePageCurl) { self.parent = parent }

        /// Page `number`; past the end of an odd count, the blank last page.
        private func controller(_ number: Int) -> UIViewController? {
            let count = parent.book.pages.count
            guard number >= 0, number < (parent.isSpread ? count + count % 2 : count) else { return nil }
            if let existing = controllers[number] { return existing }
            let page = UIHostingController(rootView: MilestonePage(book: parent.book, number: number, vehicle: parent.vehicle))
            page.safeAreaRegions = []
            page.view.tag = number
            controllers[number] = page
            return page
        }

        func show(_ number: Int, in pager: UIPageViewController, animated: Bool) {
            // In Arabic the left page of a pair is the later one.
            var visible = [controller(number)].compactMap { $0 }
            if parent.isSpread, let second = controller(number + 1) { visible.append(second) }
            if parent.isRightToLeft { visible.reverse() }
            guard visible.count == (parent.isSpread ? 2 : 1) else { return }
            let isForward = (number > shown) != parent.isRightToLeft
            let animates = animated && shown >= 0
            shown = number
            isTurning = animates
            pager.setViewControllers(visible, direction: isForward ? .forward : .reverse, animated: animates) { [weak self, weak pager] _ in
                guard animates else { return }
                // On the next pass: from inside its own completion the pager
                // ignores a new turn.
                DispatchQueue.main.async {
                    self?.isTurning = false
                    if let pager { self?.catchUp(pager) }
                }
            }
        }

        /// Goes to the page asked for last, once nothing is turning.
        func catchUp(_ pager: UIPageViewController) {
            guard !isTurning, shown != parent.book.page else { return }
            show(parent.book.page, in: pager, animated: true)
        }

        func pageViewController(_ pager: UIPageViewController, willTransitionTo pending: [UIViewController]) { isTurning = true }

        func pageViewController(_ pager: UIPageViewController, viewControllerBefore page: UIViewController) -> UIViewController? {
            controller(page.view.tag + (parent.isRightToLeft ? 1 : -1))
        }

        func pageViewController(_ pager: UIPageViewController, viewControllerAfter page: UIViewController) -> UIViewController? {
            controller(page.view.tag + (parent.isRightToLeft ? -1 : 1))
        }

        func pageViewController(_ pager: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            isTurning = false
            if completed, let first = pager.viewControllers?.map(\.view.tag).min() {
                shown = first
                parent.book.page = first
            } else {
                catchUp(pager)
            }
        }

        func pageViewController(_ pager: UIPageViewController, spineLocationFor orientation: UIInterfaceOrientation) -> UIPageViewController.SpineLocation {
            pager.spineLocation
        }
    }
}

/// On the Mac: pages slide, with a trackpad swipe or the buttons.
private struct SlidingMilestonePages: View {
    let book: MilestoneBook
    let vehicle: Vehicle

    var body: some View {
        let count = book.pages.count
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                // A pair always has two pages, the last one blank if need be.
                ForEach(0..<(book.isSpread ? count + count % 2 : count), id: \.self) { number in
                    MilestonePage(book: book, number: number, vehicle: vehicle)
                        .containerRelativeFrame(.horizontal, count: book.pagesShown, spacing: 0)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollPosition(id: Binding(get: { book.page }, set: { if let page = $0 { book.show(page) } }), anchor: .leading)
        .animation(.snappy(duration: 0.4), value: book.page)
    }
}

/// With Reduce Motion: pages fade, by swipe or with the buttons.
private struct FadingMilestonePages: View {
    let book: MilestoneBook
    let vehicle: Vehicle
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        HStack(spacing: 0) {
            ForEach(book.page..<(book.page + book.pagesShown), id: \.self) { MilestonePage(book: book, number: $0, vehicle: vehicle) }
        }
        .id(book.page)
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.25), value: book.page)
        .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { drag in
            guard abs(drag.translation.width) > abs(drag.translation.height) * 1.5 else { return }
            let isForward = (drag.translation.width < 0) != (layoutDirection == .rightToLeft)
            if isForward ? book.canGoForward : book.canGoBack { book.turn(isForward ? 1 : -1) }
        })
    }
}

// MARK: - The card behind a stamp

struct MilestoneCard: View {
    let milestone: Milestone
    @ObservedObject var vehicle: Vehicle
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @State private var eventToView: VehicleEvent?

    var body: some View {
        let wording = MilestoneWording(milestone: milestone, vehicle: vehicle)
        let palette = MilestonePalette(isDark: colorScheme == .dark)
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    MilestoneStamp(stamp: wording.stamp, isReached: milestone.isReached, color: milestone.isReached ? palette.ink(wording.stamp.ink) : palette.unreached, scale: 1.4)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(MilestonePaper(palette: palette))
                        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(spacing: 4) {
                        Text(verbatim: wording.title).font(.title.weight(.bold)).accessibilityAddTraits(.isHeader)
                        Text(verbatim: wording.detail).foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    if let progress = wording.progress, let remaining = wording.remaining {
                        ProgressView(value: milestone.fraction) { EmptyView() } currentValueLabel: {
                            HStack { Text(verbatim: progress); Spacer(); Text(verbatim: remaining) }.font(.subheadline).monospacedDigit()
                        }
                        .tint(palette.ink(.blue))
                    }
                    if milestone.isReached { facts }
                    if milestone.isReached {
                        VStack(spacing: 10) {
                            ShareMilestoneButton(milestone: milestone, vehicle: vehicle)
                            if let event = milestone.reached?.event {
                                Button { eventToView = event } label: {
                                    Group {
                                        switch event {
                                        case .fillUp(let fill) where fill.unit == .kwh: Text("Show Charge")
                                        case .fillUp: Text("Show Fill-Up")
                                        case .service: Text("Show Service")
                                        }
                                    }
                                    .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents(milestone.isReached ? [.large] : [.medium, .large])
        .sheet(item: $eventToView) { RecordReadOnlyDetailView(event: $0) }
    }

    @ViewBuilder private var facts: some View {
        VStack(spacing: 0) {
            if let reached = milestone.reached {
                row(Text("Date"), reached.date.formatted(date: .abbreviated, time: .omitted))
                if let place = milestone.place ?? placeName(reached.event) { Divider(); row(Text("Place"), place) }
                if let since = took(until: reached.date) { Divider(); row(Text("Since the First Log"), since) }
            }
        }
    }

    private func row(_ title: Text, _ value: String) -> some View {
        LabeledContent { Text(verbatim: value).foregroundStyle(.primary).multilineTextAlignment(.trailing) } label: { title.foregroundStyle(.secondary) }
            .padding(.vertical, 11)
    }

    private func placeName(_ event: VehicleEvent?) -> String? {
        let name: String?
        switch event {
        case .fillUp(let fill): name = fill.location?.name
        case .service(let service): name = service.location?.name
        case nil: name = nil
        }
        return name.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// "2 years, 3 months"; nil within the first day.
    private func took(until date: Date) -> String? {
        let first = ((vehicle.fillUps ?? []).map(\.date) + (vehicle.services ?? []).map(\.date)).min()
        guard let first, date.timeIntervalSince(first) >= 86_400 else { return nil }
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.year, .month, .day]
        formatter.unitsStyle = .full
        formatter.maximumUnitCount = 2
        return formatter.string(from: first, to: date)
    }
}

struct ShareMilestoneButton: View {
    let milestone: Milestone
    let vehicle: Vehicle
    @State private var picture: Image?
    @Environment(\.locale) private var locale
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = MilestonePalette(isDark: colorScheme == .dark)
        let label = Label("Share", systemImage: "square.and.arrow.up").font(.headline).frame(maxWidth: .infinity, minHeight: 34)
        Group {
            if let picture {
                ShareLink(item: picture, preview: SharePreview(Text(verbatim: MilestoneWording(milestone: milestone, vehicle: vehicle).title), image: picture)) { label }
            } else {
                Button {} label: { label }.disabled(true)
            }
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .tint(palette.isDark ? Color(whatsNewHex: 0x3A6FC9) : palette.ink(.blue))
        .task(id: milestone.id) { picture = MilestonePicture.render(.one(milestone), vehicle: vehicle, locale: locale, layoutDirection: layoutDirection) }
    }
}
