//
//  SharedLoggingSealTests.swift
//  Fuel LogTests
//

import Testing
import Foundation
import CloudKit
@testable import FuelLogShared

struct SharedLoggingSealTests {
    private let token = UUID(uuidString: "3F2504E0-4F89-41D3-9A0C-0305E82C3301")!

    private var payload: FuelSubmissionPayload {
        FuelSubmissionPayload(token: token, vehicleID: UUID(), date: Date(timeIntervalSince1970: 1_800_000_000), odometer: 45_210, volume: 11.2, pricePerUnit: 4.419,
                              isFullTank: true, unitRaw: "Gallons", notes: "Left the receipt", locationName: "Costco", submittedAt: Date(timeIntervalSince1970: 1_800_000_100),
                              gradeRaw: "Regular", loggedBy: "Sam", latitude: 37.33, longitude: -122.03)
    }

    /// A record as the relay writes it from the JSON it gets.
    private func record(from json: [String: Any]) -> CKRecord {
        let record = CKRecord(recordType: SharedLogging.recordType)
        for (key, value) in json {
            if ["date", "submittedAt"].contains(key), let milliseconds = value as? Int64 { record[key] = Date(timeIntervalSince1970: Double(milliseconds) / 1000) as CKRecordValue }
            else if let text = value as? String { record[key] = text as CKRecordValue }
            else if let flag = value as? Bool { record[key] = (flag ? 1 : 0) as CKRecordValue }
            else if let number = value as? NSNumber { record[key] = number.doubleValue as CKRecordValue }
        }
        return record
    }

    @Test("A sealed fill-up shows nothing of itself, and the owner gets all of it")
    func roundTrip() throws {
        let payload = payload
        let json = try payload.makeRelayJSON(sealed: true)
        let sent = String(decoding: try JSONSerialization.data(withJSONObject: json), as: UTF8.self)
        for secret in [token.uuidString, payload.vehicleID.uuidString, "Sam", "Costco", "45210", "4.419", "37.33", "receipt", "Regular"] {
            #expect(!sent.localizedCaseInsensitiveContains(secret), "\(secret) is readable")
        }
        for key in ["token", "vehicleID", "date", "volume", "pricePerUnit", "unitRaw", "submittedAt", "clientSubmissionID"] {
            #expect(json[key] != nil, "the relay refuses a submission without \(key)")
        }
        #expect(json["token"] as? String == SharedLoggingSeal.address(for: token).uuidString)
        #expect(FuelSubmissionPayload(record: record(from: json), linkToken: token) == payload)
    }

    @Test("Another link, or a changed box, opens nothing")
    func wrongKey() throws {
        var json = try payload.makeRelayJSON(sealed: true)
        #expect(FuelSubmissionPayload(record: record(from: json), linkToken: UUID()) == nil)
        let sealed = try #require(json["notes"] as? String)
        json["notes"] = String(sealed.dropLast(8)) + "AAAAAAA="
        #expect(FuelSubmissionPayload(record: record(from: json), linkToken: token) == nil)
    }

    @Test("Submissions from older links and clips still arrive")
    func plain() throws {
        let opened = try #require(FuelSubmissionPayload(record: record(from: try payload.makeRelayJSON(sealed: false)), linkToken: token))
        #expect(opened.loggedBy == "Sam" && opened.volume == 11.2 && opened.token == token)
    }

    @Test("New links ask for sealing, old ones don't")
    func links() throws {
        let link = SharedVehicleDescriptor(token: token, vehicleID: UUID(), name: "Car", fuelTypeRaw: "Gasoline", fuelUnitRaw: "Gallons", odometerUnitRaw: "Miles", currencyRaw: "USD").shareURL
        #expect(try #require(SharedVehicleDescriptor(url: link)).isSealed)
        let old = try #require(URL(string: link.absoluteString.replacingOccurrences(of: "&v=2", with: "")))
        #expect(old != link && SharedVehicleDescriptor(url: old)?.isSealed == false)
    }

    /// The links people already have depend on these never changing.
    @Test("The address of a link stays the same")
    func stableAddress() {
        let address = SharedLoggingSeal.address(for: token)
        #expect(address == SharedLoggingSeal.address(for: token) && address != token)
        #expect(address.uuidString == "699A76BD-72FB-5685-58B9-84E0CFC9A32F")
    }
}
