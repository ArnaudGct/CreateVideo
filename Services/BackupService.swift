import Foundation
import AppKit

public struct BackupManifest: Codable {
    public let appVersion: String
    public let exportDate: Date
    public let deviceHostName: String
    public let templateNames: [String]
    public let clientNames: [String]
    public let parameters: [ProjectParameter]
    public let projectNameSeparator: String
    public let openInFinderAfterCreation: Bool
    public let quitAfterCreation: Bool
    
    public init(
        appVersion: String = "1.0.1",
        exportDate: Date = Date(),
        deviceHostName: String = Host.current().localizedName ?? "Mac",
        templateNames: [String],
        clientNames: [String],
        parameters: [ProjectParameter],
        projectNameSeparator: String,
        openInFinderAfterCreation: Bool,
        quitAfterCreation: Bool
    ) {
        self.appVersion = appVersion
        self.exportDate = exportDate
        self.deviceHostName = deviceHostName
        self.templateNames = templateNames
        self.clientNames = clientNames
        self.parameters = parameters
        self.projectNameSeparator = projectNameSeparator
        self.openInFinderAfterCreation = openInFinderAfterCreation
        self.quitAfterCreation = quitAfterCreation
    }
}

public enum BackupError: LocalizedError {
    case stagingDirectoryCreationFailed
    case manifestCreationFailed
    case compressionFailed(String)
    case extractionFailed(String)
    case invalidBackupArchive
    case restoreFailed(String)
    
    public var errorDescription: String? {
        switch self {
        case .stagingDirectoryCreationFailed:
            return "Impossible de créer le dossier temporaire pour la sauvegarde."
        case .manifestCreationFailed:
            return "Impossible de générer le fichier descriptif (manifest.json)."
        case .compressionFailed(let msg):
            return "Erreur lors de la compression de l'archive : \(msg)"
        case .extractionFailed(let msg):
            return "Erreur lors de l'extraction de l'archive : \(msg)"
        case .invalidBackupArchive:
            return "Le fichier sélectionné n'est pas une archive CreateVideo valide ou est corrompu."
        case .restoreFailed(let msg):
            return "Erreur lors de la restauration des données : \(msg)"
        }
    }
}

public class BackupService {
    public static let shared = BackupService()
    
    private let fileManager = FileManager.default
    
    private var defaultTemplatesDirectory: URL {
        FileManagerService.shared.defaultTemplatesDirectory
    }
    
    private init() {}
    
    // MARK: - Exportation
    
    public func exportBackup(to destinationURL: URL) throws {
        let tempBase = fileManager.temporaryDirectory.appendingPathComponent("CreateVideo_Export_\(UUID().uuidString)")
        let stagingTemplatesDir = tempBase.appendingPathComponent("templates_data")
        
        do {
            try fileManager.createDirectory(at: stagingTemplatesDir, withIntermediateDirectories: true, attributes: nil)
        } catch {
            throw BackupError.stagingDirectoryCreationFailed
        }
        
        defer {
            try? fileManager.removeItem(at: tempBase)
        }
        
        // 1. Collecter les métadonnées
        let templates = FileManagerService.shared.getTemplates()
        let clients = ClientService.shared.getClients()
        let preferences = PreferencesService.shared
        
        let manifest = BackupManifest(
            templateNames: templates.map { $0.name },
            clientNames: clients.map { $0.name },
            parameters: preferences.customParameters,
            projectNameSeparator: preferences.projectNameSeparator,
            openInFinderAfterCreation: preferences.openInFinderAfterCreation,
            quitAfterCreation: preferences.quitAfterCreation
        )
        
        let manifestURL = tempBase.appendingPathComponent("manifest.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        
        do {
            let data = try encoder.encode(manifest)
            try data.write(to: manifestURL)
        } catch {
            throw BackupError.manifestCreationFailed
        }
        
        // 2. Copier l'intégralité du dossier templates (y compris .clients_data)
        if fileManager.fileExists(atPath: defaultTemplatesDirectory.path) {
            do {
                let items = try fileManager.contentsOfDirectory(at: defaultTemplatesDirectory, includingPropertiesForKeys: nil, options: [])
                for item in items {
                    let dest = stagingTemplatesDir.appendingPathComponent(item.lastPathComponent)
                    try fileManager.copyItem(at: item, to: dest)
                }
            } catch {
                print("Erreur copie templates dans staging: \(error)")
            }
        }
        
        // 3. Si le fichier de destination existe déjà, le supprimer
        if fileManager.fileExists(atPath: destinationURL.path) {
            try? fileManager.removeItem(at: destinationURL)
        }
        
        // 4. Compresser avec /usr/bin/ditto
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--sequesterRsrc", tempBase.path, destinationURL.path]
        
        let pipe = Pipe()
        process.standardError = pipe
        
        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus != 0 {
                let errData = pipe.fileHandleForReading.readDataToEndOfFile()
                let errMsg = String(data: errData, encoding: .utf8) ?? "Code \(process.terminationStatus)"
                throw BackupError.compressionFailed(errMsg)
            }
        } catch {
            throw BackupError.compressionFailed(error.localizedDescription)
        }
    }
    
    // MARK: - Inspection avant restauration
    
    public func inspectBackup(at fileURL: URL) throws -> BackupManifest {
        let tempExtract = fileManager.temporaryDirectory.appendingPathComponent("CreateVideo_Inspect_\(UUID().uuidString)")
        
        try? fileManager.createDirectory(at: tempExtract, withIntermediateDirectories: true, attributes: nil)
        
        defer {
            try? fileManager.removeItem(at: tempExtract)
        }
        
        // Extraire l'archive
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", fileURL.path, tempExtract.path]
        
        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus != 0 {
                throw BackupError.extractionFailed("L'archive n'a pas pu être décompressée.")
            }
        } catch {
            throw BackupError.extractionFailed(error.localizedDescription)
        }
        
        // Lire manifest.json
        let manifestURL = tempExtract.appendingPathComponent("manifest.json")
        guard fileManager.fileExists(atPath: manifestURL.path),
              let data = try? Data(contentsOf: manifestURL) else {
            throw BackupError.invalidBackupArchive
        }
        
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        
        guard let manifest = try? decoder.decode(BackupManifest.self, from: data) else {
            throw BackupError.invalidBackupArchive
        }
        
        return manifest
    }
    
    // MARK: - Importation / Restauration
    
    public func importBackup(from fileURL: URL) throws {
        let tempExtract = fileManager.temporaryDirectory.appendingPathComponent("CreateVideo_Import_\(UUID().uuidString)")
        
        try? fileManager.createDirectory(at: tempExtract, withIntermediateDirectories: true, attributes: nil)
        
        defer {
            try? fileManager.removeItem(at: tempExtract)
        }
        
        // 1. Décompresser avec /usr/bin/ditto
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", fileURL.path, tempExtract.path]
        
        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus != 0 {
                throw BackupError.extractionFailed("Extraction échouée.")
            }
        } catch {
            throw BackupError.extractionFailed(error.localizedDescription)
        }
        
        // 2. Valider le manifest.json
        let manifestURL = tempExtract.appendingPathComponent("manifest.json")
        guard fileManager.fileExists(atPath: manifestURL.path),
              let data = try? Data(contentsOf: manifestURL) else {
            throw BackupError.invalidBackupArchive
        }
        
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let manifest = try? decoder.decode(BackupManifest.self, from: data) else {
            throw BackupError.invalidBackupArchive
        }
        
        let staging = tempExtract.appendingPathComponent("templates_data")
        try Workspace.migrateLegacyLibrary(staging)
        try ClientSources(library: staging).migrate()

        // 3. Restaurer les préférences et paramètres
        let preferences = PreferencesService.shared
        preferences.customParameters = manifest.parameters
        preferences.projectNameSeparator = manifest.projectNameSeparator
        preferences.openInFinderAfterCreation = manifest.openInFinderAfterCreation
        preferences.quitAfterCreation = manifest.quitAfterCreation
        
        // 4. Restaurer les templates et données clients
        let stagingTemplatesDir = tempExtract.appendingPathComponent("templates_data")
        if fileManager.fileExists(atPath: stagingTemplatesDir.path) {
            // Créer le dossier cible s'il n'existe pas
            if !fileManager.fileExists(atPath: defaultTemplatesDirectory.path) {
                try? fileManager.createDirectory(at: defaultTemplatesDirectory, withIntermediateDirectories: true, attributes: nil)
            }
            
            do {
                let items = try fileManager.contentsOfDirectory(at: stagingTemplatesDir, includingPropertiesForKeys: nil, options: [])
                for item in items {
                    let dest = defaultTemplatesDirectory.appendingPathComponent(item.lastPathComponent)
                    if fileManager.fileExists(atPath: dest.path) {
                        try fileManager.removeItem(at: dest)
                    }
                    try fileManager.copyItem(at: item, to: dest)
                }
            } catch {
                throw BackupError.restoreFailed("Erreur lors de la copie des templates : \(error.localizedDescription)")
            }
        }
    }
}
