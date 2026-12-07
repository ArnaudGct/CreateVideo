import Foundation

public enum AutoBackupFrequency: String, CaseIterable, Identifiable, Codable {
    case onEveryChange = "À chaque modification"
    case hourly = "Toutes les heures"
    case daily = "Une fois par jour"
    case manualOnly = "Manuelle uniquement"
    
    public var id: String { self.rawValue }
}

public class PreferencesService {
    public static let shared = PreferencesService()
    
    private let defaults = UserDefaults.standard
    
    private let lastDestinationKey = "lastDestinationURL"
    private let lastTemplateKey = "lastTemplateID"
    private let parametersKey = "customParameters"
    private let separatorKey = "projectNameSeparator"
    private let openInFinderKey = "openInFinderAfterCreation"
    private let quitAfterCreationKey = "quitAfterCreation"
    
    // Clés de configuration pour les sauvegardes automatiques
    private let isAutoBackupEnabledKey = "isAutoBackupEnabled"
    private let autoBackupFrequencyKey = "autoBackupFrequency"
    private let autoBackupRetentionDaysKey = "autoBackupRetentionDays"
    private let autoBackupMaxCountKey = "autoBackupMaxCount"
    
    public var lastDestinationURL: URL? {
        get {
            if let path = defaults.string(forKey: lastDestinationKey) {
                return URL(fileURLWithPath: path)
            }
            return nil
        }
        set {
            defaults.set(newValue?.path, forKey: lastDestinationKey)
        }
    }
    
    public var customParameters: [ProjectParameter] {
        get {
            var params: [ProjectParameter] = []
            if let data = defaults.data(forKey: parametersKey),
               let decoded = try? JSONDecoder().decode([ProjectParameter].self, from: data) {
                params = decoded
            }
            
            let original = params
            // Garantir que "Client" est toujours présent
            if !params.contains(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "client" }) {
                params.insert(ProjectParameter(name: "Client", isRequired: true, type: .text), at: 0)
            }
            
            // Garantir que "Nom du Projet" est toujours présent
            if !params.contains(where: { 
                let low = $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return low == "nom du projet" || low == "projet"
            }) {
                let insertIndex = params.count > 1 ? 1 : params.count
                params.insert(ProjectParameter(name: "Nom du Projet", isRequired: true, type: .text), at: insertIndex)
            }
            
            // Forcer isRequired pour les champs système
            for i in 0..<params.count {
                if params[i].isSystem {
                    params[i].isRequired = true
                }
            }
            
            if params != original, let data = try? JSONEncoder().encode(params) { defaults.set(data,forKey:parametersKey) }
            return params
        }
        set {
            var params = newValue
            
            // S'assurer qu'on ne peut pas écraser en omettant les champs système
            if !params.contains(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "client" }) {
                params.insert(ProjectParameter(name: "Client", isRequired: true, type: .text), at: 0)
            }
            if !params.contains(where: { 
                let low = $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return low == "nom du projet" || low == "projet"
            }) {
                let insertIndex = params.count > 1 ? 1 : params.count
                params.insert(ProjectParameter(name: "Nom du Projet", isRequired: true, type: .text), at: insertIndex)
            }
            
            for i in 0..<params.count {
                if params[i].isSystem {
                    params[i].isRequired = true
                }
            }
            
            if let data = try? JSONEncoder().encode(params) {
                defaults.set(data, forKey: parametersKey)
                AutoBackupManager.shared.scheduleAutoBackup()
            }
        }
    }
    
    public var lastTemplateID: String? {
        get { defaults.string(forKey: lastTemplateKey) }
        set { defaults.set(newValue, forKey: lastTemplateKey) }
    }
    
    private let lastTemplateNameKey = "lastTemplateName"
    public var lastTemplateName: String? {
        get { defaults.string(forKey: lastTemplateNameKey) }
        set { defaults.set(newValue, forKey: lastTemplateNameKey) }
    }
    
    public var projectNameSeparator: String {
        get { defaults.string(forKey: separatorKey) ?? "_" }
        set { 
            defaults.set(newValue, forKey: separatorKey)
            AutoBackupManager.shared.scheduleAutoBackup()
        }
    }
    
    public var openInFinderAfterCreation: Bool {
        get { defaults.object(forKey: openInFinderKey) == nil ? true : defaults.bool(forKey: openInFinderKey) }
        set { defaults.set(newValue, forKey: openInFinderKey) }
    }
    
    public var quitAfterCreation: Bool {
        get { defaults.bool(forKey: quitAfterCreationKey) }
        set { defaults.set(newValue, forKey: quitAfterCreationKey) }
    }
    
    // MARK: - Réglages des sauvegardes automatiques
    
    public var isAutoBackupEnabled: Bool {
        get { defaults.bool(forKey: isAutoBackupEnabledKey) }
        set { defaults.set(newValue, forKey: isAutoBackupEnabledKey) }
    }
    
    public var autoBackupFrequency: AutoBackupFrequency {
        get {
            guard let raw = defaults.string(forKey: autoBackupFrequencyKey),
                  let freq = AutoBackupFrequency(rawValue: raw) else {
                return .onEveryChange
            }
            return freq
        }
        set {
            defaults.set(newValue.rawValue, forKey: autoBackupFrequencyKey)
        }
    }
    
    public var autoBackupRetentionDays: Int {
        get {
            let val = defaults.integer(forKey: autoBackupRetentionDaysKey)
            return val == 0 ? 30 : val
        }
        set {
            defaults.set(newValue, forKey: autoBackupRetentionDaysKey)
            AutoBackupManager.shared.purgeOldBackups()
        }
    }
    
    public var autoBackupMaxCount: Int {
        get {
            let val = defaults.integer(forKey: autoBackupMaxCountKey)
            return val == 0 ? 30 : val
        }
        set {
            defaults.set(newValue, forKey: autoBackupMaxCountKey)
            AutoBackupManager.shared.purgeOldBackups()
        }
    }
}
