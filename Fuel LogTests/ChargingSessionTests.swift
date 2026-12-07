//
//  ChargingSessionTests.swift
//  Fuel LogTests
//
//  Estimates behind the charging-session Live Activity.
//

import Testing
import Foundation
import FuelLogShared

struct ChargingSessionTests {
    private func session(powerKW: Double? = 7.2, startSoC: Double? = 20, capacity: Double? = 60, price: Double? = 0.25) -> ChargingSession {
        ChargingSession(vehicleID: UUID(), vehicleName: "Prius", currencyRaw: "USD", chargerTypeRaw: ChargerType.home.rawValue, startDate: TestStore.date(2026, 12, 6, hour: 18), powerKW: powerKW, startSoC: startSoC, batteryCapacityKWh: capacity, pricePerKWh: price)
    }

    @Test("Energy, state of charge and cost follow the power and the time elapsed")
    func twoHours() {
        let s = session()
        let estimate = s.estimate(at: s.startDate.addingTimeInterval(2 * 3600))
        #expect(estimate.elapsedMinutes == 120)
        #expect(estimate.kWh == 14.4)
        #expect(abs((estimate.stateOfCharge ?? 0) - 44) < 0.01)
        #expect(abs((estimate.cost ?? 0) - 3.6) < 0.0001)
    }

    @Test("Full time comes from the remaining capacity, and energy stops growing there")
    func fullDate() {
        let s = session()
        // 60 kWh × 80% / 7.2 kW = 6h40m
        let expectedFull = s.startDate.addingTimeInterval(6 * 3600 + 40 * 60)
        #expect(abs((ChargingEstimate.fullDate(for: s) ?? .distantPast).timeIntervalSince(expectedFull)) < 1)
        let later = s.estimate(at: s.startDate.addingTimeInterval(10 * 3600))
        #expect(later.kWh == 48)
        #expect(later.stateOfCharge == 100)
    }

    @Test("Without power there are no estimates; without a battery there is no full time")
    func missingInputs() {
        let noPower = session(powerKW: nil).estimate(at: Date(timeInterval: 3600, since: session().startDate))
        #expect(noPower.kWh == nil && noPower.stateOfCharge == nil && noPower.cost == nil && noPower.fullDate == nil)
        let noBattery = session(startSoC: nil, capacity: nil)
        #expect(ChargingEstimate.fullDate(for: noBattery) == nil)
        #expect(noBattery.estimate(at: noBattery.startDate.addingTimeInterval(1800)).kWh == 3.6)
    }

    @Test("A finished session measures up to its end date, not now")
    func finished() {
        var s = session()
        s.endDate = s.startDate.addingTimeInterval(45 * 60)
        let estimate = s.estimate(at: s.startDate.addingTimeInterval(5 * 3600))
        #expect(estimate.elapsedMinutes == 45)
        #expect(estimate.kWh == 5.4)
    }
}
