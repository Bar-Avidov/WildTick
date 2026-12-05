import SwiftUI

/// A search box: 🔍 + text + ✕. Click anywhere in it to type.
///
/// (A plain TextField inside a Form shows its hint as a separate label on the left and
/// only takes clicks on the right — this one has no label, so the whole box is the field.)
struct SearchBox: View {
    let prompt: String
    @Binding var text: String
    /// Optional: lets the caller move the cursor here (e.g. after adding a species).
    var focus: FocusState<Bool>.Binding? = nil
    var onSubmit: () -> Void = {}

    @FocusState private var ownFocus: Bool
    private var isFocused: Bool { focus?.wrappedValue ?? ownFocus }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            field
                .textFieldStyle(.plain)
                .labelsHidden()
                .onSubmit(onSubmit)
                .frame(maxWidth: .infinity)
            if !text.isEmpty {
                Button { text = ""; setFocus() } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear")
            }
        }
        .padding(8)
        .background(.background, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7)
            .stroke(isFocused ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: isFocused ? 2 : 1))
        .contentShape(RoundedRectangle(cornerRadius: 7))
        .onTapGesture(perform: setFocus)   // click on the icon or padding → start typing
    }

    @ViewBuilder private var field: some View {
        let tf = TextField(prompt, text: $text, prompt: Text(prompt))
        if let focus { tf.focused(focus) } else { tf.focused($ownFocus) }
    }

    private func setFocus() {
        if let focus { focus.wrappedValue = true } else { ownFocus = true }
    }
}
