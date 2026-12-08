import SwiftUI
import AppKit

public enum NavigationTab: String, CaseIterable, Identifiable {
    case project = "Créer"
    case projects = "Projets"
    case templates = "Modèles"
    case settings = "Réglages"
    case clients = "Clients"
    
    public var id: String { self.rawValue }
}

public struct DashboardView: View {
    @StateObject private var viewModel = CreateVideoViewModel()
    @StateObject private var updateManager = UpdateManager(feed: ReleaseFeed(repository: "ArnaudGct/CreateVideo"))
    @State private var currentTab: NavigationTab = .project
    @State private var settingsSection = StudioSettings.Section.general
    @StateObject private var catalog = CatalogStore()
    @StateObject private var draft = Preparation()
    @Environment(\.colorScheme) var appearance
    @State private var restored = false
    
    // États pour Export & Import direct depuis le menu Fichier
    @State private var showDirectExportSuccess = false
    @State private var directExportSuccessURL: URL? = nil
    @State private var showDirectImportConfirmation = false
    @State private var directPendingImportManifest: BackupManifest? = nil
    @State private var directPendingImportURL: URL? = nil
    @State private var showDirectImportSuccess = false
    @State private var showDirectErrorAlert = false
    @State private var directErrorMessage: String? = nil
    
    private static let projectMark: NSImage = {
        let mark = Bundle.module.url(forResource: "CreateVideo", withExtension: "svg")
            .flatMap(NSImage.init(contentsOf:)) ?? NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        mark.size = NSSize(width: 26, height: 26)
        return mark
    }()

    public init() {}
    
    public var body: some View {
        NavigationSplitView {
            VStack(alignment:.leading,spacing:5) {
                HStack(spacing:8) {
                    Image(nsImage: Self.projectMark).interpolation(.high).accessibilityHidden(true)
                    Text("CreateVideo").font(Studio.font(18,.semibold))
                }.padding(.bottom,10)
                Divider()
                ForEach([NavigationTab.project,.projects,.clients,.templates,.settings]) { tab in
                    Button { currentTab = tab } label: {
                        HStack(spacing:9) {
                            Image(systemName:icon(tab)).frame(width:17).foregroundStyle(currentTab == tab ? Studio.link : Color.secondary)
                            Text(tab.rawValue).font(Studio.font(14,currentTab == tab ? .semibold : .regular)); Spacer()
                        }.padding(.horizontal,9).frame(height:30).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                     .background(currentTab == tab ? Studio.primary.opacity(appearance == .dark ? 0.65 : 0.13) : Color.clear,in:RoundedRectangle(cornerRadius:6))
                     .accessibilityAddTraits(currentTab == tab ? .isSelected : [])
                }
                Spacer()
                Button { settingsSection = .catalog; currentTab = .settings } label: {
                    Label(catalog.status,systemImage:catalog.issue == nil ? "arrow.triangle.2.circlepath" : "exclamationmark.triangle")
                        .font(Studio.font(12)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }.buttonStyle(.plain).help(catalog.issue ?? catalog.status)
            }.padding(12).frame(maxHeight:.infinity,alignment:.topLeading).navigationSplitViewColumnWidth(min:155,ideal:186,max:220)
        } detail: {
            tabContentView.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        }
        .tint(Studio.link)
        .frame(minWidth:710,minHeight:490)
        .task {
            let resumed = draft.restore(catalog:catalog,vm:viewModel)
            draft.applyRefresh(catalog:catalog,vm:viewModel)
            await catalog.refresh()
            draft.applyRefresh(catalog:catalog,vm:viewModel)
            if !resumed, !restored, catalog.demo, draft.project == nil,
               let first = catalog.items(.projects).first(where:{ $0.name == "Portrait de saison" }) {
                draft.selectProject(first,catalog:catalog,vm:viewModel)
            }
            restored = true
        }
        .task {
            guard !Workspace.development else { return }
            while !Task.isCancelled {
                await updateManager.check()
                do { try await Task.sleep(nanoseconds: 600_000_000_000) } catch { return }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if !Workspace.development { Task { await updateManager.check() } }
        }
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds:30_000_000_000) } catch { return }
                if catalog.issue != nil || !catalog.cache.intents.isEmpty { await catalog.refresh() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in
            if restored { draft.save(catalog:catalog,vm:viewModel) }
        }
        .onChange(of:viewModel.config) { _ in if restored { draft.save(catalog:catalog,vm:viewModel) } }
        .onChange(of:viewModel.selectedTemplateID) { _ in if restored { draft.save(catalog:catalog,vm:viewModel) } }
        .onChange(of:draft.project) { _ in if restored { draft.save(catalog:catalog,vm:viewModel) } }
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("RestoredCreateVideoLibrary"))) { _ in
            catalog.reload(); draft.applyRefresh(catalog:catalog,vm:viewModel)
        }
        .onChange(of:catalog.cache.refreshed) { _ in draft.applyRefresh(catalog:catalog,vm:viewModel) }
        .onChange(of:catalog.cache.aliases) { _ in draft.applyRefresh(catalog:catalog,vm:viewModel) }
        .onChange(of:catalog.cache.profiles) { _ in draft.applyRefresh(catalog:catalog,vm:viewModel) }
        .onChange(of:catalog.account) { _ in
            draft.project = nil; draft.remoteClient = nil; draft.localClient = nil; viewModel.updateClientInput(to:""); viewModel.lastResult = nil
        }
        .onChange(of:currentTab) { tab in
            if tab == .project {
                viewModel.loadTemplates(); viewModel.loadClients(); draft.applyRefresh(catalog:catalog,vm:viewModel)
                Task { await catalog.refresh() }
            }
        }
        .modifier(UpdatePrompt(updates: updateManager))
        .modifier(NavigationNotificationsModifier(
            currentTab:$currentTab, onExportTrigger:triggerDirectExport, onImportTrigger:triggerDirectImport,
            onCheckUpdates:{ Task { await updateManager.check(manual: true) } }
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
        case .project: ExecutionZoneView(vm:viewModel,catalog:catalog,draft:draft)
        case .projects, .clients:
            CatalogPage(kind:currentTab == .projects ? .projects : .clients,catalog:catalog,vm:viewModel) { project in
                draft.selectProject(project,catalog:catalog,vm:viewModel); currentTab = .project
            }.id(currentTab)
        case .templates: TemplateManagerView(viewModel:viewModel)
        case .settings:
            StudioSettings(vm: viewModel, catalog: catalog, updates: updateManager, section: $settingsSection)
        }
    }

    private func icon(_ tab: NavigationTab) -> String {
        switch tab {
        case .project: return "folder.badge.plus"
        case .projects: return "folder"
        case .clients: return "person.2"
        case .templates: return "square.grid.2x2"
        case .settings: return "gearshape"
        }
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
            catalog.reload(); draft.applyRefresh(catalog:catalog,vm:viewModel)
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
    let onExportTrigger: () -> Void
    let onImportTrigger: () -> Void
    let onCheckUpdates: () -> Void
    
    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("OpenPreferences"))) { _ in
                currentTab = .settings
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
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("SwitchToCatalogTab"))) { _ in currentTab = .projects }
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
