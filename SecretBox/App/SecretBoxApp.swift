import SwiftUI
import SwiftData

@main
struct SecretBoxApp: App {
    private let modelContainer: ModelContainer

    init() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--uitesting-reset") {
            try? SystemKeychainService.shared.deleteAll()
            if let domain = Bundle.main.bundleIdentifier {
                UserDefaults.standard.removePersistentDomain(forName: domain)
            }
        }
        #endif

        let schema = Schema([
            VaultItemRecord.self,
            VaultFolderRecord.self,
            SecureNoteRecord.self
        ])

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dbDir = appSupport.appendingPathComponent("SecretBoxDatabase", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: dbDir,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]
        )
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        var mutableDBDir = dbDir
        try? mutableDBDir.setResourceValues(resourceValues)

        let storeURL = dbDir.appendingPathComponent("SecretBoxStore.sqlite")
        let config = ModelConfiguration(schema: schema, url: storeURL, cloudKitDatabase: .none)

        do {
            self.modelContainer = try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Failed to initialize local encrypted metadata store: \(error.localizedDescription)")
        }
    }

    var body: some Scene {
        WindowGroup {
            AppRootCoordinatorView()
                .modelContainer(modelContainer)
        }
    }
}
