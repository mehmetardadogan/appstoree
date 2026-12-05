import SwiftUI
import PhotosUI
import AVKit
import SwiftData

public struct VideoVaultView: View {
    public let session: UnlockedVaultSession
    public let vaultVM: VaultSessionViewModel
    public let storeManager: StoreKitManager
    public let themeManager: ThemeManager
    public let l10n: LocalizationManager
    public let toastCenter: ToastBannerCenter
    public let onOpenPaywall: () -> Void

    @Environment(\.modelContext) private var modelContext

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var selectedFolderID: UUID?
    @State private var favoritesOnly: Bool = false
    @State private var showNewFolderAlert: Bool = false
    @State private var newFolderTitle: String = ""
    @State private var activeVideoItem: DecryptedVaultItem?
    @State private var itemToMove: DecryptedVaultItem?

    private var videoFolders: [DecryptedVaultFolder] {
        vaultVM.folders.filter { $0.folderKind == .videoFolder || $0.folderKind == .mixed }
    }

    private var filteredVideos: [DecryptedVaultItem] {
        var list = vaultVM.videos
        if let selectedFolderID {
            list = list.filter { $0.folderID == selectedFolderID }
        }
        if favoritesOnly {
            list = list.filter(\.isFavorite)
        }
        return list.sorted { $0.createdAt > $1.createdAt }
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                folderChipBar

                if vaultVM.isBusyImporting {
                    VStack(spacing: 4) {
                        ProgressView(value: vaultVM.importProgress)
                            .tint(themeManager.activeTheme.primaryAccent)
                        Text(l10n.isTurkish ? "4 MB doğrulamalı parçalar şifreleniyor..." : "Encrypting 4 MB authenticated chunks...")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 20)
                }

                if filteredVideos.isEmpty {
                    Spacer()
                    emptyState
                    Spacer()
                } else {
                    videoList
                }
            }
            .padding(.bottom, 96)
            .navigationTitle(l10n.text(.videosTitle))
            .navigationBarTitleDisplayMode(.inline)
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
                    PhotosPicker(
                        selection: $pickerItems,
                        maxSelectionCount: 20,
                        matching: .videos,
                        photoLibrary: .shared()
                    ) {
                        Image(systemName: "video.badge.plus")
                            .foregroundStyle(themeManager.activeTheme.primaryAccent)
                    }
                    .accessibilityLabel(l10n.text(.videosAddFromLibrary))
                }
            }
            .onChange(of: pickerItems) { _, newItems in
                guard !newItems.isEmpty else { return }
                Task { await importPickedVideos(newItems) }
            }
            .fullScreenCover(item: $activeVideoItem) { video in
                SecureVideoPlayerView(
                    video: video,
                    session: session,
                    fileStore: vaultVM.fileStore,
                    themeManager: themeManager,
                    l10n: l10n
                )
            }
            .alert(l10n.text(.dashNewFolder), isPresented: $showNewFolderAlert) {
                TextField(l10n.isTurkish ? "Video klasörü adı" : "Video folder name", text: $newFolderTitle)
                Button(l10n.text(.cancel), role: .cancel) { newFolderTitle = "" }
                Button(l10n.text(.create)) { createVideoFolder() }
            }
            .sheet(item: $itemToMove) { movingVideo in
                NavigationStack {
                    List {
                        Button(l10n.text(.allItems)) {
                            try? vaultVM.moveItems(ids: [movingVideo.id], toFolderID: nil, session: session, modelContext: modelContext)
                            itemToMove = nil
                        }
                        ForEach(videoFolders) { folder in
                            Button(folder.metadata.title) {
                                try? vaultVM.moveItems(ids: [movingVideo.id], toFolderID: folder.id, session: session, modelContext: modelContext)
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

                ForEach(videoFolders) { folder in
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

    private var videoList: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(filteredVideos) { video in
                    Button {
                        activeVideoItem = video
                    } label: {
                        HStack(spacing: 14) {
                            ZStack(alignment: .bottomTrailing) {
                                if let thumb = vaultVM.thumbnailImage(for: video, keyRing: session.keyRing) {
                                    Image(uiImage: thumb)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 112, height: 74)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                } else {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(themeManager.activeTheme.primaryAccent.opacity(0.18))
                                        .frame(width: 112, height: 74)
                                }

                                Image(systemName: "play.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(.white)
                                    .shadow(radius: 4)
                                    .frame(width: 112, height: 74)

                                if let duration = video.metadata.durationSeconds {
                                    Text(formatDuration(duration))
                                        .font(.caption2.monospacedDigit().weight(.bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(.black.opacity(0.72), in: Capsule())
                                        .padding(5)
                                }
                            }

                            VStack(alignment: .leading, spacing: 5) {
                                Text(video.metadata.originalFilename)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                Text(ByteCountFormatter.string(fromByteCount: video.metadata.originalByteSize, countStyle: .file))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                Text(video.createdAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            if video.isFavorite {
                                Image(systemName: "heart.fill")
                                    .foregroundStyle(.pink)
                                    .font(.caption)
                            }
                        }
                        .padding(12)
                        .secretBoxGlassCard(cornerRadius: 18, accent: themeManager.activeTheme.primaryAccent, prominence: 0.85)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            try? vaultVM.toggleFavorite(itemID: video.id, session: session, modelContext: modelContext)
                        } label: {
                            Label(l10n.text(.favorites), systemImage: video.isFavorite ? "heart.slash" : "heart")
                        }

                        Button {
                            itemToMove = video
                        } label: {
                            Label(l10n.text(.move), systemImage: "folder")
                        }

                        Button(role: .destructive) {
                            try? vaultVM.deleteItems(ids: [video.id], session: session, modelContext: modelContext)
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
            Image(systemName: "film.stack.fill")
                .font(.system(size: 52))
                .foregroundStyle(themeManager.activeTheme.primaryAccent)
            Text(l10n.text(.videosEmptyTitle))
                .font(.title3.weight(.bold))
            Text(l10n.text(.videosEmptySub))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)

            PhotosPicker(
                selection: $pickerItems,
                maxSelectionCount: 20,
                matching: .videos,
                photoLibrary: .shared()
            ) {
                Label(l10n.text(.videosAddFromLibrary), systemImage: "plus.circle.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 13)
                    .background(themeManager.activeTheme.primaryAccent, in: Capsule())
            }
        }
    }

    @MainActor
    private func importPickedVideos(_ items: [PhotosPickerItem]) async {
        pickerItems.removeAll()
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
                    categoryOverride: .video,
                    folderID: selectedFolderID,
                    session: session,
                    isPremium: storeManager.isPremiumUnlocked,
                    modelContext: modelContext,
                    localizedQuotaError: l10n.text(.quotaLimitReachedPrompt)
                )
                importedCount += 1
            } catch StorageError.quotaExceeded(let msg) {
                toastCenter.show(msg, kind: .warning, hapticsEnabled: themeManager.hapticsEnabled)
                onOpenPaywall()
                break
            } catch {
                toastCenter.show(error.localizedDescription, kind: .error, hapticsEnabled: themeManager.hapticsEnabled)
            }
        }

        if importedCount > 0 {
            toastCenter.show(
                l10n.isTurkish ? "\(importedCount) video şifrelendi." : "\(importedCount) video(s) encrypted.",
                kind: .success,
                hapticsEnabled: themeManager.hapticsEnabled
            )
        }
    }

    private func createVideoFolder() {
        let trimmed = newFolderTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        newFolderTitle = ""
        guard !trimmed.isEmpty else { return }
        do {
            let folder = try vaultVM.createFolder(
                title: trimmed,
                kind: .videoFolder,
                symbolName: "film.stack",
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

    private func formatDuration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let hrs = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }
}

// MARK: - AVKit + Custom Controls Zero-Temp-File Streaming Player

public struct SecureVideoPlayerView: View {
    public let video: DecryptedVaultItem
    public let session: UnlockedVaultSession
    public let fileStore: VaultFileStore
    public let themeManager: ThemeManager
    public let l10n: LocalizationManager

    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var streamLoader: SecureVideoStreamAssetLoader?
    @State private var playbackRate: Float = 1.0

    private let availableRates: [Float] = [0.5, 1.0, 1.25, 1.5, 2.0]

    public var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let player {
                VideoPlayer(player: player)
                    .ignoresSafeArea()
            } else {
                ProgressView()
                    .tint(.white)
            }

            VStack {
                HStack {
                    Button {
                        player?.pause()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.white)
                            .padding(10)
                    }

                    Spacer()

                    Text(video.metadata.originalFilename)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Spacer()

                    Menu {
                        ForEach(availableRates, id: \.self) { rate in
                            Button {
                                playbackRate = rate
                                player?.rate = rate
                            } label: {
                                Label(
                                    String(format: "%.2gx", rate),
                                    systemImage: playbackRate == rate ? "checkmark" : "gauge.with.needle"
                                )
                            }
                        }
                    } label: {
                        Text(String(format: "%.2gx", playbackRate))
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)

                Spacer()

                // Quick ±10s Skip Overlay Bar
                HStack(spacing: 36) {
                    Button {
                        seekBy(seconds: -10)
                    } label: {
                        Image(systemName: "gobackward.10")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(12)
                            .background(.black.opacity(0.55), in: Circle())
                    }

                    Button {
                        seekBy(seconds: 10)
                    } label: {
                        Image(systemName: "goforward.10")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(12)
                            .background(.black.opacity(0.55), in: Circle())
                    }
                }
                .padding(.bottom, 42)
            }
        }
        .onAppear {
            prepareEncryptedStreamPlayer()
        }
        .onDisappear {
            player?.pause()
            player?.replaceCurrentItem(with: nil)
            player = nil
            streamLoader = nil
        }
    }

    private func prepareEncryptedStreamPlayer() {
        let encryptedURL = fileStore.resolveBlobURL(
            partitionID: video.partitionID,
            relativePath: video.relativeCiphertextPath
        )
        let loader = SecureVideoStreamAssetLoader(
            encryptedFileURL: encryptedURL,
            partitionID: video.partitionID,
            fileKey: session.keyRing.fileKey,
            utTypeIdentifier: video.metadata.utTypeIdentifier,
            fileExtension: video.metadata.fileExtension
        )
        let item = loader.makePlayerItem(fileExtension: video.metadata.fileExtension)
        let avPlayer = AVPlayer(playerItem: item)
        self.streamLoader = loader
        self.player = avPlayer
        avPlayer.play()
    }

    private func seekBy(seconds: Double) {
        guard let player else { return }
        let current = CMTimeGetSeconds(player.currentTime())
        let target = max(0, current + seconds)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
    }
}
