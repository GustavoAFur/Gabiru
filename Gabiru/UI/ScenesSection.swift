import SwiftUI

struct ScenesSection: View {
    @EnvironmentObject private var studio: Studio
    @State private var editingID: UUID?
    @State private var draftName = ""
    @FocusState private var nameFieldFocused: Bool

    private let rowHeight: CGFloat = 28
    private let rowSpacing: CGFloat = 2
    private let maxVisibleRows = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Cenas")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.muted)
                Spacer()
                Button {
                    let id = studio.addScene()
                    beginRename(id)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(IconButtonStyle(size: 22, foreground: Theme.muted))
                .help("Nova cena")
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: rowSpacing) {
                        ForEach(studio.scenes) { scene in
                            sceneRow(scene)
                                .id(scene.id)
                        }
                    }
                    .padding(.horizontal, 8)
                }
                .frame(height: listHeight)
                .onChange(of: editingID) { _, newValue in
                    guard let newValue else { return }
                    DispatchQueue.main.async {
                        withAnimation(.easeOut(duration: 0.15)) {
                            proxy.scrollTo(newValue, anchor: .bottom)
                        }
                    }
                }
            }
            .padding(.bottom, 12)
        }
    }

    private var listHeight: CGFloat {
        let count = CGFloat(studio.scenes.count)
        let content = count * rowHeight + max(0, count - 1) * rowSpacing
        let maxHeight = CGFloat(maxVisibleRows) * rowHeight + CGFloat(maxVisibleRows - 1) * rowSpacing
        return min(content, maxHeight)
    }

    @ViewBuilder
    private func sceneRow(_ scene: StudioScene) -> some View {
        let selected = scene.id == studio.activeSceneID
        if editingID == scene.id {
            HStack(spacing: 6) {
                Image(systemName: "rectangle.stack")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.muted)
                    .frame(width: 16)
                TextField("", text: $draftName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.paper)
                    .focused($nameFieldFocused)
                    .onSubmit {
                        commitRename()
                    }
                    .onChange(of: nameFieldFocused) { _, focused in
                        if !focused {
                            commitRename()
                        }
                    }
            }
            .padding(.horizontal, 8)
            .frame(height: rowHeight)
            .background(Theme.ink, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Theme.lineStrong, lineWidth: 1)
            )
            .onAppear {
                DispatchQueue.main.async {
                    nameFieldFocused = true
                }
            }
        } else {
            Button {
                studio.selectScene(scene.id)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "rectangle.stack")
                        .font(.system(size: 11.5))
                        .foregroundStyle(selected ? Theme.paper : Theme.muted)
                        .frame(width: 16)
                    Text(scene.name)
                        .font(.system(size: 12.5, weight: selected ? .medium : .regular))
                        .foregroundStyle(selected ? Theme.paper : Theme.muted)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .frame(height: rowHeight)
                .background(
                    selected ? Theme.surface : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button("Renomear") {
                    beginRename(scene.id)
                }
                Button("Excluir", role: .destructive) {
                    studio.removeScene(scene.id)
                }
                .disabled(studio.scenes.count <= 1)
            }
        }
    }

    private func beginRename(_ id: UUID) {
        if editingID != nil, editingID != id {
            commitRename()
        }
        guard let scene = studio.scenes.first(where: { $0.id == id }) else { return }
        draftName = scene.name
        editingID = id
    }

    private func commitRename() {
        guard let id = editingID else { return }
        editingID = nil
        studio.renameScene(id, to: draftName)
    }
}
