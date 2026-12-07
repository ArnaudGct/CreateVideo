import Foundation
import AppKit
import Combine

@MainActor
public class CreateVideoViewModel: ObservableObject {
    @Published public var config = ProjectConfiguration()
    @Published public var templates: [Template] = []
    @Published public var selectedTemplateID: UUID?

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
        let previous = selectedTemplate?.name
        templates = fileSystem.getTemplates().sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        selectedTemplateID = templates.first { $0.name == previous }?.id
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
        if let old = selectedClient, let local = clients.first(where:{ $0.id == old.id }) {
            if old.structureMode != local.structureMode || old.syncedTemplateName != local.syncedTemplateName {
                selectedClient = nil
                selectClient(local)
            } else {
                var refreshed = local
                refreshed.name = old.name
                selectedClient = refreshed
            }
        }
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
        if selectedClient?.structureMode == .standard || selectedClient == nil { preferences.lastTemplateName = template.name }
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
        let changed = selectedClient?.id != client.id
        selectedClient = client
        if let p = clientParameter { config.dynamicValues[p.id] = client.name }
        guard changed else { return }
        isManualTemplateOverride = false
        useCustomClientStructureIfAvailable = client.structureMode != .standard
        if client.structureMode == .standard {
            if let preferred = templates.first(where: { $0.name == preferences.lastTemplateName }) ?? templates.first(where: { $0.name.localizedCaseInsensitiveContains("montage") }) {
                selectedTemplateID = preferred.id
            }
        } else { resetToClientTemplate() }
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
    
    @Published var lastResult: URL?
    var onGenerated: ((URL) -> Void)?

    func folderPlan() throws -> FolderPlan {
        if let client = selectedClient, useCustomClientStructureIfAvailable, !isManualTemplateOverride {
            switch client.structureMode {
            case .fullyCustom:
                guard clientService.hasCustomStructure(for: client) else { throw CreationError("La structure de ce client est vide ou introuvable.") }
                return FolderPlan(template: clientService.asTemplate(for: client), injections: [])
            case .templateSync:
                let name = client.syncedTemplateName ?? "Montage Vidéo"
                guard let tpl = templates.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else {
                    throw CreationError("Modèle associé introuvable : " + name)
                }
                let files: [Injection] = client.customFiles.map { (clientService.getStoredFileURL(for: client, customFile: $0), $0.relativeFolderPath, $0.targetFileName) }
                try TemplateEngineService.validate(files)
                return FolderPlan(template: tpl, injections: files)
            case .standard: break
            }
        }
        guard let tpl = selectedTemplate else { throw CreationError("Sélectionnez un modèle.") }
        return FolderPlan(template: tpl, injections: [])
    }

    public func generate() {
        guard !isGenerating else { return }
        do {
            for p in parameters where p.isRequired && (config.dynamicValues[p.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw CreationError("Renseignez le champ « " + p.name + " ».")
            }
            let plan = try folderPlan()
            let configuration = config, fields = parameters, callback = onGenerated
            lastResult = nil
            errorMessage = nil
            isGenerating = true
            Task {
                defer { isGenerating = false }
                do {
                    let result = try await engine.generateProject(from: plan.template, config: configuration, parameters: fields, customFilesToInject: plan.injections)
                    lastResult = result
                    callback?(result)
                    if openInFinderAfterCreation { fileSystem.openInFinder(url: result) }
                    if quitAfterCreation { NSApp.terminate(nil) }
                } catch TemplateEngineServiceError.destinationExists {
                    errorMessage = "Ce dossier existe déjà. Modifiez le nom ou la destination."
                } catch { errorMessage = error.localizedDescription }
            }
        } catch { errorMessage = error.localizedDescription }
    }
}
