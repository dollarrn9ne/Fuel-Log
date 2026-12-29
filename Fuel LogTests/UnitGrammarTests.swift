//
//  UnitGrammarTests.swift
//  Fuel LogTests
//
//  Units after a number take the form the language asks for.
//

import Testing
import Foundation
import FuelLogShared

struct UnitGrammarTests {
    /// Compares with ordinary spaces: some languages use non-breaking ones.
    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
    }

    @Test(arguments: [
        ("en_US", 74_019.0, "74,019 miles"), ("de_DE", 74_019, "74.019 Meilen"),
        ("ru_RU", 74_019, "74 019 миль"), ("ru_RU", 74_022, "74 022 мили"), ("ru_RU", 74_021, "74 021 миля"),
        ("uk_UA", 74_019, "74 019 миль"), ("uk_UA", 74_022, "74 022 милі"),
        ("sw_KE", 74_019, "maili 74,019")
    ])
    func miles(locale: String, value: Double, expected: String) {
        #expect(plain(OdometerUnit.miles.text(for: value, locale: Locale(identifier: locale))) == expected)
    }

    @Test func captionsMatchTheirNumber() {
        let russian = Locale(identifier: "ru_RU")
        #expect(OdometerUnit.miles.word(for: 5, locale: russian) == "миль")
        #expect(OdometerUnit.miles.word(for: 2, locale: russian) == "мили")
        #expect(OdometerUnit.kilometers.word(for: 350, locale: Locale(identifier: "en_US")) == "kilometers")
    }

    @Test func volumes() {
        #expect(plain(FuelUnit.gallons.text(for: 195, digits: 0...0, locale: Locale(identifier: "ru_RU"))) == "195 галлонов")
        #expect(plain(FuelUnit.gallons.text(for: 195, digits: 0...0, locale: Locale(identifier: "sw_KE"))) == "galoni 195")
        #expect(FuelUnit.gallons.word(for: 195, digits: 0...0, locale: Locale(identifier: "ar_SA")) == "غالون")
        #expect(plain(FuelUnit.liters.text(for: 12.4, locale: Locale(identifier: "uk_UA"))) == "12,4 літра")
        #expect(plain(FuelUnit.gallons.text(for: 12.4, locale: Locale(identifier: "en_US"))) == "12.4 gallons")
        #expect(plain(FuelUnit.gallons.text(for: 1_382, digits: 0...0, locale: Locale(identifier: "en_GB"))) == "1,382 gallons")
    }
}
