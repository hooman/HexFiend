/// A date and time in the Gregorian calendar and Coordinated Universal Time.
///
/// Just enough calendar for time stamps in files, with no time zones and no locale: the same bytes read the same
/// everywhere. The day arithmetic is Howard Hinnant's (<https://howardhinnant.github.io/date_algorithms.html>).
/// Any numbers can be stored, because files hold any numbers. Ask ``isValid`` before calculating with them.
package struct CivilDate: Equatable, Sendable, CustomStringConvertible {
    package var year: Int
    package var month: Int
    package var day: Int
    package var hour = 0
    package var minute = 0
    package var second = 0

    package static let unixEpoch = CivilDate(year: 1970, month: 1, day: 1)
    package static let macEpoch = CivilDate(year: 1904, month: 1, day: 1)
    package static let cocoaEpoch = CivilDate(year: 2001, month: 1, day: 1)
    package static let windowsEpoch = CivilDate(year: 1601, month: 1, day: 1)

    package init(year: Int, month: Int, day: Int, hour: Int = 0, minute: Int = 0, second: Int = 0) {
        self.year = year
        self.month = month
        self.day = day
        self.hour = hour
        self.minute = minute
        self.second = second
    }

    /// `2026-12-26 18:30:00`
    package var description: String {
        let date = [String(year).padded(to: 4), String(month).padded(to: 2), String(day).padded(to: 2)]
        let time = [hour, minute, second].map { String($0).padded(to: 2) }
        return date.joined(separator: "-") + " " + time.joined(separator: ":")
    }

    package var isValid: Bool {
        // The year first: with a very large one, counting its days would overflow.
        (1...9999).contains(year) && (1...12).contains(month) && (1...31).contains(day) && hour < 24 && minute < 60
            && second < 60
            && CivilDate(daysSince1970: daysSince1970).month == month  // refuses February 30
    }

    /// The date this many seconds later, or `nil` outside the years 1 to 9999, where a time stamp is surely garbage.
    package func adding(seconds: Int) -> CivilDate? {
        let (total, overflow) = secondsSince1970.addingReportingOverflow(seconds)
        guard !overflow else { return nil }
        // `Double` rounds huge totals, but those are refused below; within those years it is exact enough to tell every
        // second from the next.
        let days = Int((Double(total) / 86400).rounded(.down))
        guard (-719_162..<2_932_897).contains(days) else { return nil }
        var result = CivilDate(daysSince1970: days)
        let rest = total - days * 86400
        result.hour = rest / 3600
        result.minute = rest / 60 % 60
        result.second = rest % 60
        return result
    }

    package var secondsSince1970: Int {
        daysSince1970 * 86400 + hour * 3600 + minute * 60 + second
    }

    private var daysSince1970: Int {
        // Years start in March, so that the leap day comes last.
        let shifted = month <= 2 ? year - 1 : year
        let era = (shifted >= 0 ? shifted : shifted - 399) / 400
        let yearOfEra = shifted - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        return era * 146_097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear - 719_468
    }

    private init(daysSince1970 days: Int) {
        let shifted = days + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let dayOfEra = shifted - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let monthFromMarch = (5 * dayOfYear + 2) / 153
        month = monthFromMarch < 10 ? monthFromMarch + 3 : monthFromMarch - 9
        day = dayOfYear - (153 * monthFromMarch + 2) / 5 + 1
        year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
    }
}
