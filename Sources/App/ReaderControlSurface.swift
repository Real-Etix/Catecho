import SwiftUI

extension View {
    func readerMenuSurface() -> some View {
        menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 7).frame(minHeight: 23)
            .background(Color.radioInk.opacity(0.07), in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.radioInk.opacity(0.35), lineWidth: 0.7).allowsHitTesting(false))
    }
}

struct ReaderChoice<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(Value, String)]
    var body: some View {
        HStack {
            Text(title).font(.system(size: 10, weight: .medium, design: .monospaced))
            Spacer()
            Menu {
                ForEach(options, id: \.0) { value, label in
                    Button { selection = value } label: {
                        if value == selection { Label(label, systemImage: "checkmark") } else { Text(label) }
                    }
                }
            } label: { Text(options.first { $0.0 == selection }?.1 ?? title) }
            .readerMenuSurface()
            .accessibilityLabel(title).accessibilityValue(options.first { $0.0 == selection }?.1 ?? "")
        }
    }
}

private struct ReaderTextKey: EnvironmentKey {
    static let defaultValue: (String) -> String = { $0 }
}
extension EnvironmentValues {
    var readerText: (String) -> String {
        get { self[ReaderTextKey.self] }
        set { self[ReaderTextKey.self] = newValue }
    }
}
