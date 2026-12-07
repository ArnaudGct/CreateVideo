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
    
    public init() {}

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
            try? data.write(to: clientsJSONURL, options: .atomic)
            AutoBackupManager.shared.scheduleAutoBackup()
        }
    }
    
    public func createClient(name: String, notes: String = "", structureMode: ClientStructureMode = .standard) -> Client {
        var clients = getClients()
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? "Nouveau Client" : trimmedName
        
        var client = Client(
            name: finalName,
            notes: notes,
            structureMode: structureMode
        )
        try? ClientSources(library: rootDirectory).prepareFolder(&client)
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
            ClientSources(library: rootDirectory).refreshModelLink(updated)
            clients[index] = updated
            saveClients(clients)
            
            if updated.structureMode == .fullyCustom && !hasCustomStructure(for: updated) {
                initializeCustomStructure(for: updated)
            }
        }
    }
    
    /// Saving an edit is also the first write for a catalogue-only client.
    func persistProfile(_ draft: Client) throws {
        var clients: [Client] = []
        if fileManager.fileExists(atPath: clientsJSONURL.path) {
            clients = try JSONDecoder().decode([Client].self, from: Data(contentsOf: clientsJSONURL))
        }
        var edited = draft
        let sources = ClientSources(library: rootDirectory)
        try sources.prepareFolder(&edited)
        edited.updatedAt = Date()
        if let index = clients.firstIndex(where: { $0.id == edited.id }) { clients[index] = edited }
        else { clients.append(edited) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        try encoder.encode(clients).write(to: clientsJSONURL, options: .atomic)
        sources.refreshModelLink(edited)
        AutoBackupManager.shared.scheduleAutoBackup()
    }

    /// Keep each original on disk, including the previous source when replacing a template file.
    func stageFiles(_ urls: [URL], in parent: String, replacing name: String?, model: String,
                    client: inout Client, occupied: Set<String>) throws -> [URL] {
        let sources = ClientSources(library: rootDirectory)
        try sources.prepareFolder(&client)
        var used = Set(occupied.map { $0.lowercased() })
        var copied: [URL] = []
        do {
            for url in urls {
                let original = url.lastPathComponent
                let stem = (original as NSString).deletingPathExtension
                let ext = url.pathExtension.isEmpty ? "" : "." + url.pathExtension
                var target = name ?? original
                var serial = 1
                while name == nil && used.contains(target.lowercased()) {
                    serial += 1
                    target = stem + " (" + String(serial) + ")" + ext
                }
                var file = ClientCustomFile(originalFileName: original, relativeFolderPath: parent,
                                            targetFileName: target, storedFileName: UUID().uuidString)
                try sources.store(url, file: &file, client: client, reserved: [], model: model)
                copied.append(sources.source(file, for: client))
                used.insert(target.lowercased())
                client.layout.files.removeAll { $0.fullRelativePath == file.fullRelativePath }
                if client.structureMode == .templateSync { client.customFiles.removeAll { $0.fullRelativePath == file.fullRelativePath } }
                client.layout.files.append(file)
            }
            return copied
        } catch {
            for url in copied { try? fileManager.removeItem(at: url) }
            throw error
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
    
    public func sourcesFolder(for client: Client) -> URL {
        ClientSources(library: rootDirectory).folder(client)
    }

    public func getStoredFileURL(for client: Client, customFile: ClientCustomFile) -> URL {
        ClientSources(library: rootDirectory).source(customFile, for: client)
    }

    public func addCustomFile(
        for client: inout Client,
        from sourceURL: URL,
        relativeFolderPath: String,
        targetFileName: String
    ) -> ClientCustomFile? {
        let sources = ClientSources(library: rootDirectory)
        do {
            try sources.prepareFolder(&client)
            var customFile = ClientCustomFile(
                originalFileName: sourceURL.lastPathComponent,
                relativeFolderPath: relativeFolderPath,
                targetFileName: targetFileName.isEmpty ? sourceURL.lastPathComponent : targetFileName,
                storedFileName: UUID().uuidString
            )
            try sources.store(sourceURL, file: &customFile, client: client, reserved: [])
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
        ClientSources(library: rootDirectory).structure(client)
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
