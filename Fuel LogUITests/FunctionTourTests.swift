//
//  FunctionTourTests.swift
//  Fuel LogUITests
//
//  Walks through every function with sample data, tapping and typing as a
//  person would, and keeps a picture of each screen. Run it before a release
//  on one simulator of each kind (iPhone, small iPhone, iPhone Duo, iPads).
//  Never on a simulator with real data: it adds and deletes logs.
//

import XCTest

final class FunctionTourTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    override func tearDown() {
        if let run = testRun, run.failureCount > 0 {
            picture("FAILED")
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "tree-\(shortName)"; tree.lifetime = .keepAlways
            add(tree)
        }
    }

    // MARK: Steps

    private var shortName: String { name.components(separatedBy: " ").last?.replacingOccurrences(of: "]", with: "") ?? name }
    private var pictures = 0

    private func picture(_ title: String) {
        pictures += 1
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.exists ? app.windows.firstMatch.screenshot() : app.screenshot())
        shot.name = "\(shortName)-\(String(format: "%02d", pictures))-\(title)"; shot.lifetime = .keepAlways
        add(shot)
    }

    private func start(sample: Bool = true, _ arguments: [String] = []) {
        app.launchArguments = (sample ? ["-UITestMockData", "-lastSeenWhatsNewVersion", "2027.2.1"] : []) + ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + arguments
        app.launch()
        answerLocationPrompt()
        if sample { XCTAssertTrue(app.buttons["QuickAddFuel"].firstMatch.waitForExistence(timeout: 20), "the dashboard") }
        sleep(1)
    }

    private func answerLocationPrompt() {
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow While Using App"]
        if allow.waitForExistence(timeout: 2) { allow.tap(); sleep(1) }
    }

    /// Anything one can tap with this label, the frontmost first.
    private func find(_ label: String, partly: Bool = false) -> XCUIElement? {
        let match = NSPredicate(format: partly ? "label CONTAINS[c] %@ OR identifier == %@" : "label == %@ OR identifier == %@", label, label)
        for query in [app.buttons, app.cells, app.switches, app.menuItems, app.staticTexts, app.otherElements] {
            for element in query.matching(match).allElementsBoundByIndex.reversed() where element.isHittable { return element }
        }
        return nil
    }

    private func scrollToFind(_ label: String, partly: Bool = false, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        for attempt in 0..<20 {
            if let element = find(label, partly: partly) { return element }
            if attempt < 2 { usleep(700_000) } else if attempt < 9 { scroll(up: true) } else { scroll(up: false) }
        }
        XCTFail("\"\(label)\" isn't on the screen", file: file, line: line)
        return app.buttons[label]
    }

    /// In the frontmost list, by a little at a time.
    private func scroll(up: Bool) {
        var lists = app.collectionViews.allElementsBoundByIndex.filter { $0.isHittable && $0.frame.height > 200 }
        if lists.isEmpty { lists = app.scrollViews.allElementsBoundByIndex.filter { $0.isHittable && $0.frame.height > 200 } }
        let area = (lists.last ?? app.windows.firstMatch).frame
        // The keyboard covers the lower part and would swallow the drag.
        let bottom = app.keyboards.firstMatch.exists ? min(area.maxY, app.keyboards.firstMatch.frame.minY - 20) : area.maxY
        let top = max(area.minY, app.navigationBars.allElementsBoundByIndex.last?.frame.maxY ?? area.minY)
        func point(_ part: CGFloat) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: area.minX + 12, dy: top + (bottom - top) * part))
        }
        point(up ? 0.8 : 0.25).press(forDuration: 0.05, thenDragTo: point(up ? 0.3 : 0.75), withVelocity: .default, thenHoldForDuration: 0.15)
    }

    private func tap(_ label: String, partly: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        scrollToFind(label, partly: partly, file: file, line: line).tap()
        usleep(900_000)
    }

    private func see(_ label: String, partly: Bool = true, file: StaticString = #filePath, line: UInt = #line) {
        let match = NSPredicate(format: partly ? "label CONTAINS[c] %@" : "label == %@", label)
        XCTAssertTrue(app.descendants(matching: .any).matching(match).firstMatch.waitForExistence(timeout: 8), "\"\(label)\" should show", file: file, line: line)
    }

    /// The text field on the row with this title.
    private func type(_ text: String, into title: String, file: StaticString = #filePath, line: UInt = #line) {
        let label = find(title) ?? scrollToFind(title, partly: true, file: file, line: line)
        let row = label.frame
        let fields = app.textFields.allElementsBoundByIndex.filter { $0.isHittable }
        guard let field = fields.first(where: { $0.placeholderValue == title || $0.label == title }) ?? fields.first(where: { abs($0.frame.midY - row.midY) < 16 }) else {
            return XCTFail("no field beside \"\(title)\"", file: file, line: line)
        }
        // The very bottom belongs to the Home gesture.
        if field.frame.maxY > app.frame.maxY - 50 || (app.keyboards.firstMatch.exists && field.frame.maxY > app.keyboards.firstMatch.frame.minY - 4) {
            scroll(up: true)
            return type(text, into: title, file: file, line: line)
        }
        field.tap()
        if let old = field.value as? String, !old.isEmpty, old != field.placeholderValue {
            field.tap(withNumberOfTaps: 3, numberOfTouches: 1) // selects it, so typing replaces it
        }
        field.typeText(text)
        usleep(400_000)
    }

    private func save(_ button: String = "Save") {
        tap(button)
        sleep(1)
    }

    private func openSettings(_ page: String) {
        tap("Settings")
        tap(page)
        sleep(1)
    }

    /// On iPads the settings list stays beside the page; nothing to go back from.
    private func goBack() {
        for label in ["Back", "BackButton", "Settings", "Trips", "chevron.backward"] {
            if let back = app.buttons.matching(NSPredicate(format: "label == %@ OR identifier == %@", label, label)).allElementsBoundByIndex.last(where: { $0.isHittable && $0.identifier != "TripsButton" && $0.identifier != "gearshape.fill" }) {
                back.tap(); sleep(1)
                return
            }
        }
    }

    /// Leaves whatever is open until the dashboard can be used again.
    private func backToDashboard() {
        for _ in 0..<8 {
            if let fuel = find("QuickAddFuel"), fuel.isHittable, app.navigationBars.allElementsBoundByIndex.allSatisfy({ !$0.isHittable }) { return }
            if let close = find("Close") ?? find("Done") ?? find("Cancel") { close.tap() } else if app.navigationBars.buttons.firstMatch.isHittable { app.navigationBars.buttons.firstMatch.tap() }
            sleep(1)
        }
    }

    // MARK: The tour

    func test00FirstLaunch() {
        start(sample: false)
        picture("welcome")
        tap("Continue")
        sleep(1); picture("location")
        if let notNow = find("Not Now") { notNow.tap(); sleep(1) }
        picture("empty")
        tap("Add Vehicle", partly: true)
        type("First Car", into: "Name")
        picture("form")
        save()
        answerLocationPrompt()
        see("First Car")
        picture("dashboard")
    }

    func test01LogFuel() {
        start()
        picture("dashboard")
        tap("QuickAddFuel")
        if let gas = find("Gasoline") { gas.tap() }
        type("4.009", into: "Price / Gallons")
        type("10", into: "Volume (Gallons)")
        picture("form")
        see("Total Cost")
        save()
        see("$40.09")
        picture("saved")
    }

    func test02LogService() {
        start()
        tap("QuickAddService")
        type("55.55", into: "Total Cost")
        picture("form")
        save()
        tap("Service Logs")
        see("$55.55")
        picture("saved")
    }

    func test03ElectricCar() {
        start()
        tap("Add Vehicle")
        type("Test EV", into: "Name")
        tap("Fuel Type", partly: true)
        tap("Electric", partly: true)
        picture("vehicle")
        save()
        see("Test EV")
        picture("dashboard")
        tap("QuickAddFuel")
        if let log = find("Log Charge") ?? find("Log a Charge") { log.tap(); sleep(1) }
        picture("charge")
        type("0.31", into: "Price / kWh")
        type("30", into: "Volume (kWh)")
        save()
        see("$9.30")
        picture("saved")
    }

    func test04Expenses() {
        start()
        openSettings("Expenses & Documents")
        picture("page")
        tap("Expenses", partly: true)
        sleep(1); picture("expenses")
        tap("Add Expense")
        type("12.34", into: "Amount (USD)")
        picture("editor")
        save()
        _ = scrollToFind("$12.34", partly: true)
        picture("saved")
        XCTAssertTrue(app.staticTexts["$12.34"].exists || find("$12.34", partly: true) != nil)
    }

    func test05Documents() {
        start()
        openSettings("Expenses & Documents")
        tap("Add Document")
        sleep(1); picture("editor")
        save()
        see("Insurance")
        picture("saved")
    }

    func test06Maintenance() {
        start()
        openSettings("Maintenance Schedules")
        picture("page")
        tap("Add Schedule")
        sleep(1); picture("editor")
        save()
        tap("Tire Sets", partly: true)
        sleep(1)
        tap("Add Tire Set")
        sleep(1); picture("tires")
        save()
        picture("saved")
    }

    func test07Trips() {
        start()
        tap("TripsButton")
        picture("trips")
        see("Weekend Getaway")
        tap("Trip Cost Calculator", partly: true)
        type("100", into: "Total Distance")
        picture("calculator")
        see("gallons")
        goBack()
        if find("Log Trip", partly: true) == nil { tap("Trips") }
        for label in ["Add Trip", "Log Trip", "Add", "plus"] { if let add = find(label) { add.tap(); break } }
        sleep(1)
        type("Coast Drive", into: "Trip Name")
        picture("new")
        save()
        see("Coast Drive")
        picture("saved")
    }

    func test08Reports() {
        start()
        tap("TripsButton")
        tap("Year in Review", partly: true)
        sleep(1); picture("year")
        _ = scrollToFind("Year Over Year", partly: true)
    }

    func test18Milestones() {
        start(["-MilestoneSample"])
        tap("TripsButton")
        tap("Milestones", partly: true)
        sleep(2); picture("page1")
        // The page turns under the finger, and with the buttons.
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.82)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.8)))
        sleep(2); picture("page2")
        turnPage("Next Page")
        picture("page3")
        turnPage("Previous Page"); turnPage("Previous Page")
        if UIDevice.current.userInterfaceIdiom == .pad {
            // Two pages side by side, and back.
            XCUIDevice.shared.orientation = .landscapeLeft
            sleep(3); picture("landscape")
            turnPage("Next Page"); picture("landscape2")
            turnPage("Previous Page")
            XCUIDevice.shared.orientation = .portrait
            sleep(2)
        }
        tap("Six Figures")
        sleep(1); picture("card")
        tap("Show Fill-Up")
        sleep(1); picture("log")
    }

    /// The App Store pictures of the pages that change with a release. On a
    /// simulator without other cars; compose.py adds the captions.
    func test40StorePictures() {
        // Started afresh for each page: leaving one works differently per device.
        // An iPhone Duo unfolded: its folded pictures don't change.
        func fresh() {
            start(["-MilestoneSample", "-ScreenshotNames", "-appTheme", "Light"])
            if let hinge = XCUIDevice.shared.hinge, hinge.angle < .pi { hinge.angle = .pi; sleep(3) }
        }
        fresh()
        tap("TripsButton")
        tap("Milestones", partly: true)
        sleep(3); picture("milestones")
        fresh()
        openSettings("Expenses & Documents")
        sleep(1); picture("documents")
        tap("Expenses", partly: true)
        sleep(2); picture("expenses")
        fresh()
        openSettings("Appearance")
        tap("App Icon", partly: true)
        sleep(2); picture("icons")
        fresh()
        tap("Settings")
        sleep(1)
        if XCUIDevice.shared.hinge != nil {
            // The list beside the page is longer than the screen.
            let window = app.windows.firstMatch
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.17, dy: 0.85)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.17, dy: 0.15)))
            sleep(1)
        }
        tap("About Fuel Log")
        sleep(1); picture("about")
    }

    /// The button of the page on top; its neighbours keep hidden ones.
    private func turnPage(_ label: String) {
        guard let button = app.buttons.matching(identifier: label).allElementsBoundByIndex.last(where: \.isHittable) else { return }
        button.tap(); sleep(2)
    }

    /// Bound at the right: the next page comes from the left.
    func test18cMilestonesInArabic() {
        start(["-MilestoneSample", "-AppleLanguages", "(ar)", "-DebugStampMilestones", "YES"])
        sleep(9); picture("page1")
        let window = app.windows.firstMatch
        func drag(_ from: CGFloat, _ to: CGFloat) {
            window.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.45)).press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.44)))
            sleep(2)
        }
        drag(0.05, 0.9); picture("page2")
        drag(0.95, 0.1); picture("page1again")
    }

    func test18bNewMilestone() {
        start()
        if find("milestones are waiting", partly: true) != nil {
            picture("waiting")
            tap("milestones are waiting", partly: true)
            sleep(2); picture("opened")
            tap("Close")
        }
        // 10,000 miles after the sample car's first log.
        tap("QuickAddFuel")
        type("19100", into: "Odometer (Miles)")
        type("4.009", into: "Price / Gallons")
        type("11", into: "Volume (Gallons)")
        picture("form")
        save()
        see("Milestones")
        usleep(300_000); picture("before")
        sleep(1); picture("stamped")
        sleep(2); picture("carded")
    }

    /// Switch on, leave the app, tap the banner, land on the page.
    private func followNotification(_ kind: String, title: String, lands: String) {
        start(["-DebugNotify", kind])
        openSettings("Notifications")
        let toggle = app.switches["Monthly Recap"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        // The switch itself; the row's middle doesn't turn it.
        func flip() { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap(); sleep(1) }
        if toggle.value as? String == "1" { flip() }
        flip()
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = board.buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        sleep(1); picture("switches")
        XCUIDevice.shared.press(.home)
        let banner = board.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", title)).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 20), "the banner")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "\(shortName)-banner"; shot.lifetime = .keepAlways; add(shot)
        banner.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        // Settings was left open: the page waits for it to be closed.
        sleep(1)
        goBack()
        tap("Close")
        see(lands)
        sleep(1); picture("landed")
    }

    func test24Recap() { followNotification("month", title: "is ready", lands: "Here's how") }
    func test24Milestones() { followNotification("milestones", title: "is ready", lands: "Page 1 of 3") }
    func test24YearRecap() { followNotification("year", title: "is ready", lands: "Year in Review") }

    func test09Months() {
        start()
        tap("TripsButton")
        tap("Monthly Reports", partly: true)
        sleep(1); picture("months")
        tap("December 2026", partly: true)
        sleep(2); picture("month")
    }

    func test10Charts() {
        start()
        tap("View Trends & Charts")
        for range in ["1M", "1Y", "All"] { tap(range); picture(range) }
        see("CO₂")
    }

    func test11SettingsPages() {
        start()
        for page in ["Ask Fuel Log", "Garage", "Appearance", "Security", "Notifications", "Fuel Budget", "Reports", "Home Charging Rates", "Import & Export", "Shared Vehicles", "Danger Zone", "What's New", "About Fuel Log"] {
            if find("Settings", partly: false) != nil, app.navigationBars["Settings"].exists == false { tap("Settings") }
            tap(page)
            sleep(1)
            picture(page.replacingOccurrences(of: " ", with: ""))
            goBack()
        }
    }

    func test11bWelcomeAgain() {
        start()
        openSettings("What's New")
        tap("Show Welcome Screen")
        sleep(2); picture("welcome")
        XCTAssertGreaterThan(scrollToFind("Continue").frame.maxY, app.frame.height * 0.8, "it fills the screen")
        tap("Continue")
        see("Show Welcome Screen")
    }

    func test12Budget() {
        start()
        openSettings("Fuel Budget")
        type("300", into: "Monthly Fuel Budget (USD)")
        tap("Done")
        see("left")
        picture("page")
    }

    func test13TaxReport() {
        start()
        openSettings("Reports")
        tap("Export Tax Report")
        sleep(1); picture("tax")
        tap("PDF")
        tap("Generate Report")
        sleep(6); picture("result")
    }

    func test14ExportAndBackup() {
        start()
        openSettings("Import & Export")
        tap("Export Vehicle Data (CSV)", partly: true)
        tap("All Vehicles")
        sleep(3); picture("export")
    }

    func test14bBackup() {
        start()
        tap("Settings")
        if find("Local Backup") == nil { tap("Backup & Restore") }
        tap("Local Backup")
        sleep(3); picture("backup")
    }

    func test14cServiceReport() {
        start()
        openSettings("Reports")
        tap("Export Service Report")
        sleep(1)
        tap("PDF")
        tap("Generate Report")
        sleep(6); picture("result")
    }

    func test15ShareLink() {
        start()
        tap("ShareVehicleButton")
        sleep(3); picture("share")
    }

    func test16BorrowerForm() {
        start()
        let link = "fuellog://debug/sharedLink?token=\(UUID().uuidString)&vehicle=\(UUID().uuidString)&name=Borrowed&fuelType=Gasoline&fuelUnit=Gallons&odoUnit=Miles&currency=USD&v=2"
        app.open(URL(string: link)!)
        sleep(2)
        see("Borrowed")
        picture("form")
    }

    func test17Search() {
        start()
        let field = app.textFields.matching(NSPredicate(format: "placeholderValue BEGINSWITH 'Search'")).firstMatch
        field.tap(); field.typeText("Shell")
        sleep(1); picture("results")
        see("Shell")
    }

    func test98ArchiveVehicle() {
        start()
        openSettings("Garage")
        tap("2024 Toyota RAV4", partly: true)
        sleep(1); picture("vehicle")
        if find("Archive Vehicle") == nil { tap("More", partly: true) }
        tap("Archive Vehicle")
        see("Archived Vehicles")
        picture("archived")
    }

    func test19ChargingRates() {
        start()
        openSettings("Home Charging Rates")
        if let add = find("Add Rate Plan", partly: true) ?? find("Add", partly: true) { add.tap() }
        sleep(1); picture("editor")
    }

    func test20EditAndDelete() {
        start()
        // On iPhones the card is pulled up to reach the log.
        let handle = scrollToFind("Fuel Logs").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        handle.press(forDuration: 0.05, thenDragTo: handle.withOffset(CGVector(dx: 0, dy: -app.frame.height * 0.45)))
        sleep(1)
        tap("$48.49", partly: true)
        type("11", into: "Volume (Gallons)")
        picture("edit")
        save()
        see("$49.39")
        picture("edited")
        scrollToFind("$49.39", partly: true).press(forDuration: 1.2)
        sleep(1); picture("menu")
        tap("Delete")
        sleep(1)
        if let confirm = find("Delete") { confirm.tap(); sleep(1) }
        picture("deleted")
        XCTAssertNil(find("$49.39", partly: true), "the deleted fill-up is gone")
    }

    func test21ChargingSession() {
        start()
        tap("Add Vehicle")
        type("Session EV", into: "Name")
        tap("Fuel Type", partly: true)
        tap("Electric", partly: true)
        save()
        see("Session EV")
        scrollToFind("QuickAddFuel").press(forDuration: 1.2)
        sleep(1); picture("menu")
        tap("Start Charging", partly: true)
        sleep(1); picture("start")
        tap("Start")
        sleep(2); picture("running")
        scrollToFind("QuickAddFuel").press(forDuration: 1.2)
        sleep(1)
        tap("Finish Charging", partly: true)
        sleep(1); picture("log")
        type("12", into: "Volume (kWh)")
        picture("energy")
        type("0.5", into: "Price / kWh")
        picture("price")
        save()
        see("$6.00")
        picture("saved")
    }

    func test22FuelBudgetOnDashboard() {
        start()
        openSettings("Fuel Budget")
        type("400", into: "Monthly Fuel Budget (USD)")
        tap("Done")
        backToDashboard()
        picture("dashboard")
    }

    /// The App Clip with a share link, to the end. Debug builds send to the
    /// Development database, where the made-up fill-up is deleted in a month.
    func test30AppClip() {
        app = XCUIApplication(bundleIdentifier: "Motosung.Fuel-Log.AppClip")
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        sleep(2); picture("nolink")
        app.open(URL(string: "https://inputfuellog.app/?token=\(UUID().uuidString)&vehicle=\(UUID().uuidString)&name=Sample%20Car&fuelType=Gasoline&fuelUnit=Gallons&odoUnit=Miles&currency=USD&v=2")!)
        sleep(2)
        answerLocationPrompt()
        see("Sample Car")
        type("10", into: "Volume (Gallons)")
        type("4", into: "Price / Gallons")
        picture("form")
        save()
        sleep(5); picture("sent")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'couldn’t be sent'")).firstMatch.exists)
    }
}
