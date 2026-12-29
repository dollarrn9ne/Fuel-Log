//
//  CarPlaySceneDelegate.swift
//  Fuel Log
//
//  Fuel Log in the car, as a CarPlay fueling app: stations around with what
//  you last paid there, logging a fill-up without typing, and which car you
//  are driving. Apple's rules shape it: at most three screens deep, only fuel
//  stations on the map, no maintenance, and never a word about picking up
//  the iPhone.
//

#if !targetEnvironment(macCatalyst)
import CarPlay
import CoreData
import FuelLogShared

final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var controller: CarPlayController?

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene, didConnect interfaceController: CPInterfaceController) {
        let controller = CarPlayController(interface: interfaceController, scene: templateApplicationScene)
        self.controller = controller
        controller.start()
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene, didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        controller = nil
    }

    func sceneDidBecomeActive(_ scene: UIScene) { controller?.refresh() }
}

@MainActor
final class CarPlayController: NSObject {
    private let interface: CPInterfaceController
    private weak var scene: CPTemplateApplicationScene?
    private let context: NSManagedObjectContext?

    private var vehicle: Vehicle?
    private var draft = CarPlayFuelDraft()
    private var stations: [CarPlayStation] = []

    private let location = CLLocationManager()
    private var here: CLLocation?
    private var searchedRegion: MKCoordinateRegion?
    private var searchTask: Task<Void, Never>?
    private var lastSearch: Date = .distantPast

    private let map = CPPointOfInterestTemplate(title: String(localized: "Fuel Stations"), pointsOfInterest: [], selectedIndex: NSNotFound)
    private let form = CPListTemplate(title: String(localized: "Log Fuel"), sections: [])
    private let garage = CPListTemplate(title: String(localized: "Garage"), sections: [])
    private lazy var tabs = CPTabBarTemplate(templates: [map, form, garage])

    init(interface: CPInterfaceController, scene: CPTemplateApplicationScene) {
        self.interface = interface
        self.scene = scene
        context = try? FuelLogContainer.viewContext()
        super.init()
        map.tabTitle = String(localized: "Stations"); map.tabImage = UIImage(systemName: "mappin.and.ellipse")
        form.tabTitle = String(localized: "Log Fuel"); form.tabImage = UIImage(systemName: "fuelpump.fill")
        garage.tabTitle = String(localized: "Garage"); garage.tabImage = UIImage(systemName: "car.fill")
        map.pointOfInterestDelegate = self
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func start() {
        interface.setRootTemplate(tabs, animated: false, completion: nil)
        refresh()
    }

    /// On connecting and on coming back to the front: a car may have been
    /// switched, or a fill-up logged, on another device meanwhile.
    func refresh() {
        let vehicles = context.map(CarPlayGarage.vehicles(in:)) ?? []
        let current = CarPlayGarage.current(among: vehicles)
        if current !== vehicle { select(current) } else { reloadLists() }
        findStations()
    }

    private func select(_ newVehicle: Vehicle?) {
        vehicle = newVehicle
        startNewDraft()
        reloadLists()
    }

    private func startNewDraft() {
        draft = CarPlayFuelDraft()
        // Goes on with the tank filled last, like the form on the iPhone.
        draft.usesSecondFuel = (vehicle?.fillUps ?? []).filter { $0.unit != .kwh }.max { $0.date < $1.date }?.isSecondFuel ?? false
    }

    private func reloadLists() {
        reloadForm()
        reloadGarage()
    }

    // MARK: Garage

    private func reloadGarage() {
        let vehicles = context.map(CarPlayGarage.vehicles(in:)) ?? []
        guard !vehicles.isEmpty else {
            garage.updateSections([])
            garage.emptyViewTitleVariants = [String(localized: "No vehicles that take fuel")]
            return
        }
        garage.updateSections([CPListSection(items: vehicles.prefix(CPListTemplate.maximumItemCount).map { vehicle in
            let isCurrent = vehicle === self.vehicle
            let item = CPListItem(text: vehicle.name, detailText: CarPlayGarage.summary(of: vehicle), image: UIImage(systemName: "car.fill"),
                                  accessoryImage: isCurrent ? UIImage(systemName: "checkmark") : nil, accessoryType: .none)
            item.handler = { [weak self] _, completion in
                UserDefaults.standard.set(vehicle.id.uuidString, forKey: "lastSelectedVehicleID")
                self?.select(vehicle)
                self?.findStations(force: true)
                completion()
            }
            return item
        })])
    }

    // MARK: Log Fuel

    private func row(_ title: String, _ detail: String?, icon: String, opensPicker: Bool = true, action: @escaping () -> Void) -> CPListItem {
        let item = CPListItem(text: title, detailText: detail, image: Self.icon(icon), accessoryImage: nil, accessoryType: opensPicker ? .disclosureIndicator : .none)
        item.handler = { _, completion in action(); completion() }
        return item
    }

    /// Symbols differ in width, and the car starts each row's text right after
    /// its icon. On a square of one size the text lines up.
    private static func icon(_ name: String) -> UIImage? {
        guard let symbol = UIImage(systemName: name) else { return nil }
        let side = max(26, symbol.size.width, symbol.size.height)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            symbol.draw(at: CGPoint(x: (side - symbol.size.width) / 2, y: (side - symbol.size.height) / 2))
        }
        .withRenderingMode(.alwaysTemplate)
    }

    private func reloadForm() {
        guard let vehicle else {
            form.updateSections([])
            form.emptyViewTitleVariants = [String(localized: "No vehicles that take fuel")]
            return
        }
        let unit = draft.unit(for: vehicle)
        let choose = String(localized: "Choose")
        var rows: [CPListItem] = []
        if let second = vehicle.secondFuel {
            rows.append(row(String(localized: "Tank"), draft.usesSecondFuel ? second.displayName : vehicle.fuelType.displayName, icon: "fuelpump.fill", opensPicker: false) { [weak self] in
                // The other tank has its own size, unit and price.
                self?.draft.usesSecondFuel.toggle(); self?.draft.volume = nil; self?.draft.pricePerUnit = nil
                self?.reloadForm()
            })
        }
        rows.append(row(String(localized: "Station"), draft.station?.name ?? String(localized: "Optional"), icon: "mappin.circle.fill") { [weak self] in self?.pickStation() })
        rows.append(row(String(localized: "Volume"), draft.volume.map { unit.text(for: $0, digits: 1...1) } ?? choose, icon: "drop.fill") { [weak self] in self?.pickVolume() })
        rows.append(row(String(localized: "Price"), draft.pricePerUnit.map { "\(price($0)) / \(unit.abbreviation)" } ?? choose, icon: "tag.fill") { [weak self] in self?.pickPrice() })
        rows.append(row(String(localized: "Full Tank"), draft.isFullTank ? String(localized: "Yes") : String(localized: "No"), icon: draft.isFullTank ? "checkmark.circle.fill" : "circle", opensPicker: false) { [weak self] in
            self?.draft.isFullTank.toggle()
            self?.reloadForm()
        })
        rows.append(row(String(localized: "Odometer"), draft.odometer.map { vehicle.odometerUnit.text(for: $0) } ?? String(localized: "Optional"), icon: "gauge.with.dots.needle.50percent") { [weak self] in self?.pickOdometer() })

        let save = row(String(localized: "Save Fill-Up"), draft.total?.formatted(.currency(code: vehicle.currencyRaw)), icon: "square.and.arrow.down.fill", opensPicker: false) { [weak self] in self?.save() }
        save.isEnabled = draft.canSave
        rows.append(save)
        form.updateSections([CPListSection(items: rows, header: vehicle.name, sectionIndexTitle: nil)])
    }

    private func price(_ value: Double) -> String {
        CarPlayFuelDraft.priceText(value, currencyCode: vehicle?.currencyRaw ?? "USD")
    }

    private func pickVolume() {
        guard let vehicle else { return }
        let unit = draft.unit(for: vehicle)
        pick(String(localized: "Volume"), draft.volumePicker(for: vehicle), text: { unit.text(for: $0, digits: 1...1) }) { [weak self] in self?.draft.volume = $0 }
    }

    private func pickPrice() {
        guard let vehicle else { return }
        pick(String(localized: "Price"), draft.pricePicker(for: vehicle), text: { [weak self] in self?.price($0) ?? "" }) { [weak self] in self?.draft.pricePerUnit = $0 }
    }

    private func pickOdometer() {
        guard let vehicle else { return }
        pick(String(localized: "Odometer"), draft.odometerPicker(for: vehicle), text: { vehicle.odometerUnit.text(for: $0) }) { [weak self] in self?.draft.odometer = $0 }
    }

    /// One pushed list that narrows the number down in place, so picking three
    /// digits doesn't take three screens (a fueling app may only have two).
    private func pick(_ title: String, _ picker: CarPlayNumberPicker, text: @escaping (Double) -> String, done: @escaping (Double) -> Void) {
        let list = CPListTemplate(title: title, sections: [])
        fill(list, with: picker, text: text, done: done)
        interface.pushTemplate(list, animated: true, completion: nil)
    }

    private func fill(_ list: CPListTemplate, with picker: CarPlayNumberPicker, text: @escaping (Double) -> String, done: @escaping (Double) -> Void) {
        func paging(_ title: String, _ icon: String, up: Bool) -> CPListItem {
            row(title, nil, icon: icon, opensPicker: false) { [weak self] in
                var next = picker
                next.page(up: up)
                self?.fill(list, with: next, text: text, done: done)
            }
        }
        var items = picker.options.map { option in
            let label = picker.isLastStep ? text(option) : "\(text(option)) – \(text(picker.upperEnd(of: option)))"
            let item = CPListItem(text: label, detailText: nil)
            item.handler = { [weak self, weak list] _, completion in
                defer { completion() }
                guard let self, let list else { return }
                var next = picker
                if let value = next.choose(option) {
                    done(value)
                    self.reloadForm()
                    self.interface.popTemplate(animated: true, completion: nil)
                } else {
                    self.fill(list, with: next, text: text, done: done)
                }
            }
            return item
        }
        if picker.canPageDown { items.insert(paging(String(localized: "Lower"), "chevron.up", up: false), at: 0) }
        if picker.canPageUp { items.append(paging(String(localized: "Higher"), "chevron.down", up: true)) }
        list.updateSections([CPListSection(items: items)])
    }

    private func pickStation() {
        let list = CPListTemplate(title: String(localized: "Station"), sections: [])
        // One row is for clearing the choice, and some cars show twelve.
        var items = stations.prefix(CarPlayStation.maximumCount - 1).map { station in
            row(station.name, detail(for: station), icon: "fuelpump.fill", opensPicker: false) { [weak self] in
                self?.draft.station = station
                self?.reloadForm()
                self?.interface.popTemplate(animated: true, completion: nil)
            }
        }
        items.append(row(String(localized: "None"), nil, icon: "mappin.slash", opensPicker: false) { [weak self] in
            self?.draft.station = nil
            self?.reloadForm()
            self?.interface.popTemplate(animated: true, completion: nil)
        })
        list.updateSections([CPListSection(items: items)])
        interface.pushTemplate(list, animated: true, completion: nil)
    }

    private func save() {
        guard let vehicle, let context else { return }
        do {
            guard let fill = try draft.insert(for: vehicle, in: context) else { return }
            if vehicle.fillUps == nil { vehicle.fillUps = [] }
            try finishLogging(for: vehicle, in: context)
            IntentDonations.fillUpLogged(fill, vehicle: vehicle)
            startNewDraft()
            reloadLists()
            // The station now has a newer price.
            show(CarPlayStation.ranked(stations, for: vehicle, from: here))
            alert(String(localized: "Fill-Up Saved"))
        } catch {
            context.rollback()
            reloadForm()
            alert(String(localized: "Couldn't Save"))
        }
    }

    private func alert(_ title: String) {
        let ok = CPAlertAction(title: String(localized: "OK"), style: .default) { [weak self] _ in
            self?.interface.dismissTemplate(animated: true, completion: nil)
        }
        interface.presentTemplate(CPAlertTemplate(titleVariants: [title], actions: [ok]), animated: true, completion: nil)
    }

    // MARK: Stations

    /// Never asks for the location here: that prompt appears on the iPhone,
    /// which a driver shouldn't have to touch. Without it the map shows the
    /// stations already in the log.
    private var mayLocate: Bool { [.authorizedWhenInUse, .authorizedAlways].contains(location.authorizationStatus) }

    private func findStations(force: Bool = false) {
        // Apple asks for no more than one refresh a minute.
        guard force || Date.now.timeIntervalSince(lastSearch) > 60 else { return }
        lastSearch = .now
        guard let vehicle else { show([]); return }
        if mayLocate {
            location.requestLocation()
        } else {
            show(CarPlayStation.ranked(CarPlayStation.logged(for: vehicle), for: vehicle, from: nil))
        }
    }

    private func search(in region: MKCoordinateRegion) {
        guard let vehicle else { return }
        searchedRegion = region
        searchTask?.cancel()
        searchTask = Task { [weak self] in
            let found = await CarPlayStation.search(for: vehicle, in: region)
            guard !Task.isCancelled, let self, self.vehicle === vehicle else { return }
            let origin = self.here ?? CLLocation(latitude: region.center.latitude, longitude: region.center.longitude)
            // Out of coverage the search finds nothing; the log still knows some.
            self.show(CarPlayStation.ranked(found.isEmpty ? CarPlayStation.logged(for: vehicle) : found, for: vehicle, from: origin))
        }
    }

    private func detail(for station: CarPlayStation, showsPrice: Bool = true) -> String {
        var parts: [String] = []
        if let distance = station.distance {
            parts.append(Measurement(value: distance, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road)))
        }
        if showsPrice, let paid = station.lastPrice, let vehicle { parts.append("\(price(paid)) / \(vehicle.fuelUnit.abbreviation)") }
        return parts.joined(separator: " · ")
    }

    private func show(_ found: [CarPlayStation]) {
        stations = found
        map.setPointsOfInterest(found.map(point(for:)), selectedIndex: NSNotFound)
    }

    private func point(for station: CarPlayStation) -> CPPointOfInterest {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: station.coordinate))
        item.name = station.name
        var visited: String?
        if let paid = station.lastPrice, let date = station.lastVisit {
            // The list has room for one short line: no year unless it's an older one.
            let thisYear = Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
            let day = thisYear ? date.formatted(.dateTime.month(.abbreviated).day()) : date.formatted(date: .abbreviated, time: .omitted)
            visited = String(localized: "You paid \(price(paid)) on \(day)")
        }
        let point = CPPointOfInterest(location: item, title: station.name, subtitle: detail(for: station, showsPrice: visited == nil), summary: visited,
                                      detailTitle: station.name, detailSubtitle: station.address ?? detail(for: station), detailSummary: visited, pinImage: nil)
        point.primaryButton = CPTextButton(title: String(localized: "Directions"), textStyle: .normal) { [weak self] _ in
            // Through the scene, so Maps opens on the car's screen.
            guard let url = station.directionsURL else { return }
            self?.scene?.open(url, options: nil, completionHandler: nil)
        }
        point.secondaryButton = CPTextButton(title: String(localized: "Log Fuel"), textStyle: .confirm) { [weak self] _ in
            guard let self else { return }
            self.draft.station = station
            self.reloadForm()
            self.tabs.select(self.form)
        }
        return point
    }
}

extension CarPlayController: CPPointOfInterestTemplateDelegate {
    func pointOfInterestTemplate(_ pointOfInterestTemplate: CPPointOfInterestTemplate, didChangeMapRegion region: MKCoordinateRegion) {
        // Showing results moves the map too, which mustn't start the next
        // search; only a map moved well away from the last one does.
        guard mayLocate, let searched = searchedRegion else { return }
        let moved = abs(region.center.latitude - searched.center.latitude) > searched.span.latitudeDelta / 2
            || abs(region.center.longitude - searched.center.longitude) > searched.span.longitudeDelta / 2
        if moved { search(in: region) }
    }
}

extension CarPlayController: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor in
            here = latest
            search(in: MKCoordinateRegion(center: latest.coordinate, latitudinalMeters: 8_000, longitudinalMeters: 8_000))
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            guard let vehicle, stations.isEmpty else { return }
            show(CarPlayStation.ranked(CarPlayStation.logged(for: vehicle), for: vehicle, from: here))
        }
    }
}
#endif
