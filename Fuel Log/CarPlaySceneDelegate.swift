//
//  CarPlaySceneDelegate.swift
//  Fuel Log
//
//  Fuel Log in the car, as a CarPlay fueling and EV charging app: stations or
//  chargers around with what you last paid there, logging without typing, and
//  which car you are driving. Apple's rules shape it: at most three screens
//  deep, fuel stations and chargers never on one map, no maintenance, and
//  never a word about picking up the iPhone.
//

#if !targetEnvironment(macCatalyst)
import CarPlay
import CoreData
import FuelLogShared
import os

final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var controller: CarPlayController?

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene, didConnect interfaceController: CPInterfaceController) {
        let controller = CarPlayController(interface: interfaceController, scene: templateApplicationScene)
        self.controller = controller
        controller.start()
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene, didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        controller?.stopFollowing()
        controller = nil
    }

    func sceneDidBecomeActive(_ scene: UIScene) { controller?.refresh() }
    func sceneDidEnterBackground(_ scene: UIScene) { controller?.stopFollowing() }
}

@MainActor
final class CarPlayController: NSObject {
    private let interface: CPInterfaceController
    private weak var scene: CPTemplateApplicationScene?
    private let context: NSManagedObjectContext?

    private var vehicle: Vehicle?
    private var draft = CarPlayFuelDraft()
    private var charge = CarPlayChargeDraft()
    /// Which of the two the form logs; only a plug-in hybrid has the choice.
    private var logsCharge = false
    private var charging: ChargingSessionCoordinator { .shared }

    private let location = CLLocationManager()
    private var here: CLLocation?
    /// Which stations were looked for and why; places only show to Xcode.
    private let log = Logger(subsystem: "Motosung.Fuel-Log", category: "CarPlay")

    private let fuelMap = CarPlayMap(title: String(localized: "Fuel Stations"), tabTitle: String(localized: "Stations"), icon: "mappin.and.ellipse", charging: false)
    private let chargerMap = CarPlayMap(title: String(localized: "Chargers"), tabTitle: String(localized: "Chargers"), icon: "ev.charger.fill", charging: true)
    private let form = CPListTemplate(title: String(localized: "Log Fuel"), sections: [])
    private let garage = CPListTemplate(title: String(localized: "Garage"), sections: [])
    private lazy var tabs = CPTabBarTemplate(templates: [fuelMap.template, form, garage])

    init(interface: CPInterfaceController, scene: CPTemplateApplicationScene) {
        self.interface = interface
        self.scene = scene
        context = try? FuelLogContainer.viewContext()
        super.init()
        form.tabTitle = String(localized: "Log Fuel"); form.tabImage = UIImage(systemName: "fuelpump.fill")
        garage.tabTitle = String(localized: "Garage"); garage.tabImage = UIImage(systemName: "car.fill")
        for map in [fuelMap, chargerMap] {
            map.regionChanged = { [weak self, weak map] region in
                guard let self, let map, self.mayLocate else { return }
                let center = CLLocation(latitude: region.center.latitude, longitude: region.center.longitude)
                let height = region.span.latitudeDelta * 111_000
                guard map.follower.mapMoved(to: center, visibleMeters: height, stationsInView: map.stations(in: region), car: self.here) else { return }
                self.log.info("map moved, searching at \(center.coordinate.latitude, privacy: .private), \(center.coordinate.longitude, privacy: .private)")
                self.search(map, in: region)
            }
        }
        tabs.delegate = self
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyHundredMeters
        location.activityType = .automotiveNavigation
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
        if current !== vehicle { select(current) } else { adoptFinishedSession(); reloadLists() }
        maps.forEach { $0.follower.startFollowing() }
        followCar()
    }

    private func select(_ newVehicle: Vehicle?) {
        vehicle = newVehicle
        logsCharge = newVehicle?.fuelType == .electric
        startNewDraft()
        startNewCharge()
        updateTabs()
        reloadLists()
    }

    /// The maps this vehicle has a use for, each on a tab of its own.
    private var maps: [CarPlayMap] {
        guard let type = vehicle?.fuelType else { return [fuelMap] }
        if type == .electric { return [chargerMap] }
        guard type.canCharge else { return [fuelMap] }
        // Where a car shows only three tabs, the map follows what is logged.
        return CPTabBarTemplate.maximumTabCount >= 4 ? [fuelMap, chargerMap] : [logsCharge ? chargerMap : fuelMap]
    }

    private func updateTabs() {
        form.tabTitle = logsCharge ? String(localized: "Log Charge") : String(localized: "Log Fuel")
        form.tabImage = UIImage(systemName: logsCharge ? "bolt.fill" : "fuelpump.fill")
        tabs.updateTemplates(maps.map(\.template) + [form, garage])
    }

    private func log(charge: Bool) {
        guard charge != logsCharge else { return }
        logsCharge = charge
        updateTabs()
        reloadForm()
        // A map that wasn't on a tab until now has searched for nothing yet.
        followCar()
    }

    private func startNewDraft() {
        draft = CarPlayFuelDraft()
        // Goes on with the tank filled last, like the form on the iPhone.
        draft.usesSecondFuel = (vehicle?.fillUps ?? []).filter { $0.unit != .kwh }.max(by: FillUp.isEarlier)?.isSecondFuel ?? false
    }

    private func startNewCharge() {
        charge = CarPlayChargeDraft()
        if let last = (vehicle?.fillUps ?? []).filter({ $0.unit == .kwh }).max(by: FillUp.isEarlier)?.chargerType { charge.type = last }
        adoptFinishedSession()
    }

    /// A session stopped here, on the iPhone or by Siri and not logged yet.
    /// One the iPhone has dealt with meanwhile is let go of.
    private func adoptFinishedSession() {
        guard let vehicle else { return }
        let pending = charging.pendingLog.flatMap { $0.vehicleID == vehicle.id ? $0 : nil }
        guard pending?.id != charge.session?.id else { return }
        charge.session = pending
        charge.kWh = nil
        if let type = pending?.chargerType, charge.station == nil { charge.type = type }
        if let price = pending?.pricePerKWh { charge.pricePerKWh = price }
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
            garage.emptyViewTitleVariants = [String(localized: "No Vehicles")]
            return
        }
        garage.updateSections([CPListSection(items: vehicles.prefix(CPListTemplate.maximumItemCount).map { vehicle in
            let isCurrent = vehicle === self.vehicle
            let item = CPListItem(text: vehicle.name, detailText: CarPlayGarage.summary(of: vehicle), image: UIImage(systemName: "car.fill"),
                                  accessoryImage: isCurrent ? UIImage(systemName: "checkmark") : nil, accessoryType: .none)
            item.handler = { [weak self] _, completion in
                UserDefaults.standard.set(vehicle.id.uuidString, forKey: "lastSelectedVehicleID")
                self?.select(vehicle)
                self?.searchAgain()
                completion()
            }
            return item
        })])
    }

    // MARK: Log Fuel

    /// Icons are symbols, which the car colors itself, and all in a circle:
    /// a row's text starts right after its icon, so equal widths line it up.
    private func row(_ title: String, _ detail: String?, icon: String, opensPicker: Bool = true, action: @escaping () -> Void) -> CPListItem {
        let item = CPListItem(text: title, detailText: detail, image: UIImage(systemName: icon), accessoryImage: nil, accessoryType: opensPicker ? .disclosureIndicator : .none)
        item.handler = { _, completion in action(); completion() }
        return item
    }

    private func reloadForm() {
        guard let vehicle else {
            form.updateSections([])
            form.emptyViewTitleVariants = [String(localized: "No Vehicles")]
            return
        }
        var rows = logsCharge ? chargeRows(for: vehicle) : fuelRows(for: vehicle)
        if vehicle.fuelType.logsFuelAndCharging {
            rows.insert(row(String(localized: "Type"), logsCharge ? String(localized: "Charge") : String(localized: "Fuel"), icon: "arrow.left.arrow.right.circle.fill", opensPicker: false) { [weak self] in
                guard let self else { return }
                self.log(charge: !self.logsCharge)
            }, at: 0)
        }
        form.updateSections([CPListSection(items: rows, header: vehicle.name, sectionIndexTitle: nil)])
    }

    private func fuelRows(for vehicle: Vehicle) -> [CPListItem] {
        let unit = draft.unit(for: vehicle)
        let choose = String(localized: "Choose")
        var rows: [CPListItem] = []
        if let second = vehicle.secondFuel {
            rows.append(row(String(localized: "Tank"), draft.usesSecondFuel ? second.displayName : vehicle.fuelType.displayName, icon: "fuelpump.circle.fill", opensPicker: false) { [weak self] in
                // The other tank has its own size, unit and price.
                self?.draft.usesSecondFuel.toggle(); self?.draft.volume = nil; self?.draft.pricePerUnit = nil
                self?.reloadForm()
            })
        }
        rows.append(row(String(localized: "Station"), draft.station?.name ?? String(localized: "Optional"), icon: "mappin.circle.fill") { [weak self] in self?.pickStation() })
        rows.append(row(String(localized: "Volume"), draft.volume.map { unit.text(for: $0, digits: 1...1) } ?? choose, icon: "drop.circle.fill") { [weak self] in self?.pickVolume() })
        rows.append(row(String(localized: "Price"), draft.pricePerUnit.map { "\(price($0)) / \(unit.abbreviation)" } ?? choose, icon: "tag.circle.fill") { [weak self] in self?.pickPrice() })
        rows.append(row(String(localized: "Full Tank"), draft.isFullTank ? String(localized: "Yes") : String(localized: "No"), icon: draft.isFullTank ? "checkmark.circle.fill" : "circle", opensPicker: false) { [weak self] in
            self?.draft.isFullTank.toggle()
            self?.reloadForm()
        })
        rows.append(row(String(localized: "Odometer"), draft.odometer.map { vehicle.odometerUnit.text(for: $0) } ?? String(localized: "Optional"), icon: "gauge.with.dots.needle.50percent") { [weak self] in self?.pickOdometer() })

        let save = row(String(localized: "Save Fill-Up"), draft.total?.formatted(.currency(code: vehicle.currencyRaw)), icon: "arrow.down.circle.fill", opensPicker: false) { [weak self] in self?.save() }
        save.isEnabled = draft.canSave
        rows.append(save)
        return rows
    }

    private func chargeRows(for vehicle: Vehicle) -> [CPListItem] {
        let choose = String(localized: "Choose"), optional = String(localized: "Optional")
        var rows = [
            row(String(localized: "Charger"), charge.station?.name ?? optional, icon: "mappin.circle.fill") { [weak self] in self?.pickStation() },
            row(String(localized: "Charger Type"), charge.type.displayName, icon: "bolt.circle.fill", opensPicker: false) { [weak self] in
                self?.charge.chooseNextType()
                self?.reloadForm()
            },
            sessionRow(for: vehicle),
            row(String(localized: "Energy"), charge.kWh.map { FuelUnit.kwh.text(for: $0, digits: 1...1) } ?? choose, icon: "battery.100percent.circle.fill") { [weak self] in self?.pickEnergy() },
            row(String(localized: "Price"), charge.pricePerKWh.map { "\(price($0)) / \(FuelUnit.kwh.abbreviation)" } ?? choose, icon: "tag.circle.fill") { [weak self] in self?.pickChargePrice() },
            row(String(localized: "Odometer"), charge.odometer.map { vehicle.odometerUnit.text(for: $0) } ?? optional, icon: "gauge.with.dots.needle.50percent") { [weak self] in self?.pickOdometer() },
        ]
        let save = row(String(localized: "Save Charge"), charge.total?.formatted(.currency(code: vehicle.currencyRaw)), icon: "arrow.down.circle.fill", opensPicker: false) { [weak self] in self?.saveCharge() }
        save.isEnabled = charge.canSave
        rows.append(save)
        return rows
    }

    /// Starts and stops the same charging session as the iPhone and Siri do,
    /// with its Live Activity. Once stopped it shows how long it took.
    private func sessionRow(for vehicle: Vehicle) -> CPListItem {
        if let active = charging.activeSession {
            let isThisCar = active.vehicleID == vehicle.id
            let since = active.startDate.formatted(date: .omitted, time: .shortened)
            let stop = row(String(localized: "Stop Charging"), isThisCar ? since : active.vehicleName, icon: "stop.circle.fill", opensPicker: false) { [weak self] in
                guard let self else { return }
                self.charging.finish()
                self.adoptFinishedSession()
                self.reloadForm()
            }
            stop.isEnabled = isThisCar
            return stop
        }
        if let finished = charge.session {
            let time = Duration.seconds(finished.estimate().elapsedMinutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
            let took = row(String(localized: "Duration"), time, icon: "clock.fill", opensPicker: false) {}
            took.isEnabled = false
            return took
        }
        return row(String(localized: "Start Charging"), nil, icon: "play.circle.fill", opensPicker: false) { [weak self] in
            guard let self, let vehicle = self.vehicle, self.charging.activeSession == nil else { return }
            let plan = self.charge.type == .home ? RatePlan.bestMatch(in: RatePlanStore.load(), on: .now, vehicleID: vehicle.id) : nil
            self.charging.start(vehicle: vehicle, chargerType: self.charge.type, powerKW: self.charge.sessionPowerKW, startSoC: nil,
                                pricePerKWh: self.charge.pricePerKWh ?? self.charge.station?.lastPrice, ratePlanName: plan?.name)
            self.reloadForm()
        }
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
        pick(String(localized: "Odometer"), draft.odometerPicker(for: vehicle), text: { vehicle.odometerUnit.text(for: $0) }) { [weak self] in
            guard let self else { return }
            if self.logsCharge { self.charge.odometer = $0 } else { self.draft.odometer = $0 }
        }
    }

    private func pickEnergy() {
        guard let vehicle else { return }
        pick(String(localized: "Energy"), charge.energyPicker(for: vehicle), text: { FuelUnit.kwh.text(for: $0, digits: 1...1) }) { [weak self] in self?.charge.kWh = $0 }
    }

    private func pickChargePrice() {
        guard let vehicle else { return }
        pick(String(localized: "Price"), charge.pricePicker(for: vehicle), text: { [weak self] in self?.price($0) ?? "" }) { [weak self] in self?.charge.pricePerKWh = $0 }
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
            let label = picker.isLastStep ? text(picker.lowerEnd(of: option)) : "\(text(picker.lowerEnd(of: option))) – \(text(picker.upperEnd(of: option)))"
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
        let charging = logsCharge
        func choose(_ station: CarPlayStation?) {
            if charging { if let vehicle { charge.choose(station, for: vehicle) } } else { draft.station = station }
            reloadForm()
            interface.popTemplate(animated: true, completion: nil)
        }
        let list = CPListTemplate(title: charging ? String(localized: "Charger") : String(localized: "Station"), sections: [])
        // One row is for clearing the choice, and some cars show twelve.
        var items = (charging ? chargerMap : fuelMap).stations.prefix(CarPlayStation.maximumCount - 1).map { station in
            row(station.name, detail(for: station, charging: charging), icon: charging ? "bolt.circle.fill" : "fuelpump.circle.fill", opensPicker: false) { choose(station) }
        }
        items.append(row(String(localized: "None"), nil, icon: "xmark.circle.fill", opensPicker: false) { choose(nil) })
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
            show(CarPlayStation.ranked(fuelMap.stations, for: vehicle, from: here), on: fuelMap)
            alert(String(localized: "Fill-Up Saved"))
        } catch {
            context.rollback()
            reloadForm()
            alert(String(localized: "Couldn't Save"))
        }
    }

    private func saveCharge() {
        guard let vehicle, let context else { return }
        guard !charge.isAlreadyLogged(for: vehicle) else {
            charging.consumePending()
            startNewCharge()
            reloadLists()
            return alert(String(localized: "Already Logged"))
        }
        do {
            guard let saved = try charge.insert(for: vehicle, in: context) else { return }
            if vehicle.fillUps == nil { vehicle.fillUps = [] }
            try finishLogging(for: vehicle, in: context)
            IntentDonations.fillUpLogged(saved, vehicle: vehicle)
            // Takes back the form the iPhone may have opened for the session.
            if charge.session != nil { charging.consumePending() }
            startNewCharge()
            reloadLists()
            show(CarPlayStation.ranked(chargerMap.stations, for: vehicle, from: here, charging: true), on: chargerMap)
            alert(String(localized: "Charge Saved"))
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

    /// Keeps up with the car for as long as Fuel Log is on its screen. The
    /// first position comes right away, later ones as it drives.
    private func followCar() {
        guard let vehicle else { return maps.forEach { show([], on: $0) } }
        guard mayLocate else { return showLogged(for: vehicle) }
        // Every fix until the first fresh one: a remembered position is passed
        // over, and with a distance to cover first a parked car would get no other.
        if here == nil { location.distanceFilter = kCLDistanceFilterNone }
        location.startUpdatingLocation()
        if let here { carMoved(to: here) }
    }

    /// Off the car's screen. Where the car was then says nothing about where
    /// it is when Fuel Log comes back.
    func stopFollowing() {
        location.stopUpdatingLocation()
        here = nil
    }

    /// Another vehicle: other fuel, other prices.
    private func searchAgain() {
        maps.forEach { $0.follower = CarPlayMapFollower() }
        followCar()
    }

    private func carMoved(to car: CLLocation) {
        for map in maps {
            switch map.follower.carMoved(to: car, isReading: map.isReading) {
            case .none: break
            case .reorder:
                guard let vehicle else { break }
                map.follower.reordered(around: car)
                show(CarPlayStation.ranked(map.stations, for: vehicle, from: car, charging: map.charging), on: map)
            case .search: search(map, around: car)
            }
        }
    }

    private func search(_ map: CarPlayMap, around car: CLLocation) {
        search(map, in: MKCoordinateRegion(center: car.coordinate, latitudinalMeters: 8_000, longitudinalMeters: 8_000))
    }

    private func showLogged(for vehicle: Vehicle) {
        for map in maps {
            show(CarPlayStation.ranked(CarPlayStation.logged(for: vehicle, charging: map.charging, near: here), for: vehicle, from: here, charging: map.charging), on: map)
        }
    }

    private func search(_ map: CarPlayMap, in region: MKCoordinateRegion) {
        guard let vehicle else { return }
        let charging = map.charging
        map.follower.searching(around: CLLocation(latitude: region.center.latitude, longitude: region.center.longitude))
        map.search { [weak self, weak map] in
            let found = charging ? await CarPlayStation.searchChargers(in: region) : await CarPlayStation.search(for: vehicle, in: region)
            guard !Task.isCancelled, let self, let map, self.vehicle === vehicle else { return }
            let center = CLLocation(latitude: region.center.latitude, longitude: region.center.longitude)
            let origin = self.here ?? center
            // Out of coverage the search finds nothing; the log still knows some.
            if found.isEmpty { map.follower.foundNothing() }
            self.log.info("\(charging ? "chargers" : "stations", privacy: .public): \(found.count) found")
            let stations = found.isEmpty ? CarPlayStation.logged(for: vehicle, charging: charging, near: center) : found
            self.show(CarPlayStation.ranked(stations, for: vehicle, from: origin, around: center, charging: charging), on: map)
        }
    }

    private func distanceText(_ station: CarPlayStation) -> String {
        station.distance.map { Measurement(value: $0, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road)) } ?? ""
    }

    private func detail(for station: CarPlayStation, charging: Bool, showsPrice: Bool = true) -> String {
        var parts: [String] = []
        if station.distance != nil { parts.append(distanceText(station)) }
        if showsPrice, let paid = station.lastPrice, let vehicle {
            let unit = charging ? FuelUnit.kwh : vehicle.fuelUnit
            parts.append("\(price(paid)) / \(unit.abbreviation)")
        }
        if let charger = station.charger, let vehicle, let capacity = charger.capacity(charger.type(for: vehicle), short: true) { parts.append(capacity) }
        return parts.joined(separator: " · ")
    }

    private func show(_ found: [CarPlayStation], on map: CarPlayMap) {
        map.show(found, as: found.map { point(for: $0, charging: map.charging) })
        map.follower.showed()
    }

    private func point(for station: CarPlayStation, charging: Bool) -> CPPointOfInterest {
        let item = MKMapItem(at: station.coordinate)
        item.name = station.name
        var visited: String?
        if let paid = station.lastPrice, let date = station.lastVisit {
            // The list has room for one short line: no year unless it's an older one.
            let thisYear = Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
            let day = thisYear ? date.formatted(.dateTime.month(.abbreviated).day()) : date.formatted(date: .abbreviated, time: .omitted)
            visited = String(localized: "You paid \(price(paid)) on \(day)")
        }
        // CarPlay reuses one panel for every station's details, and without a
        // summary leaves the previous station's on it. So there always is one.
        let distance = distanceText(station)
        var facts: [String] = []
        if let charger = station.charger {
            if !charger.open { facts.append(String(localized: "Temporarily Closed")) }
            facts += charger.capacityLines
            facts.append(([charger.network].compactMap { $0 } + [charger.plugNames.joined(separator: ", ")]).filter { !$0.isEmpty }.joined(separator: " · "))
            if let pricing = charger.pricing, pricing.count <= 60 { facts.append(pricing) }
        }
        facts.append(visited ?? distance)
        let summary = facts.filter { !$0.isEmpty }.joined(separator: "\n")
        let detailSummary = summary.isEmpty ? " " : summary
        let point = CPPointOfInterest(location: item, title: station.name, subtitle: detail(for: station, charging: charging, showsPrice: visited == nil), summary: visited,
                                      detailTitle: station.name, detailSubtitle: station.address ?? distanceText(station), detailSummary: detailSummary, pinImage: nil)
        point.primaryButton = CPTextButton(title: String(localized: "Directions"), textStyle: .normal) { [weak self] _ in
            // Through the scene, so Maps opens on the car's screen.
            guard let url = station.directionsURL else { return }
            self?.scene?.open(url, options: nil, completionHandler: nil)
        }
        point.secondaryButton = CPTextButton(title: charging ? String(localized: "Log Charge") : String(localized: "Log Fuel"), textStyle: .confirm) { [weak self] _ in
            guard let self else { return }
            if charging { if let vehicle = self.vehicle { self.charge.choose(station, for: vehicle) } } else { self.draft.station = station }
            self.log(charge: charging)
            self.reloadForm()
            self.tabs.select(self.form)
        }
        return point
    }
}

/// One map tab with its list: fuel stations or chargers, never both.
@MainActor
final class CarPlayMap: NSObject, CPPointOfInterestTemplateDelegate {
    let charging: Bool
    let template: CPPointOfInterestTemplate
    var regionChanged: ((MKCoordinateRegion) -> Void)?
    private(set) var stations: [CarPlayStation] = []
    var follower = CarPlayMapFollower()
    private var task: Task<Void, Never>?
    private var settling: Task<Void, Never>?
    /// A station's details are open.
    var isReading: Bool { template.selectedIndex != NSNotFound && template.pointsOfInterest.indices.contains(template.selectedIndex) }

    init(title: String, tabTitle: String, icon: String, charging: Bool) {
        self.charging = charging
        template = CPPointOfInterestTemplate(title: title, pointsOfInterest: [], selectedIndex: NSNotFound)
        super.init()
        template.tabTitle = tabTitle
        template.tabImage = UIImage(systemName: icon)
        template.pointOfInterestDelegate = self
    }

    func show(_ stations: [CarPlayStation], as points: [CPPointOfInterest]) {
        self.stations = stations
        template.setPointsOfInterest(points, selectedIndex: NSNotFound)
    }

    func search(work: @escaping () async -> Void) {
        task?.cancel()
        task = Task { await work() }
    }

    func stations(in region: MKCoordinateRegion) -> Int {
        stations.count {
            abs($0.latitude - region.center.latitude) <= region.span.latitudeDelta / 2 && abs($0.longitude - region.center.longitude) <= region.span.longitudeDelta / 2
        }
    }

    /// Called again and again while the map moves; only where it stops counts.
    func pointOfInterestTemplate(_ pointOfInterestTemplate: CPPointOfInterestTemplate, didChangeMapRegion region: MKCoordinateRegion) {
        settling?.cancel()
        settling = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self?.regionChanged?(region)
        }
    }
}

extension CarPlayController: CPTabBarTemplateDelegate {
    /// Opening a map shows what is near now. Its map was hidden while the car
    /// drove on, and may still report the old place for a moment.
    func tabBarTemplate(_ tabBarTemplate: CPTabBarTemplate, didSelect selectedTemplate: CPTemplate) {
        guard let map = maps.first(where: { $0.template === selectedTemplate }), let here else { return }
        if !map.follower.isBrowsing() { map.follower.startFollowing() }
        carMoved(to: here)
    }
}

extension CarPlayController: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // The first one is often remembered from hours ago, a city away.
        guard let latest = locations.last, latest.horizontalAccuracy >= 0, latest.timestamp.timeIntervalSinceNow > -60 else { return }
        Task { @MainActor in
            here = latest
            location.distanceFilter = 300
            carMoved(to: latest)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            guard let vehicle, maps.allSatisfy({ $0.stations.isEmpty }) else { return }
            showLogged(for: vehicle)
        }
    }
}
#endif
