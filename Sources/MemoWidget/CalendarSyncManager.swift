import Foundation
import EventKit

@MainActor
final class CalendarSyncManager {
    private let eventStore = EKEventStore()
    private let importedKeysDefaultsKey = "MemoWidgetImportedCalendarEventKeys"
    private let exportedKeysDefaultsKey = "MemoWidgetExportedMemoEventKeys"
    private var isAuthorized = false

    var onCalendarChanged: (() -> Void)?

    init() {
        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: eventStore,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.onCalendarChanged?()
            }
        }
    }

    func requestAccessIfNeeded() async -> Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        switch status {
        case .fullAccess, .authorized:
            isAuthorized = true
            return true
        case .notDetermined:
            do {
                let granted = try await eventStore.requestFullAccessToEvents()
                isAuthorized = granted
                return granted
            } catch {
                isAuthorized = false
                return false
            }
        default:
            isAuthorized = false
            return false
        }
    }

    /// Returns formatted `- [ ] ...` lines for upcoming events (today .. +14 days)
    /// that haven't been imported before, and marks them as imported.
    func fetchNewUpcomingChecklistLines(existingContent: String) async -> [String] {
        guard await requestAccessIfNeeded() else { return [] }

        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())
        guard let endDate = calendar.date(byAdding: .day, value: 14, to: startOfToday) else {
            return []
        }

        // Exclude subscription & birthday calendars (공휴일·생일 등 구독 캘린더 제외)
        let allowedCalendars = eventStore.calendars(for: .event).filter { cal in
            cal.type != .subscription && cal.type != .birthday
        }
        guard !allowedCalendars.isEmpty else { return [] }

        let predicate = eventStore.predicateForEvents(
            withStart: startOfToday,
            end: endDate,
            calendars: allowedCalendars
        )
        let events = eventStore.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }

        var importedKeys = loadKeys(forKey: importedKeysDefaultsKey)
        var newLines: [String] = []
        var didUpdateKeys = false

        for event in events {
            let key = eventUniqueKey(event)
            if importedKeys.contains(key) {
                continue
            }

            let line = formatEventAsChecklistLine(event, calendar: calendar)
            let strippedBody = line.replacingOccurrences(of: "- [ ] ", with: "")

            // Also avoid duplicating if the exact text is already in the file
            if existingContent.contains(strippedBody) {
                importedKeys.insert(key)
                didUpdateKeys = true
                continue
            }

            newLines.append(line)
            importedKeys.insert(key)
            didUpdateKeys = true
        }

        if didUpdateKeys {
            saveKeys(importedKeys, forKey: importedKeysDefaultsKey)
        }

        return newLines
    }

    /// Scans unchecked `- [ ] <title> - <day>일 [<hour>시 [<minute>분]]` lines in the memo
    /// and creates corresponding events in the default macOS Calendar if not already present.
    func exportChecklistEventsToCalendar(from content: String) async {
        guard await requestAccessIfNeeded() else { return }
        guard let targetCalendar = eventStore.defaultCalendarForNewEvents else { return }

        let pattern = #"^[\t ]*- \[ \] (.+?)\s*-\s*(\d{1,2})일(?:\s+(\d{1,2})시(?:\s*(\d{1,2})분)?)?\s*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return }

        let cal = Calendar.current
        let now = Date()
        let todayComponents = cal.dateComponents([.year, .month, .day], from: now)
        guard let todayDay = todayComponents.day else { return }

        var importedKeys = loadKeys(forKey: importedKeysDefaultsKey)
        var exportedKeys = loadKeys(forKey: exportedKeysDefaultsKey)
        var didUpdateImported = false
        var didUpdateExported = false

        for line in content.components(separatedBy: "\n") {
            let nsLine = line as NSString
            guard let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: nsLine.length)) else {
                continue
            }

            let title = nsLine.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }

            guard let day = Int(nsLine.substring(with: match.range(at: 2))), (1...31).contains(day) else {
                continue
            }

            let hasHour = match.range(at: 3).location != NSNotFound
            let hour = hasHour ? Int(nsLine.substring(with: match.range(at: 3))) : nil
            if let hour, !(0...23).contains(hour) { continue }

            let hasMinute = match.range(at: 4).location != NSNotFound
            let minute = hasMinute ? (Int(nsLine.substring(with: match.range(at: 4))) ?? 0) : 0
            if !(0...59).contains(minute) { continue }

            var baseMonthDate = cal.startOfDay(for: now)
            if day < todayDay, let nextMonth = cal.date(byAdding: .month, value: 1, to: baseMonthDate) {
                baseMonthDate = nextMonth
            }
            var targetComps = cal.dateComponents([.year, .month], from: baseMonthDate)
            targetComps.day = day
            targetComps.hour = hour ?? 0
            targetComps.minute = minute
            targetComps.second = 0

            guard let startDate = cal.date(from: targetComps) else { continue }
            let isAllDay = (hour == nil)
            let exportKey = "\(title)|\(Int(startDate.timeIntervalSince1970))|\(isAllDay)"

            if exportedKeys.contains(exportKey) {
                continue
            }

            let dayStart = cal.startOfDay(for: startDate)
            guard let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart) else { continue }
            let existingPredicate = eventStore.predicateForEvents(withStart: dayStart, end: dayEnd, calendars: nil)
            let alreadyInCalendar = eventStore.events(matching: existingPredicate).contains { ev in
                (ev.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines) == title
            }

            if alreadyInCalendar {
                exportedKeys.insert(exportKey)
                didUpdateExported = true
                continue
            }

            let newEvent = EKEvent(eventStore: eventStore)
            newEvent.title = title
            newEvent.calendar = targetCalendar
            newEvent.startDate = startDate
            if isAllDay {
                newEvent.isAllDay = true
                newEvent.endDate = startDate
            } else {
                newEvent.isAllDay = false
                newEvent.endDate = cal.date(byAdding: .hour, value: 1, to: startDate) ?? startDate.addingTimeInterval(3600)
            }

            do {
                try eventStore.save(newEvent, span: .thisEvent, commit: true)
                exportedKeys.insert(exportKey)
                didUpdateExported = true

                importedKeys.insert(eventUniqueKey(newEvent))
                didUpdateImported = true
            } catch {
                // Ignore save errors
            }
        }

        if didUpdateImported {
            saveKeys(importedKeys, forKey: importedKeysDefaultsKey)
        }
        if didUpdateExported {
            saveKeys(exportedKeys, forKey: exportedKeysDefaultsKey)
        }
    }

    private func eventUniqueKey(_ event: EKEvent) -> String {
        let id = event.eventIdentifier ?? event.title ?? "unknown"
        let ts = Int(event.startDate.timeIntervalSince1970)
        return "\(id)|\(ts)"
    }

    private func formatEventAsChecklistLine(_ event: EKEvent, calendar: Calendar) -> String {
        let title = (event.title ?? "일정").trimmingCharacters(in: .whitespacesAndNewlines)
        let day = calendar.component(.day, from: event.startDate)

        if event.isAllDay {
            return "- [ ] \(title) - \(day)일 종일"
        }

        let hour = calendar.component(.hour, from: event.startDate)
        let minute = calendar.component(.minute, from: event.startDate)

        if minute == 0 {
            return "- [ ] \(title) - \(day)일 \(hour)시"
        } else {
            return "- [ ] \(title) - \(day)일 \(hour)시 \(minute)분"
        }
    }

    private func loadKeys(forKey key: String) -> Set<String> {
        let array = UserDefaults.standard.stringArray(forKey: key) ?? []
        return Set(array)
    }

    private func saveKeys(_ keys: Set<String>, forKey key: String) {
        // Keep only the most recent 500 keys to prevent unbounded growth
        let trimmed = Array(keys.suffix(500))
        UserDefaults.standard.set(trimmed, forKey: key)
    }
}
