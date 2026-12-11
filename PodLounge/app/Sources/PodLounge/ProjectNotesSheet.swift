import SwiftUI

/// One notepad for the whole project. Each room opens this same text.
struct ProjectNotesSheet: View {
    @EnvironmentObject private var session: ProjectSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Project notes")
                .font(.system(size: 18, weight: .semibold))
            Text("Notes stay with this project and show in every room.")
                .font(.system(size: 12))
                .foregroundStyle(LoungeTheme.textDim)
            TextEditor(text: $session.projectNotes)
                .font(.system(size: 13))
                .foregroundStyle(LoungeTheme.text)
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(minWidth: 420, minHeight: 220)
                .background(RoundedRectangle(cornerRadius: 8).fill(LoungeTheme.field))
                .disabled(session.package == nil)
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(LoungeButtonStyle(prominent: true))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520, height: 360)
        .preferredColorScheme(.dark)
    }
}
