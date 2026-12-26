import SwiftUI
import IntentCore

enum Look {
    static let background = Color(red: 0.07, green: 0.07, blue: 0.08)
    static let card = Color(white: 0.13)
    static let accent = Color(red: 0.36, green: 0.62, blue: 1.0)
    static let urgent = Color(red: 0.86, green: 0.47, blue: 0.20)
    static let soft = Color.white.opacity(0.6)
    static let error = Color(red: 1, green: 0.55, blue: 0.5)
    static let good = Color(red: 0.55, green: 0.85, blue: 0.6)

    static func icon(_ door: String) -> String {
        switch door {
        case "claude": return "chevron.left.forwardslash.chevron.right"
        case "mail": return "envelope"
        case "japanese": return "character.book.closed"
        case "book": return "book"
        case "reselling": return "shippingbox"
        case "chess": return "checkerboard.rectangle"
        default: return "wrench.and.screwdriver"
        }
    }
}

/// "44:10" or "1:02:03"
func countdown(_ seconds: Int) -> String {
    let s = max(0, seconds)
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}
/// "at once", "after 30 s", "after 3 min"
func waitText(_ seconds: Int) -> String { seconds == 0 ? "at once" : "after \(spoken(seconds))" }

/// A quiet button. `strong` is the one to press next.
struct Soft: ButtonStyle {
    var strong = false, color = Look.accent, small = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: small ? 11 : 13, weight: strong ? .semibold : .regular))
            .foregroundColor(.white)
            .padding(.horizontal, small ? 8 : 12).padding(.vertical, small ? 4 : 7)
            .background(RoundedRectangle(cornerRadius: 7).fill(strong ? color : Color.white.opacity(0.10)))
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .foregroundColor(.white)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Look.card))
    }
}

struct Field: View {
    let prompt: String
    @Binding var text: String
    var secure = false
    var submit: () -> Void = {}
    var body: some View {
        Group {
            if secure { SecureField("", text: $text, prompt: Text(prompt).foregroundColor(.white.opacity(0.4))) }
            else { TextField("", text: $text, prompt: Text(prompt).foregroundColor(.white.opacity(0.4))) }
        }
        .textFieldStyle(.plain)
        .font(.system(size: 14))
        .foregroundColor(.white)
        .onSubmit(submit)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
        .accessibilityLabel(prompt)
    }
}

/// The last answer, good or bad.
struct MessageLine: View {
    @ObservedObject var model: AppModel
    var size: CGFloat = 13
    var body: some View {
        if let m = model.message {
            Text(m).font(.system(size: size)).foregroundColor(model.isError ? Look.error : Look.good)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Name and password of an administrator, for the few things that need it.
struct AdminFields: View {
    @ObservedObject var model: AppModel
    let button: String
    let cmd: String
    var body: some View {
        HStack {
            Field(prompt: "Account name", text: $model.adminUser).frame(width: 150)
            Field(prompt: "Mac password", text: $model.adminPassword, secure: true) { go() }.frame(width: 180)
            Button(button) { go() }.buttonStyle(Soft(strong: true)).disabled(model.adminPassword.isEmpty || model.busy)
        }
    }
    private func go() { if !model.adminPassword.isEmpty { model.withPassword(cmd) } }
}
