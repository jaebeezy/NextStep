import Foundation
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
        #expect(validDraft().issues.isEmpty)
    }

    @Test func requiresTitle() {
        var draft = validDraft()
        draft.roleTitle = "   "
        #expect(draft.issues == [.init(field: .roleTitle, message: "Enter the job title.")])
    }

    @Test func requiresCompany() {
        var draft = validDraft()
        draft.companyName = ""
        #expect(draft.issues == [.init(field: .companyName, message: "Enter the company.")])
    }

    @Test func listsIssuesInFormOrder() {
        var draft = ApplicationDraft()
        draft.salaryMin = "abc"
        #expect(draft.issues.map(\.field) == [.roleTitle, .companyName, .salaryMin])
    }

    @Test func rejectsMinimumAboveMaximum() {
        var draft = validDraft()
        draft.salaryMin = "200000"
        draft.salaryMax = "150000"
        #expect(draft.issues == [.init(field: .salaryMax,
                                       message: "The salary minimum is higher than the maximum.")])
    }

    @Test(arguments: ["abc", "99999999999"])
    func rejectsSalaryThatIsNotAStorableNumber(_ text: String) {
        let message = "Enter the salary as a whole number, like 150000."
        var draft = validDraft()
        draft.salaryMin = text
        #expect(draft.issues == [.init(field: .salaryMin, message: message)])

        draft = validDraft()
        draft.salaryMax = text
        #expect(draft.issues == [.init(field: .salaryMax, message: message)])
    }

    @Test func readsSalaryWithThousandsSeparators() {
        var draft = validDraft()
        draft.salaryMin = "150,000"
        draft.salaryMax = "$180,000"
        #expect(draft.minValue == 150_000)
        #expect(draft.maxValue == 180_000)
        #expect(draft.issues.isEmpty)
    }

    @Test func inputTrimsTextAndDropsEmptyFields() {
        var draft = validDraft()
        draft.roleTitle = "  iOS Engineer  "
        draft.companyName = " Acme\n"
        draft.location = "   "
        draft.notes = ""
        draft.salaryPeriod = .hour
        draft.salaryMin = "85"

        let input = draft.input
        #expect(input.roleTitle == "iOS Engineer")
        #expect(input.companyName == "Acme")
        #expect(input.location == nil)
        #expect(input.notes == nil)
        #expect(input.salaryMin == 85)
        #expect(input.salaryMax == nil)
        #expect(input.salaryPeriod == .hour)
    }

    /// The id makes a retried save idempotent, so it must not change between reads.
    @Test func idIsStableForOneDraftAndNewForTheNext() {
        let draft = validDraft()
        #expect(draft.input.id == draft.input.id)
        #expect(ApplicationDraft().id != ApplicationDraft().id)
    }
}

/// The edit form starts from the saved application and sends it back unchanged.
@MainActor
struct EditDraftTests {
    private let saved = ApplicationSummary(
        id: UUID(), companyName: "Acme", roleTitle: "iOS Engineer", level: nil, source: .referral,
        status: .applied, displayStatus: .applied, appliedAt: Date(timeIntervalSince1970: 1_790_000_000),
        firstResponseAt: nil, daysToResponse: nil, lastEventAt: nil, location: "Remote", workMode: .remote,
        salaryMin: 150_000, salaryMax: nil, salaryCurrency: "CAD", salaryPeriod: .year,
        jobUrl: nil, notes: "Referred by Sam", createdAt: .now)

    @Test func startsFromTheSavedApplication() {
        let input = ApplicationDraft(saved).input
        #expect(input.id == saved.id)
        #expect(input.companyName == "Acme" && input.roleTitle == "iOS Engineer")
        #expect(input.appliedAt == saved.appliedAt)
        #expect(input.salaryMin == 150_000 && input.salaryMax == nil && input.salaryCurrency == "CAD")
        #expect(input.location == "Remote" && input.workMode == .remote && input.source == .referral)
        #expect(input.level == nil && input.jobUrl == nil && input.notes == "Referred by Sam")
    }

    @Test func noEditsUntilSomethingChanges() {
        let original = ApplicationDraft(saved)
        var draft = original
        #expect(draft == original)
        draft.level = "Senior"
        #expect(draft != original)
    }
}

/// Earlier companies, levels and locations offered while typing.
struct SuggestionTests {
    private let used = ["Apple", "Apple Music", "Airbnb", "apple ", "Amazon", "Anthropic", "Adobe"]

    @Test func nothingUntilSomethingIsTyped() {
        #expect(ApplicationDraft.suggestions(for: "  ", from: used).isEmpty)
    }

    @Test func matchesTheStartIgnoringCase() {
        #expect(ApplicationDraft.suggestions(for: "app", from: used) == ["Apple", "Apple Music"])
    }

    @Test func leavesOutWhatIsAlreadyTyped() {
        #expect(ApplicationDraft.suggestions(for: "Apple", from: used) == ["Apple Music"])
    }

    @Test func showsOneSpellingOfTheSameValue() {
        #expect(ApplicationDraft.suggestions(for: "ap", from: ["Apple", "apple ", "APPLE"]) == ["Apple"])
    }

    @Test func showsAtMostThreeInOrder() {
        #expect(ApplicationDraft.suggestions(for: "a", from: used) == ["Adobe", "Airbnb", "Amazon"])
    }
}
