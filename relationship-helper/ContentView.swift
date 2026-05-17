import AppKit
import SwiftUI

struct ContentView: View {
    @State private var reader: MessageReader
    @State private var store: CheckInStore
    @State private var selectedTab = 0
    @State private var selectedThread: UnreadThread?
    @State private var selectedPerson: CheckInPerson?

    init(reader: MessageReader = MessageReader(), store: CheckInStore = CheckInStore()) {
        _reader = State(initialValue: reader)
        _store = State(initialValue: store)
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            TodayDashboardView(
                reader: reader,
                store: store,
                openThread: { thread in
                    selectedThread = thread
                    selectedTab = 1
                },
                openPerson: { person in
                    selectedPerson = person
                    selectedTab = 2
                }
            )
            .tabItem { Label("Today", systemImage: "sun.max") }
            .tag(0)

            NeedsReplyView(reader: reader, selected: $selectedThread)
                .tabItem { Label("Needs Reply", systemImage: "bubble.left.and.exclamationmark.bubble.right") }
                .tag(1)

            CheckInsView(store: store, composingFor: $selectedPerson)
                .tabItem { Label("Check-Ins", systemImage: "heart.circle") }
                .tag(2)
        }
        .frame(minWidth: 820, minHeight: 560)
        .background(AppTheme.background)
        .onAppear { reader.load() }
    }
}

enum AppTheme {
    private static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? dark : light
        })
    }

    static let background = LinearGradient(
        colors: [
            adaptive(
                light: NSColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1),
                dark: NSColor(red: 0.07, green: 0.08, blue: 0.10, alpha: 1)
            ),
            adaptive(
                light: NSColor(red: 0.93, green: 0.96, blue: 1.00, alpha: 1),
                dark: NSColor(red: 0.10, green: 0.12, blue: 0.16, alpha: 1)
            ),
            adaptive(
                light: NSColor(red: 0.97, green: 0.95, blue: 1.00, alpha: 1),
                dark: NSColor(red: 0.14, green: 0.10, blue: 0.18, alpha: 1)
            ),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let panel = adaptive(
        light: NSColor(red: 0.99, green: 0.99, blue: 1.00, alpha: 1),
        dark: NSColor(red: 0.13, green: 0.14, blue: 0.16, alpha: 1)
    )
    static let elevatedPanel = adaptive(
        light: NSColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
        dark: NSColor(red: 0.18, green: 0.19, blue: 0.22, alpha: 1)
    )
    static let sidebar = adaptive(
        light: NSColor(red: 0.94, green: 0.96, blue: 0.98, alpha: 1),
        dark: NSColor(red: 0.09, green: 0.10, blue: 0.12, alpha: 1)
    )
    static let divider = adaptive(
        light: NSColor.separatorColor,
        dark: NSColor(red: 0.30, green: 0.31, blue: 0.33, alpha: 1)
    )
    static let warm = adaptive(
        light: NSColor(red: 0.22, green: 0.45, blue: 0.92, alpha: 1),
        dark: NSColor(red: 0.35, green: 0.60, blue: 1.00, alpha: 1)
    )
    static let mint = adaptive(
        light: NSColor(red: 0.08, green: 0.58, blue: 0.70, alpha: 1),
        dark: NSColor(red: 0.28, green: 0.82, blue: 0.95, alpha: 1)
    )
    static let gold = adaptive(
        light: NSColor(red: 0.64, green: 0.38, blue: 0.88, alpha: 1),
        dark: NSColor(red: 0.88, green: 0.55, blue: 1.00, alpha: 1)
    )
}

struct MetricPill: View {
    let value: String
    let label: String
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundColor(color)
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(AppTheme.elevatedPanel)
        .overlay {
            Capsule()
                .stroke(color.opacity(0.35), lineWidth: 1)
        }
        .clipShape(Capsule())
    }
}

struct InitialBadge: View {
    let name: String
    let color: Color

    var body: some View {
        Text(String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1)).uppercased())
            .font(.headline.weight(.bold))
            .foregroundColor(.white)
            .frame(width: 36, height: 36)
            .background(color.gradient)
            .clipShape(Circle())
    }
}

// MARK: - Today Tab

struct TodayDashboardView: View {
    var reader: MessageReader
    var store: CheckInStore
    let openThread: (UnreadThread) -> Void
    let openPerson: (CheckInPerson) -> Void

    var oldestThread: UnreadThread? {
        reader.unreadThreads.sorted { $0.lastMessageDate < $1.lastMessageDate }.first
    }

    var duePeople: [CheckInPerson] {
        store.people
            .filter(\.isDue)
            .sorted { duePriority($0) > duePriority($1) }
    }

    var nextPerson: CheckInPerson? { duePeople.first }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                blockers
                nextUp
                dashboardSections
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(AppTheme.background)
    }

    var header: some View {
        HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 7) {
                Label("Today", systemImage: "sparkles")
                    .font(.largeTitle.bold())
                    .foregroundColor(AppTheme.warm)
                Text("Start with the one conversation that deserves attention most.")
                    .foregroundColor(.secondary)
            }

            Spacer()

            HStack(spacing: 10) {
                MetricPill(value: "\(reader.unreadThreads.count)", label: "waiting", color: AppTheme.warm)
                MetricPill(value: "\(duePeople.count)", label: "due", color: AppTheme.mint)
            }
        }
    }

    @ViewBuilder
    var blockers: some View {
        if reader.isLoading || reader.errorMessage != nil || reader.contactsWarning != nil {
            VStack(alignment: .leading, spacing: 8) {
                if reader.isLoading {
                    Label("Reading Messages…", systemImage: "arrow.triangle.2.circlepath")
                        .foregroundColor(.secondary)
                }

                if let error = reader.errorMessage {
                    Label(error, systemImage: "lock.fill")
                        .foregroundColor(.orange)
                }

                if let warning = reader.contactsWarning {
                    Label(warning, systemImage: "person.crop.circle.badge.exclamationmark")
                        .foregroundColor(.secondary)
                }
            }
            .font(.callout)
        }
    }

    @ViewBuilder
    var nextUp: some View {
        if let thread = oldestThread {
            NextActionPanel(
                title: thread.displayName,
                reason: "Oldest unanswered message · \(thread.daysAgo)d ago",
                detail: thread.lastMessage,
                actionTitle: "Review",
                systemImage: "arrow.right"
            ) {
                openThread(thread)
            }
        } else if let person = nextPerson {
            NextActionPanel(
                title: person.name,
                reason: person.lastCheckIn == nil ? "Never reached out" : "Check-in overdue",
                detail: person.statusLabel,
                actionTitle: "Check In",
                systemImage: "arrow.right"
            ) {
                openPerson(person)
            }
        } else {
            CalmEmptyState(
                systemImage: "checkmark.seal.fill",
                title: "Nothing needs attention right now",
                message: "No unanswered messages or overdue check-ins."
            )
        }
    }

    var dashboardSections: some View {
        HStack(alignment: .top, spacing: 28) {
            DashboardListSection(
                title: "Waiting on you",
                emptyText: "No unanswered messages",
                items: Array(reader.unreadThreads.prefix(5)),
                row: { thread in
                    DashboardThreadRow(thread: thread) {
                        openThread(thread)
                    }
                }
            )

            DashboardListSection(
                title: "Due check-ins",
                emptyText: "No due check-ins",
                items: Array(duePeople.prefix(5)),
                row: { person in
                    DashboardPersonRow(person: person) {
                        openPerson(person)
                    }
                }
            )
        }
    }

    func duePriority(_ person: CheckInPerson) -> Int {
        guard person.lastCheckIn != nil else { return Int.max }
        return person.daysSince - person.intervalDays
    }
}

struct NextActionPanel: View {
    let title: String
    let reason: String
    let detail: String
    let actionTitle: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Next up", systemImage: "target")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                    .textCase(.uppercase)
                Spacer()
                Image(systemName: "arrow.up.message.fill")
                    .foregroundColor(AppTheme.warm)
            }

            Text(title)
                .font(.title.bold())
            Text(reason)
                .font(.callout)
                .foregroundColor(.secondary)
            Text(detail)
                .lineLimit(3)
                .foregroundColor(.primary)

            Button(action: action) {
                Label(actionTitle, systemImage: systemImage)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(AppTheme.elevatedPanel)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(AppTheme.warm.gradient)
                        .frame(width: 5)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(AppTheme.warm.opacity(0.18), lineWidth: 1)
                }
        )
        .shadow(color: AppTheme.warm.opacity(0.18), radius: 22, x: 0, y: 10)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

struct DashboardListSection<Item, RowContent: View>: View {
    let title: String
    let emptyText: String
    let items: [Item]
    @ViewBuilder let row: (Item) -> RowContent

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)

            if items.isEmpty {
                Text(emptyText)
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                        row(item)
                        if index < items.count - 1 {
                            AppTheme.divider.frame(height: 1)
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(AppTheme.panel)
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(AppTheme.divider.opacity(0.8), lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DashboardThreadRow: View {
    let thread: UnreadThread
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                InitialBadge(name: thread.displayName, color: AppTheme.warm)
                VStack(alignment: .leading, spacing: 3) {
                    Text(thread.displayName)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    Text(thread.lastMessage)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                AgeBadge(days: thread.daysAgo, color: AppTheme.warm)
            }
            .contentShape(Rectangle())
            .padding(.vertical, 9)
        }
        .buttonStyle(.plain)
    }
}

struct DashboardPersonRow: View {
    let person: CheckInPerson
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                InitialBadge(name: person.name, color: AppTheme.mint)
                VStack(alignment: .leading, spacing: 3) {
                    Text(person.name)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    Text(person.statusLabel)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Text("Due")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(AppTheme.gold)
            }
            .contentShape(Rectangle())
            .padding(.vertical, 9)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Needs Reply Tab

struct NeedsReplyView: View {
    var reader: MessageReader
    @Binding var selected: UnreadThread?

    var body: some View {
        HSplitView {
            threadList
            if let thread = selected {
                composePanel(thread: thread)
            } else {
                emptyState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.background)
    }

    var threadList: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Waiting on you")
                        .font(.headline)
                    Text("\(reader.unreadThreads.count) conversation\(reader.unreadThreads.count == 1 ? "" : "s")")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button { reader.load() } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.plain)
                .help("Refresh")
            }
            .padding([.horizontal, .top])
            .padding(.bottom, 8)

            contactsStatusBanner

            if reader.isLoading {
                Spacer()
                ProgressView("Reading messages…")
                Spacer()
            } else if let err = reader.errorMessage {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "lock.fill").font(.largeTitle).foregroundColor(.orange)
                    Text(err).multilineTextAlignment(.center).font(.callout)
                }
                .padding()
                Spacer()
            } else if reader.unreadThreads.isEmpty {
                Spacer()
                CalmEmptyState(
                    systemImage: "checkmark.bubble.fill",
                    title: "You're all caught up",
                    message: "No unanswered messages in the last 90 days."
                )
                Spacer()
            } else {
                List(reader.unreadThreads, selection: $selected) { thread in
                    ThreadRow(thread: thread)
                        .tag(thread)
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
            }
        }
        .frame(minWidth: 320, idealWidth: 360, maxWidth: 420, maxHeight: .infinity, alignment: .top)
        .background(AppTheme.sidebar)
    }

    var contactsStatusBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: reader.contactsAccessState.canReadContacts ? "person.crop.circle.badge.checkmark" : "person.crop.circle.badge.exclamationmark")
                    .foregroundColor(reader.contactsAccessState.canReadContacts ? .green : .orange)
                Text(reader.contactsStatusText)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }

            if let warning = reader.contactsWarning {
                Text(warning)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(3)
            }

            HStack(spacing: 8) {
                if reader.canRequestContactsAccess {
                    Button("Allow Contacts") {
                        reader.requestContactsAccessAndReload()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }

                if reader.canOpenContactsSettings {
                    Button("Open Settings") {
                        MessageReader.openContactsSettings()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 6)
    }

    func composePanel(thread: UnreadThread) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center, spacing: 14) {
                    InitialBadge(name: thread.displayName, color: AppTheme.warm)
                        .scaleEffect(1.25)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(thread.displayName)
                            .font(.title.bold())
                        Text(thread.chatIdentifier)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    AgeBadge(days: thread.daysAgo, color: AppTheme.warm)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Label("Latest incoming message", systemImage: "quote.bubble.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.secondary)
                    Text(thread.lastMessage)
                        .font(.title3)
                        .lineSpacing(3)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.elevatedPanel)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                VStack(alignment: .leading, spacing: 10) {
                    MessageCodexPanel()
                }

                HStack {
                    Button {
                        MessageSender.openConversation(with: thread.chatIdentifier)
                    } label: {
                        Label("Open in Messages", systemImage: "message.fill")
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        withAnimation {
                            reader.checkOff(thread)
                            selected = nil
                        }
                    } label: {
                        Label("Check Off", systemImage: "checkmark.circle")
                    }
                    .buttonStyle(.bordered)
                    .help("Hide this conversation until a newer message arrives")

                    Spacer()
                }
            }
            .padding(28)
        }
        .background(AppTheme.background)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    var emptyState: some View {
        CalmEmptyState(
            systemImage: "bubble.left.and.text.bubble.right.fill",
            title: "Pick a conversation",
            message: "Review the latest message, open it in Messages, or check it off."
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.background)
    }
}

struct ThreadRow: View {
    let thread: UnreadThread

    var urgencyColor: Color {
        switch thread.daysAgo {
        case 0...2: return .yellow
        case 3...7: return .orange
        default: return .red
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            InitialBadge(name: thread.displayName, color: urgencyColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(thread.displayName)
                    .font(.headline)
                    .lineLimit(1)
                Text(thread.lastMessage)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            AgeBadge(days: thread.daysAgo, color: urgencyColor)
        }
        .padding(.vertical, 4)
    }
}

struct AgeBadge: View {
    let days: Int
    let color: Color

    var body: some View {
        Text(days == 0 ? "Today" : "\(days)d")
            .font(.caption2.weight(.bold))
            .foregroundColor(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.12))
            .clipShape(Capsule())
    }
}

struct IntentChip: View {
    let title: String
    let systemImage: String
    let color: Color

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .foregroundColor(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(color.opacity(0.12))
            .clipShape(Capsule())
    }
}

struct MessageCodexPanel: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Message Codex", systemImage: "wand.and.sparkles")
                    .font(.headline)
                Spacer()
                Circle()
                    .fill(AppTheme.gold.opacity(0.55))
                    .frame(width: 10, height: 10)
            }

            Text("ChatGPT-assisted responses will live here. For now, use this screen to triage the conversation, open the thread in Messages, and check it off when it no longer needs attention.")
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                IntentChip(title: "Warm", systemImage: "heart.fill", color: AppTheme.warm)
                IntentChip(title: "Quick", systemImage: "bolt.fill", color: AppTheme.gold)
                IntentChip(title: "Thoughtful", systemImage: "sparkles", color: AppTheme.mint)
            }
        }
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: 22)
                .fill(AppTheme.panel)
                .shadow(color: AppTheme.mint.opacity(0.28), radius: 16, x: -18, y: 12)
                .shadow(color: AppTheme.gold.opacity(0.25), radius: 16, x: 18, y: -10)
                .shadow(color: AppTheme.warm.opacity(0.22), radius: 20, x: 0, y: 0)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .stroke(
                    LinearGradient(
                        colors: [
                            AppTheme.mint.opacity(0.85),
                            AppTheme.warm.opacity(0.45),
                            AppTheme.gold.opacity(0.85),
                        ],
                        startPoint: .bottomLeading,
                        endPoint: .topTrailing
                    ),
                    lineWidth: 1.4
                )
        }
    }
}

struct CalmEmptyState: View {
    let systemImage: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 38))
                .foregroundStyle(AppTheme.mint.gradient)
            Text(title)
                .font(.headline)
            Text(message)
                .font(.callout)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
    }
}

// MARK: - Check-Ins Tab

struct CheckInsView: View {
    var store: CheckInStore
    @Binding var composingFor: CheckInPerson?
    @State private var showAdd = false
    @State private var newName = ""
    @State private var newPhone = ""
    @State private var newInterval = 7
    @State private var draftMessage = ""
    @State private var sendError: String?

    var sortedPeople: [CheckInPerson] {
        store.people.sorted {
            let a = $0.lastCheckIn.map { Calendar.current.dateComponents([.day], from: $0, to: Date()).day ?? 0 } ?? Int.max
            let b = $1.lastCheckIn.map { Calendar.current.dateComponents([.day], from: $0, to: Date()).day ?? 0 } ?? Int.max
            return a > b
        }
    }

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                HStack {
                    Text("People to check in with")
                        .font(.headline)
                    Spacer()
                    Button { showAdd = true } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.plain)
                }
                .padding([.horizontal, .top])
                .padding(.bottom, 8)

                List {
                    ForEach(sortedPeople) { person in
                        CheckInRow(person: person)
                            .contentShape(Rectangle())
                            .onTapGesture { composingFor = person }
                        .swipeActions {
                            Button(role: .destructive) {
                                store.delete(person)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                    .onDelete { offsets in
                        for offset in offsets {
                            store.delete(sortedPeople[offset])
                        }
                    }
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
            }
            .frame(minWidth: 260, maxWidth: 320)
            .background(AppTheme.sidebar)

            if let person = composingFor {
                checkInCompose(person: person)
            } else {
                CalmEmptyState(
                    systemImage: "heart.text.square.fill",
                    title: "Select someone",
                    message: "Review their check-in cadence or mark a recent touchpoint."
                )
                .frame(maxWidth: .infinity)
                .background(AppTheme.background)
            }
        }
        .sheet(isPresented: $showAdd) {
            AddPersonSheet(name: $newName, phone: $newPhone, interval: $newInterval) {
                store.add(CheckInPerson(name: newName, phone: newPhone, intervalDays: newInterval, lastCheckIn: nil))
                newName = ""; newPhone = ""; newInterval = 7
                showAdd = false
            } onCancel: {
                newName = ""; newPhone = ""; newInterval = 7
                showAdd = false
            }
        }
    }

    func checkInCompose(person: CheckInPerson) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(person.name).font(.title2).bold()
                if !person.phone.isEmpty {
                    Text(person.phone).font(.caption).foregroundColor(.secondary)
                }
                Text(person.statusLabel).font(.callout).foregroundColor(.secondary)
            }

            Divider()

            Text("Your message:").font(.caption).foregroundColor(.secondary)

            if draftMessage.isEmpty {
                HStack(spacing: 8) {
                    ForEach(suggestions(for: person.name), id: \.self) { s in
                        Button(s) { draftMessage = s }
                            .buttonStyle(.bordered)
                            .font(.callout)
                    }
                }
            }

            TextEditor(text: $draftMessage)
                .font(.body)
                .padding(8)
                .background(AppTheme.elevatedPanel)
                .cornerRadius(10)
                .frame(minHeight: 100)

            HStack {
                if !person.phone.isEmpty {
                    Button("Send via Messages") {
                        guard !draftMessage.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                        if let error = MessageSender.send(to: person.phone, message: draftMessage) {
                            sendError = error
                            return
                        }
                        store.markCheckedIn(person)
                        draftMessage = ""
                        composingFor = nil
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(draftMessage.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                Button("Mark as checked in") {
                    store.markCheckedIn(person)
                    draftMessage = ""
                    composingFor = nil
                }
                .buttonStyle(.bordered)

                Spacer()

                Button("Cancel") {
                    draftMessage = ""
                    composingFor = nil
                }
                .buttonStyle(.plain)
                .foregroundColor(.secondary)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AppTheme.background)
        .alert("Message Not Sent", isPresented: Binding(
            get: { sendError != nil },
            set: { if !$0 { sendError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(sendError ?? "Messages could not send this message.")
        }
        .onChange(of: composingFor?.id) {
            draftMessage = ""
            sendError = nil
        }
    }

    func suggestions(for name: String) -> [String] {
        let first = name.components(separatedBy: " ").first ?? name
        return [
            "Hey \(first)! Thinking of you 💛",
            "Hi \(first)! How are you doing?",
            "Hey \(first)! Hope you're having a great week!"
        ]
    }
}

struct CheckInRow: View {
    let person: CheckInPerson

    var color: Color {
        if person.isDue { return .orange }
        return .green
    }

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(color).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(person.name).font(.headline)
                Text(person.statusLabel).font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            if person.isDue {
                Text("DUE").font(.caption2).bold().foregroundColor(.orange)
            }
        }
        .padding(.vertical, 4)
    }
}

struct AddPersonSheet: View {
    @Binding var name: String
    @Binding var phone: String
    @Binding var interval: Int
    let onSave: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add Person").font(.title2).bold()

            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)

            TextField("Phone number (optional, for sending)", text: $phone)
                .textFieldStyle(.roundedBorder)

            HStack {
                Text("Check in every")
                Stepper("\(interval) days", value: $interval, in: 1...90)
            }

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Add") { if !name.isEmpty { onSave() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(name.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 360)
    }
}

#Preview {
    ContentView()
}
