import Foundation

public enum ClientStructureMode: String, Codable, CaseIterable, Identifiable {
    case standard = "Par défaut"
    case templateSync = "Fichiers personnalisés"
    case fullyCustom = "Structure personnalisée"
    
    public var id: String { self.rawValue }
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        if raw == "Arborescence libre" || raw == "Structure personnalisée" {
            self = .fullyCustom
        } else if raw == "Synchronisé avec template" || raw == "Fichiers personnalisés" {
            self = .templateSync
        } else {
            self = .standard
        }
    }
}

public struct ClientCustomFile: Identifiable, Codable, Equatable, Hashable {
    public var id: UUID
    public var originalFileName: String
    public var relativeFolderPath: String    // Ex: "Projet - After Effects" ou "" pour la racine
    public var targetFileName: String         // Ex: "[template].aep" ou "Logo.png"
    public var sourcePath: String? = nil
    public var storedFileName: String         // Nom du fichier sur disque dans .clients_data/files/<clientID>/
    public var addedAt: Date
    
    public init(
        id: UUID = UUID(),
        originalFileName: String,
        relativeFolderPath: String,
        targetFileName: String,
        storedFileName: String,
        addedAt: Date = Date()
    ) {
        self.id = id
        self.originalFileName = originalFileName
        self.relativeFolderPath = relativeFolderPath
        self.targetFileName = targetFileName
        self.storedFileName = storedFileName
        self.addedAt = addedAt
    }
    
    // Chemin complet relatif dans le projet généré
    public var fullRelativePath: String {
        if relativeFolderPath.isEmpty {
            return targetFileName
        } else {
            return (relativeFolderPath as NSString).appendingPathComponent(targetFileName)
        }
    }
}

enum ClientBaseModel: Codable, Hashable {
    case applicationDefault
    case named(String)
    case originalStructure
}

struct ClientLayout: Codable, Equatable, Hashable {
    var base: ClientBaseModel?
    var folders: [String] = []
    var removed: [String] = []
    var files: [ClientCustomFile] = []
}

public struct Client: Identifiable, Codable, Equatable, Hashable {
    public var id: UUID
    public var name: String
    public var notes: String
    public var structureMode: ClientStructureMode
    var layout = ClientLayout()

    var baseModel: ClientBaseModel {
        if let base = layout.base { return base }
        switch structureMode {
        case .standard: return .applicationDefault
        case .templateSync: return .named(syncedTemplateName ?? "Montage Vidéo")
        case .fullyCustom: return .originalStructure
        }
    }

    var layoutFiles: [ClientCustomFile] {
        (structureMode == .templateSync ? customFiles : []) + layout.files
    }

    var hasClientLayout: Bool {
        baseModel != .applicationDefault || !layoutFiles.isEmpty || !layout.folders.isEmpty || !layout.removed.isEmpty
    }

    public var sourceFolder: String? = nil
    public var syncedTemplateName: String?
    public var customFiles: [ClientCustomFile]
    public var createdAt: Date
    public var updatedAt: Date
    
    // Rétrocompatibilité avec l'ancien système
    public var useCustomStructure: Bool {
        get { structureMode != .standard }
        set { structureMode = newValue ? .templateSync : .standard }
    }
    
    public init(
        id: UUID = UUID(),
        name: String,
        notes: String = "",
        structureMode: ClientStructureMode = .standard,
        syncedTemplateName: String? = nil,
        customFiles: [ClientCustomFile] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.notes = notes
        self.structureMode = structureMode
        self.syncedTemplateName = syncedTemplateName
        self.customFiles = customFiles
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
    
    // Décodage avec rétrocompatibilité
    enum CodingKeys: String, CodingKey {
        case id, name, notes, layout, structureMode, useCustomStructure, sourceFolder, syncedTemplateName, customFiles, createdAt, updatedAt
    }
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        
        if let mode = try container.decodeIfPresent(ClientStructureMode.self, forKey: .structureMode) {
            self.structureMode = mode
        } else if let legacyUseCustom = try container.decodeIfPresent(Bool.self, forKey: .useCustomStructure), legacyUseCustom {
            self.structureMode = .fullyCustom
        } else {
            self.structureMode = .standard
        }
        
        layout = try container.decodeIfPresent(ClientLayout.self, forKey: .layout) ?? ClientLayout()
        self.sourceFolder = try container.decodeIfPresent(String.self, forKey: .sourceFolder)
        self.syncedTemplateName = try container.decodeIfPresent(String.self, forKey: .syncedTemplateName)
        self.customFiles = try container.decodeIfPresent([ClientCustomFile].self, forKey: .customFiles) ?? []
        self.createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        self.updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }
    
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(notes, forKey: .notes)
        if layout != ClientLayout() { try container.encode(layout, forKey: .layout) }
        try container.encode(structureMode, forKey: .structureMode)
        try container.encode(useCustomStructure, forKey: .useCustomStructure)
        try container.encodeIfPresent(sourceFolder, forKey: .sourceFolder)
        try container.encode(syncedTemplateName, forKey: .syncedTemplateName)
        try container.encode(customFiles, forKey: .customFiles)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
    }
}
