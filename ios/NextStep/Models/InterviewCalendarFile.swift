import Foundation

/// An interview as an iCalendar (.ics) file, for Add to Calendar on Mac:
/// opening the file in Calendar offers to add the event, with no calendar
/// permission needed.
nonisolated enum InterviewCalendarFile {
    /// The event lasts an hour, as on iPhone.
    static let length: TimeInterval = 3_600

    static func contents(for interview: UpcomingInterview, now: Date = .now) -> String {
        var lines = [
            "BEGIN:VCALENDAR",
            "VERSION:2.0",
            "PRODID:-//NextStep//Interviews//EN",
            "BEGIN:VEVENT",
            "UID:\(interview.id.uuidString)@nextstep",
            "DTSTAMP:\(stamp(now))",
            "DTSTART:\(stamp(interview.date))",
            "DTEND:\(stamp(interview.date.addingTimeInterval(length)))",
            "SUMMARY:\(escape("\(interview.title): \(interview.application.companyName)"))",
            "DESCRIPTION:\(escape(interview.application.roleTitle))",
        ]
        if let link = interview.application.jobUrl, URL(string: link) != nil {
            lines.append("URL:\(link)")
        }
        lines += ["END:VEVENT", "END:VCALENDAR"]
        // iCalendar lines end in CRLF.
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    /// A file name the Finder and Calendar show: "Technical interview, Northwind.ics".
    static func fileName(for interview: UpcomingInterview) -> String {
        let name = "\(interview.title), \(interview.application.companyName)"
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        return name + ".ics"
    }

    /// UTC, as iCalendar's "20261213T190000Z".
    private static func stamp(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: .gmt)
            .year().month().day().time(includingFractionalSeconds: false)
            .dateTimeSeparator(.standard).timeSeparator(.omitted))
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "Z", with: "") + "Z"
    }

    /// Text values escape backslashes, commas, semicolons and line breaks.
    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: "\n", with: "\\n")
    }
}
