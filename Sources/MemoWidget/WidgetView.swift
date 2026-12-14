import SwiftUI

struct WidgetView: View {
    @ObservedObject var store: MemoStore
    @Binding var isFloating: Bool
    var onToggleFloat: () -> Void

    @State private var showFilePanel: Bool = false

    private let bgColor = Color(red: 242 / 255, green: 242 / 255, blue: 242 / 255)
    private let textColor = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)
    private let secondaryColor = Color(red: 110 / 255, green: 110 / 255, blue: 115 / 255)
    private let accentColor = Color(red: 0 / 255, green: 122 / 255, blue: 255 / 255)

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            if showFilePanel {
                Divider()
                    .background(Color.black.opacity(0.08))
                fileLinkerPanel
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Divider()
                .background(Color.black.opacity(0.08))

            if store.syncStatus == .externalConflict {
                conflictBanner
            }

            if !store.fileExists {
                missingFileView
            } else if store.isEditing {
                MemoTextView(
                    text: Binding(
                        get: { store.content },
                        set: { store.updateContentFromEditor($0) }
                    ),
                    pendingCursorLocation: $store.pendingCursorLocation,
                    onCommit: {
                        store.finishEditing()
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                markdownScrollView
            }
        }
        .background(bgColor)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.black.opacity(0.09), lineWidth: 1)
        )
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(statusDotColor)
                .frame(width: 7, height: 7)
                .help(statusHelpText)

            Button(action: {
                withAnimation(.easeInOut(duration: 0.16)) {
                    showFilePanel.toggle()
                }
            }) {
                HStack(spacing: 4) {
                    Text(store.displayTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(textColor)
                        .lineLimit(1)

                    Image(systemName: showFilePanel ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(secondaryColor)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(showFilePanel ? Color.black.opacity(0.07) : Color.clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("연결된 마크다운(.md) 파일 변경")

            Spacer()

            Button(action: onToggleFloat) {
                Image(systemName: isFloating ? "pin.fill" : "pin")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(isFloating ? accentColor : secondaryColor)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isFloating ? "바탕화면 고정으로 전환" : "항상 위에 고정")

            Button(action: {
                if store.isEditing {
                    store.finishEditing()
                } else {
                    store.beginEditing()
                }
            }) {
                Text(store.isEditing ? "완료" : "편집")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(store.isEditing ? .white : textColor)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(store.isEditing ? accentColor : Color.black.opacity(0.07))
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var statusDotColor: Color {
        switch store.syncStatus {
        case .synced:
            return Color.green.opacity(0.85)
        case .saving:
            return Color.orange
        case .externalConflict:
            return Color.yellow
        case .error:
            return Color.red
        }
    }

    private var statusHelpText: String {
        switch store.syncStatus {
        case .synced:
            return "동기화됨"
        case .saving:
            return "저장 중..."
        case .externalConflict:
            return "외부(Obsidian/iMac)에서 파일이 변경되었습니다"
        case .error(let msg):
            return msg
        }
    }

    // MARK: - File Linker Panel

    private var fileLinkerPanel: some View {
        let otherRecent = store.recentFilePaths.filter { $0 != store.fileURL.path }

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "doc.text")
                    .font(.system(size: 11))
                    .foregroundColor(secondaryColor)

                Text(store.displayPath)
                    .font(.system(size: 11))
                    .foregroundColor(secondaryColor)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer()

                Button(action: {
                    NSWorkspace.shared.activateFileViewerSelecting([store.fileURL])
                }) {
                    Image(systemName: "folder")
                        .font(.system(size: 11))
                        .foregroundColor(secondaryColor)
                }
                .buttonStyle(.plain)
                .help("Finder에서 보기")
            }

            HStack(spacing: 6) {
                Button(action: {
                    store.chooseExistingFile()
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showFilePanel = false
                    }
                }) {
                    Label("파일 연결...", systemImage: "link")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(accentColor)
                        )
                }
                .buttonStyle(.plain)

                Button(action: {
                    store.createNewMarkdownFile()
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showFilePanel = false
                    }
                }) {
                    Label("새 파일...", systemImage: "plus")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(textColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.black.opacity(0.07))
                        )
                }
                .buttonStyle(.plain)
            }

            if !otherRecent.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("최근 파일")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(secondaryColor)

                    ForEach(otherRecent.prefix(3), id: \.self) { path in
                        let url = URL(fileURLWithPath: path)
                        Button(action: {
                            store.updateFileURL(url)
                            withAnimation(.easeInOut(duration: 0.16)) {
                                showFilePanel = false
                            }
                        }) {
                            HStack(spacing: 5) {
                                Image(systemName: "clock")
                                    .font(.system(size: 9.5))
                                    .foregroundColor(secondaryColor)
                                Text(url.lastPathComponent)
                                    .font(.system(size: 11))
                                    .foregroundColor(textColor)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.black.opacity(0.035))
    }

    private var missingFileView: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "doc.badge.plus")
                .font(.system(size: 26, weight: .light))
                .foregroundColor(secondaryColor)

            Text("연결된 마크다운 파일이 없습니다")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(textColor)

            Text("기존 .md 파일을 연결하거나\n새 메모 파일을 만들어 시작하세요.")
                .font(.system(size: 11))
                .foregroundColor(secondaryColor)
                .multilineTextAlignment(.center)

            VStack(spacing: 6) {
                Button(action: { store.chooseExistingFile() }) {
                    Text("기존 .md 파일 연결하기")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(.white)
                        .frame(maxWidth: 170)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(accentColor)
                        )
                }
                .buttonStyle(.plain)

                Button(action: { store.createNewMarkdownFile() }) {
                    Text("새 .md 파일 만들기")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(textColor)
                        .frame(maxWidth: 170)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.black.opacity(0.07))
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 4)

            Spacer()
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Conflict Banner

    private var conflictBanner: some View {
        HStack(spacing: 6) {
            Text("외부 변경 감지")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(textColor)
            Spacer()
            Button("불러오기") {
                store.acceptExternalChanges()
            }
            .font(.system(size: 11, weight: .semibold))
            .buttonStyle(.plain)
            .foregroundColor(accentColor)

            Button("유지") {
                store.keepLocalChanges()
            }
            .font(.system(size: 11))
            .buttonStyle(.plain)
            .foregroundColor(secondaryColor)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.yellow.opacity(0.22))
    }

    // MARK: - Markdown View Mode

    private var markdownScrollView: some View {
        let lines = MarkdownParser.parse(store.content)

        return ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 5) {
                ForEach(lines) { line in
                    lineView(line)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                store.beginEditing()
            }
        }
    }

    @ViewBuilder
    private func lineView(_ line: MemoLine) -> some View {
        switch line.kind {
        case .blank:
            Spacer()
                .frame(height: 4)

        case .divider:
            Divider()
                .background(Color.black.opacity(0.12))
                .padding(.vertical, 4)

        case .heading(let level, let text):
            Text(MarkdownParser.inlineAttributedString(text))
                .font(.system(size: headingFontSize(level), weight: .bold))
                .foregroundColor(textColor)
                .padding(.top, level <= 3 ? 6 : 3)
                .padding(.bottom, 1)

        case .checkbox(let checked, let indent, let text):
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundColor(checked ? accentColor : secondaryColor)
                    .frame(width: 16, height: 18)

                Text(MarkdownParser.inlineAttributedString(text))
                    .font(.system(size: 12.5))
                    .foregroundColor(checked ? secondaryColor : textColor)
                    .strikethrough(checked, color: secondaryColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .tint(accentColor)

                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                store.toggleCheckbox(atLine: line.id)
            }
            .padding(.leading, CGFloat(indent) * 14)

        case .bullet(let indent, let text):
            HStack(alignment: .top, spacing: 6) {
                Text("•")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundColor(secondaryColor)
                    .frame(width: 10, alignment: .center)

                Text(MarkdownParser.inlineAttributedString(text))
                    .font(.system(size: 12.5))
                    .foregroundColor(textColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .tint(accentColor)
            }
            .padding(.leading, CGFloat(indent) * 14)

        case .paragraph(let text):
            Text(MarkdownParser.inlineAttributedString(text))
                .font(.system(size: 12.5))
                .foregroundColor(textColor)
                .fixedSize(horizontal: false, vertical: true)
                .tint(accentColor)
        }
    }

    private func headingFontSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: return 16
        case 2: return 15
        case 3: return 14
        default: return 13
        }
    }
}
