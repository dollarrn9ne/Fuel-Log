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
}
