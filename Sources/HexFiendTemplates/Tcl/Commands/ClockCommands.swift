internal import Foundation
internal import HexFiendCore

// `clock(n)`, as far as templates need it.

/// The `clock` command, in Coordinated Universal Time only: a file should read the same everywhere.
extension TclInterpreter {
    func registerClockCommands() {
        register("clock") { tcl, words throws(Interruption) in
            guard words.count >= 2 else { throw .usage("clock subcommand ?arg ...?") }
            let name = words[1].string
            guard words.count >= 3 || name.hasSuffix("seconds") || name == "clicks" else {
                throw .usage("clock \(name) ?arg ...?")
            }
            // An option that is not honoured must not be ignored: the time shown would be wrong.
            let zone = Self.option("-timezone", in: words)?.string.uppercased().filter { $0 != ":" } ?? "UTC"
            guard zone == "UTC" || zone == "GMT" else { throw .failure("time zone \"\(zone)\" not found: only UTC is") }
            let now = Date().timeIntervalSince1970
            switch name {
            case "seconds": return TclValue(Int(now))
            case "milliseconds", "clicks": return TclValue(Int(now * 1000))
            case "microseconds": return TclValue(Int(now * 1_000_000))
            case "format":
                guard let date = CivilDate.unixEpoch.adding(seconds: try tcl.integer(words[2])) else {
                    throw .failure("the date is out of range")
                }
                let pattern = Self.option("-format", in: words)
                return .string(date.formatted(pattern?.string ?? "%a %b %d %H:%M:%S %Z %Y"))
            case "scan":
                // `2001-01-01 00:00:00`, or the same without the time. The free-form dates of Tcl are a guessing game.
                let numbers = words[2].string.split { !$0.isWholeNumber }.compactMap { Int($0) }
                guard numbers.count == 3 || numbers.count == 6 else {
                    throw .failure("unable to convert date-time string \"\(words[2].string)\"")
                }
                let time = numbers.count == 6 ? Array(numbers[3...]) : [0, 0, 0]
                let date = CivilDate(
                    year: numbers[0], month: numbers[1], day: numbers[2], hour: time[0], minute: time[1],
                    second: time[2])
                guard date.isValid else { throw .failure("the date is out of range") }
                return TclValue(date.secondsSince1970)
            case "add":
                var result = try tcl.integer(words[2])
                for index in stride(from: 3, to: words.count - 1, by: 2)
                where !words[index].string.hasPrefix("-") || words[index].integer != nil {
                    let unit = words[index + 1].string
                    guard let (_, length) = Self.units.first(where: { unit.hasPrefix($0.name) }) else {
                        throw .failure("unknown unit \"\(unit)\"")
                    }
                    let (step, stepOverflow) = try tcl.integer(words[index]).multipliedReportingOverflow(by: length)
                    let (sum, sumOverflow) = result.addingReportingOverflow(step)
                    guard !stepOverflow, !sumOverflow else { throw .failure("the date is out of range") }
                    result = sum
                }
                return TclValue(result)
            default: throw .failure("unknown or ambiguous subcommand \"\(name)\"")
            }
        }
    }

    private static let units: [(name: String, seconds: Int)] = [
        ("second", 1), ("minute", 60), ("hour", 3600), ("day", 86400), ("week", 604_800),
    ]

    private static func option(_ name: String, in words: [TclValue]) -> TclValue? {
        guard let index = words.firstIndex(where: { $0.string == name }), index + 1 < words.count else { return nil }
        return words[index + 1]
    }
}

extension CivilDate {
    fileprivate func formatted(_ pattern: String) -> String {
        func two(_ value: Int) -> String { String(value).padded(to: 2) }
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        let days = ["Thu", "Fri", "Sat", "Sun", "Mon", "Tue", "Wed"]  // the first of January 1970 was a Thursday
        let dayNumber = (secondsSince1970 - (hour * 3600 + minute * 60 + second)) / 86400
        var result = ""
        var rest = pattern[...]
        while let next = rest.popFirst() {
            guard next == "%", let field = rest.popFirst() else {
                result.append(next)
                continue
            }
            switch field {
            case "Y": result += String(year).padded(to: 4)
            case "y": result += two(year % 100)
            case "m": result += two(month)
            case "d": result += two(day)
            case "e": result += String(day).padded(to: 2, with: " ")
            case "H": result += two(hour)
            case "I": result += two((hour + 11) % 12 + 1)
            case "M": result += two(minute)
            case "S": result += two(second)
            case "p": result += hour < 12 ? "AM" : "PM"
            case "b": result += months[month - 1]
            case "a": result += days[((dayNumber % 7) + 7) % 7]
            case "Z": result += "GMT"
            case "z": result += "+0000"
            case "s": result += String(secondsSince1970)
            case "D": result += "\(two(month))/\(two(day))/\(String(year).padded(to: 4))"
            case "T": result += "\(two(hour)):\(two(minute)):\(two(second))"
            case "%": result += "%"
            default: result += "%\(field)"
            }
        }
        return result
    }
}
