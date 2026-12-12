import SwiftUI

/// PodParlor Settings. Opening this window only reads the playback preference.
struct LoungeSettingsView: View {
    var body: some View {
        Form {
            Section("Playback") {
                Picker("When Spacebar stops playback", selection: stopBehavior) {
                    Text("Return playhead to where playback started")
                        .tag(LoungeSpacebarStopBehavior.returnToStart)
                    Text("Stay where it stopped")
                        .tag(LoungeSpacebarStopBehavior.stayInPlace)
                }
                .pickerStyle(.radioGroup)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .padding(16)
        .background(LoungeTheme.background)
        .preferredColorScheme(.dark)
    }

    /// Reads on get. Writes only when the choice actually changes.
    private var stopBehavior: Binding<LoungeSpacebarStopBehavior> {
        Binding(
            get: { LoungeSpacebarStopSetting.read() },
            set: { LoungeSpacebarStopSetting.apply($0) }
        )
    }
}
