import SwiftUI

/// Inset hardware-style segments stage the next operation's output language.
struct ReaderLanguageControl: View {
    let value: String
    let allowsSource: Bool
    let localize: (String) -> String
    let select: (String) -> Void
    private var options: [(String, String, String)] {
        (allowsSource ? [("source", localize("Source"), localize("Source language"))] : []) +
        [("en", "EN", "English"), ("zh-Hans", "简", "简体中文"), ("zh-Hant", "繁", "繁體中文")]
    }
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { option in
                Button { select(option.0) } label: {
                    Text(option.1).font(.system(size: 10, weight: value == option.0 ? .semibold : .regular, design: .monospaced))
                        .frame(maxWidth: .infinity, minHeight: 23)
                        .background(value == option.0 ? Color.radioCream : .clear, in: RoundedRectangle(cornerRadius: 3))
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.radioInk.opacity(value == option.0 ? 0.25 : 0), lineWidth: 0.6))
                }.buttonStyle(.plain).help(option.2).accessibilityLabel(option.2)
                    .accessibilityAddTraits(value == option.0 ? .isSelected : [])
            }
        }.padding(3)
            .background(Color.radioInk.opacity(0.09).shadow(.inner(color: .black.opacity(0.14), radius: 2, y: 1)), in: RoundedRectangle(cornerRadius: 5))
            .accessibilityElement(children: .contain).accessibilityLabel(localize("Output language"))
    }
}
