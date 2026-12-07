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
    
    @Published private(set) var preferredModelName: String?
    private var defaultModelFile: URL {
        Workspace.library.appendingPathComponent(".clients_data/default-model.json")
    }

    var defaultTemplate: Template? {
        templates.first { $0.name == preferredModelName }
            ?? templates.first { $0.name.localizedCaseInsensitiveCompare("Montage Vidéo") == .orderedSame }
            ?? templates.first { $0.name.localizedCaseInsensitiveContains("montage") }
            ?? templates.first
    }

    func setDefaultModel(_ template: Template?) throws {
        try FileManager.default.createDirectory(at: defaultModelFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(template?.name).write(to: defaultModelFile, options: .atomic)
        preferredModelName = template?.name
        if !isManualTemplateOverride { resetToClientTemplate() }
        AutoBackupManager.shared.scheduleAutoBackup()
    }

    public func loadTemplates() {
        let manualName = isManualTemplateOverride ? selectedTemplate?.name : nil
        preferredModelName = (try? Data(contentsOf: defaultModelFile)).flatMap { try? JSONDecoder().decode(String.self, from: $0) }
        templates = fileSystem.getTemplates().sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if let match = templates.first(where: { $0.name == manualName }) { selectedTemplateID = match.id }
        else { resetToClientTemplate() }
    }

    public func ensureTemplateSelection() {
        if selectedTemplate == nil { resetToClientTemplate() }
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
            if (old.baseModel != local.baseModel || old.hasClientLayout != local.hasClientLayout) && !isManualTemplateOverride {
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
        let name = (config.dynamicValues[clientParam.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = clients.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            selectClient(match)
        } else {
            selectedClient = nil
            resetToClientTemplate()
        }
    }

    public func selectTemplateByUser(_ template: Template) {
        selectedTemplateID = template.id
        useCustomClientStructureIfAvailable = false
        isManualTemplateOverride = selectedClient?.hasClientLayout == true || template.id != defaultTemplate?.id
    }

    public func selectCustomStructureByUser() { resetToClientTemplate() }

    public func resetToClientTemplate() {
        isManualTemplateOverride = false
        useCustomClientStructureIfAvailable = selectedClient?.hasClientLayout == true
        switch selectedClient?.baseModel ?? .applicationDefault {
        case .named(let name): selectedTemplateID = templates.first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }?.id
        case .applicationDefault, .originalStructure: selectedTemplateID = defaultTemplate?.id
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
        resetToClientTemplate()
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
        selectedClient?.hasClientLayout == true && useCustomClientStructureIfAvailable && !isManualTemplateOverride
    }

    @Published var lastResult: URL?
    var onGenerated: ((URL) -> Void)?

    func plan(for client: Client) throws -> FolderPlan {
        let template: Template
        switch client.baseModel {
        case .originalStructure:
            template = clientService.asTemplate(for: client)
        case .named(let name):
            guard let match = templates.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else {
                throw CreationError("Modèle associé introuvable : " + name)
            }
            template = match
        case .applicationDefault:
            guard let match = defaultTemplate else { throw CreationError("Choisissez un modèle dans Modèles.") }
            template = match
        }
        let files: [Injection] = client.layoutFiles.map { (clientService.getStoredFileURL(for: client, customFile: $0), $0.relativeFolderPath, $0.targetFileName) }
        return FolderPlan(template: template, injections: files, folders: client.layout.folders, removed: client.layout.removed)
    }

    func folderPlan() throws -> FolderPlan {
        if let client = selectedClient, isUsingCustomClientStructure {
            let plan = try plan(for: client)
            try TemplateEngineService.validate(plan.injections)
            return plan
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
                    let result = try await engine.generateProject(from: plan.template, config: configuration, parameters: fields, customFilesToInject: plan.injections, folders: plan.folders, removed: plan.removed)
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
