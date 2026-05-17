import Foundation
import SQLite3
import Observation
import Contacts
import AppKit

enum ContactsAccessState: String {
    case notDetermined
    case authorized
    case limited
    case denied
    case restricted
    case unknown

    var canReadContacts: Bool {
        self == .authorized || self == .limited
    }

    var label: String {
        switch self {
        case .notDetermined: return "Contacts access not requested"
        case .authorized: return "Full Contacts access"
        case .limited: return "Limited Contacts access"
        case .denied: return "Contacts access denied"
        case .restricted: return "Contacts access restricted"
        case .unknown: return "Contacts access unknown"
        }
    }
}

struct UnreadThread: Identifiable, Hashable {
    let id: String
    let chatIdentifier: String
    let displayName: String
    let lastMessage: String
    let lastMessageDate: Date
    var daysAgo: Int {
        Calendar.current.dateComponents([.day], from: lastMessageDate, to: Date()).day ?? 0
    }
    var urgencyColor: String {
        switch daysAgo {
        case 0...2: return "yellow"
        case 3...7: return "orange"
        default: return "red"
        }
    }
}

@Observable
class MessageReader {
    var unreadThreads: [UnreadThread] = []
    var isLoading = false
    var errorMessage: String?

    private let checkedOffThreadsKey = "checked_off_threads"
    private let legacyCheckedOffThreadIDsKey = "checked_off_thread_ids"
    private var contactsByDigits: [String: String] = [:]
    private var contactsByEmail: [String: String] = [:]
    var loadedContactCount: Int = 0
    var contactsWarning: String?
    var contactsAccessState: ContactsAccessState = .notDetermined
    private var contactsAccessError: String?

    func load() {
        isLoading = true
        errorMessage = nil
        contactsWarning = nil
        contactsAccessError = nil
        requestContactsAccess { state, accessError in
            DispatchQueue.global(qos: .userInitiated).async {
                var indexingError: String?
                if state.canReadContacts {
                    indexingError = self.buildContactIndex()
                } else {
                    self.clearContactIndex()
                }
                let threads = self.fetchUnansweredThreads()
                DispatchQueue.main.async {
                    self.unreadThreads = threads
                    self.contactsAccessState = state
                    self.contactsAccessError = accessError
                    if let accessError {
                        self.contactsWarning = accessError
                    } else if let indexingError {
                        self.contactsWarning = indexingError
                    } else if state == .notDetermined {
                        self.contactsWarning = "Contacts access has not been requested yet."
                    } else if state == .denied {
                        self.contactsWarning = "Contacts access denied. Names can't be resolved until you enable access in System Settings."
                    } else if state == .restricted {
                        self.contactsWarning = "Contacts access is restricted on this Mac. Names can't be resolved."
                    } else if state == .limited {
                        self.contactsWarning = "Limited Contacts access. Shared contacts will show names; others will use phone numbers or emails."
                    } else if self.loadedContactCount == 0 {
                        self.contactsWarning = "No contacts loaded. Check Contacts access in System Settings."
                    } else {
                        self.contactsWarning = nil
                    }
                    self.isLoading = false
                }
            }
        }
    }

    func requestContactsAccessAndReload() {
        requestContactsAccess { _, accessError in
            DispatchQueue.main.async {
                self.contactsAccessError = accessError
                self.load()
            }
        }
    }

    func checkOff(_ thread: UnreadThread) {
        var threads = checkedOffThreads
        let timestamp = thread.lastMessageDate.timeIntervalSince1970
        threads[thread.id] = timestamp
        threads[thread.chatIdentifier] = timestamp
        saveCheckedOffThreads(threads)
        unreadThreads.removeAll { $0.id == thread.id }
    }

    private var checkedOffThreads: [String: TimeInterval] {
        if let threads = UserDefaults.standard.dictionary(forKey: checkedOffThreadsKey) as? [String: TimeInterval] {
            return threads
        }

        // Older builds stored only chat IDs, which hid conversations forever.
        // Treat those as very old checkoffs so new messages can surface again.
        let legacyIDs = UserDefaults.standard.stringArray(forKey: legacyCheckedOffThreadIDsKey) ?? []
        return Dictionary(uniqueKeysWithValues: legacyIDs.map { ($0, Date.distantPast.timeIntervalSince1970) })
    }

    private func saveCheckedOffThreads(_ threads: [String: TimeInterval]) {
        UserDefaults.standard.set(threads, forKey: checkedOffThreadsKey)
    }

    private func requestContactsAccess(then completion: @escaping (ContactsAccessState, String?) -> Void) {
        let store = CNContactStore()
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized:
            completion(.authorized, nil)
        case .limited:
            completion(.limited, nil)
        case .notDetermined:
            store.requestAccess(for: .contacts) { granted, error in
                let state = Self.currentContactsAccessState()
                let resolvedState: ContactsAccessState = granted ? state : (state == .restricted ? .restricted : .denied)
                let message = error.map { "Could not request Contacts access: \($0.localizedDescription)" }
                completion(resolvedState, message)
            }
        case .denied:
            completion(.denied, nil)
        case .restricted:
            completion(.restricted, nil)
        @unknown default:
            completion(.unknown, nil)
        }
    }

    private static func currentContactsAccessState() -> ContactsAccessState {
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized:
            return .authorized
        case .limited:
            return .limited
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        case .restricted:
            return .restricted
        @unknown default:
            return .unknown
        }
    }

    private func clearContactIndex() {
        contactsByDigits.removeAll()
        contactsByEmail.removeAll()
        loadedContactCount = 0
    }

    var canRequestContactsAccess: Bool {
        contactsAccessState == .notDetermined
    }

    var canOpenContactsSettings: Bool {
        contactsAccessState == .denied || contactsAccessState == .restricted || contactsAccessState == .limited
    }

    var contactsStatusText: String {
        if contactsAccessState.canReadContacts {
            return "\(contactsAccessState.label) · \(loadedContactCount) loaded"
        }
        return contactsAccessState.label
    }

    static func openContactsSettings() {
        if let contactsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Contacts") {
            NSWorkspace.shared.open(contactsURL)
            return
        }

        if let addressBookURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AddressBook") {
            NSWorkspace.shared.open(addressBookURL)
            return
        }

        if let privacyURL = URL(string: "x-apple.systempreferences:com.apple.preference.security") {
            NSWorkspace.shared.open(privacyURL)
        }
    }

    // Strip everything but digits.
    private func digitsOnly(_ s: String) -> String {
        s.unicodeScalars.filter { CharacterSet.decimalDigits.contains($0) }.map { String($0) }.joined()
    }

    // Walk every contact once and build two lookup maps:
    //   - phone digits (last 10, last 7) → name
    //   - lowercased email → name
    // This is what makes "+15551234567" match a contact saved as "(555) 123-4567".
    private func buildContactIndex() -> String? {
        clearContactIndex()
        guard Self.currentContactsAccessState().canReadContacts else { return nil }

        let store = CNContactStore()
        let keys: [CNKeyDescriptor] = [
            CNContactGivenNameKey as CNKeyDescriptor,
            CNContactFamilyNameKey as CNKeyDescriptor,
            CNContactOrganizationNameKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor,
            CNContactEmailAddressesKey as CNKeyDescriptor,
        ]
        let request = CNContactFetchRequest(keysToFetch: keys)
        request.unifyResults = true

        do {
            try store.enumerateContacts(with: request) { contact, _ in
                self.loadedContactCount += 1
                let name = self.displayName(for: contact)
                guard !name.isEmpty else { return }

                for phone in contact.phoneNumbers {
                    let digits = self.digitsOnly(phone.value.stringValue)
                    if digits.count >= 10 {
                        let last10 = String(digits.suffix(10))
                        if self.contactsByDigits[last10] == nil { self.contactsByDigits[last10] = name }
                    }
                    if digits.count >= 7 {
                        let last7 = String(digits.suffix(7))
                        if self.contactsByDigits[last7] == nil { self.contactsByDigits[last7] = name }
                    }
                    if !digits.isEmpty, self.contactsByDigits[digits] == nil {
                        self.contactsByDigits[digits] = name
                    }
                }

                for email in contact.emailAddresses {
                    let key = (email.value as String).lowercased()
                    if self.contactsByEmail[key] == nil { self.contactsByEmail[key] = name }
                }
            }
            return nil
        } catch {
            clearContactIndex()
            return "Could not load Contacts: \(error.localizedDescription)"
        }
    }

    private func displayName(for contact: CNContact) -> String {
        let full = "\(contact.givenName) \(contact.familyName)".trimmingCharacters(in: .whitespaces)
        if !full.isEmpty { return full }
        return contact.organizationName.trimmingCharacters(in: .whitespaces)
    }

    private func lookupContactName(for identifier: String) -> String? {
        if identifier.contains("@") {
            return contactsByEmail[identifier.lowercased()]
        }

        let digits = digitsOnly(identifier)
        if digits.isEmpty { return nil }

        if digits.count >= 10, let hit = contactsByDigits[String(digits.suffix(10))] { return hit }
        if digits.count >= 7, let hit = contactsByDigits[String(digits.suffix(7))] { return hit }
        return contactsByDigits[digits]
    }

    private func resolvedDisplayName(chatIdentifier: String, databaseName: String, participantHandles: [String]) -> String {
        let contactNames = participantHandles.compactMap { lookupContactName(for: $0) }.deduplicated()
        if !contactNames.isEmpty {
            return contactNames.joined(separator: ", ")
        }

        if let chatName = cleanFallbackName(databaseName) {
            return chatName
        }

        let handleFallbacks = participantHandles.compactMap { cleanFallbackName($0) }.deduplicated()
        if !handleFallbacks.isEmpty {
            return handleFallbacks.joined(separator: ", ")
        }

        return chatIdentifier
    }

    private func hasKnownContact(chatIdentifier: String, participantHandles: [String]) -> Bool {
        let identifiers = participantHandles.isEmpty ? [chatIdentifier] : participantHandles
        return identifiers.contains { lookupContactName(for: $0) != nil }
    }

    private func cleanFallbackName(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return trimmed
    }

    private func participantHandles(for chatRowID: Int64, in db: OpaquePointer?) -> [String] {
        let sql = """
        SELECT DISTINCT h.id
        FROM chat_handle_join chj
        JOIN handle h ON chj.handle_id = h.rowid
        WHERE chj.chat_id = ?
          AND h.id IS NOT NULL
          AND length(trim(h.id)) > 0
        ORDER BY h.id
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_int64(stmt, 1, chatRowID)

        var handles: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let raw = sqlite3_column_text(stmt, 0) {
                handles.append(String(cString: raw))
            }
        }
        return handles
    }

    private func messageDate(from rawDate: Int64) -> Date {
        let appleEpoch: TimeInterval = 978307200
        let value = Double(rawDate)
        let seconds = rawDate > 10_000_000_000 ? value / 1_000_000_000.0 : value
        return Date(timeIntervalSince1970: appleEpoch + seconds)
    }

    private func messageText(from stmt: OpaquePointer?) -> String? {
        if let rawText = sqlite3_column_text(stmt, 3) {
            let text = String(cString: rawText).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return text }
        }

        if let attributedText = attributedMessageText(from: stmt, column: 4) {
            return attributedText
        }

        if sqlite3_column_int(stmt, 6) != 0 {
            return "Attachment"
        }

        return nil
    }

    private func attributedMessageText(from stmt: OpaquePointer?, column: Int32) -> String? {
        guard let bytes = sqlite3_column_blob(stmt, column) else { return nil }

        let length = Int(sqlite3_column_bytes(stmt, column))
        guard length > 0 else { return nil }

        let data = Data(bytes: bytes, count: length)
        let classes: [AnyClass] = [
            NSAttributedString.self,
            NSMutableAttributedString.self,
            NSString.self,
            NSDictionary.self,
            NSArray.self,
            NSNumber.self,
            NSData.self,
            NSURL.self,
            NSColor.self,
            NSFont.self,
            NSParagraphStyle.self,
            NSMutableParagraphStyle.self,
        ]
        guard let attributedString = try? NSKeyedUnarchiver.unarchivedObject(ofClasses: classes, from: data) as? NSAttributedString else {
            return nil
        }

        let text = attributedString.string.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private func fetchUnansweredThreads() -> [UnreadThread] {
        let dbPath = "\(NSHomeDirectory())/Library/Messages/chat.db"
        var db: OpaquePointer?
        let checkedOffThreads = checkedOffThreads

        guard sqlite3_open_v2(dbPath, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            DispatchQueue.main.async { self.errorMessage = "Could not open iMessage database. Make sure this app has Full Disk Access in System Settings → Privacy & Security." }
            return []
        }
        defer { sqlite3_close(db) }

        let sql = """
        WITH ranked AS (
          SELECT
            c.rowid AS chat_id,
            c.chat_identifier,
            COALESCE(NULLIF(c.display_name, ''), c.chat_identifier) AS display_name,
            m.text,
            m.attributedBody,
            m.is_from_me,
            m.date,
            m.cache_has_attachments,
            ROW_NUMBER() OVER (PARTITION BY c.rowid ORDER BY m.date DESC) AS rn
          FROM chat c
          JOIN chat_message_join cmj ON c.rowid = cmj.chat_id
          JOIN message m ON cmj.message_id = m.rowid
          WHERE m.date > (strftime('%s','now') - strftime('%s','2001-01-01') - 90*86400) * 1000000000
        )
        SELECT chat_id, chat_identifier, display_name, text, attributedBody, is_from_me, cache_has_attachments, date
        FROM ranked
        WHERE rn = 1
          AND is_from_me = 0
          AND length(chat_identifier) > 6
        ORDER BY date ASC
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        var results: [UnreadThread] = []

        while sqlite3_step(stmt) == SQLITE_ROW {
            let chatRowID = sqlite3_column_int64(stmt, 0)
            let threadID = String(chatRowID)
            let chatId = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
            let dbName = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
            let text = messageText(from: stmt) ?? "Message"
            let rawDate = sqlite3_column_int64(stmt, 7)
            let date = messageDate(from: rawDate)
            let checkedOffDate = max(checkedOffThreads[threadID] ?? 0, checkedOffThreads[chatId] ?? 0)
            if checkedOffDate >= date.timeIntervalSince1970 {
                continue
            }

            let handles = participantHandles(for: chatRowID, in: db)
            guard hasKnownContact(chatIdentifier: chatId, participantHandles: handles) else { continue }

            let spamKeywords = ["verification code", "verify", "unsubscribe", "bill is paid", "free msg", "opt out", "reply stop"]
            let lowerText = text.lowercased()
            let isSpam = spamKeywords.contains(where: { lowerText.contains($0) })
                || (chatId.count < 7 && !chatId.contains("+"))

            if !isSpam {
                let resolvedName = resolvedDisplayName(chatIdentifier: chatId, databaseName: dbName, participantHandles: handles)
                results.append(UnreadThread(
                    id: threadID,
                    chatIdentifier: chatId,
                    displayName: resolvedName,
                    lastMessage: text,
                    lastMessageDate: date
                ))
            }
        }

        return results
    }
}

private extension Array where Element: Hashable {
    func deduplicated() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
