import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// The few places iPhone and Mac differ, so the views themselves don't need
// `#if os()` for keyboards, bar placements and system colors.

/// Ends text editing anywhere in the app, which dismisses the keyboard on
/// iPhone. A focused text field ignores new text until editing ends, so call
/// this before replacing what a form shows.
func endTextEditing() {
    #if os(iOS)
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    #else
    NSApp.keyWindow?.makeFirstResponder(nil)
    #endif
}

/// What to call this device in text: "iPhone", "iPad" or "Mac".
var deviceName: String {
    #if os(iOS)
    UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
    #else
    "Mac"
    #endif
}

/// The verb for picking a point, in hints: "Touch" on iPhone, "Click" on Mac.
var pickVerb: String {
    #if os(iOS)
    "Touch"
    #else
    "Click"
    #endif
}

/// The gesture for a context menu, in hints: "Touch and hold" or "Right-click".
var contextMenuGesture: String {
    #if os(iOS)
    "Touch and hold"
    #else
    "Right-click"
    #endif
}

extension View {
    /// A field for a web link: URL keyboard, no capitals or autocorrect.
    func linkField() -> some View {
        #if os(iOS)
        keyboardType(.URL)
            .textContentType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        #else
        autocorrectionDisabled()
        #endif
    }

    /// A field for an email address used to sign in.
    func emailField() -> some View {
        #if os(iOS)
        textContentType(.emailAddress)
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        #else
        textContentType(.username)
            .autocorrectionDisabled()
        #endif
    }

    /// A password field, for signing in or choosing a new password.
    func passwordField(new: Bool) -> some View {
        #if os(iOS)
        textContentType(new ? .newPassword : .password)
        #else
        textContentType(.password)
        #endif
    }

    /// A field for a whole number, such as a salary.
    func numberField() -> some View {
        #if os(iOS)
        keyboardType(.numberPad)
        #else
        self
        #endif
    }

    /// A field for a name or title, capitalizing each word.
    func wordsField() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.words)
        #else
        self
        #endif
    }

    /// On Mac, a sheet gets a grouped form, like iPhone's, and a size to
    /// open at, since it doesn't fill the screen. Nothing changes on iPhone.
    func macSheetSize(width: CGFloat, height: CGFloat? = nil) -> some View {
        #if os(macOS)
        formStyle(.grouped)
            .frame(minWidth: width, idealWidth: width, minHeight: height, idealHeight: height)
        #else
        self
        #endif
    }

    /// A small title in the navigation bar on iPhone. Mac windows and sheets
    /// have no large titles, so nothing changes there.
    func inlineNavigationTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}

extension ToolbarItemPlacement {
    /// The trailing end of the navigation bar on iPhone; the toolbar's
    /// primary spot on Mac.
    static var barTrailing: ToolbarItemPlacement {
        #if os(iOS)
        .topBarTrailing
        #else
        .primaryAction
        #endif
    }

    /// The leading end of the navigation bar on iPhone; the toolbar's
    /// navigation spot on Mac.
    static var barLeading: ToolbarItemPlacement {
        #if os(iOS)
        .topBarLeading
        #else
        .navigation
        #endif
    }
}

extension Color {
    /// Behind grouped content, like a settings screen.
    static var groupedBackground: Color {
        #if os(iOS)
        Color(.systemGroupedBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    /// A card on `groupedBackground`.
    static var secondaryGroupedBackground: Color {
        #if os(iOS)
        Color(.secondarySystemGroupedBackground)
        #else
        // The control color matches the window in dark mode, so a faint tint
        // of the text color marks out the card in either appearance.
        Color.primary.opacity(0.06)
        #endif
    }

    /// A quiet gray, for things that are over.
    static var pastGray: Color {
        #if os(iOS)
        Color(.systemGray3)
        #else
        Color(nsColor: .tertiaryLabelColor)
        #endif
    }
}
