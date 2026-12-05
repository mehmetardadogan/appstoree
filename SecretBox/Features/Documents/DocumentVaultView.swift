import SwiftUI
import UniformTypeIdentifiers
import QuickLook
import SwiftData

public struct DocumentVaultView: View {
    public let session: UnlockedVaultSession
    public let vaultVM: VaultSessionViewModel
    public let storeManager: StoreKitManager
    public let themeManager: ThemeManager
    public let l10n: LocalizationManager
    public let toastCenter: ToastBannerCenter
    public let onOpenPaywall: () -> Void

    @Environment(\.modelContext) private var modelContext

    @State private var showFileImporter: Bool = false
    @State private var searchQuery: String = ""
    @State private var selectedFolderID: UUID?
    @State private var showNewFolderAlert: Bool = false
    @State private var newFolderTitle: String = ""
    @State private var previewFileURL: URL?
    @State private var itemToRename: DecryptedVaultItem?
    @State private var renameText: String = ""
    @State private var itemToMove: DecryptedVaultItem?
    @State private var shareURL: URL?

    private var supportedDocumentTypes: [UTType] {
        [
            .pdf,
            .plainText,
            .rtf,
            .commaSeparatedText,
            .zip,
            .archive,
            .image,
            .audio,
            .spreadsheet,
            .presentation,
            .CompositeContent,
            .data,
            .item
        ]
    }

    private var documentFolders: [DecryptedVaultFolder] {
        vaultVM.folders.filter { $0.folderKind == .documentFolder || $0.folderKind == .mixed }
    }

    private var filteredDocuments: [DecryptedVaultItem] {
        var list = vaultVM.documents
        if let selectedFolderID {
            list = list.filter { $0.folderID == selectedFolderID }
        }
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            list = list.filter { $0.metadata.originalFilename.lowercased().contains(q) }
        }
        return list.sorted { $0.createdAt > $1.createdAt }
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                folderChipBar

                if filteredDocuments.isEmpty {
                    Spacer()
                    emptyState
                    Spacer()
                } else {
                    documentList
                }
            }
            .padding(.bottom, 96)
            .navigationTitle(l10n.text(.docsTitle))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchQuery, prompt: l10n.text(.searchPlaceholder))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showFileImporter = true
                    } label: {
                        Image(systemName: "doc.badge.plus")
                            .foregroundStyle(themeManager.activeTheme.primaryAccent)
                    }
                    .accessibilityLabel(l10n.text(.docsImportFiles))
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: supportedDocumentTypes,
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    Task { await handleImportedDocumentURLs(urls) }
                case .failure(let error):
                    toastCenter.show(error.localizedDescription, kind: .error, hapticsEnabled: themeManager.hapticsEnabled)
                }
            }
            .fullScreenCover(
                isPresented: Binding(
                    get: { previewFileURL != nil },
                    set: { isPresented in
                        if !isPresented {
                            if let url = previewFileURL {
                                SecureTempWorkspace.shared.shredFile(at: url)
                            }
                            previewFileURL = nil
                        }
                    }
                )
            ) {
                if let url = previewFileURL {
                    SecureQuickLookPreviewSheet(fileURL: url, closeLabel: l10n.text(.close))
                }
            }
            .sheet(
                isPresented: Binding(
                    get: { shareURL != nil },
                    set: { isPresented in
                        if !isPresented {
                            if let url = shareURL {
                                SecureTempWorkspace.shared.shredFile(at: url)
                            }
                            shareURL = nil
                        }
                    }
                )
            ) {
                if let url = shareURL {
                    ActivityShareSheet(activityItems: [url])
                }
            }
            .alert(l10n.text(.dashNewFolder), isPresented: $showNewFolderAlert) {
                TextField(l10n.isTurkish ? "Belge klasörü adı" : "Document folder name", text: $newFolderTitle)
                Button(l10n.text(.cancel), role: .cancel) { newFolderTitle = "" }
                Button(l10n.text(.create)) { createDocFolder() }
            }
            .alert(l10n.text(.rename), isPresented: Binding(
                get: { itemToRename != nil },
                set: { if !$0 { itemToRename = nil } }
            )) {
                TextField("", text: $renameText)
                Button(l10n.text(.cancel), role: .cancel) { itemToRename = nil }
                Button(l10n.text(.save)) {
                    if let doc = itemToRename {
                        try? vaultVM.renameItem(id: doc.id, newName: renameText, session: session, modelContext: modelContext)
                    }
                    itemToRename = nil
                }
            }
            .sheet(item: $itemToMove) { movingDoc in
                NavigationStack {
                    List {
                        Button(l10n.text(.allItems)) {
                            try? vaultVM.moveItems(ids: [movingDoc.id], toFolderID: nil, session: session, modelContext: modelContext)
                            itemToMove = nil
                        }
                        ForEach(documentFolders) { folder in
                            Button(folder.metadata.title) {
                                try? vaultVM.moveItems(ids: [movingDoc.id], toFolderID: folder.id, session: session, modelContext: modelContext)
                                itemToMove = nil
                            }
                        }
                    }
                    .navigationTitle(l10n.text(.move))
                }
                .presentationDetents([.medium])
            }
        }
    }

    private var folderChipBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                Button {
                    selectedFolderID = nil
                } label: {
                    Text(l10n.text(.allItems))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(selectedFolderID == nil ? .white : .primary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            Capsule().fill(selectedFolderID == nil ? themeManager.activeTheme.primaryAccent : Color.primary.opacity(0.08))
                        )
                }
                .buttonStyle(.plain)

                ForEach(documentFolders) { folder in
                    Button {
                        selectedFolderID = folder.id
                    } label: {
                        Label(folder.metadata.title, systemImage: "folder.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(selectedFolderID == folder.id ? .white : .primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                Capsule().fill(selectedFolderID == folder.id ? themeManager.activeTheme.primaryAccent : Color.primary.opacity(0.08))
                            )
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    showNewFolderAlert = true
                } label: {
                    Label(l10n.text(.dashNewFolder), systemImage: "plus")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .secretBoxGlassCard(cornerRadius: 14, accent: themeManager.activeTheme.primaryAccent)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
        }
    }

    private var documentList: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(filteredDocuments) { doc in
                    let badge = badgeStyle(for: doc.metadata.fileExtension)
                    Button {
                        openPreview(for: doc)
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: badge.symbol)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(badge.color)
                                .frame(width: 46, height: 46)
                                .background(badge.color.opacity(0.15), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                            VStack(alignment: .leading, spacing: 4) {
                                Text(doc.metadata.originalFilename)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                HStack(spacing: 8) {
                                    Text(doc.metadata.fileExtension.uppercased().isEmpty ? "FILE" : doc.metadata.fileExtension.uppercased())
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(badge.color)

                                    Text("•")
                                        .foregroundStyle(.secondary)

                                    Text(ByteCountFormatter.string(fromByteCount: doc.metadata.originalByteSize, countStyle: .file))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)

                                    Text("•")
                                        .foregroundStyle(.secondary)

                                    Text(doc.createdAt.formatted(date: .abbreviated, time: .omitted))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            Spacer()

                            Image(systemName: "eye.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(13)
                        .secretBoxGlassCard(cornerRadius: 18, accent: badge.color, prominence: 0.75)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            openPreview(for: doc)
                        } label: {
                            Label(l10n.text(.docsPreviewButton), systemImage: "eye")
                        }

                        Button {
                            renameText = (doc.metadata.originalFilename as NSString).deletingPathExtension
                            itemToRename = doc
                        } label: {
                            Label(l10n.text(.rename), systemImage: "pencil")
                        }

                        Button {
                            itemToMove = doc
                        } label: {
                            Label(l10n.text(.move), systemImage: "folder")
                        }

                        Button {
                            if let url = try? vaultVM.fileStore.decryptItemToEphemeralURL(doc, keyRing: session.keyRing) {
                                shareURL = url
                            }
                        } label: {
                            Label(l10n.text(.export), systemImage: "square.and.arrow.up")
                        }

                        Button(role: .destructive) {
                            try? vaultVM.deleteItems(ids: [doc.id], session: session, modelContext: modelContext)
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
            Image(systemName: "doc.viewfinder.fill")
                .font(.system(size: 52))
                .foregroundStyle(themeManager.activeTheme.primaryAccent)
            Text(l10n.text(.docsEmptyTitle))
                .font(.title3.weight(.bold))
            Text(l10n.text(.docsEmptySub))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)

            Button {
                showFileImporter = true
            } label: {
                Label(l10n.text(.docsImportFiles), systemImage: "plus.circle.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 13)
                    .background(themeManager.activeTheme.primaryAccent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Helpers

    @MainActor
    private func handleImportedDocumentURLs(_ urls: [URL]) async {
        var count = 0
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
            }
            do {
                let ext = url.pathExtension.lowercased()
                let isAudio = ["mp3", "m4a", "wav", "aac", "flac"].contains(ext)
                _ = try await vaultVM.importFile(
                    from: url,
                    preferredFilename: url.lastPathComponent,
                    categoryOverride: isAudio ? .audio : .document,
                    folderID: selectedFolderID,
                    session: session,
                    isPremium: storeManager.isPremiumUnlocked,
                    modelContext: modelContext,
                    localizedQuotaError: l10n.text(.quotaLimitReachedPrompt)
                )
                count += 1
            } catch StorageError.quotaExceeded(let msg) {
                toastCenter.show(msg, kind: .warning, hapticsEnabled: themeManager.hapticsEnabled)
                onOpenPaywall()
                break
            } catch {
                toastCenter.show(error.localizedDescription, kind: .error, hapticsEnabled: themeManager.hapticsEnabled)
            }
        }
        if count > 0 {
            toastCenter.show(
                l10n.isTurkish ? "\(count) belge şifrelendi." : "\(count) file(s) encrypted.",
                kind: .success,
                hapticsEnabled: themeManager.hapticsEnabled
            )
        }
    }

    private func openPreview(for doc: DecryptedVaultItem) {
        do {
            previewFileURL = try vaultVM.fileStore.decryptItemToEphemeralURL(doc, keyRing: session.keyRing)
        } catch {
            toastCenter.show(error.localizedDescription, kind: .error, hapticsEnabled: themeManager.hapticsEnabled)
        }
    }

    private func createDocFolder() {
        let trimmed = newFolderTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        newFolderTitle = ""
        guard !trimmed.isEmpty else { return }
        do {
            let folder = try vaultVM.createFolder(
                title: trimmed,
                kind: .documentFolder,
                symbolName: "folder.fill",
                session: session,
                isPremium: storeManager.isPremiumUnlocked,
                modelContext: modelContext,
                localizedQuotaError: l10n.text(.quotaLimitReachedPrompt)
            )
            selectedFolderID = folder.id
        } catch StorageError.quotaExceeded(let msg) {
            toastCenter.show(msg, kind: .warning, hapticsEnabled: themeManager.hapticsEnabled)
            onOpenPaywall()
        } catch {
            toastCenter.show(error.localizedDescription, kind: .error, hapticsEnabled: themeManager.hapticsEnabled)
        }
    }

    private func badgeStyle(for ext: String) -> (symbol: String, color: Color) {
        switch ext.lowercased() {
        case "pdf":
            return ("doc.richtext.fill", Color(red: 0.94, green: 0.27, blue: 0.27))
        case "doc", "docx":
            return ("doc.text.fill", Color(red: 0.23, green: 0.51, blue: 0.96))
        case "xls", "xlsx", "csv":
            return ("tablecells.fill", Color(red: 0.09, green: 0.72, blue: 0.48))
        case "ppt", "pptx":
            return ("rectangle.on.rectangle.angled", Color(red: 0.96, green: 0.52, blue: 0.18))
        case "zip", "rar", "7z", "tar", "gz":
            return ("doc.zipper", Color(red: 0.65, green: 0.55, blue: 0.98))
        case "mp3", "m4a", "wav", "aac", "flac":
            return ("waveform.circle.fill", Color(red: 0.92, green: 0.34, blue: 0.68))
        case "txt", "md", "rtf":
            return ("text.alignleft", Color(red: 0.58, green: 0.64, blue: 0.75))
        default:
            return ("doc.fill", Color(red: 0.55, green: 0.36, blue: 0.96))
        }
    }
}

private extension UTType {
    static var CompositeContent: UTType {
        UTType("public.composite-content") ?? .content
    }
}

// MARK: - In-App Native QuickLook Preview Wrapper

public struct SecureQuickLookPreviewSheet: View {
    public let fileURL: URL
    public let closeLabel: String
    @Environment(\.dismiss) private var dismiss

    public var body: some View {
        NavigationStack {
            QuickLookRepresentable(fileURL: fileURL)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(fileURL.lastPathComponent)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(closeLabel) {
                            dismiss()
                        }
                    }
                }
        }
    }
}

private struct QuickLookRepresentable: UIViewControllerRepresentable {
    let fileURL: URL

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: QLPreviewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(fileURL: fileURL)
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let fileURL: URL

        init(fileURL: URL) {
            self.fileURL = fileURL
        }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
            1
        }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            fileURL as NSURL
        }
    }
}
