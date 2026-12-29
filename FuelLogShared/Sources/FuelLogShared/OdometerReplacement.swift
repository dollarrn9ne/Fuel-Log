import Foundation

/// A car whose odometer was replaced shows fewer miles than it has driven.
/// The app stores the true total everywhere, so distances, economy and
/// service intervals carry on; only what is typed off the dashboard, and what
/// a form shows for it, goes through here.
public extension Vehicle {
    /// What to add to the new odometer to get the car's true total.
    var odometerOffset: Double? {
        guard let oldOdometerReading, odometerReplacedOn != nil else { return nil }
        return oldOdometerReading - (newOdometerReading ?? 0)
    }

    private func isAfterReplacement(_ date: Date) -> Bool {
        odometerReplacedOn.map { date >= Calendar.current.startOfDay(for: $0) } ?? false
    }

    private func isReplacementDay(_ date: Date) -> Bool {
        odometerReplacedOn.map { Calendar.current.isDate($0, inSameDayAs: date) } ?? false
    }

    /// The true total for a number read off the dashboard on `date`.
    func totalOdometer(_ reading: Double?, on date: Date) -> Double? {
        guard let reading, let odometerOffset, let oldOdometerReading, isAfterReplacement(date) else { return reading }
        // Both odometers were in the car that day; only the old one reads that high.
        if isReplacementDay(date), reading >= oldOdometerReading { return reading }
        return reading + odometerOffset
    }

    /// What the dashboard showed on `date`, for a stored total.
    func dashboardOdometer(_ total: Double?, on date: Date) -> Double? {
        guard let total, let odometerOffset, let oldOdometerReading, isAfterReplacement(date), total > oldOdometerReading else { return total }
        return total - odometerOffset
    }

    /// Records the swap. Logs already entered with the new odometer's low
    /// readings are raised to the true total; everything else stays.
    func replaceOdometer(old: Double, new: Double, on date: Date) {
        let isFirst = odometerOffset == nil
        oldOdometerReading = old
        newOdometerReading = new
        odometerReplacedOn = date
        guard isFirst else { return }
        func raised(_ odometer: Double?, _ day: Date) -> Double? {
            guard let odometer, odometer < old else { return odometer }
            return totalOdometer(odometer, on: day)
        }
        for fill in fillUps ?? [] { fill.odometer = raised(fill.odometer, fill.date) }
        for service in services ?? [] where service.odometer > 0 { service.odometer = raised(service.odometer, service.date) ?? service.odometer }
        for expense in expenses ?? [] { expense.odometer = raised(expense.odometer, expense.date) }
        for trip in trips ?? [] {
            trip.startOdometer = raised(trip.startOdometer, trip.startDate)
            trip.endOdometer = raised(trip.endOdometer, trip.endDate)
        }
    }

    /// Forgets the swap. Logs keep their true totals.
    func removeOdometerReplacement() {
        oldOdometerReading = nil
        newOdometerReading = nil
        odometerReplacedOn = nil
    }
}
