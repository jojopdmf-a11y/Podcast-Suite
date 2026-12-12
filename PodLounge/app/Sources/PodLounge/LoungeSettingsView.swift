import SwiftUI

/// PodParlor Settings. Opening this window only reads the playback preference.
struct LoungeSettingsView: View {
    @State private var selection: LoungeSpacebarStopBehavior = LoungeSpacebarStopSetting.read()

    var body: some View {
        Form {
            Section("Playback") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("When Spacebar stops playback")
                        .foregroundStyle(LoungeTheme.text)
                    radioRow(
                        "Return playhead to where playback started",
                        tag: .returnToStart
                    )
                    radioRow(
                        "Stay where it stopped",
                        tag: .stayInPlace
                    )
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .padding(16)
        .background(LoungeTheme.background)
        .preferredColorScheme(.dark)
        .onAppear {
            selection = LoungeSpacebarStopSetting.read()
        }
    }

    /// Reads `selection`. Writes only when the choice actually changes.
    private var stopBehavior: Binding<LoungeSpacebarStopBehavior> {
        Binding(
            get: { selection },
            set: { newValue in
                selection = newValue
                LoungeSpacebarStopSetting.apply(newValue)
            }
        )
    }

    /// A grouped-form radio picker does not take the click on macOS, so each
    /// option is its own button. The dot follows `selection` immediately.
    private func radioRow(_ title: String, tag: LoungeSpacebarStopBehavior) -> some View {
        Button {
            stopBehavior.wrappedValue = tag
        } label: {
            HStack(spacing: 8) {
                Image(systemName: selection == tag ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(LoungeTheme.cyan)
                Text(title)
                    .foregroundStyle(LoungeTheme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selection == tag ? [.isButton, .isSelected] : .isButton)
    }
}
