import Foundation

public class PreferencesService {
    public static let shared = PreferencesService()
    
    private let defaults = UserDefaults.standard
    
    private let lastDestinationKey = "lastDestinationURL"
    private let lastTemplateKey = "lastTemplateID"
    private let parametersKey = "customParameters"
    private let separatorKey = "projectNameSeparator"
    private let openInFinderKey = "openInFinderAfterCreation"
    private let quitAfterCreationKey = "quitAfterCreation"
    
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
            }
        }
    }
    
    public var lastTemplateID: String? {
        get { defaults.string(forKey: lastTemplateKey) }
        set { defaults.set(newValue, forKey: lastTemplateKey) }
    }
    
    public var projectNameSeparator: String {
        get { defaults.string(forKey: separatorKey) ?? "_" }
        set { defaults.set(newValue, forKey: separatorKey) }
    }
    
    public var openInFinderAfterCreation: Bool {
        get { defaults.object(forKey: openInFinderKey) == nil ? true : defaults.bool(forKey: openInFinderKey) }
        set { defaults.set(newValue, forKey: openInFinderKey) }
    }
    
    public var quitAfterCreation: Bool {
        get { defaults.bool(forKey: quitAfterCreationKey) }
        set { defaults.set(newValue, forKey: quitAfterCreationKey) }
    }
}
