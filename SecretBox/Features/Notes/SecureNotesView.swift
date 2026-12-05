import SwiftUI
import SwiftData

public struct SecureNotesView: View {
    public let session: UnlockedVaultSession
    public let vaultVM: VaultSessionViewModel
    public let storeManager: StoreKitManager
    public let themeManager: ThemeManager
    public let l10n: LocalizationManager
    public let toastCenter: ToastBannerCenter
    public let onOpenPaywall: () -> Void

    @Environment(\.modelContext) private var modelContext

    @State private var searchQuery: String = ""
    @State private var selectedCategory: String?
    @State private var favoritesOnly: Bool = false
    @State private var editingNote: NoteEditorDraft?

    private var availableCategories: [String] {
        let cats = Set(
            vaultVM.notes
                .map { $0.payload.categoryName.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )
        return cats.sorted()
    }

    private var filteredNotes: [DecryptedSecureNote] {
        var list = vaultVM.notes
        if favoritesOnly {
            list = list.filter(\.isFavorite)
        }
        if let selectedCategory {
            list = list.filter { $0.payload.categoryName == selectedCategory }
        }
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            list = list.filter { note in
                note.payload.title.lowercased().contains(q)
                    || note.payload.bodyText.lowercased().contains(q)
                    || note.payload.categoryName.lowercased().contains(q)
                    || note.payload.checklist.contains { $0.text.lowercased().contains(q) }
            }
        }
        return list.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if !availableCategories.isEmpty || favoritesOnly {
                    categoryFilterBar
                }

                if filteredNotes.isEmpty {
                    Spacer()
                    emptyState
                    Spacer()
                } else {
                    notesList
                }
            }
            .padding(.bottom, 96)
            .navigationTitle(l10n.text(.notesTitle))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchQuery, prompt: l10n.text(.searchPlaceholder))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        favoritesOnly.toggle()
                    } label: {
                        Image(systemName: favoritesOnly ? "heart.fill" : "heart")
                            .foregroundStyle(favoritesOnly ? .pink : .secondary)
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        startNewNote()
                    } label: {
                        Image(systemName: "square.and.pencil")
                            .foregroundStyle(themeManager.activeTheme.primaryAccent)
                    }
                    .accessibilityLabel(l10n.text(.notesNewNote))
                    .accessibilityIdentifier("notes_create_button")
                }
            }
            .sheet(item: $editingNote) { draft in
                SecureNoteEditorSheet(
                    initialDraft: draft,
                    session: session,
                    vaultVM: vaultVM,
                    storeManager: storeManager,
                    themeManager: themeManager,
                    l10n: l10n,
                    toastCenter: toastCenter
                )
            }
        }
    }

    private var categoryFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    selectedCategory = nil
                } label: {
                    Text(l10n.text(.allItems))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(selectedCategory == nil ? .white : .primary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .background(
                            Capsule().fill(selectedCategory == nil ? themeManager.activeTheme.primaryAccent : Color.primary.opacity(0.08))
                        )
                }
                .buttonStyle(.plain)

                ForEach(availableCategories, id: \.self) { category in
                    Button {
                        selectedCategory = category
                    } label: {
                        Text(category)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(selectedCategory == category ? .white : .primary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7)
                            .background(
                                Capsule().fill(selectedCategory == category ? themeManager.activeTheme.primaryAccent : Color.primary.opacity(0.08))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
        }
    }

    private var notesList: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(filteredNotes) { note in
                    let accent = colorForTag(note.colorTag)
                    Button {
                        editingNote = NoteEditorDraft(from: note)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                if note.isPinned {
                                    Image(systemName: "pin.fill")
                                        .font(.caption)
                                        .foregroundStyle(accent)
                                }

                                Text(note.payload.title.isEmpty ? (l10n.isTurkish ? "Başlıksız Not" : "Untitled Note") : note.payload.title)
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                Spacer()

                                if note.isFavorite {
                                    Image(systemName: "heart.fill")
                                        .font(.caption)
                                        .foregroundStyle(.pink)
                                }
                            }

                            if !note.payload.categoryName.isEmpty {
                                Text(note.payload.categoryName.uppercased())
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(accent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(accent.opacity(0.16), in: Capsule())
                            }

                            if !note.payload.bodyText.isEmpty {
                                Text(note.payload.bodyText)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)
                            }

                            if !note.payload.checklist.isEmpty {
                                let doneCount = note.payload.checklist.filter(\.isCompleted).count
                                Label("\(doneCount)/\(note.payload.checklist.count)", systemImage: "checklist")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(accent)
                            }

                            Text(note.updatedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2)
                                .foregroundStyle(.secondary.opacity(0.8))
                        }
                        .padding(16)
                        .secretBoxGlassCard(cornerRadius: 20, accent: accent, prominence: 1.05)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            var payload = note.payload
                            _ = try? vaultVM.upsertNote(
                                existingID: note.id,
                                payload: payload,
                                isPinned: !note.isPinned,
                                isFavorite: note.isFavorite,
                                colorTag: note.colorTag,
                                session: session,
                                isPremium: storeManager.isPremiumUnlocked,
                                modelContext: modelContext,
                                localizedQuotaError: l10n.text(.quotaLimitReachedPrompt)
                            )
                            _ = payload.title
                        } label: {
                            Label(
                                note.isPinned ? (l10n.isTurkish ? "Sabitlemeyi Kaldır" : "Unpin") : l10n.text(.notesPinnedSection),
                                systemImage: note.isPinned ? "pin.slash" : "pin"
                            )
                        }

                        Button {
                            _ = try? vaultVM.upsertNote(
                                existingID: note.id,
                                payload: note.payload,
                                isPinned: note.isPinned,
                                isFavorite: !note.isFavorite,
                                colorTag: note.colorTag,
                                session: session,
                                isPremium: storeManager.isPremiumUnlocked,
                                modelContext: modelContext,
                                localizedQuotaError: l10n.text(.quotaLimitReachedPrompt)
                            )
                        } label: {
                            Label(l10n.text(.favorites), systemImage: note.isFavorite ? "heart.slash" : "heart")
                        }

                        Button(role: .destructive) {
                            try? vaultVM.deleteNote(noteID: note.id, session: session, modelContext: modelContext)
                        } label: {
                            Label(l10n.text(.delete), systemImage: "trash")
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.doc.fill")
                .font(.system(size: 52))
                .foregroundStyle(themeManager.activeTheme.primaryAccent)
            Text(l10n.text(.notesEmptyTitle))
                .font(.title3.weight(.bold))
            Text(l10n.text(.notesEmptySub))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)

            Button {
                startNewNote()
            } label: {
                Label(l10n.text(.notesNewNote), systemImage: "plus.circle.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 13)
                    .background(themeManager.activeTheme.primaryAccent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private func startNewNote() {
        guard VaultQuotaPolicy.canAddSecureNote(
            currentCount: vaultVM.notes.count,
            isPremium: storeManager.isPremiumUnlocked
        ) else {
            toastCenter.show(l10n.text(.quotaLimitReachedPrompt), kind: .warning, hapticsEnabled: themeManager.hapticsEnabled)
            onOpenPaywall()
            return
        }
        editingNote = NoteEditorDraft()
    }
}

public struct NoteEditorDraft: Identifiable {
    public let id: UUID
    public var existingRecordID: UUID?
    public var title: String
    public var categoryName: String
    public var bodyText: String
    public var checklist: [NoteChecklistItem]
    public var isPinned: Bool
    public var isFavorite: Bool
    public var colorTag: NoteColorTag
    public var createdAt: Date?
    public var updatedAt: Date?

    public init() {
        self.id = UUID()
        self.existingRecordID = nil
        self.title = ""
        self.categoryName = ""
        self.bodyText = ""
        self.checklist = []
        self.isPinned = false
        self.isFavorite = false
        self.colorTag = .electricViolet
        self.createdAt = nil
        self.updatedAt = nil
    }

    public init(from note: DecryptedSecureNote) {
        self.id = note.id
        self.existingRecordID = note.id
        self.title = note.payload.title
        self.categoryName = note.payload.categoryName
        self.bodyText = note.payload.bodyText
        self.checklist = note.payload.checklist
        self.isPinned = note.isPinned
        self.isFavorite = note.isFavorite
        self.colorTag = note.colorTag
        self.createdAt = note.createdAt
        self.updatedAt = note.updatedAt
    }
}

public struct SecureNoteEditorSheet: View {
    @State private var draft: NoteEditorDraft
    public let session: UnlockedVaultSession
    public let vaultVM: VaultSessionViewModel
    public let storeManager: StoreKitManager
    public let themeManager: ThemeManager
    public let l10n: LocalizationManager
    public let toastCenter: ToastBannerCenter

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var newChecklistItemText: String = ""
    @State private var autoSaveTask: Task<Void, Never>?
    @State private var lastAutoSaveStamp: Date?

    public init(
        initialDraft: NoteEditorDraft,
        session: UnlockedVaultSession,
        vaultVM: VaultSessionViewModel,
        storeManager: StoreKitManager,
        themeManager: ThemeManager,
        l10n: LocalizationManager,
        toastCenter: ToastBannerCenter
    ) {
        self._draft = State(initialValue: initialDraft)
        self.session = session
        self.vaultVM = vaultVM
        self.storeManager = storeManager
        self.themeManager = themeManager
        self.l10n = l10n
        self.toastCenter = toastCenter
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Color Accent Selector + Pin & Favorite Controls
                    HStack(spacing: 12) {
                        ForEach(NoteColorTag.allCases, id: \.self) { tag in
                            Circle()
                                .fill(colorForTag(tag))
                                .frame(width: 26, height: 26)
                                .overlay(
                                    Circle()
                                        .stroke(Color.white, lineWidth: draft.colorTag == tag ? 2.5 : 0)
                                )
                                .onTapGesture {
                                    draft.colorTag = tag
                                    scheduleAutoSave()
                                }
                        }

                        Spacer()

                        Button {
                            draft.isPinned.toggle()
                            scheduleAutoSave()
                        } label: {
                            Image(systemName: draft.isPinned ? "pin.fill" : "pin")
                                .foregroundStyle(draft.isPinned ? colorForTag(draft.colorTag) : .secondary)
                        }

                        Button {
                            draft.isFavorite.toggle()
                            scheduleAutoSave()
                        } label: {
                            Image(systemName: draft.isFavorite ? "heart.fill" : "heart")
                                .foregroundStyle(draft.isFavorite ? .pink : .secondary)
                        }
                    }

                    TextField(l10n.text(.notesTitlePlaceholder), text: $draft.title)
                        .font(.title2.weight(.bold))
                        .onChange(of: draft.title) { _, _ in scheduleAutoSave() }

                    TextField(l10n.text(.notesCategoryPlaceholder), text: $draft.categoryName)
                        .font(.subheadline)
                        .padding(10)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                        .onChange(of: draft.categoryName) { _, _ in scheduleAutoSave() }

                    TextEditor(text: $draft.bodyText)
                        .frame(minHeight: 190)
                        .scrollContentBackground(.hidden)
                        .padding(12)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))
                        .onChange(of: draft.bodyText) { _, _ in scheduleAutoSave() }

                    // Interactive Checklist
                    VStack(alignment: .leading, spacing: 10) {
                        Text(l10n.text(.notesChecklistHeader))
                            .font(.subheadline.weight(.bold))

                        ForEach($draft.checklist) { $item in
                            HStack(spacing: 10) {
                                Button {
                                    item.isCompleted.toggle()
                                    scheduleAutoSave()
                                } label: {
                                    Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(item.isCompleted ? Color.green : .secondary)
                                }
                                .buttonStyle(.plain)

                                TextField("", text: $item.text)
                                    .strikethrough(item.isCompleted)
                                    .foregroundStyle(item.isCompleted ? .secondary : .primary)
                                    .onChange(of: item.text) { _, _ in scheduleAutoSave() }

                                Button {
                                    draft.checklist.removeAll { $0.id == item.id }
                                    scheduleAutoSave()
                                } label: {
                                    Image(systemName: "xmark.circle")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        HStack {
                            TextField(l10n.text(.notesAddChecklistItem), text: $newChecklistItemText)
                                .font(.subheadline)
                            Button {
                                let trimmed = newChecklistItemText.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !trimmed.isEmpty else { return }
                                draft.checklist.append(NoteChecklistItem(text: trimmed))
                                newChecklistItemText = ""
                                scheduleAutoSave()
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(colorForTag(draft.colorTag))
                            }
                        }
                        .padding(10)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                    }

                    if let lastAutoSaveStamp {
                        HStack(spacing: 6) {
                            Image(systemName: "lock.fill")
                                .font(.caption2)
                            Text("\(l10n.text(.notesAutoSavedEncrypted)) • \(lastAutoSaveStamp.formatted(date: .omitted, time: .standard))")
                                .font(.caption2)
                        }
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(20)
            }
            .navigationTitle(l10n.text(.notesTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(l10n.text(.close)) {
                        persistImmediatelyIfNonEmpty()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(l10n.text(.save)) {
                        persistImmediatelyIfNonEmpty()
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
            .onDisappear {
                autoSaveTask?.cancel()
            }
        }
    }

    private func scheduleAutoSave() {
        autoSaveTask?.cancel()
        autoSaveTask = Task {
            try? await Task.sleep(for: .milliseconds(550))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                persistImmediatelyIfNonEmpty()
            }
        }
    }

    @MainActor
    private func persistImmediatelyIfNonEmpty() {
        let hasContent = !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !draft.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !draft.checklist.isEmpty
        guard hasContent else { return }

        let payload = EncryptedNotePayload(
            title: draft.title,
            bodyText: draft.bodyText,
            categoryName: draft.categoryName,
            checklist: draft.checklist
        )
        if let saved = try? vaultVM.upsertNote(
            existingID: draft.existingRecordID,
            payload: payload,
            isPinned: draft.isPinned,
            isFavorite: draft.isFavorite,
            colorTag: draft.colorTag,
            session: session,
            isPremium: storeManager.isPremiumUnlocked,
            modelContext: modelContext,
            localizedQuotaError: l10n.text(.quotaLimitReachedPrompt)
        ) {
            draft.existingRecordID = saved.id
            lastAutoSaveStamp = Date()
        }
    }
}

private func colorForTag(_ tag: NoteColorTag) -> Color {
    switch tag {
    case .obsidian: return Color(red: 0.45, green: 0.52, blue: 0.66)
    case .electricViolet: return Color(red: 0.55, green: 0.36, blue: 0.96)
    case .sapphire: return Color(red: 0.23, green: 0.51, blue: 0.96)
    case .emerald: return Color(red: 0.08, green: 0.72, blue: 0.52)
    case .amber: return Color(red: 0.95, green: 0.62, blue: 0.18)
    case .crimson: return Color(red: 0.93, green: 0.28, blue: 0.40)
    }
}
