import SwiftUI
import SwiftData

public struct DashboardView: View {
    public let session: UnlockedVaultSession
    public let vaultVM: VaultSessionViewModel
    public let authManager: AuthenticationManager
    public let storeManager: StoreKitManager
    public let screenMonitor: ScreenSecurityMonitor
    public let themeManager: ThemeManager
    public let l10n: LocalizationManager
    public let autoLockSeconds: Int
    public let toastCenter: ToastBannerCenter
    @Binding public var selectedTab: VaultMainTab
    public let onOpenSettings: () -> Void
    public let onOpenPaywall: () -> Void
    public let onOpenBackup: () -> Void
    public let onLockRequested: () -> Void

    @Environment(\.modelContext) private var modelContext
    @State private var showQuickAddSheet: Bool = false
    @State private var showCreateFolderAlert: Bool = false
    @State private var newFolderTitle: String = ""
    @State private var ringAnimatedProgress: Double = 0.0
    @State private var heroBoltAnimation: CGFloat = 1.0

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    vaultHeroHeader
                    metricsGrid
                    storageRingCard
                    if !storeManager.isPremiumUnlocked {
                        premiumUpgradeCard
                    }
                    recentFilesSection
                    customFoldersSection
                    verifiedSecurityPostureCard
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 108)
            }
            .background(Color.clear)
            .navigationTitle(l10n.text(.dashControlCenter))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        HapticsManager.rigidVaultClick(enabled: themeManager.hapticsEnabled)
                        onLockRequested()
                    } label: {
                        Label(l10n.text(.dashLockNow), systemImage: "lock.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(themeManager.activeTheme.primaryAccent)
                    }
                    .accessibilityIdentifier("dashboard_lock_button")
                }

                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        Button {
                            showQuickAddSheet = true
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                                .foregroundStyle(themeManager.activeTheme.primaryAccent)
                        }
                        .accessibilityLabel(l10n.text(.dashQuickAdd))

                        Button {
                            onOpenSettings()
                        } label: {
                            Image(systemName: "gearshape.fill")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.primary)
                        }
                        .accessibilityLabel(l10n.text(.settingsTitle))
                        .accessibilityIdentifier("dashboard_settings_button")
                    }
                }
            }
            .confirmationDialog(l10n.text(.dashQuickAdd), isPresented: $showQuickAddSheet, titleVisibility: .visible) {
                Button(l10n.text(.tabPhotos)) { selectedTab = .photos }
                Button(l10n.text(.tabVideos)) { selectedTab = .videos }
                Button(l10n.text(.tabFiles)) { selectedTab = .documents }
                Button(l10n.text(.notesNewNote)) { selectedTab = .notes }
                Button(l10n.text(.cancel), role: .cancel) {}
            }
            .alert(l10n.text(.dashNewFolder), isPresented: $showCreateFolderAlert) {
                TextField(l10n.isTurkish ? "Klasör adı" : "Folder name", text: $newFolderTitle)
                Button(l10n.text(.cancel), role: .cancel) { newFolderTitle = "" }
                Button(l10n.text(.create)) {
                    createMixedFolder()
                }
            }
            .onAppear {
                vaultVM.refreshStorageMetrics(partitionID: session.keyRing.partitionID)
                withAnimation(.easeOut(duration: 0.85)) {
                    ringAnimatedProgress = calculatedVaultUsageFraction
                }
            }
        }
    }

    // MARK: - Sections

    private var vaultHeroHeader: some View {
        HStack(spacing: 16) {
            ZStack {
                VaultDoorCanvasView(
                    accent: themeManager.activeTheme.primaryAccent,
                    dialDegrees: 32,
                    boltRetraction: heroBoltAnimation
                )
                .frame(width: 72, height: 72)

                Image(systemName: "checkmark.shield.fill")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 8, height: 8)
                    Text(l10n.text(.dashVaultUnlocked))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.green)
                }

                Text(l10n.text(.appName))
                    .font(.title3.weight(.bold))

                Text(
                    storeManager.isPremiumUnlocked
                        ? l10n.text(.dashPremiumActive)
                        : l10n.text(.brandFooter)
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 0)

            Button {
                HapticsManager.rigidVaultClick(enabled: themeManager.hapticsEnabled)
                onLockRequested()
            } label: {
                Image(systemName: "lock.rotation")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(
                        Circle().fill(
                            LinearGradient(
                                colors: [
                                    themeManager.activeTheme.primaryAccent,
                                    themeManager.activeTheme.secondaryGlow
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(l10n.text(.dashLockNow))
        }
        .padding(18)
        .secretBoxGlassCard(cornerRadius: 24, accent: themeManager.activeTheme.primaryAccent, prominence: 1.25)
    }

    private var metricsGrid: some View {
        let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        return LazyVGrid(columns: columns, spacing: 12) {
            metricTile(
                title: l10n.text(.dashPhotosCount),
                count: vaultVM.photos.count,
                symbol: "photo.stack.fill",
                tint: Color(red: 0.55, green: 0.36, blue: 0.96)
            ) { selectedTab = .photos }

            metricTile(
                title: l10n.text(.dashVideosCount),
                count: vaultVM.videos.count,
                symbol: "film.stack.fill",
                tint: Color(red: 0.24, green: 0.56, blue: 0.98)
            ) { selectedTab = .videos }

            metricTile(
                title: l10n.text(.dashDocsCount),
                count: vaultVM.documents.count,
                symbol: "doc.text.fill",
                tint: Color(red: 0.12, green: 0.78, blue: 0.58)
            ) { selectedTab = .documents }

            metricTile(
                title: l10n.text(.dashNotesCount),
                count: vaultVM.notes.count,
                symbol: "lock.doc.fill",
                tint: Color(red: 0.95, green: 0.62, blue: 0.22)
            ) { selectedTab = .notes }
        }
    }

    private func metricTile(
        title: String,
        count: Int,
        symbol: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 42, height: 42)
                    .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 13, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(count)")
                        .font(.title3.monospacedDigit().weight(.bold))
                        .foregroundStyle(.primary)
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .secretBoxGlassCard(cornerRadius: 20, accent: tint, prominence: 0.9)
        }
        .buttonStyle(.plain)
    }

    private var storageRingCard: some View {
        HStack(spacing: 20) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.10), lineWidth: 11)
                    .frame(width: 92, height: 92)

                Circle()
                    .trim(from: 0, to: max(0.03, ringAnimatedProgress))
                    .stroke(
                        AngularGradient(
                            colors: [
                                themeManager.activeTheme.primaryAccent,
                                themeManager.activeTheme.secondaryGlow,
                                Color.cyan,
                                themeManager.activeTheme.primaryAccent
                            ],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 11, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: 92, height: 92)

                VStack(spacing: 1) {
                    Image(systemName: "internaldrive.fill")
                        .font(.caption)
                        .foregroundStyle(themeManager.activeTheme.primaryAccent)
                    Text(ByteCountFormatter.string(fromByteCount: vaultVM.usedStorageBytes, countStyle: .file))
                        .font(.caption2.monospacedDigit().weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(l10n.text(.dashStorageTitle))
                    .font(.subheadline.weight(.bold))

                HStack {
                    Text(l10n.text(.dashVaultUsed))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: vaultVM.usedStorageBytes, countStyle: .file))
                        .font(.caption.monospacedDigit().weight(.semibold))
                }

                HStack {
                    Text(l10n.text(.dashDeviceFree))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: vaultVM.availableStorageBytes, countStyle: .file))
                        .font(.caption.monospacedDigit().weight(.semibold))
                }

                Button {
                    onOpenBackup()
                } label: {
                    Label(l10n.text(.backupScreenTitle), systemImage: "externaldrive.badge.checkmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(themeManager.activeTheme.primaryAccent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(18)
        .secretBoxGlassCard(cornerRadius: 22, accent: themeManager.activeTheme.primaryAccent)
    }

    private var premiumUpgradeCard: some View {
        Button {
            onOpenPaywall()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "crown.fill")
                    .font(.title2)
                    .foregroundStyle(Color.yellow)
                    .frame(width: 46, height: 46)
                    .background(Color.yellow.opacity(0.15), in: RoundedRectangle(cornerRadius: 14))

                VStack(alignment: .leading, spacing: 4) {
                    Text(l10n.text(.dashUpgradeBannerTitle))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                    Text(l10n.text(.dashUpgradeBannerSub))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .secretBoxGlassCard(cornerRadius: 22, accent: .yellow, prominence: 1.1)
        }
        .buttonStyle(.plain)
    }

    private var recentFilesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(l10n.text(.dashRecentItems))
                    .font(.headline.weight(.bold))
                Spacer()
                Button(l10n.text(.dashQuickAdd)) {
                    showQuickAddSheet = true
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(themeManager.activeTheme.primaryAccent)
            }

            if vaultVM.recentItems.isEmpty {
                Text(l10n.text(.dashNoRecentItems))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .secretBoxGlassCard(cornerRadius: 18, accent: themeManager.activeTheme.primaryAccent, prominence: 0.6)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(vaultVM.recentItems) { item in
                            Button {
                                switch item.category {
                                case .photo: selectedTab = .photos
                                case .video: selectedTab = .videos
                                case .document, .audio: selectedTab = .documents
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    ZStack {
                                        if let thumb = vaultVM.thumbnailImage(for: item, keyRing: session.keyRing) {
                                            Image(uiImage: thumb)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 112, height: 84)
                                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        } else {
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(themeManager.activeTheme.primaryAccent.opacity(0.16))
                                                .frame(width: 112, height: 84)
                                                .overlay(
                                                    Image(systemName: symbolForCategory(item.category))
                                                        .font(.title2)
                                                        .foregroundStyle(themeManager.activeTheme.primaryAccent)
                                                )
                                        }
                                    }

                                    Text(item.metadata.originalFilename)
                                        .font(.caption2.weight(.semibold))
                                        .lineLimit(1)
                                        .frame(width: 112, alignment: .leading)
                                        .foregroundStyle(.primary)

                                    Text(ByteCountFormatter.string(fromByteCount: item.metadata.originalByteSize, countStyle: .file))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(10)
                                .secretBoxGlassCard(cornerRadius: 16, accent: themeManager.activeTheme.primaryAccent, prominence: 0.8)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var customFoldersSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(l10n.text(.dashCustomFolders))
                    .font(.headline.weight(.bold))
                Spacer()
                Button {
                    showCreateFolderAlert = true
                } label: {
                    Label(l10n.text(.dashNewFolder), systemImage: "folder.badge.plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(themeManager.activeTheme.primaryAccent)
                }
            }

            if vaultVM.folders.isEmpty {
                Button {
                    showCreateFolderAlert = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "folder.fill.badge.plus")
                            .font(.title3)
                            .foregroundStyle(themeManager.activeTheme.primaryAccent)
                        Text(l10n.isTurkish ? "Özel şifreli klasör oluşturmak için dokunun" : "Tap to create your first encrypted custom folder")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(15)
                    .secretBoxGlassCard(cornerRadius: 18, accent: themeManager.activeTheme.primaryAccent, prominence: 0.7)
                }
                .buttonStyle(.plain)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(vaultVM.folders) { folder in
                            let itemCount = vaultVM.items.filter { $0.folderID == folder.id }.count
                            Button {
                                switch folder.folderKind {
                                case .photoAlbum: selectedTab = .photos
                                case .videoFolder: selectedTab = .videos
                                case .documentFolder, .mixed: selectedTab = .documents
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: folder.metadata.symbolName)
                                        .font(.title3)
                                        .foregroundStyle(Color(hex: folder.metadata.accentHex))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(folder.metadata.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text("\(itemCount)")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .secretBoxGlassCard(cornerRadius: 16, accent: Color(hex: folder.metadata.accentHex))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    /// Strictly truthful, verifiable security indicators — zero fake scores or fabricated scans.
    private var verifiedSecurityPostureCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                    .foregroundStyle(themeManager.activeTheme.primaryAccent)
                Text(l10n.text(.dashSecurityPosture))
                    .font(.subheadline.weight(.bold))
                Spacer()
                Button(l10n.text(.settingsTitle)) {
                    onOpenSettings()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(themeManager.activeTheme.primaryAccent)
            }

            Divider().opacity(0.25)

            postureRow(
                icon: "faceid",
                label: l10n.text(.settingsFaceIDToggle),
                value: authManager.isFaceIDEnabled ? l10n.text(.dashFaceIDActive) : l10n.text(.dashFaceIDInactive),
                isPositive: authManager.isFaceIDEnabled
            )

            postureRow(
                icon: "clock.badge.checkmark",
                label: l10n.text(.dashAutoLockLabel),
                value: formattedAutoLockLabel,
                isPositive: autoLockSeconds <= 300
            )

            postureRow(
                icon: "eye.slash.circle.fill",
                label: l10n.text(.settingsScreenShield),
                value: screenMonitor.protectDuringScreenCapture
                    ? l10n.text(.dashCaptureShieldOn)
                    : (l10n.isTurkish ? "Kapalı" : "Disabled"),
                isPositive: screenMonitor.protectDuringScreenCapture
            )

            postureRow(
                icon: "externaldrive.fill.badge.timemachine",
                label: l10n.text(.dashLastBackup),
                value: vaultVM.lastEncryptedBackupDate.map {
                    $0.formatted(date: .abbreviated, time: .shortened)
                } ?? l10n.text(.dashNeverBackedUp),
                isPositive: vaultVM.lastEncryptedBackupDate != nil
            )
        }
        .padding(18)
        .secretBoxGlassCard(cornerRadius: 22, accent: themeManager.activeTheme.primaryAccent)
    }

    private func postureRow(icon: String, label: String, value: String, isPositive: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(isPositive ? Color.green : Color.orange)
                .frame(width: 24)

            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            Text(value)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
        }
    }

    // MARK: - Helpers

    private var calculatedVaultUsageFraction: Double {
        let used = Double(max(0, vaultVM.usedStorageBytes))
        let free = Double(max(1, vaultVM.availableStorageBytes))
        let ratio = used / (used + free)
        return min(0.98, max(used > 0 ? 0.06 : 0.02, ratio))
    }

    private var formattedAutoLockLabel: String {
        switch autoLockSeconds {
        case 0: return l10n.text(.autoLockImmediate)
        case 30: return l10n.text(.autoLock30s)
        case 60: return l10n.text(.autoLock1m)
        case 300: return l10n.text(.autoLock5m)
        default: return l10n.text(.autoLock15m)
        }
    }

    private func symbolForCategory(_ category: VaultItemCategory) -> String {
        switch category {
        case .photo: return "photo.fill"
        case .video: return "film.fill"
        case .audio: return "waveform"
        case .document: return "doc.fill"
        }
    }

    private func createMixedFolder() {
        let trimmed = newFolderTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        newFolderTitle = ""
        guard !trimmed.isEmpty else { return }
        do {
            _ = try vaultVM.createFolder(
                title: trimmed,
                kind: .mixed,
                session: session,
                isPremium: storeManager.isPremiumUnlocked,
                modelContext: modelContext,
                localizedQuotaError: l10n.text(.quotaLimitReachedPrompt)
            )
            toastCenter.show(
                l10n.isTurkish ? "Şifreli klasör oluşturuldu." : "Encrypted folder created.",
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
}
