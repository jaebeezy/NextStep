import Testing
@testable import NextStep

/// How salaries are shown in the list and compared when sorting.
struct SalaryTests {
    @Test func showsRangeInCompactForm() {
        let app = makeApplication(salaryMin: 150_000, salaryMax: 180_000)
        #expect(app.salaryText == "$150K–$180K /yr")
    }

    @Test func showsSingleValueWhenMinEqualsMax() {
        let app = makeApplication(salaryMin: 120_000, salaryMax: 120_000)
        #expect(app.salaryText == "$120K /yr")
    }

    @Test func showsOpenEndedRanges() {
        #expect(makeApplication(salaryMin: 85, period: .hour).salaryText == "$85+ /hr")
        #expect(makeApplication(salaryMax: 9_000, period: .month).salaryText == "Up to $9K /mo")
    }

    @Test func showsNothingWithoutSalary() {
        #expect(makeApplication().salaryText == nil)
    }

    @Test func keepsOneDecimalForUnevenThousands() {
        let app = makeApplication(salaryMin: 152_500, salaryMax: 152_500)
        #expect(app.salaryText == "$152.5K /yr")
    }

    @Test func usesTheApplicationsCurrency() {
        let app = makeApplication(salaryMin: 70_000, salaryMax: 70_000, currency: "EUR")
        #expect(app.salaryText?.contains("€") == true)
    }

    @Test func sortValueIsYearlyAndPrefersTheTopOfTheRange() {
        #expect(makeApplication(salaryMin: 150_000, salaryMax: 180_000).salarySortValue == 180_000)
        #expect(makeApplication(salaryMin: 150_000).salarySortValue == 150_000)
        #expect(makeApplication(salaryMin: 10_000, period: .month).salarySortValue == 120_000)
        #expect(makeApplication(salaryMin: 85, period: .hour).salarySortValue == 176_800)
        #expect(makeApplication().salarySortValue == nil)
    }
}
