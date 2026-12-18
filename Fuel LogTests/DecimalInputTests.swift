//
//  DecimalInputTests.swift
//  Fuel LogTests
//
//  Number fields parse with Double(text.decimalNormalized). ASCII input must
//  parse exactly as before (only "," becomes "."), and Arabic-Indic digits
//  with the Arabic separators must now parse instead of failing.
//

import Testing
import FuelLogShared

struct DecimalInputTests {

    @Test("ASCII input parses as it always did")
    func asciiUnchanged() {
        #expect(Double("14.5".decimalNormalized) == 14.5)
        #expect(Double("14,5".decimalNormalized) == 14.5)
        #expect(Double("300".decimalNormalized) == 300)
        #expect("abc".decimalNormalized == "abc")
        #expect(Double("".decimalNormalized) == nil)
    }

    @Test("Arabic-Indic and Persian digits parse")
    func easternDigits() {
        #expect(Double("٣٠٠".decimalNormalized) == 300)
        #expect(Double("١٤٫٥".decimalNormalized) == 14.5)
        #expect(Double("١٬٢٣٤".decimalNormalized) == 1234)
        #expect(Double("۱۲۳".decimalNormalized) == 123)
    }

    @Test("Superscripts and fractions are not treated as digits")
    func nonDecimalNumerals() {
        #expect(Double("2²".decimalNormalized) == nil)
        #expect(Double("½".decimalNormalized) == nil)
    }

    @Test("Odometer readings treat a three-digit group as thousands")
    func odometerGrouping() {
        #expect(Double("42,300".odometerNormalized) == 42300)
        #expect(Double("42.300".odometerNormalized) == 42300)
        #expect(Double("1,234,567".odometerNormalized) == 1234567)
        #expect(Double("42,300.5".odometerNormalized) == 42300.5)
        #expect(Double("42 300".odometerNormalized) == 42300)
        #expect(Double("42,3".odometerNormalized) == 42.3)
        #expect(Double("42.3".odometerNormalized) == 42.3)
        #expect(Double("42300".odometerNormalized) == 42300)
        #expect(Double("٤٢٬٣٠٠".odometerNormalized) == 42300)
    }
}
