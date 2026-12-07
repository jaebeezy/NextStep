import Testing
@testable import NextStep

/// The add form's validation and what it sends to `log_application`.
@MainActor
struct ApplicationDraftTests {
    private func validDraft() -> ApplicationDraft {
        var draft = ApplicationDraft()
        draft.roleTitle = "iOS Engineer"
        draft.companyName = "Acme"
        return draft
    }

    @Test func titleAndCompanyAreEnough() {
        #expect(validDraft().problem == nil)
    }

    @Test func requiresTitle() {
        var draft = validDraft()
        draft.roleTitle = "   "
        #expect(draft.problem == "Enter the job title.")
    }

    @Test func requiresCompany() {
        var draft = validDraft()
        draft.companyName = ""
        #expect(draft.problem == "Enter the company.")
    }

    @Test func rejectsMinimumAboveMaximum() {
        var draft = validDraft()
        draft.salaryMin = "200000"
        draft.salaryMax = "150000"
        #expect(draft.problem == "The salary minimum is higher than the maximum.")
    }

    @Test(arguments: ["abc", "99999999999"])
    func rejectsSalaryThatIsNotAStorableNumber(_ text: String) {
        var draft = validDraft()
        draft.salaryMin = text
        #expect(draft.problem == "Enter the salary as a whole number, like 150000.")
    }

    @Test func readsSalaryWithThousandsSeparators() {
        var draft = validDraft()
        draft.salaryMin = "150,000"
        draft.salaryMax = "$180,000"
        #expect(draft.minValue == 150_000)
        #expect(draft.maxValue == 180_000)
        #expect(draft.problem == nil)
    }

    @Test func paramsTrimTextAndDropEmptyFields() {
        var draft = validDraft()
        draft.roleTitle = "  iOS Engineer  "
        draft.companyName = " Acme\n"
        draft.location = "   "
        draft.notes = ""
        draft.salaryPeriod = .hour
        draft.salaryMin = "85"

        let params = draft.params
        #expect(params.roleTitle == "iOS Engineer")
        #expect(params.companyName == "Acme")
        #expect(params.location == nil)
        #expect(params.notes == nil)
        #expect(params.salaryMin == 85)
        #expect(params.salaryMax == nil)
        #expect(params.salaryPeriod == .hour)
    }

    /// The id makes a retried save idempotent, so it must not change between reads.
    @Test func idIsStableForOneDraftAndNewForTheNext() {
        let draft = validDraft()
        #expect(draft.params.id == draft.params.id)
        #expect(ApplicationDraft().id != ApplicationDraft().id)
    }
}
