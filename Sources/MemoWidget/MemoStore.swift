import Foundation
import Combine
import AppKit
import UniformTypeIdentifiers

enum SyncStatus: Equatable {
    case synced
    case saving
    case externalConflict
    case error(String)
}

@MainActor
final class MemoStore: ObservableObject {
    private static let filePathDefaultsKey = "MemoWidgetFilePath"
    private static let recentFilesDefaultsKey = "MemoWidgetRecentFilePaths"

    nonisolated static var defaultFileURL: URL {
        if let saved = UserDefaults.standard.string(forKey: "MemoWidgetFilePath"), !saved.isEmpty {
            return URL(fileURLWithPath: saved)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop/MemoWidget.md")
    }

    @Published private(set) var fileURL: URL

    @Published var content: String = ""
    @Published var isEditing: Bool = false
    @Published var syncStatus: SyncStatus = .synced
    @Published var lastSyncedAt: Date?
    @Published var pendingCursorLocation: Int?
    @Published var recentFilePaths: [String] = []

    var displayTitle: String {
        fileURL.deletingPathExtension().lastPathComponent
    }

    var displayPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = fileURL.path
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    var fileExists: Bool {
        FileManager.default.fileExists(atPath: fileURL.path)
    }

    private var saveWorkItem: DispatchWorkItem?
    private var stabilityWorkItem: DispatchWorkItem?
    private var dirMonitorSource: DispatchSourceFileSystemObject?
    private var dirFileDescriptor: Int32 = -1
    private var pollTimer: Timer?

    private var lastKnownModDate: Date?
    private var lastKnownFileSize: UInt64?
    private var lastWrittenContent: String?
    private var lastWriteTime: Date = .distantPast
    private var lastCheckedDayString: String = ""
    private let calendarSync = CalendarSyncManager()

    init(fileURL: URL = MemoStore.defaultFileURL) {
        self.fileURL = fileURL
        self.recentFilePaths = UserDefaults.standard.stringArray(forKey: Self.recentFilesDefaultsKey) ?? []
        ensureDefaultFileIfNeeded()
        recordRecentFile(fileURL)
        loadFromDisk(force: true)
        startWatching()

        calendarSync.onCalendarChanged = { [weak self] in
            self?.syncCalendarEvents()
        }
        syncCalendarEvents()
    }

    func updateFileURL(_ newURL: URL) {
        saveImmediately()
        UserDefaults.standard.set(newURL.path, forKey: Self.filePathDefaultsKey)
        fileURL = newURL
        recordRecentFile(newURL)
        lastKnownModDate = nil
        lastKnownFileSize = nil
        lastWrittenContent = nil
        dirMonitorSource?.cancel()
        dirMonitorSource = nil
        loadFromDisk(force: true)
        startWatching()
        syncCalendarEvents()
    }

    func chooseExistingFile() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = "연결할 마크다운(.md) 파일 선택"
        panel.prompt = "연결"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [
            UTType(filenameExtension: "md") ?? .plainText,
            .plainText
        ]
        panel.directoryURL = fileURL.deletingLastPathComponent()

        if panel.runModal() == .OK, let url = panel.url {
            updateFileURL(url)
        }
    }

    func createNewMarkdownFile() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSSavePanel()
        panel.title = "새 마크다운(.md) 메모 파일 만들기"
        panel.prompt = "생성 및 연결"
        panel.nameFieldStringValue = "오늘의메모.md"
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.directoryURL = fileURL.deletingLastPathComponent()

        if panel.runModal() == .OK, let url = panel.url {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy.MM.dd."
            let todayStr = formatter.string(from: Date())
            let starter = """
            ### \(todayStr)
            - [ ] 
            """
            try? starter.write(to: url, atomically: true, encoding: .utf8)
            updateFileURL(url)
        }
    }

    private func recordRecentFile(_ url: URL) {
        var list = UserDefaults.standard.stringArray(forKey: Self.recentFilesDefaultsKey) ?? []
        list.removeAll { $0 == url.path }
        list.insert(url.path, at: 0)
        if list.count > 4 {
            list = Array(list.prefix(4))
        }
        UserDefaults.standard.set(list, forKey: Self.recentFilesDefaultsKey)
        recentFilePaths = list
    }

    private func ensureDefaultFileIfNeeded() {
        guard UserDefaults.standard.string(forKey: Self.filePathDefaultsKey) == nil,
              !FileManager.default.fileExists(atPath: fileURL.path) else {
            return
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd."
        let todayStr = formatter.string(from: Date())
        let starter = """
        **[Pinned]**
        - Double-click anywhere to edit

        ### \(todayStr)
        - [ ] Welcome to remind-md-widget!
        """
        try? starter.write(to: fileURL, atomically: true, encoding: .utf8)
    }

    deinit {
        dirMonitorSource?.cancel()
        pollTimer?.invalidate()
    }

    // MARK: - Load & Save

    func loadFromDisk(force: Bool = false) {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            syncStatus = .error("파일을 찾을 수 없음")
            return
        }

        do {
            let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
            let modDate = attrs[.modificationDate] as? Date
            let fileSize = (attrs[.size] as? NSNumber)?.uint64Value

            let data = try Data(contentsOf: fileURL)
            guard let text = String(data: data, encoding: .utf8) else {
                syncStatus = .error("UTF-8 디코딩 실패")
                return
            }

            if !force && text == content {
                lastKnownModDate = modDate
                lastKnownFileSize = fileSize
                syncStatus = .synced
                return
            }

            if !force && isEditing && text != lastWrittenContent {
                syncStatus = .externalConflict
                return
            }

            content = text
            lastWrittenContent = text
            lastKnownModDate = modDate
            lastKnownFileSize = fileSize
            lastSyncedAt = Date()
            syncStatus = .synced

            if !isEditing {
                _ = rolloverUncheckedToToday()
                exportMemoEventsToCalendar()
            }
        } catch {
            syncStatus = .error("읽기 오류")
        }
    }

    func updateContentFromEditor(_ newText: String) {
        guard newText != content else { return }
        content = newText
        scheduleSave()
    }

    func toggleCheckbox(atLine lineIndex: Int) {
        var lines = content.components(separatedBy: "\n")
        guard lineIndex >= 0, lineIndex < lines.count else { return }

        let line = lines[lineIndex]
        if let range = line.range(of: "- [ ] ") {
            lines[lineIndex] = line.replacingCharacters(in: range, with: "- [x] ")
        } else if let range = line.range(of: "- [x] ") {
            lines[lineIndex] = line.replacingCharacters(in: range, with: "- [ ] ")
        } else if let range = line.range(of: "- [X] ") {
            lines[lineIndex] = line.replacingCharacters(in: range, with: "- [ ] ")
        } else {
            return
        }

        content = lines.joined(separator: "\n")
        saveImmediately()
    }

    func scheduleSave() {
        syncStatus = .saving
        saveWorkItem?.cancel()

        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.saveImmediately()
            }
        }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
    }

    func saveImmediately() {
        saveWorkItem?.cancel()
        saveWorkItem = nil

        let textToWrite = content
        if textToWrite == lastWrittenContent {
            syncStatus = .synced
            return
        }

        do {
            try textToWrite.write(to: fileURL, atomically: true, encoding: .utf8)
            lastWrittenContent = textToWrite
            lastWriteTime = Date()

            let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
            lastKnownModDate = attrs[.modificationDate] as? Date
            lastKnownFileSize = (attrs[.size] as? NSNumber)?.uint64Value
            lastSyncedAt = Date()
            syncStatus = .synced
        } catch {
            syncStatus = .error("저장 실패")
        }
    }

    func beginEditing() {
        _ = rolloverUncheckedToToday()

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "yyyy.MM.dd."
        let todayStr = formatter.string(from: Date())
        let todayPrefix = String(todayStr.dropLast()) // "yyyy.MM.dd"

        let lines = content.components(separatedBy: "\n")
        let hasTodayHeading = lines.contains { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.hasPrefix("#") && trimmed.contains(todayPrefix)
        }

        if !hasTodayHeading {
            let dateHeadingPattern = #"^#{1,6}\s*\d{4}\.\d{2}\.\d{2}\.?"#
            let insertBlock = "### \(todayStr)\n- [ ] "
            let cursorOffsetInBlock = (insertBlock as NSString).length

            if let firstDateIdx = lines.firstIndex(where: { line in
                line.trimmingCharacters(in: .whitespaces).range(of: dateHeadingPattern, options: .regularExpression) != nil
            }) {
                let prefixLines = Array(lines[..<firstDateIdx])
                let suffixLines = Array(lines[firstDateIdx...])

                let prefixText = prefixLines.joined(separator: "\n")
                let separator = prefixLines.isEmpty ? "" : "\n"
                let updated = prefixText + separator + insertBlock + "\n\n" + suffixLines.joined(separator: "\n")

                let cursorLocation = (prefixText as NSString).length + (separator as NSString).length + cursorOffsetInBlock
                content = updated
                pendingCursorLocation = cursorLocation
                scheduleSave()
            } else {
                let separator = content.isEmpty ? "" : "\n\n"
                let cursorLocation = (insertBlock as NSString).length
                content = insertBlock + separator + content
                pendingCursorLocation = cursorLocation
                scheduleSave()
            }
        }

        isEditing = true
    }

    @discardableResult
    func rolloverUncheckedToToday() -> Bool {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "yyyy.MM.dd."
        let todayStr = formatter.string(from: Date())
        let todayPrefix = String(todayStr.dropLast()) // "yyyy.MM.dd"

        let dateHeadingPattern = #"^#{1,6}\s*(\d{4}\.\d{2}\.\d{2})\.?"#
        guard let dateRegex = try? NSRegularExpression(pattern: dateHeadingPattern) else { return false }

        let lines = content.components(separatedBy: "\n")
        var remainingLines: [String] = []
        var rolledOverLines: [String] = []
        var currentSectionDate: String?

        var i = 0
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let nsTrimmed = trimmed as NSString

            if let match = dateRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: nsTrimmed.length)) {
                currentSectionDate = nsTrimmed.substring(with: match.range(at: 1))
                remainingLines.append(line)
                i += 1
                continue
            }

            if let sectionDate = currentSectionDate, sectionDate != todayPrefix {
                let afterIndent = line.drop(while: { $0 == "\t" || $0 == " " })
                if afterIndent.hasPrefix("- [ ] ") {
                    let baseIndent = line.prefix(while: { $0 == "\t" || $0 == " " }).count
                    rolledOverLines.append(line)
                    i += 1

                    // Move nested indented child lines along with the parent unchecked item
                    while i < lines.count {
                        let nextLine = lines[i]
                        let nextTrimmed = nextLine.trimmingCharacters(in: .whitespaces)
                        if nextTrimmed.isEmpty { break }
                        let nextIndent = nextLine.prefix(while: { $0 == "\t" || $0 == " " }).count
                        if nextIndent > baseIndent {
                            rolledOverLines.append(nextLine)
                            i += 1
                        } else {
                            break
                        }
                    }
                    continue
                }
            }

            remainingLines.append(line)
            i += 1
        }

        guard !rolledOverLines.isEmpty else { return false }

        // Insert rolledOverLines into today's section (or create today's section above the first date heading)
        content = insertingLinesIntoTodaySection(rolledOverLines, in: remainingLines)
        saveImmediately()
        return true
    }

    func syncCalendarEvents() {
        Task { @MainActor in
            let newLines = await calendarSync.fetchNewUpcomingChecklistLines(existingContent: content)
            guard !newLines.isEmpty else { return }

            let lines = content.components(separatedBy: "\n")
            content = insertingLinesIntoTodaySection(newLines, in: lines)
            saveImmediately()
        }
    }

    private func insertingLinesIntoTodaySection(_ linesToInsert: [String], in sourceLines: [String]) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "yyyy.MM.dd."
        let todayStr = formatter.string(from: Date())
        let todayPrefix = String(todayStr.dropLast())

        let dateHeadingPattern = #"^#{1,6}\s*(\d{4}\.\d{2}\.\d{2})\.?"#
        let dateRegex = try? NSRegularExpression(pattern: dateHeadingPattern)

        var result = sourceLines

        if let todayIdx = result.firstIndex(where: { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.hasPrefix("#") && trimmed.contains(todayPrefix)
        }) {
            var insertIdx = todayIdx + 1
            while insertIdx < result.count {
                let t = result[insertIdx].trimmingCharacters(in: .whitespaces)
                if t == "---" || t == "***" || t == "___" { break }
                if let dateRegex,
                   dateRegex.firstMatch(in: t, range: NSRange(location: 0, length: (t as NSString).length)) != nil {
                    break
                }
                insertIdx += 1
            }
            while insertIdx > todayIdx + 1 && result[insertIdx - 1].trimmingCharacters(in: .whitespaces).isEmpty {
                insertIdx -= 1
            }
            result.insert(contentsOf: linesToInsert, at: insertIdx)
        } else if let firstDateIdx = result.firstIndex(where: { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            guard let dateRegex else { return false }
            return dateRegex.firstMatch(in: t, range: NSRange(location: 0, length: (t as NSString).length)) != nil
        }) {
            var block = ["### \(todayStr)"]
            block.append(contentsOf: linesToInsert)
            block.append("")
            block.append("")
            result.insert(contentsOf: block, at: firstDateIdx)
        } else {
            result.append("### \(todayStr)")
            result.append(contentsOf: linesToInsert)
        }

        return result.joined(separator: "\n")
    }

    func finishEditing() {
        isEditing = false
        saveImmediately()
        exportMemoEventsToCalendar()
    }

    func exportMemoEventsToCalendar() {
        let snapshot = content
        Task { @MainActor in
            await calendarSync.exportChecklistEventsToCalendar(from: snapshot)
        }
    }

    func acceptExternalChanges() {
        loadFromDisk(force: true)
    }

    func keepLocalChanges() {
        lastWrittenContent = nil
        saveImmediately()
    }

    // MARK: - File Watching (Tailscale / Obsidian sync safe)

    private func startWatching() {
        let parentDir = fileURL.deletingLastPathComponent()
        dirFileDescriptor = open(parentDir.path, O_EVTONLY)

        if dirFileDescriptor >= 0 {
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: dirFileDescriptor,
                eventMask: [.write, .rename, .attrib, .extend],
                queue: .main
            )
            source.setEventHandler { [weak self] in
                Task { @MainActor in
                    self?.checkForExternalChange()
                }
            }
            source.setCancelHandler { [weak self] in
                if let fd = self?.dirFileDescriptor, fd >= 0 {
                    close(fd)
                    self?.dirFileDescriptor = -1
                }
            }
            source.resume()
            dirMonitorSource = source
        }

        // Fallback timer handles atomic renames or network/Tailscale sync edge cases
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkForDayChange()
                self?.checkForExternalChange()
            }
        }
    }

    private func checkForDayChange() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "yyyy.MM.dd"
        let today = formatter.string(from: Date())
        if today != lastCheckedDayString {
            lastCheckedDayString = today
            if !isEditing {
                _ = rolloverUncheckedToToday()
                syncCalendarEvents()
            }
        }
    }

    private func checkForExternalChange() {
        // Ignore events right after our own write
        if Date().timeIntervalSince(lastWriteTime) < 0.8 {
            return
        }

        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path) else {
            return
        }
        let modDate = attrs[.modificationDate] as? Date
        let fileSize = (attrs[.size] as? NSNumber)?.uint64Value

        guard modDate != lastKnownModDate || fileSize != lastKnownFileSize else {
            return
        }

        // Wait briefly to ensure Tailscale/Obsidian sync has finished writing the file
        stabilityWorkItem?.cancel()
        let snapshotSize = fileSize
        let snapshotDate = modDate

        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                guard let currentAttrs = try? FileManager.default.attributesOfItem(atPath: self.fileURL.path) else {
                    return
                }
                let currentMod = currentAttrs[.modificationDate] as? Date
                let currentSize = (currentAttrs[.size] as? NSNumber)?.uint64Value

                if currentMod == snapshotDate && currentSize == snapshotSize {
                    self.loadFromDisk(force: false)
                } else {
                    // Still changing; check again
                    self.checkForExternalChange()
                }
            }
        }
        stabilityWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: item)
    }
}
