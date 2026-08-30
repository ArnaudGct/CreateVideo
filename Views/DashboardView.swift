import SwiftUI
import AppKit

public enum NavigationTab: String, CaseIterable, Identifiable {
    case project = "Créer"
    case templates = "Templates"
    case clients = "Clients"
    
    public var id: String { self.rawValue }
}

public struct DashboardView: View {
    @StateObject private var viewModel = CreateVideoViewModel()
    @StateObject private var updateManager = UpdateManager(repoName: "ArnaudGct/CreateVideo")
    @State private var currentTab: NavigationTab = .project
    @State private var isShowingPreferences = false
    
    // États pour Export & Import direct depuis le menu Fichier
    @State private var showDirectExportSuccess = false
    @State private var directExportSuccessURL: URL? = nil
    @State private var showDirectImportConfirmation = false
    @State private var directPendingImportManifest: BackupManifest? = nil
    @State private var directPendingImportURL: URL? = nil
    @State private var showDirectImportSuccess = false
    @State private var showDirectErrorAlert = false
    @State private var directErrorMessage: String? = nil
    
    public init() {}
    
    public var body: some View {
        VStack(spacing: 0) {
            tabContentView
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transaction { transaction in
            transaction.animation = nil
        }
        .frame(minWidth: 920, minHeight: 640)
        .toolbar {
            ToolbarItem(placement: .principal) {
                topToolbarPicker
            }
        }
        .onAppear {
            updateManager.checkForUpdates()
        }
        .sheet(isPresented: $updateManager.showUpdateSheet) {
            UpdateSheetView(updateManager: updateManager)
        }
        .sheet(isPresented: $isShowingPreferences) {
            SettingsView(viewModel: viewModel)
        }
        .onChange(of: currentTab) { newTab in
            if newTab == .project {
                viewModel.loadTemplates()
                viewModel.loadClients()
                viewModel.ensureTemplateSelection()
            }
        }
        .modifier(NavigationNotificationsModifier(
            currentTab: $currentTab,
            isShowingPreferences: $isShowingPreferences,
            onExportTrigger: triggerDirectExport,
            onImportTrigger: triggerDirectImport,
            onCheckUpdates: { updateManager.checkForUpdates(isManualCheck: true) }
        ))
        .modifier(DirectBackupAlertsModifier(
            showExportSuccess: $showDirectExportSuccess,
            exportSuccessURL: directExportSuccessURL,
            showImportConfirmation: $showDirectImportConfirmation,
            pendingImportManifest: directPendingImportManifest,
            showImportSuccess: $showDirectImportSuccess,
            showErrorAlert: $showDirectErrorAlert,
            errorMessage: directErrorMessage,
            onConfirmImport: performDirectImport
        ))
    }
    
    @ViewBuilder
    private var tabContentView: some View {
        switch currentTab {
        case .project:
            ExecutionZoneView(
                viewModel: viewModel,
                onNavigateToTemplates: { currentTab = .templates },
                onNavigateToClients: { currentTab = .clients }
            )
        case .templates:
            TemplateManagerView(viewModel: viewModel)
        case .clients:
            ClientDatabaseView(viewModel: viewModel)
        }
    }
    
    private var topToolbarPicker: some View {
        Picker("", selection: $currentTab) {
            Text("Créer").tag(NavigationTab.project)
            Text("Templates").tag(NavigationTab.templates)
            Text("Clients").tag(NavigationTab.clients)
        }
        .pickerStyle(.segmented)
        .fixedSize()
    }
    
    // MARK: - Actions Directes depuis le Menu Fichier
    
    private func triggerDirectExport() {
        let panel = NSSavePanel()
        panel.title = "Exporter toutes les données de CreateVideo"
        panel.message = "Choisissez l'emplacement de votre fichier de sauvegarde (.createvideo)"
        panel.prompt = "Exporter"
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let dateString = dateFormatter.string(from: Date())
        panel.nameFieldStringValue = "CreateVideo-Backup-\(dateString).createvideo"
        panel.allowedContentTypes = [.init(filenameExtension: "createvideo") ?? .data]
        panel.canCreateDirectories = true
        
        NSApp.activate(ignoringOtherApps: true)
        
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            panel.beginSheetModal(for: window) { response in
                if response == .OK, let destinationURL = panel.url {
                    do {
                        try BackupService.shared.exportBackup(to: destinationURL)
                        self.directExportSuccessURL = destinationURL
                        self.showDirectExportSuccess = true
                    } catch {
                        self.directErrorMessage = error.localizedDescription
                        self.showDirectErrorAlert = true
                    }
                }
            }
        } else {
            panel.begin { response in
                if response == .OK, let destinationURL = panel.url {
                    do {
                        try BackupService.shared.exportBackup(to: destinationURL)
                        self.directExportSuccessURL = destinationURL
                        self.showDirectExportSuccess = true
                    } catch {
                        self.directErrorMessage = error.localizedDescription
                        self.showDirectErrorAlert = true
                    }
                }
            }
        }
    }
    
    private func triggerDirectImport() {
        let panel = NSOpenPanel()
        panel.title = "Importer une sauvegarde CreateVideo"
        panel.message = "Sélectionnez votre fichier .createvideo exporté depuis un autre Mac"
        panel.prompt = "Inspecter la sauvegarde"
        panel.allowedContentTypes = [.init(filenameExtension: "createvideo") ?? .data, .zip]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        
        NSApp.activate(ignoringOtherApps: true)
        
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            panel.beginSheetModal(for: window) { response in
                if response == .OK, let sourceURL = panel.url {
                    do {
                        let manifest = try BackupService.shared.inspectBackup(at: sourceURL)
                        self.directPendingImportManifest = manifest
                        self.directPendingImportURL = sourceURL
                        self.showDirectImportConfirmation = true
                    } catch {
                        self.directErrorMessage = error.localizedDescription
                        self.showDirectErrorAlert = true
                    }
                }
            }
        } else {
            panel.begin { response in
                if response == .OK, let sourceURL = panel.url {
                    do {
                        let manifest = try BackupService.shared.inspectBackup(at: sourceURL)
                        self.directPendingImportManifest = manifest
                        self.directPendingImportURL = sourceURL
                        self.showDirectImportConfirmation = true
                    } catch {
                        self.directErrorMessage = error.localizedDescription
                        self.showDirectErrorAlert = true
                    }
                }
            }
        }
    }
    
    private func performDirectImport() {
        guard let url = directPendingImportURL else { return }
        do {
            try BackupService.shared.importBackup(from: url)
            viewModel.loadTemplates()
            viewModel.loadClients()
            viewModel.reloadPreferences()
            showDirectImportSuccess = true
        } catch {
            directErrorMessage = error.localizedDescription
            showDirectErrorAlert = true
        }
        directPendingImportURL = nil
        directPendingImportManifest = nil
    }
}

// MARK: - Modifiers pour séparer l'arbre de type-checking SwiftUI

private struct NavigationNotificationsModifier: ViewModifier {
    @Binding var currentTab: NavigationTab
    @Binding var isShowingPreferences: Bool
    let onExportTrigger: () -> Void
    let onImportTrigger: () -> Void
    let onCheckUpdates: () -> Void
    
    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("OpenPreferences"))) { _ in
                isShowingPreferences = true
            }
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("TriggerExportBackup"))) { _ in
                onExportTrigger()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("TriggerImportBackup"))) { _ in
                onImportTrigger()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("CheckForUpdates"))) { _ in
                onCheckUpdates()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("SwitchToProjectTab"))) { _ in
                currentTab = .project
            }
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("SwitchToTemplatesTab"))) { _ in
                currentTab = .templates
            }
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("SwitchToClientsTab"))) { _ in
                currentTab = .clients
            }
    }
}

private struct DirectBackupAlertsModifier: ViewModifier {
    @Binding var showExportSuccess: Bool
    let exportSuccessURL: URL?
    @Binding var showImportConfirmation: Bool
    let pendingImportManifest: BackupManifest?
    @Binding var showImportSuccess: Bool
    @Binding var showErrorAlert: Bool
    let errorMessage: String?
    let onConfirmImport: () -> Void
    
    func body(content: Content) -> some View {
        content
            .alert("Exportation réussie !", isPresented: $showExportSuccess) {
                if let url = exportSuccessURL {
                    Button("Ouvrir dans le Finder") {
                        NSWorkspace.shared.selectFile(url.path, inFileViewerRootedAtPath: url.deletingLastPathComponent().path)
                    }
                }
                Button("OK", role: .cancel) {}
            } message: {
                Text("L'ensemble de vos templates, base clients, presets et réglages a été exporté avec succès.")
            }
            .alert("Confirmer l'importation", isPresented: $showImportConfirmation) {
                Button("Remplacer et restaurer", role: .destructive) {
                    onConfirmImport()
                }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text(confirmationText(for: pendingImportManifest))
            }
            .alert("Restauration terminée avec succès !", isPresented: $showImportSuccess) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Tous vos templates, clients, presets et réglages ont été restaurés et sont immédiatement prêts à l'emploi.")
            }
            .alert("Erreur", isPresented: $showErrorAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "Une erreur est survenue.")
            }
    }
    
    private func confirmationText(for manifest: BackupManifest?) -> String {
        guard let manifest = manifest else {
            return "Voulez-vous restaurer cette sauvegarde ?"
        }
        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .medium
        dateFormatter.timeStyle = .short
        let dateStr = dateFormatter.string(from: manifest.exportDate)
        let templatesStr = manifest.templateNames.isEmpty ? "aucun" : manifest.templateNames.joined(separator: ", ")
        return "Cette sauvegarde a été créée le \(dateStr) depuis « \(manifest.deviceHostName) ».\n\nElle contient :\n• \(manifest.templateNames.count) template(s) : \(templatesStr)\n• \(manifest.clientNames.count) client(s) avec leurs presets\n• \(manifest.parameters.count) champ(s) de configuration\n\nAttention : vos données actuelles seront remplacées par celles de la sauvegarde."
    }
}
