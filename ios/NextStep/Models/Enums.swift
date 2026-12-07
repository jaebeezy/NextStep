import SwiftUI

/// Where an application stands. Mirrors `application.status`, plus the
/// derived `ghosted` that only `application_overview.display_status` returns.
nonisolated enum ApplicationStatus: String, CaseIterable, Codable, Identifiable, Sendable {
    case saved, applied, screening, interviewing, offer, accepted, declined, rejected, withdrawn, ghosted

    var id: String { rawValue }

    var title: String {
        switch self {
        case .saved: "Saved"
        case .applied: "Applied"
        case .screening: "Screening"
        case .interviewing: "Interviewing"
        case .offer: "Offer"
        case .accepted: "Accepted"
        case .declined: "Declined"
        case .rejected: "Rejected"
        case .withdrawn: "Withdrawn"
        case .ghosted: "Ghosted"
        }
    }

    var color: Color {
        switch self {
        case .saved: .secondary
        case .applied: .blue
        case .screening: .teal
        case .interviewing: .indigo
        case .offer, .accepted: .green
        case .declined: .orange
        case .rejected: .red
        case .withdrawn, .ghosted: .gray
        }
    }

    /// Pipeline order, for sorting by status.
    var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

nonisolated enum WorkMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case onsite, hybrid, remote
    var id: String { rawValue }
    var title: String {
        switch self {
        case .onsite: "On-site"
        case .hybrid: "Hybrid"
        case .remote: "Remote"
        }
    }
}

nonisolated enum JobSource: String, CaseIterable, Codable, Identifiable, Sendable {
    case linkedin, companySite = "company_site", referral, indeed
    case recruiterOutreach = "recruiter_outreach", jobBoard = "job_board", network, other

    var id: String { rawValue }
    var title: String {
        switch self {
        case .linkedin: "LinkedIn"
        case .companySite: "Company site"
        case .referral: "Referral"
        case .indeed: "Indeed"
        case .recruiterOutreach: "Recruiter reached out"
        case .jobBoard: "Other job board"
        case .network: "Network"
        case .other: "Other"
        }
    }
}

nonisolated enum SalaryPeriod: String, CaseIterable, Codable, Identifiable, Sendable {
    case year, month, hour
    var id: String { rawValue }
    var title: String {
        switch self {
        case .year: "Year"
        case .month: "Month"
        case .hour: "Hour"
        }
    }
    /// Multiplier to a yearly figure (full-time: 2,080 hours a year).
    var perYear: Int {
        switch self {
        case .year: 1
        case .month: 12
        case .hour: 2_080
        }
    }
    var suffix: String {
        switch self {
        case .year: "/yr"
        case .month: "/mo"
        case .hour: "/hr"
        }
    }
}

/// Kinds of timeline event (the `event.kind` column).
nonisolated enum EventKind: String, Codable, Sendable {
    case applied, response
    case roundScheduled = "round_scheduled", roundCompleted = "round_completed"
    case roundPassed = "round_passed", roundFailed = "round_failed"
    case offerReceived = "offer_received", offerAccepted = "offer_accepted", offerDeclined = "offer_declined"
    case rejected, withdrawn
    case followUp = "follow_up", note

    var title: String {
        switch self {
        case .applied: "Applied"
        case .response: "Heard back"
        case .roundScheduled: "Interview scheduled"
        case .roundCompleted: "Interview done"
        case .roundPassed: "Passed interview"
        case .roundFailed: "Didn't pass interview"
        case .offerReceived: "Offer received"
        case .offerAccepted: "Accepted offer"
        case .offerDeclined: "Declined offer"
        case .rejected: "Rejected"
        case .withdrawn: "Withdrew"
        case .followUp: "Followed up"
        case .note: "Note"
        }
    }

    var systemImage: String {
        switch self {
        case .applied: "paperplane"
        case .response: "envelope.open"
        case .roundScheduled, .roundCompleted: "calendar"
        case .roundPassed: "checkmark.circle"
        case .roundFailed: "xmark.circle"
        case .offerReceived: "gift"
        case .offerAccepted: "hand.thumbsup"
        case .offerDeclined: "hand.thumbsdown"
        case .rejected: "xmark.octagon"
        case .withdrawn: "arrow.uturn.backward"
        case .followUp: "arrowshape.turn.up.right"
        case .note: "note.text"
        }
    }

    /// Who acts in this kind of event; the analytics views read it.
    var actor: String {
        switch self {
        case .response, .roundScheduled, .roundPassed, .roundFailed, .offerReceived, .rejected: "company"
        default: "me"
        }
    }
}

nonisolated enum RoundType: String, CaseIterable, Codable, Identifiable, Sendable {
    case recruiterScreen = "recruiter_screen", hiringManager = "hiring_manager", technical
    case takeHome = "take_home", systemDesign = "system_design", behavioral, onsite, final, other

    var id: String { rawValue }
    var title: String {
        switch self {
        case .recruiterScreen: "Recruiter screen"
        case .hiringManager: "Hiring manager"
        case .technical: "Technical"
        case .takeHome: "Take-home"
        case .systemDesign: "System design"
        case .behavioral: "Behavioral"
        case .onsite: "Onsite"
        case .final: "Final"
        case .other: "Other"
        }
    }
}
