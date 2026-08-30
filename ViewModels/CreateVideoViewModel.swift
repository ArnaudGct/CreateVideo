import Foundation
import AppKit
import Combine

@MainActor
public class CreateVideoViewModel: ObservableObject {
    @Published public var config = ProjectConfiguration()
    @Published public var templates: [Template] = []
    @Published public var selectedTemplateID: UUID? {
        didSet {
            if let tpl = selectedTemplate {
                PreferencesService.shared.lastTemplateName = tpl.name
                PreferencesService.shared.lastTemplateID = tpl.id.uuidString
            }
        }
    }
    
    @Published public var parameters: [ProjectParameter] = []
    
    // Base de données clients
    @Published public var clients: [Client] = []
    @Published public var selectedClient: Client?
    @Published public var useCustomClientStructureIfAvailable: Bool = true
    
    // Binding for DatePickers
    @Published public var dynamicDates: [UUID: Date] = [:]
    
    @Published public var isGenerating: Bool = false
    @Published public var errorMessage: String?
    
    @Published public var projectNameSeparator: String = "_" {
        didSet {
            PreferencesService.shared.projectNameSeparator = projectNameSeparator
            config.separator = projectNameSeparator
        }
    }
    
    @Published public var openInFinderAfterCreation: Bool = true {
        didSet { PreferencesService.shared.openInFinderAfterCreation = openInFinderAfterCreation }
    }
    
    @Published public var quitAfterCreation: Bool = false {
        didSet { PreferencesService.shared.quitAfterCreation = quitAfterCreation }
    }
    
    private let fileSystem = FileManagerService.shared
    private let preferences = PreferencesService.shared
    private let clientService = ClientService.shared
    private let engine = TemplateEngineService()
    
    public init() {
        loadTemplates()
        loadClients()
        reloadPreferences()
        
        if let dest = preferences.lastDestinationURL {
            config.destinationURL = dest
        }
        
        ensureTemplateSelection()
    }
    
    public func reloadPreferences() {
        parameters = preferences.customParameters
        projectNameSeparator = preferences.projectNameSeparator
        openInFinderAfterCreation = preferences.openInFinderAfterCreation
        quitAfterCreation = preferences.quitAfterCreation
        config.separator = projectNameSeparator
        
        // Initialiser les valeurs dynamiques avec les valeurs par défaut
        var initialValues: [UUID: String] = [:]
        for param in parameters {
            if param.type == .date {
                let formatter = DateFormatter()
                formatter.dateFormat = param.defaultValue.isEmpty ? "yyyy-MM-dd" : param.defaultValue
                let now = Date()
                dynamicDates[param.id] = now
                initialValues[param.id] = formatter.string(from: now)
            } else {
                initialValues[param.id] = param.defaultValue
            }
        }
        config.dynamicValues = initialValues
    }
    
    public func updateDate(for id: UUID, date: Date, format: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = format.isEmpty ? "yyyy-MM-dd" : format
        config.dynamicValues[id] = formatter.string(from: date)
    }
    
    public func loadTemplates() {
        templates = fileSystem.getTemplates()
        ensureTemplateSelection()
    }
    
    public func ensureTemplateSelection() {
        guard !templates.isEmpty else {
            selectedTemplateID = nil
            return
        }
        
        // 1. Si la sélection actuelle est valide, on la garde
        if let currentID = selectedTemplateID, templates.contains(where: { $0.id == currentID }) {
            return
        }
        
        // 2. Chercher le dernier template mémorisé par son nom
        if let lastTplName = preferences.lastTemplateName,
           let match = templates.first(where: { $0.name == lastTplName }) {
            selectedTemplateID = match.id
            return
        }
        
        // 3. Chercher "Montage Vidéo" par défaut
        if let defaultMatch = templates.first(where: { $0.name.lowercased().contains("montage") }) {
            selectedTemplateID = defaultMatch.id
            return
        }
        
        // 4. Fallback sur le premier template disponible
        selectedTemplateID = templates.first?.id
    }
    
    public var selectedTemplate: Template? {
        templates.first { $0.id == selectedTemplateID }
    }
    
    public func selectDestination() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Sélectionner la destination"
        
        if panel.runModal() == .OK, let url = panel.url {
            config.destinationURL = url
            preferences.lastDestinationURL = url
        }
    }
    
    // MARK: - Clients & Suggestions
    
    @Published public var isManualTemplateOverride: Bool = false
    
    public func loadClients() {
        clients = clientService.getClients()
        syncSelectedClientWithInput()
    }
    
    public var clientParameter: ProjectParameter? {
        parameters.first { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "client" }
    }
    
    public func syncSelectedClientWithInput() {
        guard let clientParam = clientParameter else { return }
        let currentClientName = (config.dynamicValues[clientParam.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if currentClientName.isEmpty {
            selectedClient = nil
            isManualTemplateOverride = false
        } else {
            let matchedClient = clients.first { $0.name.localizedCaseInsensitiveCompare(currentClientName) == .orderedSame }
            selectedClient = matchedClient
            
            // Auto-aligner la sélection selon le client
            if let client = matchedClient {
                isManualTemplateOverride = false
                switch client.structureMode {
                case .templateSync:
                    useCustomClientStructureIfAvailable = true
                    let targetName = client.syncedTemplateName ?? "Montage Vidéo"
                    if let match = templates.first(where: { $0.name.localizedCaseInsensitiveCompare(targetName) == .orderedSame }) {
                        selectedTemplateID = match.id
                    }
                case .fullyCustom:
                    useCustomClientStructureIfAvailable = true
                case .standard:
                    useCustomClientStructureIfAvailable = false
                }
            }
        }
    }
    
    public func selectTemplateByUser(_ template: Template) {
        selectedTemplateID = template.id
        if let client = selectedClient {
            if client.structureMode == .templateSync {
                let clientTplName = client.syncedTemplateName ?? "Montage Vidéo"
                if template.name.localizedCaseInsensitiveCompare(clientTplName) == .orderedSame {
                    useCustomClientStructureIfAvailable = true
                    isManualTemplateOverride = false
                } else {
                    useCustomClientStructureIfAvailable = false
                    isManualTemplateOverride = true
                }
            } else if client.structureMode == .fullyCustom {
                useCustomClientStructureIfAvailable = false
                isManualTemplateOverride = true
            }
        }
    }
    
    public func selectCustomStructureByUser() {
        useCustomClientStructureIfAvailable = true
        isManualTemplateOverride = false
    }
    
    public func resetToClientTemplate() {
        guard let client = selectedClient else { return }
        isManualTemplateOverride = false
        if client.structureMode == .templateSync {
            let clientTplName = client.syncedTemplateName ?? "Montage Vidéo"
            if let match = templates.first(where: { $0.name.localizedCaseInsensitiveCompare(clientTplName) == .orderedSame }) {
                selectedTemplateID = match.id
            }
            useCustomClientStructureIfAvailable = true
        } else if client.structureMode == .fullyCustom {
            useCustomClientStructureIfAvailable = true
        }
    }
    
    public func updateClientInput(to name: String) {
        guard let clientParam = clientParameter else { return }
        config.dynamicValues[clientParam.id] = name
        syncSelectedClientWithInput()
    }
    
    public func selectClient(_ client: Client) {
        updateClientInput(to: client.name)
        selectedClient = client
    }
    
    public func quickCreateClient(name: String) -> Client {
        let created = clientService.createClient(name: name, notes: "", structureMode: .standard)
        loadClients()
        selectClient(created)
        return created
    }
    
    public func matchingClients(for query: String) -> [Client] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return clients
        }
        return clients.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }
    
    public var isUsingCustomClientStructure: Bool {
        guard let client = selectedClient, client.structureMode != .standard, useCustomClientStructureIfAvailable else {
            return false
        }
        if client.structureMode == .fullyCustom {
            return clientService.hasCustomStructure(for: client)
        }
        return true
    }
    
    public func generate() {
        var templateToUse: Template? = selectedTemplate
        var customFilesToInject: [(sourceFileURL: URL, relativeFolderPath: String, targetFileName: String)] = []
        
        if let client = selectedClient, useCustomClientStructureIfAvailable && !isManualTemplateOverride {
            switch client.structureMode {
            case .templateSync:
                if let syncedName = client.syncedTemplateName,
                   let matchingTemplate = templates.first(where: { $0.name == syncedName }) {
                    templateToUse = matchingTemplate
                }
                for customFile in client.customFiles {
                    let storedURL = clientService.getStoredFileURL(for: client, customFile: customFile)
                    if FileManager.default.fileExists(atPath: storedURL.path) {
                        customFilesToInject.append((
                            sourceFileURL: storedURL,
                            relativeFolderPath: customFile.relativeFolderPath,
                            targetFileName: customFile.targetFileName
                        ))
                    }
                }
                
            case .fullyCustom:
                if clientService.hasCustomStructure(for: client) {
                    templateToUse = clientService.asTemplate(for: client)
                }
                
            case .standard:
                templateToUse = selectedTemplate
            }
        }
        
        guard let template = templateToUse else {
            errorMessage = "Veuillez sélectionner un template."
            return
        }
        
        guard config.destinationURL != nil else {
            errorMessage = "Veuillez sélectionner un dossier de destination."
            return
        }
        
        // Vérifier les champs requis
        for param in parameters where param.isRequired {
            let val = config.dynamicValues[param.id] ?? ""
            if val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errorMessage = "Le champ '\(param.name)' est requis."
                return
            }
        }
        
        isGenerating = true
        errorMessage = nil
        
        Task {
            do {
                let url = try await engine.generateProject(
                    from: template,
                    config: config,
                    parameters: parameters,
                    customFilesToInject: customFilesToInject
                )
                
                if let selectedTemplateID = selectedTemplateID {
                    preferences.lastTemplateID = selectedTemplateID.uuidString
                }
                
                if openInFinderAfterCreation {
                    fileSystem.openInFinder(url: url)
                }
                
                if quitAfterCreation {
                    DispatchQueue.main.async {
                        NSApplication.shared.terminate(nil)
                    }
                }
                
            } catch TemplateEngineServiceError.destinationExists {
                errorMessage = "Un dossier avec ce nom existe déjà à la destination."
            } catch {
                errorMessage = "Erreur lors de la génération : \(error.localizedDescription)"
            }
            
            isGenerating = false
        }
    }
}
