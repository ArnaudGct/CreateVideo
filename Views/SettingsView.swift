import SwiftUI
import AppKit

public struct SettingsView: View {
    @ObservedObject var viewModel: CreateVideoViewModel
    @ObservedObject private var autoBackupManager = AutoBackupManager.shared
    @Environment(\.dismiss) var dismiss
    
    // États pour Export & Import manuel
    @State private var showImportConfirmation = false
    @State private var pendingImportManifest: BackupManifest? = nil
    @State private var pendingImportURL: URL? = nil
    @State private var showExportSuccess = false
    @State private var exportSuccessURL: URL? = nil
    @State private var showImportSuccess = false
    @State private var showErrorAlert = false
    @State private var errorMessage: String? = nil
    
    // États pour Sauvegardes Automatiques
    @State private var backupToRestore: AutoBackupItem? = nil
    @State private var backupToDelete: AutoBackupItem? = nil
    @State private var showRestoreConfirmation = false
    @State private var showDeleteBackupConfirmation = false
    @State private var showClearAllConfirmation = false
    @State private var showRestoreSuccess = false
    
    // Réglages Sauvegardes Automatiques
    @State private var isAutoBackupEnabled: Bool = PreferencesService.shared.isAutoBackupEnabled
    @State private var autoBackupFrequency: AutoBackupFrequency = PreferencesService.shared.autoBackupFrequency
    @State private var autoBackupRetentionDays: Int = PreferencesService.shared.autoBackupRetentionDays
    @State private var autoBackupMaxCount: Int = PreferencesService.shared.autoBackupMaxCount
    
    public init(viewModel: CreateVideoViewModel) {
        self.viewModel = viewModel
    }
    
    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            manualSyncSection
            autoBackupSection
        }
        .alert("Confirmer l'importation", isPresented: $showImportConfirmation) {
            Button("Remplacer et restaurer", role: .destructive) {
                confirmImport()
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text(importConfirmationText)
        }
        .alert("Confirmer la restauration", isPresented: $showRestoreConfirmation) {
            Button("Restaurer cet état", role: .destructive) {
                if let item = backupToRestore {
                    restoreAutoBackup(item)
                }
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            if let item = backupToRestore {
                Text("Voulez-vous restaurer le point de sauvegarde automatique du \(item.formattedDate) (\(item.formattedSize)) ?\n\nAttention : vos modèles, clients et réglages actuels seront remplacés par ce snapshot.")
            } else {
                Text("Voulez-vous restaurer cette sauvegarde ?")
            }
        }
        .alert("Vider toutes les sauvegardes", isPresented: $showClearAllConfirmation) {
            Button("Supprimer tout", role: .destructive) {
                autoBackupManager.clearAllBackups()
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Êtes-vous sûr de vouloir supprimer l'historique complet des sauvegardes automatiques ? Cela libérera \(autoBackupManager.formattedTotalSize) d'espace disque.")
        }
        .alert("Supprimer ce point de restauration ?", isPresented: $showDeleteBackupConfirmation) {
            Button("Supprimer", role: .destructive) {
                if let item = backupToDelete {
                    autoBackupManager.deleteBackup(item: item)
                }
                backupToDelete = nil
            }
            Button("Annuler", role: .cancel) {
                backupToDelete = nil
            }
        } message: {
            if let item = backupToDelete {
                Text("Voulez-vous vraiment supprimer la sauvegarde du \(item.formattedDate) (\(item.formattedSize)) ?")
            }
        }
        .alert("Exportation réussie !", isPresented: $showExportSuccess) {
            if let url = exportSuccessURL {
                Button("Ouvrir dans le Finder") {
                    NSWorkspace.shared.selectFile(url.path, inFileViewerRootedAtPath: url.deletingLastPathComponent().path)
                }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text("L'ensemble de vos modèles, base clients, presets et réglages a été exporté avec succès.")
        }
        .alert("Restauration terminée avec succès !", isPresented: $showImportSuccess) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Tous vos modèles, clients, presets et réglages ont été restaurés et sont immédiatement prêts à l'emploi.")
        }
        .alert("Point de sauvegarde restauré !", isPresented: $showRestoreSuccess) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("L'application a été remise à l'état de la sauvegarde sélectionnée.")
        }
        .alert("Erreur", isPresented: $showErrorAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "Une erreur est survenue.")
        }
        .onAppear {
            autoBackupManager.refreshBackupList()
        }
    }
    
    // MARK: - Sections UI
    
    private var manualSyncSection: some View {
        StudioSettingsSection("Export et import") {
            Text("Le fichier .createvideo contient les modèles, les clients, leurs fichiers et les réglages de ce Mac.")
                .font(Studio.font(13))
                .foregroundStyle(.secondary)
            ControlFlow(spacing: 10) {
                Button(action: exportAllData) {
                    Label("Exporter toutes les données...", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(StudioButton(primary: false))
                
                Button(action: importDataBackup) {
                    Label("Importer une sauvegarde...", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(StudioButton(primary: false))
            }
            .padding(.top, 4)
        }
    }
    
    private var autoBackupSection: some View {
        StudioSettingsSection("Sauvegardes automatiques") {
            if autoBackupManager.isBackingUp {
                ProgressView("Sauvegarde en cours…").controlSize(.small)
            }
            // Interrupteur d'activation
            Toggle("Activer les sauvegardes automatiques en arrière-plan", isOn: Binding(
                get: { isAutoBackupEnabled },
                set: {
                    isAutoBackupEnabled = $0
                    PreferencesService.shared.isAutoBackupEnabled = $0
                }
            ))
            .font(Studio.font(14))
            
            if isAutoBackupEnabled {
                VStack(alignment: .leading, spacing: 8) {
                    ControlFlow(spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Fréquence :")
                                .font(.caption.bold())
                                .foregroundColor(.secondary)
                            ValueChoice(prompt: "Rechercher une fréquence", icon: "clock", selection: Binding(
                                get: { autoBackupFrequency }, set: {
                                    autoBackupFrequency = $0
                                    PreferencesService.shared.autoBackupFrequency = $0
                                }), values: AutoBackupFrequency.allCases) { $0.rawValue }
                            .frame(maxWidth: 195)
                        }
                        
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Conservation :")
                                .font(.caption.bold())
                                .foregroundColor(.secondary)
                            ValueChoice(prompt: "Rechercher une durée", icon: "calendar", selection: Binding(
                                get: { autoBackupRetentionDays }, set: {
                                    autoBackupRetentionDays = $0
                                    PreferencesService.shared.autoBackupRetentionDays = $0
                                }), values: [7, 15, 30, 90, -1]) { $0 == -1 ? "Illimité" : "\($0) jours" }
                            .frame(maxWidth: 150)
                        }
                        
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Limite :")
                                .font(.caption.bold())
                                .foregroundColor(.secondary)
                            ValueChoice(prompt: "Rechercher une limite", icon: "tray", selection: Binding(
                                get: { autoBackupMaxCount }, set: {
                                    autoBackupMaxCount = $0
                                    PreferencesService.shared.autoBackupMaxCount = $0
                                }), values: [10, 20, 30, 50, -1]) { $0 == -1 ? "Illimité" : "\($0) fichiers max" }
                            .frame(maxWidth: 175)
                        }
                    }
                }
                .padding(10)
                .background(Color(nsColor: .controlBackgroundColor))
                .cornerRadius(6)
            }
            
            HStack {
                Text("Espace utilisé :")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(autoBackupManager.formattedTotalSize)
                    .font(.caption.bold())
                    .foregroundColor(.primary)
                Text("(\(autoBackupManager.backups.count) point(s) de restauration)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            ControlFlow(spacing: 10) {
                Button(action: {
                    autoBackupManager.performBackupNow()
                }) {
                    Label("Sauvegarder maintenant", systemImage: "arrow.clockwise")
                }
                .buttonStyle(StudioButton(primary: false))
                
                Button(action: {
                    showClearAllConfirmation = true
                }) {
                    Label("Vider l'historique", systemImage: "trash")
                }
                .buttonStyle(StudioButton(primary: false))
                .disabled(autoBackupManager.backups.isEmpty)
                
                Button(action: {
                    autoBackupManager.openBackupsInFinder()
                }) {
                    Label("Ouvrir dans le Finder", systemImage: "folder")
                }
                .buttonStyle(StudioButton(primary: false))
            }
            .padding(.top, 2)
            
            // Liste des sauvegardes récentes
            if autoBackupManager.backups.isEmpty {
                Text("Aucune sauvegarde automatique enregistrée.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 4) {
                    ForEach(autoBackupManager.backups.prefix(8)) { backup in
                        HStack(spacing: 10) {
                            Image(systemName: "doc.badge.clock")
                                .foregroundColor(.secondary)
                            
                            VStack(alignment: .leading, spacing: 1) {
                                Text(backup.formattedDate)
                                    .font(.system(.caption, weight: .medium))
                                Text(backup.filename)
                                    .font(.system(size: 10))
                                    .foregroundColor(.secondary)
                            }
                            
                            Spacer()
                            
                            Text(backup.formattedSize)
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.12))
                                .cornerRadius(4)
                            
                            Button("Restaurer") {
                                backupToRestore = backup
                                showRestoreConfirmation = true
                            }
                            .buttonStyle(StudioButton(primary: false))
                            
                            Button(action: {
                                backupToDelete = backup
                                showDeleteBackupConfirmation = true
                            }) {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(StudioButton(primary: false))
                            .accessibilityLabel("Supprimer ce point de restauration")
                            .help("Supprimer ce point de restauration")
                        }
                        .padding(8)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .cornerRadius(6)
                    }
                }
                .padding(.top, 4)
            }
        }
    }
    
    // MARK: - Actions
    
    private var importConfirmationText: String {
        guard let manifest = pendingImportManifest else {
            return "Voulez-vous restaurer cette sauvegarde ?"
        }
        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .medium
        dateFormatter.timeStyle = .short
        let dateStr = dateFormatter.string(from: manifest.exportDate)
        let templatesStr = manifest.templateNames.isEmpty ? "aucun" : manifest.templateNames.joined(separator: ", ")
        
        return "Cette sauvegarde a été créée le \(dateStr) depuis « \(manifest.deviceHostName) ».\n\nElle contient :\n• \(manifest.templateNames.count) template(s) : \(templatesStr)\n• \(manifest.clientNames.count) client(s) avec leurs presets\n• \(manifest.parameters.count) champ(s) de configuration\n\nAttention : vos données actuelles seront remplacées par celles de la sauvegarde."
    }
    
    private func exportAllData() {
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
                        self.exportSuccessURL = destinationURL
                        self.showExportSuccess = true
                    } catch {
                        self.errorMessage = error.localizedDescription
                        self.showErrorAlert = true
                    }
                }
            }
        } else {
            panel.begin { response in
                if response == .OK, let destinationURL = panel.url {
                    do {
                        try BackupService.shared.exportBackup(to: destinationURL)
                        self.exportSuccessURL = destinationURL
                        self.showExportSuccess = true
                    } catch {
                        self.errorMessage = error.localizedDescription
                        self.showErrorAlert = true
                    }
                }
            }
        }
    }
    
    private func importDataBackup() {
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
                        self.pendingImportManifest = manifest
                        self.pendingImportURL = sourceURL
                        self.showImportConfirmation = true
                    } catch {
                        self.errorMessage = error.localizedDescription
                        self.showErrorAlert = true
                    }
                }
            }
        } else {
            panel.begin { response in
                if response == .OK, let sourceURL = panel.url {
                    do {
                        let manifest = try BackupService.shared.inspectBackup(at: sourceURL)
                        self.pendingImportManifest = manifest
                        self.pendingImportURL = sourceURL
                        self.showImportConfirmation = true
                    } catch {
                        self.errorMessage = error.localizedDescription
                        self.showErrorAlert = true
                    }
                }
            }
        }
    }
    
    private func confirmImport() {
        guard let url = pendingImportURL else { return }
        do {
            try BackupService.shared.importBackup(from: url)
            viewModel.loadTemplates()
            viewModel.loadClients()
            viewModel.reloadPreferences()
            NotificationCenter.default.post(name:Notification.Name("RestoredCreateVideoLibrary"),object:nil)
            showImportSuccess = true
        } catch {
            errorMessage = error.localizedDescription
            showErrorAlert = true
        }
        pendingImportURL = nil
        pendingImportManifest = nil
    }
    
    private func restoreAutoBackup(_ item: AutoBackupItem) {
        do {
            try autoBackupManager.restoreBackup(item: item)
            viewModel.loadTemplates()
            viewModel.loadClients()
            viewModel.reloadPreferences()
            NotificationCenter.default.post(name:Notification.Name("RestoredCreateVideoLibrary"),object:nil)
            showRestoreSuccess = true
        } catch {
            errorMessage = error.localizedDescription
            showErrorAlert = true
        }
        backupToRestore = nil
    }
}
