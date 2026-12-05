import SwiftUI
import UniformTypeIdentifiers
import SwiftData

/// FileDocument wrapper enabling direct export of encrypted `.sbxbackup` archives to Apple Files / iCloud Drive / external drives.
public struct SecretBoxBackupFileDocument: FileDocument {
    public static var readableContentTypes: [UTType] { [.data] }
    public let sourceTempURL: URL

    public init(sourceTempURL: URL) {
        self.sourceTempURL = sourceTempURL
    }

    public init(configuration: ReadConfiguration) throws {
        throw CocoaError(.fileReadUnsupportedScheme)
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(url: sourceTempURL, options: .immediate)
    }
}

public struct BackupRestoreView: View {
    public let session: UnlockedVaultSession
    public let vaultVM: VaultSessionViewModel
    public let themeManager: ThemeManager
    public let l10n: LocalizationManager
    public let toastCenter: ToastBannerCenter

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var exportPassword: String = ""
    @State private var exportConfirmPassword: String = ""
    @State private var restorePassword: String = ""
    @State private var selectedRestoreURL: URL?

    @State private var isRunningOperation: Bool = false
    @State private var operationProgress: Double = 0.0

    @State private var generatedBackupURL: URL?
    @State private var showFileExporter: Bool = false
    @State private var showFileImporter: Bool = false

    public var body: some View {
        NavigationStack {
            ZStack {
                AnimatedAuroraBackground(themeManager: themeManager)

                ScrollView {
                    VStack(spacing: 20) {
                        criticalCustodyWarningBanner

                        if isRunningOperation {
                            progressCard
                        }

                        createBackupCard
                        restoreBackupCard
                    }
                    .padding(18)
                }
            }
            .navigationTitle(l10n.text(.backupScreenTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(l10n.text(.done)) { dismiss() }
                }
            }
            .fileExporter(
                isPresented: $showFileExporter,
                document: generatedBackupURL.map { SecretBoxBackupFileDocument(sourceTempURL: $0) },
                contentType: .data,
                defaultFilename: generatedBackupURL?.lastPathComponent ?? "SecretBox.sbxbackup"
            ) { result in
                if let url = generatedBackupURL {
                    SecureTempWorkspace.shared.shredFile(at: url)
                    generatedBackupURL = nil
                }
                switch result {
                case .success:
                    vaultVM.recordSuccessfulBackup()
                    toastCenter.show(l10n.text(.backupSuccessMessage), kind: .success, hapticsEnabled: themeManager.hapticsEnabled)
                case .failure(let error):
                    toastCenter.show(error.localizedDescription, kind: .error, hapticsEnabled: themeManager.hapticsEnabled)
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.data, .item],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    selectedRestoreURL = urls.first
                case .failure(let error):
                    toastCenter.show(error.localizedDescription, kind: .error, hapticsEnabled: themeManager.hapticsEnabled)
                }
            }
        }
    }

    private var criticalCustodyWarningBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(l10n.text(.backupCriticalWarningTitle))
                    .font(.subheadline.weight(.bold))
            }

            Text(l10n.text(.backupCriticalWarningBody))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .secretBoxGlassCard(cornerRadius: 20, accent: .orange, prominence: 0.9)
    }

    private var progressCard: some View {
        VStack(spacing: 10) {
            ProgressView(value: operationProgress)
                .tint(themeManager.activeTheme.primaryAccent)
            Text("\(Int(operationProgress * 100))%")
                .font(.caption.monospacedDigit().weight(.bold))
                .foregroundStyle(themeManager.activeTheme.primaryAccent)
        }
        .padding(16)
        .secretBoxGlassCard(cornerRadius: 18, accent: themeManager.activeTheme.primaryAccent)
    }

    private var createBackupCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(l10n.text(.backupCreateSection), systemImage: "externaldrive.fill.badge.plus")
                .font(.headline.weight(.bold))

            SecureField(l10n.text(.backupPasswordPlaceholder), text: $exportPassword)
                .textContentType(.newPassword)
                .padding(12)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))

            SecureField(l10n.text(.backupConfirmPasswordPlaceholder), text: $exportConfirmPassword)
                .textContentType(.newPassword)
                .padding(12)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))

            Button {
                Task { await runCreateBackup() }
            } label: {
                HStack {
                    Image(systemName: "lock.doc.fill")
                    Text(l10n.text(.backupExportCTA))
                        .fontWeight(.bold)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(themeManager.activeTheme.primaryAccent, in: RoundedRectangle(cornerRadius: 14))
            }
            .disabled(isRunningOperation || exportPassword.count < 8 || exportPassword != exportConfirmPassword)
            .buttonStyle(.plain)
        }
        .padding(18)
        .secretBoxGlassCard(cornerRadius: 22, accent: themeManager.activeTheme.primaryAccent)
    }

    private var restoreBackupCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(l10n.text(.backupRestoreSection), systemImage: "arrow.clockwise.icloud.fill")
                .font(.headline.weight(.bold))

            Button {
                showFileImporter = true
            } label: {
                HStack {
                    Image(systemName: "folder.fill")
                    Text(selectedRestoreURL?.lastPathComponent ?? l10n.text(.backupSelectFileCTA))
                        .lineLimit(1)
                    Spacer()
                }
                .font(.subheadline.weight(.medium))
                .padding(12)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)

            SecureField(l10n.text(.backupPasswordPlaceholder), text: $restorePassword)
                .textContentType(.password)
                .padding(12)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))

            Button {
                Task { await runRestoreBackup() }
            } label: {
                HStack {
                    Image(systemName: "checkmark.shield.fill")
                    Text(l10n.text(.backupRestoreCTA))
                        .fontWeight(.bold)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color(red: 0.10, green: 0.72, blue: 0.50), in: RoundedRectangle(cornerRadius: 14))
            }
            .disabled(isRunningOperation || selectedRestoreURL == nil || restorePassword.isEmpty)
            .buttonStyle(.plain)
        }
        .padding(18)
        .secretBoxGlassCard(cornerRadius: 22, accent: Color(red: 0.10, green: 0.72, blue: 0.50))
    }

    @MainActor
    private func runCreateBackup() async {
        isRunningOperation = true
        operationProgress = 0.02
        defer { isRunningOperation = false }

        let service = EncryptedBackupService(fileStore: vaultVM.fileStore)
        do {
            let archiveURL = try await service.exportEncryptedBackup(
                password: exportPassword,
                confirmPassword: exportConfirmPassword,
                keyRing: session.keyRing,
                modelContext: modelContext
            ) { prog in
                Task { @MainActor in
                    operationProgress = prog
                }
            }
            exportPassword = ""
            exportConfirmPassword = ""
            generatedBackupURL = archiveURL
            showFileExporter = true
        } catch {
            toastCenter.show(error.localizedDescription, kind: .error, hapticsEnabled: themeManager.hapticsEnabled)
        }
    }

    @MainActor
    private func runRestoreBackup() async {
        guard let url = selectedRestoreURL else { return }
        isRunningOperation = true
        operationProgress = 0.05
        defer { isRunningOperation = false }

        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }

        let service = EncryptedBackupService(fileStore: vaultVM.fileStore)
        do {
            _ = try await service.restoreEncryptedBackup(
                from: url,
                password: restorePassword,
                keyRing: session.keyRing,
                modelContext: modelContext
            ) { prog in
                Task { @MainActor in
                    operationProgress = prog
                }
            }
            restorePassword = ""
            selectedRestoreURL = nil
            vaultVM.loadUnlockedPartition(session: session, modelContext: modelContext)
            toastCenter.show(l10n.text(.backupRestoreSuccessMessage), kind: .success, hapticsEnabled: themeManager.hapticsEnabled)
        } catch {
            toastCenter.show(error.localizedDescription, kind: .error, hapticsEnabled: themeManager.hapticsEnabled)
        }
    }
}
