import Foundation
import Testing
@testable import NextStep

struct InterviewCalendarFileTests {
    let interview = UpcomingInterview(
        application: makeApplication(company: "Northwind, Inc.", role: "iOS Engineer; Platform"),
        id: UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!,
        date: date("2026-12-13"),
        roundType: .technical)

    @Test func theEventHasTheInterviewsTimesAndTitleInUTC() {
        let ics = InterviewCalendarFile.contents(for: interview, now: date("2026-12-10"))
        let lines = ics.components(separatedBy: "\r\n")
        #expect(lines.first == "BEGIN:VCALENDAR")
        #expect(lines.contains("UID:6F9619FF-8B86-D011-B42D-00C04FC964FF@nextstep"))
        #expect(lines.contains("DTSTAMP:20261210T120000Z"))
        #expect(lines.contains("DTSTART:20261213T120000Z"))
        #expect(lines.contains("DTEND:20261213T130000Z"))
        #expect(lines.contains("SUMMARY:Technical interview: Northwind\\, Inc."))
        #expect(lines.contains("DESCRIPTION:iOS Engineer\\; Platform"))
        #expect(!lines.contains { $0.hasPrefix("URL:") })
        #expect(ics.hasSuffix("END:VCALENDAR\r\n"))
    }

    @Test func theFileNameIsReadableAndSafe() {
        #expect(InterviewCalendarFile.fileName(for: interview) == "Technical interview, Northwind, Inc..ics")
    }
}
