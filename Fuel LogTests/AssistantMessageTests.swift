//
//  AssistantMessageTests.swift
//  Fuel LogTests
//

import Testing
import Foundation
import FoundationModels
@testable import Fuel_Log

@MainActor
struct AssistantMessageTests {
    /// iOS 27 has a new type for these errors. Unhandled, each of them would
    /// only say "Something went wrong".
    @Test("Each failure of the model gets its own explanation")
    func messages() throws {
        guard #available(iOS 27.0, *) else { return }
        let errors: [Error] = [
            LanguageModelError.contextSizeExceeded(.init(contextSize: 1, tokenCount: 2, debugDescription: "", metadata: [:])),
            LanguageModelError.rateLimited(.init(resetDate: nil, debugDescription: "", metadata: [:])),
            LanguageModelError.unsupportedLanguageOrLocale(.init(languageCode: .init("xx"), debugDescription: "", metadata: [:])),
        ]
        let texts = errors.map { FuelLogAssistant.message(for: $0) } + [FuelLogAssistant.message(for: CancellationError())]
        #expect(Set(texts).count == 4)
    }
}
