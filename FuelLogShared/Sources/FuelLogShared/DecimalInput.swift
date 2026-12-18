//
//  DecimalInput.swift
//  FuelLogShared
//
//  Typed numbers are parsed with `Double(_:)`, which only reads ASCII digits
//  and a "." separator. Number fields used to swap "," for "." and stop
//  there, so a device set to Arabic-Indic digits (٣٠٠) or the Arabic decimal
//  separator (٫) produced nothing: fill-ups saved 0 and a budget shown in
//  those digits cleared itself when its page closed.
//

import Foundation

public extension String {
    /// Number text made readable by `Double(_:)`.
    ///
    /// Decimal digits from any script become ASCII, "," and the Arabic decimal
    /// separator "٫" become ".", and the Arabic thousands separator "٬" is
    /// dropped. Text that is already ASCII only has "," swapped for ".", which
    /// is exactly what the number fields did before.
    var decimalNormalized: String {
        var scalars = String.UnicodeScalarView()
        for scalar in unicodeScalars {
            if !scalar.isASCII, scalar.properties.numericType == .decimal,
               let value = scalar.properties.numericValue, (0...9).contains(value) {
                scalars.append(Unicode.Scalar(UInt8(48 + Int(value))))
            } else if scalar == "," || scalar == "\u{066B}" {
                scalars.append(".")
            } else if scalar == "\u{066C}" {
                continue
            } else {
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }

    /// Odometer text made readable by `Double(_:)`: `decimalNormalized`, minus
    /// spaces, and a separator followed by exactly three digits read as a
    /// thousands separator ("42,300" or "42.300" is 42300). Odometers never
    /// show three decimal places, and reading it as a decimal saved 42.3 for a
    /// 42,300 reading. "42,3" and "42.3" still mean 42.3.
    var odometerNormalized: String {
        let text = decimalNormalized.filter { !$0.isWhitespace }
        guard text.range(of: #"^[0-9]{1,3}(\.[0-9]{3})+(\.[0-9]{1,2})?$"#, options: .regularExpression) != nil else {
            return text
        }
        var parts = text.split(separator: ".").map(String.init)
        var decimals: String?
        if let last = parts.last, last.count < 3 { decimals = parts.removeLast() }
        return parts.joined() + (decimals.map { "." + $0 } ?? "")
    }
}
