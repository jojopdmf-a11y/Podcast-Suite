import PodLoungeCore
import SwiftUI

enum ValetColumns {
    /// 10 pt semibold "Original" is about 40 pt. 42 leaves a little air and does not scale the word.
    static let kind: CGFloat = 42
    /// 11 pt monospaced "1:02:45" is 48 pt, and the LENGTH header is about 42. 50 fits both.
    static let length: CGFloat = 50
    /// Space between name, kind, and length. The header and the rows share it.
    static let columnSpacing: CGFloat = 4
    /// Play button, and the blank that lines the header up with that button.
    static let leadingSlot: CGFloat = 22
    /// Space between that slot and the name. The header and the rows share it.
    static let leadingGap: CGFloat = 4
    /// Inset so the header lines up with the padded rows.
    static let rowInset: CGFloat = 6
}

struct DepotSidebar: View {
    @EnvironmentObject private var session: ProjectSession
    @State private var finderDropHover = false

    var body: some View {
        GeometryReader { geo in
            // A long list scrolls. A short one stays as tall as its rows.
            // Room below the list for the selected-file actions, including Save a Copy and Show in Finder.
            let listCap = max(72, geo.size.height - 340)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        ValetTitleText(size: 16)
                        Text("Project audio")
                            .font(.system(size: 11))
                            .foregroundStyle(LoungeTheme.textDim)
                    }
                    Spacer(minLength: 8)
                    Button("Import Audio") { session.importAudio() }
                        .buttonStyle(LoungeButtonStyle(prominent: true))
                        .disabled(session.package == nil || session.navigationLocked)
                        .accessibilityIdentifier("lounge.import")
                }
                if session.limiterExporting {
                    Text("Exporting…")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(LoungeTheme.amber)
                    Text("TheValet stays locked until the file is written.")
                        .font(.system(size: 11))
                        .foregroundStyle(LoungeTheme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                } else if session.trimmerExporting {
                    Text("Exporting…")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(LoungeTheme.amber)
                    Text("TheValet stays locked until the cut is written.")
                        .font(.system(size: 11))
                        .foregroundStyle(LoungeTheme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                } else if session.stripperRunning {
                    Text("Splitting…")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(LoungeTheme.amber)
                    Text("TheValet stays locked until the split finishes or you press Cancel.")
                        .font(.system(size: 11))
                        .foregroundStyle(LoungeTheme.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if session.package != nil {
                    VStack(alignment: .leading, spacing: 6) {
                        columnHeader
                        if session.assets.count > 8 {
                            ScrollView { assetRows }
                                .frame(height: listCap)
                        } else {
                            assetRows
                        }
                    }
                    .fixedSize(horizontal: false, vertical: session.assets.count <= 8)
                    selectedSection
                } else if session.activeWorkspace == .fixer {
                    addSelectedButton
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .background(LoungeTheme.backgroundRaised)
        .overlay {
            FinderAudioDropCatcher(
                enabled: session.navigationLocked == false,
                onHover: { finderDropHover = $0 },
                onDrop: { urls in
                    session.importAudio(urls: urls)
                    return true
                }
            )
            .allowsHitTesting(false)
        }
        .overlay {
            if finderDropHover {
                FinderDropHighlight(identifier: "valet.dropHighlight")
            }
        }
    }

    private var columnHeader: some View {
        HStack(spacing: ValetColumns.leadingGap) {
            Color.clear.frame(width: ValetColumns.leadingSlot)
            HStack(spacing: ValetColumns.columnSpacing) {
                Text("NAME")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("KIND")
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: ValetColumns.kind, alignment: .leading)
                Text("LENGTH")
                    .lineLimit(1)
                    .frame(width: ValetColumns.length, alignment: .trailing)
            }
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(LoungeTheme.textDim)
        .padding(.horizontal, ValetColumns.rowInset)
    }

    private var assetRows: some View {
        VStack(spacing: 4) {
            if session.assets.isEmpty {
                Text("No audio yet.")
                    .font(.system(size: 12))
                    .foregroundStyle(LoungeTheme.textDim)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            }
            ForEach(session.assets) { asset in
                DepotRow(asset: asset)
            }
        }
        .opacity(session.navigationLocked ? 0.35 : 1)
        .allowsHitTesting(!session.navigationLocked)
    }

    private var selectedSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("SELECTED")
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.1)
                .foregroundStyle(LoungeTheme.textDim)
            if let asset = session.assets.first(where: { $0.id == session.selectedAssetID }) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(asset.displayName)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(2)
                        .accessibilityIdentifier("depot.selectedName")
                        .accessibilityValue(asset.displayName)
                    Text("\(asset.kind.label)  ·  \(ByteCountLabel.string(asset.byteCount))")
                        .font(.system(size: 11))
                        .foregroundStyle(LoungeTheme.textDim)
                    healthLabel(session.health(of: asset))
                    VStack(alignment: .leading, spacing: 8) {
                        Button("Rename…") { session.promptRename(asset) }
                            .buttonStyle(LoungeButtonStyle())
                            .disabled(session.navigationLocked)
                            .accessibilityIdentifier("depot.rename")
                        Button("Save a Copy…") { session.exportCopy(of: asset) }
                            .buttonStyle(LoungeButtonStyle())
                            .disabled(exportActionsDisabled(asset))
                        Button("Show in Finder") { session.showInFinder(asset) }
                            .buttonStyle(LoungeButtonStyle())
                            .disabled(exportActionsDisabled(asset))
                        Button("Delete from Project") { session.deleteAsset(asset) }
                            .buttonStyle(LoungeButtonStyle())
                            .disabled(session.navigationLocked)
                        if session.activeWorkspace == .fixer {
                            addSelectedButton
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .loungePanel(radius: 10)
            } else {
                Text("Select a file in TheValet.")
                    .font(.system(size: 12))
                    .foregroundStyle(LoungeTheme.textDim)
                if session.activeWorkspace == .fixer {
                    addSelectedButton
                        .padding(.top, 4)
                }
            }
        }
    }

    /// Same action as the button that used to sit on TheDecks' toolbar.
    private var addSelectedButton: some View {
        Button("ADD SELECTED") { session.addSelectedDepotToFixer() }
            .buttonStyle(LoungeButtonStyle())
            .disabled(session.fixerRecording)
            .accessibilityIdentifier("valet.addSelected")
            .help("Add the file selected in TheValet. A mono file becomes a speaker strip. A stereo file becomes a music strip.")
    }

    private func exportActionsDisabled(_ asset: DepotAsset) -> Bool {
        session.navigationLocked || session.health(of: asset) == .missing
    }

    @ViewBuilder
    private func healthLabel(_ health: AssetHealth) -> some View {
        switch health {
        case .present:
            EmptyView()
        case .missing:
            Text("Missing file in the package. Save will not recreate it.")
                .font(.system(size: 11))
                .foregroundStyle(LoungeTheme.danger)
        case .sizeMismatch:
            Text("File size differs from the project. Save will not rewrite it.")
                .font(.system(size: 11))
                .foregroundStyle(LoungeTheme.amber)
        }
    }
}

private struct DepotRow: View {
    @EnvironmentObject private var session: ProjectSession
    @EnvironmentObject private var player: DepotPreviewPlayer
    let asset: DepotAsset
    @State private var length = "—"

    private var playing: Bool { player.playingAssetID == asset.id }

    var body: some View {
        let selected = session.selectedAssetID == asset.id
        VStack(spacing: 0) {
            HStack(spacing: ValetColumns.leadingGap) {
                Button {
                    session.toggleDepotPlayback(asset)
                } label: {
                    Image(systemName: playing ? "stop.fill" : "play.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(canPlay ? LoungeTheme.cyan : LoungeTheme.textDim)
                        .frame(width: ValetColumns.leadingSlot, height: 22)
                        .background(
                            Circle().fill(LoungeTheme.cyan.opacity(playing ? 0.22 : 0.08))
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canPlay || session.navigationLocked)
                .help(playing ? "Stop" : "Play this file as it is, with no processing")
                .accessibilityLabel(playing ? "Stop \(asset.displayName)" : "Play \(asset.displayName)")
                .accessibilityIdentifier("depot.play.\(asset.displayName)")

                // Not a Button. On macOS a Button takes the mouse-down, so a drag
                // from the name never starts. A tap selects; a drag uses onDrag.
                HStack(spacing: ValetColumns.columnSpacing) {
                    Text(asset.displayName)
                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .simultaneousGesture(
                            TapGesture(count: 2).onEnded {
                                session.promptRename(asset)
                            }
                        )
                    Text(asset.kind.label)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(asset.kind == .original ? LoungeTheme.original : LoungeTheme.result)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(width: ValetColumns.kind, alignment: .leading)
                    Text(length)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(LoungeTheme.textDim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(width: ValetColumns.length, alignment: .trailing)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .simultaneousGesture(
                    TapGesture().onEnded {
                        session.select(asset)
                    }
                )
                .onDrag {
                    DepotAssetDrag(assetID: asset.id).itemProvider()
                } preview: {
                    Text(asset.displayName)
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(asset.displayName)
                .accessibilityIdentifier("depot.file.\(asset.displayName)")
                .accessibilityAction { session.select(asset) }
            }
            .padding(.horizontal, ValetColumns.rowInset)
            .padding(.vertical, 5)
        }
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(selected ? LoungeTheme.cyan.opacity(0.12) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(selected ? LoungeTheme.cyan.opacity(0.7) : Color.clear, lineWidth: 1)
        )
        .overlay(alignment: .bottom) {
            if playing {
                Capsule()
                    .fill(LoungeTheme.cyan)
                    .frame(height: 2)
                    .scaleEffect(x: max(0.02, CGFloat(player.progress)), y: 1, anchor: .leading)
                    .padding(.horizontal, 6)
                    .allowsHitTesting(false)
            }
        }
        .contextMenu {
            Button("Rename…") { session.promptRename(asset) }
                .disabled(session.navigationLocked)
            Button("Save a Copy…") { session.exportCopy(of: asset) }
                .disabled(session.navigationLocked || session.health(of: asset) == .missing)
            Button("Show in Finder") { session.showInFinder(asset) }
                .disabled(session.navigationLocked || session.health(of: asset) == .missing)
            Button("Delete from Project…") { session.deleteAsset(asset) }
                .disabled(session.navigationLocked)
        }
        .task(id: asset.id) {
            length = await loadLength()
        }
    }

    private var canPlay: Bool {
        session.package != nil && session.health(of: asset) == .present
    }

    private func loadLength() async -> String {
        guard session.health(of: asset) == .present, let package = session.package else {
            return "—"
        }
        let url = try? package.resolvedURL(for: asset)
        return AudioDuration.label(for: url)
    }
}

enum ByteCountLabel {
    static func string(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
