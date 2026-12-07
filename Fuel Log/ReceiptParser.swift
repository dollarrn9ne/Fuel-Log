//
//  ReceiptParser.swift
//  Fuel Log
//
//  Reads a scanned receipt: Vision OCR first, then (on Apple Intelligence
//  devices) the on-device language model picks the total, volume and unit
//  price out of the recognised text. The original number heuristics remain
//  as the fallback for every other device, and as a sanity check.
//

#if canImport(UIKit)
import UIKit
#endif
@preconcurrency import Vision
import FoundationModels

class ReceiptParser {
    typealias Reading = (total: Double?, volume: Double?, price: Double?, station: String?)

    /// Completion form kept for the Add Fill-Up / Add Service forms; the
    /// callback arrives on the main actor.
    static func parse(image: UIImage, isFuel: Bool, completion: @escaping @Sendable (Double?, Double?, Double?, String?) -> Void) {
        Task.detached(priority: .userInitiated) {
            let reading = await parse(image: image, isFuel: isFuel)
            await MainActor.run { completion(reading.total, reading.volume, reading.price, reading.station) }
        }
    }

    static func parse(image: UIImage, isFuel: Bool) async -> Reading {
        guard let lines = await recognizeText(in: image), !lines.isEmpty else { return (nil, nil, nil, nil) }
        let heuristic = heuristicReading(lines: lines, isFuel: isFuel)
        if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable,
           let smart = await ReceiptReader.read(lines: lines, isFuel: isFuel) {
            return merge(smart: smart, heuristic: heuristic, isFuel: isFuel)
        }
        return heuristic
    }

    // MARK: OCR

    private static func recognizeText(in image: UIImage) async -> [String]? {
        guard let cgImage = image.cgImage else { return nil }
        return await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, _ in
                let observations = request.results as? [VNRecognizedTextObservation] ?? []
                continuation.resume(returning: observations.compactMap { $0.topCandidates(1).first?.string })
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do { try handler.perform([request]) } catch { continuation.resume(returning: nil) }
        }
    }

    // MARK: Model reading

    /// Takes the model's figures when they hang together (volume × price ≈
    /// total), otherwise falls back field by field to the heuristics.
    private static func merge(smart: Reading, heuristic: Reading, isFuel: Bool) -> Reading {
        let station = smart.station ?? heuristic.station
        var total = smart.total ?? heuristic.total
        var volume = smart.volume ?? heuristic.volume
        var price = smart.price ?? heuristic.price
        if let t = total, t <= 0 { total = heuristic.total }
        if isFuel, let t = total, let v = volume, let p = price, v > 0, p > 0 {
            let tolerance = max(1.0, t * 0.05)
            if abs(v * p - t) > tolerance {
                // Pair doesn't match the total: trust the heuristic pair if it does.
                if let hv = heuristic.volume, let hp = heuristic.price, abs(hv * hp - t) <= tolerance {
                    volume = hv; price = hp
                } else if v < p {
                    // The model swapped them; volume is almost always the larger figure.
                    swap(&volume, &price)
                }
            }
        }
        return (total, volume, price, station)
    }

    // MARK: Heuristics (pre-Apple Intelligence behaviour)

    private static func heuristicReading(lines: [String], isFuel: Bool) -> Reading {
        let text = lines.joined(separator: " ")
        let regex = try? NSRegularExpression(pattern: "\\b\\d+[\\.,]\\d{2,3}\\b")
        let nsString = text as NSString
        let results = regex?.matches(in: text, range: NSRange(location: 0, length: nsString.length)) ?? []
        var numbers = results.map { nsString.substring(with: $0.range) }
            .compactMap { Double($0.replacingOccurrences(of: ",", with: ".")) }
        numbers.sort(by: >)

        var total: Double?
        var volume: Double?
        var price: Double?

        // The largest number is almost always the total.
        if let maxNum = numbers.first, maxNum > 0 { total = maxNum }

        if isFuel, numbers.count >= 2 {
            let candidates = numbers.filter { $0 != total }
            var found = false
            // Look for a volume and price where volume × price ≈ total.
            for v in candidates {
                for p in candidates where v != p {
                    if abs((v * p) - (total ?? 0)) < 1.0 {
                        volume = max(v, p)
                        price = min(v, p)
                        found = true
                        break
                    }
                }
                if found { break }
            }
            if !found {
                volume = candidates.first { $0 > 4.0 && $0 < 100.0 }
                price = candidates.first { $0 > 0.5 && $0 < 10.0 }
            }
        }
        return (total, volume, price, heuristicStation(lines: lines))
    }

    /// The first line that looks like a name: mostly letters, no amounts.
    private static func heuristicStation(lines: [String]) -> String? {
        for line in lines.prefix(4) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            let letters = trimmed.filter(\.isLetter).count
            guard letters >= 4, !trimmed.contains("$"), trimmed.filter(\.isNumber).count <= letters / 2 else { continue }
            return trimmed.capitalized
        }
        return nil
    }
}

@available(iOS 26.0, *)
enum ReceiptReader {
    @Generable(description: "Amounts printed on a receipt.")
    struct Reading {
        @Guide(description: "The grand total actually paid, as printed. 0 if not on the receipt.")
        var total: Double
        @Guide(description: "Fuel volume dispensed (gallons or litres), or energy in kWh for a charging receipt. 0 if not on the receipt.")
        var volume: Double
        @Guide(description: "Price per gallon, litre or kWh. 0 if not on the receipt.")
        var pricePerUnit: Double
        @Guide(description: "Name of the station, shop or charging network as printed, without address or store number. Empty if unclear.")
        var station: String
    }

    static func read(lines: [String], isFuel: Bool) async -> ReceiptParser.Reading? {
        // Cap the text so a long receipt can't blow the context window.
        let text = lines.prefix(60).joined(separator: "\n")
        let session = LanguageModelSession(instructions: """
            You read receipts that were scanned with OCR, so some characters may be garbled. \
            Report only numbers that appear in the text. Use 0 for anything the receipt does not show.
            """)
        let prompt = isFuel
            ? "This is a fuel station or EV charging receipt. Find the total paid, the volume (or kWh) dispensed and the unit price.\n\n\(text)"
            : "This is a vehicle service or parts receipt. Find the total paid.\n\n\(text)"
        guard let reading = try? await session.respond(to: prompt, generating: Reading.self).content else { return nil }
        func positive(_ value: Double) -> Double? { value > 0 ? value : nil }
        let station = reading.station.trimmingCharacters(in: .whitespacesAndNewlines)
        return (positive(reading.total), isFuel ? positive(reading.volume) : nil, isFuel ? positive(reading.pricePerUnit) : nil, station.count >= 2 ? station : nil)
    }
}
