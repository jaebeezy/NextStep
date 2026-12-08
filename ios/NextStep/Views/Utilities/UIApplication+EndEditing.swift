import UIKit

extension UIApplication {
    /// Ends text editing anywhere in the app, which dismisses the keyboard.
    /// A focused text field ignores new text until editing ends, so call this
    /// before replacing what a form shows.
    func endEditing() {
        sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
