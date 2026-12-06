//
//  SharedLocalization.swift
//  FuelLogShared
//
//  Where the shared code's user-facing strings live. Built as a package (the
//  app and the widget) they come from the package's own String Catalog via
//  Bundle.module; the App Clip compiles these sources straight into its own
//  target, where Bundle.module doesn't exist and the clip's catalog holds
//  the same keys. Every `String(localized:)` in this package passes this
//  bundle so both arrangements resolve.
//

import Foundation

public let sharedLocalizationBundle: Bundle = {
    #if SWIFT_PACKAGE
    return Bundle.module
    #else
    return Bundle.main
    #endif
}()
