import Foundation

/// One instance per listing. A missing date needs neither formatter.
final class ListingDates {
    private let timeZone: TimeZone

    init(timeZone: TimeZone = .current) { self.timeZone = timeZone }

    private lazy var local: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        return formatter
    }()

    private lazy var internet: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = timeZone
        return formatter
    }()

    func text(_ date: Date?) -> String {
        date.map { local.string(from: $0) } ?? "(no date)"
    }

    func json(_ date: Date?) -> Any {
        guard let date else { return NSNull() }
        return internet.string(from: date)
    }
}
