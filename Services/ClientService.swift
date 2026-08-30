import Foundation
import AppKit

public class ClientService {
    public static let shared = ClientService()
    
    private let fileManager = FileManager.default
    
    // Chemin vers le dossier racine des templates
    private var rootDirectory: URL {
        FileManagerService.shared.defaultTemplatesDirectory
    }
    
    // Dossier interne caché pour les données clients
    private var clientsDataDirectory: URL {
        let dir = rootDirectory.appendingPathComponent(".clients_data")
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        }
        return dir
    }
    
    // Fichier clients.json stocké dans .clients_data
    private var clientsJSONURL: URL {
        clientsDataDirectory.appendingPathComponent("clients.json")
    }
    
    // Dossier contenant les structures personnalisées de chaque client
    public var clientStructuresDirectory: URL {
        let dir = clientsDataDirectory.appendingPathComponent("structures")
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        }
        return dir
    }
    
    public init() {
        migrateOldDataIfNeeded()
    }
    
    private func migrateOldDataIfNeeded() {
        // Migration de l'ancien clients.json à la racine des templates
        let oldJSON = rootDirectory.appendingPathComponent("clients.json")
        if fileManager.fileExists(atPath: oldJSON.path) && !fileManager.fileExists(atPath: clientsJSONURL.path) {
            try? fileManager.moveItem(at: oldJSON, to: clientsJSONURL)
        } else if fileManager.fileExists(atPath: oldJSON.path) {
            try? fileManager.removeItem(at: oldJSON)
        }
        
        // Suppression/nettoyage de l'ancien dossier ClientsStructures visible
        let oldStructures = rootDirectory.appendingPathComponent("ClientsStructures")
        if fileManager.fileExists(atPath: oldStructures.path) {
            try? fileManager.removeItem(at: oldStructures)
        }
    }
    
    // MARK: - CRUD Clients
    
    public func getClients() -> [Client] {
        guard fileManager.fileExists(atPath: clientsJSONURL.path),
              let data = try? Data(contentsOf: clientsJSONURL),
              let clients = try? JSONDecoder().decode([Client].self, from: data) else {
            return []
        }
        return clients.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
    
    public func saveClients(_ clients: [Client]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        if let data = try? encoder.encode(clients) {
            try? data.write(to: clientsJSONURL)
            AutoBackupManager.shared.scheduleAutoBackup()
        }
    }
    
    public func createClient(name: String, notes: String = "", structureMode: ClientStructureMode = .standard) -> Client {
        var clients = getClients()
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? "Nouveau Client" : trimmedName
        
        let client = Client(
            name: finalName,
            notes: notes,
            structureMode: structureMode
        )
        clients.append(client)
        saveClients(clients)
        
        if structureMode == .fullyCustom {
            initializeCustomStructure(for: client)
        }
        
        return client
    }
    
    public func updateClient(_ client: Client) {
        var clients = getClients()
        if let index = clients.firstIndex(where: { $0.id == client.id }) {
            var updated = client
            updated.updatedAt = Date()
            clients[index] = updated
            saveClients(clients)
            
            if updated.structureMode == .fullyCustom && !hasCustomStructure(for: updated) {
                initializeCustomStructure(for: updated)
            }
        }
    }
    
    public func deleteClient(_ client: Client) {
        var clients = getClients()
        clients.removeAll { $0.id == client.id }
        saveClients(clients)
        deleteCustomStructure(for: client)
        let filesDir = clientsDataDirectory.appendingPathComponent("files").appendingPathComponent(client.id.uuidString)
        if fileManager.fileExists(atPath: filesDir.path) {
            try? fileManager.removeItem(at: filesDir)
        }
    }
    
    // MARK: - Gestion des fichiers personnalisés (Mode Synchronisé)
    
    public func clientFilesDirectory(for client: Client) -> URL {
        let dir = clientsDataDirectory.appendingPathComponent("files").appendingPathComponent(client.id.uuidString)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        }
        return dir
    }
    
    public func getStoredFileURL(for client: Client, customFile: ClientCustomFile) -> URL {
        clientFilesDirectory(for: client).appendingPathComponent(customFile.storedFileName)
    }
    
    public func addCustomFile(
        for client: inout Client,
        from sourceURL: URL,
        relativeFolderPath: String,
        targetFileName: String
    ) -> ClientCustomFile? {
        let dir = clientFilesDirectory(for: client)
        let fileId = UUID()
        let ext = sourceURL.pathExtension
        let storedFileName = "\(fileId.uuidString).\(ext.isEmpty ? "file" : ext)"
        let destination = dir.appendingPathComponent(storedFileName)
        
        do {
            try fileManager.copyItem(at: sourceURL, to: destination)
            let customFile = ClientCustomFile(
                id: fileId,
                originalFileName: sourceURL.lastPathComponent,
                relativeFolderPath: relativeFolderPath,
                targetFileName: targetFileName.isEmpty ? sourceURL.lastPathComponent : targetFileName,
                storedFileName: storedFileName
            )
            client.customFiles.append(customFile)
            updateClient(client)
            return customFile
        } catch {
            print("Erreur addCustomFile: \(error)")
            return nil
        }
    }
    
    public func removeCustomFile(for client: inout Client, fileId: UUID) {
        if let index = client.customFiles.firstIndex(where: { $0.id == fileId }) {
            let file = client.customFiles[index]
            let storedURL = getStoredFileURL(for: client, customFile: file)
            try? fileManager.removeItem(at: storedURL)
            client.customFiles.remove(at: index)
            updateClient(client)
        }
    }
    
    public func updateCustomFile(
        for client: inout Client,
        fileId: UUID,
        newRelativeFolderPath: String,
        newTargetFileName: String
    ) {
        if let index = client.customFiles.firstIndex(where: { $0.id == fileId }) {
            client.customFiles[index].relativeFolderPath = newRelativeFolderPath
            if !newTargetFileName.isEmpty {
                client.customFiles[index].targetFileName = newTargetFileName
            }
            updateClient(client)
        }
    }
    
    public func validateCustomFiles(for client: Client, against templateURL: URL) -> [UUID: String] {
        var errors: [UUID: String] = [:]
        for file in client.customFiles {
            if !file.relativeFolderPath.isEmpty {
                let targetFolder = templateURL.appendingPathComponent(file.relativeFolderPath)
                var isDir: ObjCBool = false
                if !fileManager.fileExists(atPath: targetFolder.path, isDirectory: &isDir) || !isDir.boolValue {
                    errors[file.id] = "Le dossier '\(file.relativeFolderPath)' n'existe plus dans le template."
                }
            }
        }
        return errors
    }
    
    // MARK: - Gestion de l'arborescence personnalisée du client
    
    public func customStructureURL(for client: Client) -> URL {
        clientStructuresDirectory.appendingPathComponent(client.id.uuidString)
    }
    
    public func hasCustomStructure(for client: Client) -> Bool {
        let url = customStructureURL(for: client)
        var isDir: ObjCBool = false
        if fileManager.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue {
            let contents = (try? fileManager.contentsOfDirectory(atPath: url.path)) ?? []
            return !contents.isEmpty
        }
        return false
    }
    
    public func initializeCustomStructure(for client: Client, fromTemplate templateURL: URL? = nil) {
        let targetURL = customStructureURL(for: client)
        
        // Toujours recréer proprement le dossier cible
        if !fileManager.fileExists(atPath: targetURL.path) {
            try? fileManager.createDirectory(at: targetURL, withIntermediateDirectories: true, attributes: nil)
        }
        
        // Sélectionner en priorité "Template_Montage Vidéo" ou le premier template disponible
        let allTemplates = FileManagerService.shared.getTemplates()
        let defaultSource = allTemplates.first(where: { $0.name.lowercased().contains("montage") })?.sourceURL 
            ?? allTemplates.first?.sourceURL
        let source = templateURL ?? defaultSource
        
        if let source = source, fileManager.fileExists(atPath: source.path) {
            copyContents(from: source, to: targetURL)
        }
    }
    
    public func resetCustomStructure(for client: Client, fromTemplate templateURL: URL) {
        let targetURL = customStructureURL(for: client)
        if fileManager.fileExists(atPath: targetURL.path) {
            try? fileManager.removeItem(at: targetURL)
        }
        try? fileManager.createDirectory(at: targetURL, withIntermediateDirectories: true, attributes: nil)
        copyContents(from: templateURL, to: targetURL)
    }
    
    private func copyContents(from sourceDir: URL, to targetDir: URL) {
        do {
            let contents = try fileManager.contentsOfDirectory(at: sourceDir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            for item in contents {
                let dest = targetDir.appendingPathComponent(item.lastPathComponent)
                if !fileManager.fileExists(atPath: dest.path) {
                    try fileManager.copyItem(at: item, to: dest)
                }
            }
        } catch {
            print("Erreur copie arborescence: \(error)")
        }
    }
    
    public func deleteCustomStructure(for client: Client) {
        let targetURL = customStructureURL(for: client)
        if fileManager.fileExists(atPath: targetURL.path) {
            try? fileManager.removeItem(at: targetURL)
        }
    }
    
    // Convertit la structure du client en objet Template pour réutiliser l'éditeur et l'engine
    public func asTemplate(for client: Client) -> Template {
        let url = customStructureURL(for: client)
        return Template(id: client.id, name: client.name, sourceURL: url)
    }
    
    // Importation de fichier externe (ex: un .aep ou .prproj existant avec les presets du client)
    public func importFile(from sourceURL: URL, to destinationFolder: URL) -> URL? {
        let fileName = sourceURL.lastPathComponent
        var targetFile = destinationFolder.appendingPathComponent(fileName)
        
        var counter = 1
        let nameWithoutExt = sourceURL.deletingPathExtension().lastPathComponent
        let ext = sourceURL.pathExtension
        
        while fileManager.fileExists(atPath: targetFile.path) {
            let newName = "\(nameWithoutExt) (\(counter))\(ext.isEmpty ? "" : ".\(ext)")"
            targetFile = destinationFolder.appendingPathComponent(newName)
            counter += 1
        }
        
        do {
            try fileManager.copyItem(at: sourceURL, to: targetFile)
            return targetFile
        } catch {
            print("Erreur lors de l'importation de fichier: \(error)")
            return nil
        }
    }
}
