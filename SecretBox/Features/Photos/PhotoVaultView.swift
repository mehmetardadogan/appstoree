import SwiftUI
import PhotosUI
import Photos
import UniformTypeIdentifiers
import SwiftData
import UIKit

/// Transferable file wrapper so picked photos & videos stream via disk URL instead of spiking memory.
public struct ImportedMediaFileTransferable: Transferable {
    public let fileURL: URL
    public let originalFilename: String

    public static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .item) { received in
            let originalName = received.file.lastPathComponent
            let dest = try SecureTempWorkspace.shared.makeEphemeralURL(preferredFilename: originalName)
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: received.file, to: dest)
            return ImportedMediaFileTransferable(fileURL: dest, originalFilename: originalName)
        }
    }
}

public enum VaultSortOrder: String, CaseIterable, Identifiable {
    case newest
    case oldest
    case nameAZ

    public var id: String { rawValue }
}

public struct PhotoVaultView: View {
    public let session: UnlockedVaultSession
    public let vaultVM: VaultSessionViewModel
    public let storeManager: StoreKitManager
    public let themeManager: ThemeManager
    public let l10n: LocalizationManager
    public let toastCenter: ToastBannerCenter
    public let onOpenPaywall: () -> Void

    @Environment(\.modelContext) private var modelContext

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var selectedAlbumID: UUID?
    @State private var favoritesOnly: Bool = false
    @State private var sortOrder: VaultSortOrder = .newest
    @State private var isSelectionMode: Bool = false
    @State private var selectedPhotoIDs: Set<UUID> = []

    @State private var showCameraSheet: Bool = false
    @State private var showNewAlbumAlert: Bool = false
    @State private var newAlbumTitle: String = ""
    @State private var showMoveSheet: Bool = false
    @State private var itemToRename: DecryptedVaultItem?
    @State private var renameText: String = ""
    @State private var activeViewerPhotoID: UUID?

    // Post-import system-approved Apple Photos deletion prompt state
    @State private var importedAssetLocalIdentifiersToPrompt: [String] = []
    @State private var showDeleteOriginalsPrompt: Bool = false
    @State private var exportedShareURLs: [URL] = []
    @State private var showShareSheet: Bool = false

    private var photoAlbums: [DecryptedVaultFolder] {
        vaultVM.folders.filter { $0.folderKind == .photoAlbum || $0.folderKind == .mixed }
    }

    private var filteredPhotos: [DecryptedVaultItem] {
        var list = vaultVM.photos
        if let selectedAlbumID {
            list = list.filter { $0.folderID == selectedAlbumID }
        }
        if favoritesOnly {
            list = list.filter(\.isFavorite)
        }
        switch sortOrder {
        case .newest:
            list.sort { $0.createdAt > $1.createdAt }
        case .oldest:
            list.sort { $0.createdAt < $1.createdAt }
        case .nameAZ:
            list.sort { $0.metadata.originalFilename.localizedStandardCompare($1.metadata.originalFilename) == .orderedAscending }
        }
        return list
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                albumsStrip
                filterToolbar

                if vaultVM.isBusyImporting {
                    ProgressView(value: vaultVM.importProgress)
                        .tint(themeManager.activeTheme.primaryAccent)
                        .padding(.horizontal, 20)
                }

                if filteredPhotos.isEmpty {
                    Spacer()
                    emptyStateView
                    Spacer()
                } else {
                    photoGridView
                }

                if isSelectionMode && !selectedPhotoIDs.isEmpty {
                    batchActionBar
                }
            }
            .padding(.bottom, isSelectionMode ? 88 : 96)
            .navigationTitle(l10n.text(.photosTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !filteredPhotos.isEmpty {
                        Button(isSelectionMode ? l10n.text(.done) : l10n.text(.select)) {
                            isSelectionMode.toggle()
                            if !isSelectionMode { selectedPhotoIDs.removeAll() }
                        }
                    }
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
                            toastCenter.show(
                                l10n.isTurkish ? "Bu cihazda kamera kullanılamıyor." : "Camera is unavailable on this device.",
                                kind: .warning,
                                hapticsEnabled: themeManager.hapticsEnabled
                            )
                            return
                        }
                        showCameraSheet = true
                    } label: {
                        Image(systemName: "camera.fill")
                    }
                    .accessibilityLabel(l10n.text(.photosTakeCamera))

                    PhotosPicker(
                        selection: $pickerItems,
                        maxSelectionCount: 50,
                        matching: .images,
                        photoLibrary: .shared()
                    ) {
                        Image(systemName: "photo.badge.plus")
                            .foregroundStyle(themeManager.activeTheme.primaryAccent)
                    }
                    .accessibilityLabel(l10n.text(.photosAddFromLibrary))
                }
            }
            .onChange(of: pickerItems) { _, newItems in
                guard !newItems.isEmpty else { return }
                Task { await handlePickedPhotos(newItems) }
            }
            .fullScreenCover(isPresented: $showCameraSheet) {
                CameraCaptureView { capturedJPEGData in
                    Task { await handleCapturedCameraPhoto(capturedJPEGData) }
                }
                .ignoresSafeArea()
            }
            .fullScreenCover(
                isPresented: Binding(
                    get: { activeViewerPhotoID != nil },
                    set: { if !$0 { activeViewerPhotoID = nil } }
                )
            ) {
                if let startID = activeViewerPhotoID {
                    PhotoDetailPagerView(
                        photos: filteredPhotos,
                        initialPhotoID: startID,
                        session: session,
                        vaultVM: vaultVM,
                        themeManager: themeManager,
                        l10n: l10n,
                        toastCenter: toastCenter
                    )
                }
            }
            .alert(l10n.text(.dashNewFolder), isPresented: $showNewAlbumAlert) {
                TextField(l10n.isTurkish ? "Albüm adı" : "Album name", text: $newAlbumTitle)
                Button(l10n.text(.cancel), role: .cancel) { newAlbumTitle = "" }
                Button(l10n.text(.create)) { createPhotoAlbum() }
            }
            .alert(l10n.text(.rename), isPresented: Binding(
                get: { itemToRename != nil },
                set: { if !$0 { itemToRename = nil } }
            )) {
                TextField("", text: $renameText)
                Button(l10n.text(.cancel), role: .cancel) { itemToRename = nil }
                Button(l10n.text(.save)) {
                    if let item = itemToRename {
                        try? vaultVM.renameItem(
                            id: item.id,
                            newName: renameText,
                            session: session,
                            modelContext: modelContext
                        )
                    }
                    itemToRename = nil
                }
            }
            .alert(l10n.text(.photosAskDeleteOriginalTitle), isPresented: $showDeleteOriginalsPrompt) {
                Button(l10n.text(.photosKeepOriginal), role: .cancel) {
                    importedAssetLocalIdentifiersToPrompt.removeAll()
                }
                Button(l10n.text(.photosDeleteOriginalConfirm), role: .destructive) {
                    requestSystemOriginalDeletion()
                }
            } message: {
                Text(l10n.text(.photosAskDeleteOriginalMessage))
            }
            .sheet(isPresented: $showMoveSheet) {
                folderDestinationPickerSheet
            }
            .sheet(isPresented: $showShareSheet, onDismiss: {
                for url in exportedShareURLs {
                    SecureTempWorkspace.shared.shredFile(at: url)
                }
                exportedShareURLs.removeAll()
            }) {
                ActivityShareSheet(activityItems: exportedShareURLs)
            }
        }
    }

    // MARK: - Subviews

    private var albumsStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                albumChip(title: l10n.text(.allItems), folder: nil, isSelected: selectedAlbumID == nil) {
                    selectedAlbumID = nil
                }

                ForEach(photoAlbums) { album in
                    albumChip(title: album.metadata.title, folder: album, isSelected: selectedAlbumID == album.id) {
                        selectedAlbumID = album.id
                    }
                }

                Button {
                    showNewAlbumAlert = true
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

    private func albumChip(
        title: String,
        folder: DecryptedVaultFolder?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let coverID = folder?.coverItemID,
                   let coverItem = vaultVM.photos.first(where: { $0.id == coverID }),
                   let coverThumb = vaultVM.thumbnailImage(for: coverItem, keyRing: session.keyRing) {
                    Image(uiImage: coverThumb)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 20, height: 20)
                        .clipShape(Circle())
                } else {
                    Image(systemName: folder == nil ? "rectangle.stack.fill" : "photo.on.rectangle")
                        .font(.caption)
                }
                Text(title)
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(isSelected ? .white : .primary)
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .background {
                if isSelected {
                    Capsule().fill(themeManager.activeTheme.primaryAccent)
                } else {
                    Capsule().fill(Color.primary.opacity(0.08))
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var filterToolbar: some View {
        HStack {
            Button {
                favoritesOnly.toggle()
            } label: {
                Label(l10n.text(.favorites), systemImage: favoritesOnly ? "heart.fill" : "heart")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(favoritesOnly ? .pink : .secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.primary.opacity(0.07), in: Capsule())
            }
            .buttonStyle(.plain)

            Spacer()

            Menu {
                Button(l10n.text(.sortNewest)) { sortOrder = .newest }
                Button(l10n.text(.sortOldest)) { sortOrder = .oldest }
                Button(l10n.text(.sortNameAZ)) { sortOrder = .nameAZ }
            } label: {
                Label(sortTitle, systemImage: "arrow.up.arrow.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 18)
    }

    private var sortTitle: String {
        switch sortOrder {
        case .newest: return l10n.text(.sortNewest)
        case .oldest: return l10n.text(.sortOldest)
        case .nameAZ: return l10n.text(.sortNameAZ)
        }
    }

    private var photoGridView: some View {
        let cols = [
            GridItem(.adaptive(minimum: 108, maximum: 150), spacing: 8)
        ]
        return ScrollView {
            LazyVGrid(columns: cols, spacing: 8) {
                ForEach(filteredPhotos) { photo in
                    let isSelected = selectedPhotoIDs.contains(photo.id)
                    ZStack(alignment: .topTrailing) {
                        Group {
                            if let thumb = vaultVM.thumbnailImage(for: photo, keyRing: session.keyRing) {
                                Image(uiImage: thumb)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                Rectangle()
                                    .fill(themeManager.activeTheme.primaryAccent.opacity(0.18))
                                    .overlay(Image(systemName: "photo.fill").foregroundStyle(.secondary))
                            }
                        }
                        .frame(minWidth: 0, maxWidth: .infinity)
                        .frame(height: 116)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(
                                    isSelected ? themeManager.activeTheme.primaryAccent : Color.white.opacity(0.12),
                                    lineWidth: isSelected ? 3 : 0.8
                                )
                        )

                        if isSelectionMode {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(isSelected ? themeManager.activeTheme.primaryAccent : .white)
                                .padding(7)
                        } else if photo.isFavorite {
                            Image(systemName: "heart.fill")
                                .font(.caption)
                                .foregroundStyle(.pink)
                                .padding(7)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if isSelectionMode {
                            if isSelected {
                                selectedPhotoIDs.remove(photo.id)
                            } else {
                                selectedPhotoIDs.insert(photo.id)
                            }
                        } else {
                            activeViewerPhotoID = photo.id
                        }
                    }
                    .contextMenu {
                        Button {
                            try? vaultVM.toggleFavorite(itemID: photo.id, session: session, modelContext: modelContext)
                        } label: {
                            Label(l10n.text(.favorites), systemImage: photo.isFavorite ? "heart.slash" : "heart")
                        }

                        if let selectedAlbumID {
                            Button {
                                try? vaultVM.setFolderCoverItem(
                                    folderID: selectedAlbumID,
                                    coverItemID: photo.id,
                                    session: session,
                                    modelContext: modelContext
                                )
                                toastCenter.show(
                                    l10n.isTurkish ? "Albüm kapağı güncellendi." : "Album cover updated.",
                                    kind: .success,
                                    hapticsEnabled: themeManager.hapticsEnabled
                                )
                            } label: {
                                Label(l10n.text(.photosSetAlbumCover), systemImage: "rectangle.portrait.on.rectangle.portrait.angled")
                            }
                        }

                        Button {
                            renameText = (photo.metadata.originalFilename as NSString).deletingPathExtension
                            itemToRename = photo
                        } label: {
                            Label(l10n.text(.rename), systemImage: "pencil")
                        }

                        Button {
                            selectedPhotoIDs = [photo.id]
                            showMoveSheet = true
                        } label: {
                            Label(l10n.text(.move), systemImage: "folder")
                        }

                        Button {
                            exportPhotos([photo])
                        } label: {
                            Label(l10n.text(.export), systemImage: "square.and.arrow.up")
                        }

                        Button(role: .destructive) {
                            try? vaultVM.deleteItems(ids: [photo.id], session: session, modelContext: modelContext)
                        } label: {
                            Label(l10n.text(.delete), systemImage: "trash")
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 16) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 52))
                .foregroundStyle(themeManager.activeTheme.primaryAccent)
            Text(l10n.text(.photosEmptyTitle))
                .font(.title3.weight(.bold))
            Text(l10n.text(.photosEmptySub))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)

            PhotosPicker(
                selection: $pickerItems,
                maxSelectionCount: 50,
                matching: .images,
                photoLibrary: .shared()
            ) {
                Label(l10n.text(.photosAddFromLibrary), systemImage: "plus.circle.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 13)
                    .background(themeManager.activeTheme.primaryAccent, in: Capsule())
            }
        }
    }

    private var batchActionBar: some View {
        HStack(spacing: 18) {
            Button {
                showMoveSheet = true
            } label: {
                Label(l10n.text(.move), systemImage: "folder")
                    .font(.caption.weight(.semibold))
            }

            Spacer()

            Button {
                let targets = vaultVM.photos.filter { selectedPhotoIDs.contains($0.id) }
                exportPhotos(targets)
            } label: {
                Label(l10n.text(.export), systemImage: "square.and.arrow.up")
                    .font(.caption.weight(.semibold))
            }

            Spacer()

            Button(role: .destructive) {
                try? vaultVM.deleteItems(ids: selectedPhotoIDs, session: session, modelContext: modelContext)
                selectedPhotoIDs.removeAll()
                isSelectionMode = false
            } label: {
                Label(l10n.text(.delete), systemImage: "trash")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 13)
        .secretBoxGlassCard(cornerRadius: 20, accent: themeManager.activeTheme.primaryAccent)
        .padding(.horizontal, 16)
    }

    private var folderDestinationPickerSheet: some View {
        NavigationStack {
            List {
                Button(l10n.text(.allItems)) {
                    try? vaultVM.moveItems(ids: selectedPhotoIDs, toFolderID: nil, session: session, modelContext: modelContext)
                    selectedPhotoIDs.removeAll()
                    isSelectionMode = false
                    showMoveSheet = false
                }
                ForEach(photoAlbums) { album in
                    Button(album.metadata.title) {
                        try? vaultVM.moveItems(ids: selectedPhotoIDs, toFolderID: album.id, session: session, modelContext: modelContext)
                        selectedPhotoIDs.removeAll()
                        isSelectionMode = false
                        showMoveSheet = false
                    }
                }
            }
            .navigationTitle(l10n.text(.move))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(l10n.text(.cancel)) { showMoveSheet = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: - Actions

    @MainActor
    private func handlePickedPhotos(_ items: [PhotosPickerItem]) async {
        pickerItems.removeAll()
        var succeededIdentifiers: [String] = []
        var importedCount = 0

        for item in items {
            do {
                guard let transferred = try await item.loadTransferable(type: ImportedMediaFileTransferable.self) else {
                    continue
                }
                defer {
                    SecureTempWorkspace.shared.shredFile(at: transferred.fileURL)
                }
                _ = try await vaultVM.importFile(
                    from: transferred.fileURL,
                    preferredFilename: transferred.originalFilename,
                    categoryOverride: .photo,
                    folderID: selectedAlbumID,
                    session: session,
                    isPremium: storeManager.isPremiumUnlocked,
                    modelContext: modelContext,
                    localizedQuotaError: l10n.text(.quotaLimitReachedPrompt)
                )
                importedCount += 1
                if let assetID = item.itemIdentifier {
                    succeededIdentifiers.append(assetID)
                }
            } catch StorageError.quotaExceeded(let msg) {
                toastCenter.show(msg, kind: .warning, hapticsEnabled: themeManager.hapticsEnabled)
                onOpenPaywall()
                break
            } catch {
                toastCenter.show(error.localizedDescription, kind: .error, hapticsEnabled: themeManager.hapticsEnabled)
            }
        }

        // Only offer original photo deletion for assets whose encrypted import 100% succeeded
        if importedCount > 0 {
            toastCenter.show(
                l10n.isTurkish ? "\(importedCount) fotoğraf şifrelendi." : "\(importedCount) photo(s) encrypted.",
                kind: .success,
                hapticsEnabled: themeManager.hapticsEnabled
            )
            if !succeededIdentifiers.isEmpty {
                importedAssetLocalIdentifiersToPrompt = succeededIdentifiers
                showDeleteOriginalsPrompt = true
            }
        }
    }

    @MainActor
    private func requestSystemOriginalDeletion() {
        let identifiers = importedAssetLocalIdentifiersToPrompt
        importedAssetLocalIdentifiersToPrompt.removeAll()
        guard !identifiers.isEmpty else { return }

        Task {
            let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            guard status == .authorized || status == .limited else { return }
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil)
            guard assets.count > 0 else { return }
            try? await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets)
            }
        }
    }

    @MainActor
    private func handleCapturedCameraPhoto(_ jpegData: Data) async {
        let name = "Camera-\(Int(Date().timeIntervalSince1970)).jpg"
        do {
            _ = try await vaultVM.importData(
                jpegData,
                preferredFilename: name,
                category: .photo,
                folderID: selectedAlbumID,
                session: session,
                isPremium: storeManager.isPremiumUnlocked,
                modelContext: modelContext,
                localizedQuotaError: l10n.text(.quotaLimitReachedPrompt)
            )
            toastCenter.show(
                l10n.isTurkish ? "Fotoğraf şifrelenerek kaydedildi." : "Photo encrypted and saved.",
                kind: .success,
                hapticsEnabled: themeManager.hapticsEnabled
            )
        } catch StorageError.quotaExceeded(let msg) {
            toastCenter.show(msg, kind: .warning, hapticsEnabled: themeManager.hapticsEnabled)
            onOpenPaywall()
        } catch {
            toastCenter.show(error.localizedDescription, kind: .error, hapticsEnabled: themeManager.hapticsEnabled)
        }
    }

    private func createPhotoAlbum() {
        let trimmed = newAlbumTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        newAlbumTitle = ""
        guard !trimmed.isEmpty else { return }
        do {
            let created = try vaultVM.createFolder(
                title: trimmed,
                kind: .photoAlbum,
                symbolName: "photo.on.rectangle.angled",
                session: session,
                isPremium: storeManager.isPremiumUnlocked,
                modelContext: modelContext,
                localizedQuotaError: l10n.text(.quotaLimitReachedPrompt)
            )
            selectedAlbumID = created.id
        } catch StorageError.quotaExceeded(let msg) {
            toastCenter.show(msg, kind: .warning, hapticsEnabled: themeManager.hapticsEnabled)
            onOpenPaywall()
        } catch {
            toastCenter.show(error.localizedDescription, kind: .error, hapticsEnabled: themeManager.hapticsEnabled)
        }
    }

    private func exportPhotos(_ targets: [DecryptedVaultItem]) {
        var urls: [URL] = []
        for item in targets {
            if let url = try? vaultVM.fileStore.decryptItemToEphemeralURL(item, keyRing: session.keyRing) {
                urls.append(url)
            }
        }
        guard !urls.isEmpty else { return }
        exportedShareURLs = urls
        showShareSheet = true
    }
}

// MARK: - Full-Screen Swipeable & Pinch-Zoom Photo Viewer + Camera & Share Helpers

public struct PhotoDetailPagerView: View {
    public let photos: [DecryptedVaultItem]
    @State private var currentID: UUID
    public let session: UnlockedVaultSession
    public let vaultVM: VaultSessionViewModel
    public let themeManager: ThemeManager
    public let l10n: LocalizationManager
    public let toastCenter: ToastBannerCenter

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var exportURL: URL?

    public init(
        photos: [DecryptedVaultItem],
        initialPhotoID: UUID,
        session: UnlockedVaultSession,
        vaultVM: VaultSessionViewModel,
        themeManager: ThemeManager,
        l10n: LocalizationManager,
        toastCenter: ToastBannerCenter
    ) {
        self.photos = photos
        self._currentID = State(initialValue: initialPhotoID)
        self.session = session
        self.vaultVM = vaultVM
        self.themeManager = themeManager
        self.l10n = l10n
        self.toastCenter = toastCenter
    }

    public var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            TabView(selection: $currentID) {
                ForEach(photos) { photo in
                    ZoomableEncryptedPhotoSlide(
                        photo: photo,
                        session: session,
                        fileStore: vaultVM.fileStore
                    )
                    .tag(photo.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .automatic))
            .ignoresSafeArea()

            VStack {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(12)
                    }

                    Spacer()

                    if let active = photos.first(where: { $0.id == currentID }) {
                        Text(active.metadata.originalFilename)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }

                    Spacer()

                    Button {
                        if let active = photos.first(where: { $0.id == currentID }),
                           let url = try? vaultVM.fileStore.decryptItemToEphemeralURL(active, keyRing: session.keyRing) {
                            exportURL = url
                        }
                    } label: {
                        Image(systemName: "square.and.arrow.up.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(12)
                    }
                }
                .padding(.horizontal, 10)
                .background(
                    LinearGradient(colors: [.black.opacity(0.65), .clear], startPoint: .top, endPoint: .bottom)
                )

                Spacer()
            }
        }
        .sheet(
            isPresented: Binding(get: { exportURL != nil }, set: { if !$0 {
                if let url = exportURL { SecureTempWorkspace.shared.shredFile(at: url) }
                exportURL = nil
            } })
        ) {
            if let url = exportURL {
                ActivityShareSheet(activityItems: [url])
            }
        }
    }
}

private struct ZoomableEncryptedPhotoSlide: View {
    let photo: DecryptedVaultItem
    let session: UnlockedVaultSession
    let fileStore: VaultFileStore

    @State private var decodedImage: UIImage?
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0

    var body: some View {
        ZStack {
            if let decodedImage {
                Image(uiImage: decodedImage)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .gesture(
                        MagnifyGesture()
                            .onChanged { value in
                                scale = min(5.0, max(1.0, lastScale * value.magnification))
                            }
                            .onEnded { _ in
                                if scale < 1.05 { scale = 1.0 }
                                lastScale = scale
                            }
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            scale = (scale > 1.1) ? 1.0 : 2.5
                            lastScale = scale
                        }
                    }
            } else {
                ProgressView().tint(.white)
            }
        }
        .task(id: photo.id) {
            scale = 1.0
            lastScale = 1.0
            if let plainData = try? fileStore.decryptItemToMemory(photo, keyRing: session.keyRing),
               let img = UIImage(data: plainData) {
                decodedImage = img
            }
        }
        .onDisappear {
            decodedImage = nil
        }
    }
}

public struct CameraCaptureView: UIViewControllerRepresentable {
    public let onPhotoCaptured: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    public func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    public func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        private let parent: CameraCaptureView

        init(parent: CameraCaptureView) {
            self.parent = parent
        }

        public func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage,
               let data = image.jpegData(compressionQuality: 0.90) {
                parent.onPhotoCaptured(data)
            }
            parent.dismiss()
        }

        public func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

public struct ActivityShareSheet: UIViewControllerRepresentable {
    public let activityItems: [Any]

    public init(activityItems: [Any]) {
        self.activityItems = activityItems
    }

    public func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    public func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
