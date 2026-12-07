import SwiftUI
import AppKit

public struct ClientTemplateSyncView: View {
    @Binding var client: Client
    let onClientUpdated: () -> Void
    
    @State private var allTemplates: [Template] = []
    @State private var pendingImportURL: URL?
    @State private var pendingImportURLs: [URL] = []
    @State private var fileToReassign: ClientCustomFile?
    @State private var fileToDelete: ClientCustomFile?
    @State private var isShowingFolderPicker = false
    @State private var isShowingBatchFolderPicker = false
    @State private var showDeleteConfirmation = false
    
    public init(client: Binding<Client>, onClientUpdated: @escaping () -> Void) {
        self._client = client
        self.onClientUpdated = onClientUpdated
    }
    
    private var effectiveTemplateName: String {
        if let name = client.syncedTemplateName, allTemplates.contains(where: { $0.name == name }) {
            return name
        }
        let defaultTemplate = allTemplates.first(where: { $0.name.lowercased().contains("montage") }) ?? allTemplates.first
        return defaultTemplate?.name ?? "Montage Vidéo"
    }
    
    private var selectedTemplate: Template? {
        allTemplates.first(where: { $0.name == effectiveTemplateName })
    }
    
    private var fileErrors: [UUID: String] {
        guard let template = selectedTemplate else { return [:] }
        return ClientService.shared.validateCustomFiles(for: client, against: template.sourceURL)
    }
    
    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header Bar : Sélecteur de template & info de synchronisation
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Fichiers personnalisés")
                            .font(.headline)
                        Text("Injectez des fichiers spécifiques (logos, projets, presets) dans un template.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    Spacer()
                    
                    ValueChoice(prompt: "Rechercher un modèle", icon: "folder", selection: Binding(
                        get: { effectiveTemplateName },
                        set: { newName in
                            client.syncedTemplateName = newName
                            ClientService.shared.updateClient(client)
                            onClientUpdated()
                        }
                    ), values: allTemplates.map(\.name)) { $0 }
                    .frame(width: 250)
                }
                
                // Statut de liaison
                HStack(spacing: 8) {
                    Image(systemName: "link")
                        .foregroundColor(.secondary)
                    Text("Basé sur le template « \(effectiveTemplateName) » : vos fichiers personnalisés viendront remplacer ou s'ajouter à sa structure.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .padding(.top, 2)
                
                // Alerte d'erreurs (si un dossier cible n'existe plus)
                if !fileErrors.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.red)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Dossier(s) introuvable(s) dans le template")
                                .font(.caption.bold())
                                .foregroundColor(.red)
                            Text("Un ou plusieurs dossiers cibles n'existent plus dans « \(effectiveTemplateName) ». Veuillez réaffecter les fichiers concernés ci-dessous.")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                    }
                    .padding(8)
                    .background(Color.red.opacity(0.1))
                    .cornerRadius(6)
                }
            }
            .padding(16)
            .background(Color(nsColor: .windowBackgroundColor))
            
            Divider()
            
            // Liste des fichiers personnalisés
            if client.customFiles.isEmpty {
                VStack(spacing: 16) {
                    Spacer()
                    Image(systemName: "doc.badge.plus")
                        .font(.system(size: 44))
                        .foregroundColor(.secondary.opacity(0.6))
                    
                    VStack(spacing: 4) {
                        Text("Aucun fichier personnalisé pour ce client")
                            .font(.headline)
                        Text("Par défaut, les fichiers du template « \(effectiveTemplateName) » seront utilisés.\nVous pouvez importer un projet After Effects, Première ou tout autre asset avec vos presets.")
                            .font(.callout)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 460)
                    }
                    
                    Button(action: startFileImport) {
                        Label("Importer des fichiers personnalisés...", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(StudioButton(primary: true))
                    
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Fichiers injectés pour ce client (\(client.customFiles.count))")
                                .font(.subheadline.bold())
                            Spacer()
                            Button(action: startFileImport) {
                                Label("Ajouter des fichiers...", systemImage: "plus")
                            }
                            .buttonStyle(StudioButton(primary: false))
                        }
                        .padding(.horizontal, 4)
                        .padding(.top, 8)
                        
                        ForEach(client.customFiles) { customFile in
                            let hasError = fileErrors[customFile.id] != nil
                            
                            HStack(alignment: .center, spacing: 12) {
                                let ext = (customFile.targetFileName as NSString).pathExtension
                                Image(nsImage: NSWorkspace.shared.icon(forFileType: ext).resizedForSyncList())
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 32, height: 32)
                                
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(customFile.targetFileName)
                                            .font(.body.weight(.semibold))
                                        
                                        if customFile.targetFileName.contains("[template]") {
                                            Text("Renommé auto")
                                                .font(.system(size: 9, weight: .bold))
                                                .padding(.horizontal, 4)
                                                .padding(.vertical, 1)
                                                .background(Color.accentColor.opacity(0.15))
                                                .foregroundColor(.accentColor)
                                                .cornerRadius(3)
                                        }
                                    }
                                    
                                    HStack(spacing: 4) {
                                        Text("Dossier cible :")
                                            .foregroundColor(.secondary)
                                        Text(customFile.relativeFolderPath.isEmpty ? "(Racine)" : customFile.relativeFolderPath)
                                            .foregroundColor(hasError ? .red : .primary)
                                            .font(.system(.caption, design: .monospaced))
                                    }
                                    .font(.caption)
                                    
                                    if let error = fileErrors[customFile.id] {
                                        Text("⚠️ \(error)")
                                            .font(.caption2.bold())
                                            .foregroundColor(.red)
                                    }
                                }
                                
                                Spacer()
                                
                                // Boutons d'action
                                Button("Changer d'emplacement") {
                                    reassignFile(customFile)
                                }
                                .buttonStyle(StudioButton(primary: false))
                                
                                Button {
                                    revealStoredFile(customFile)
                                } label: {
                                    Image(systemName: "folder")
                                }
                                .buttonStyle(StudioButton(primary: false))
                                .accessibilityLabel("Afficher la source dans le Finder")
                                .help("Afficher la source dans le Finder")
                                
                                Button(role: .destructive) {
                                    fileToDelete = customFile
                                    showDeleteConfirmation = true
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundColor(.red)
                                }
                                .buttonStyle(StudioButton(primary: false))
                                .help("Supprimer ce fichier personnalisé")
                            }
                            .padding(12)
                            .background(hasError ? Color.red.opacity(0.08) : Color(nsColor: .windowBackgroundColor))
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(hasError ? Color.red.opacity(0.4) : Color.clear, lineWidth: 1)
                            )
                        }
                    }
                    .padding(16)
                }
                .background(Color(nsColor: .textBackgroundColor))
            }
        }
        .onAppear {
            allTemplates = FileManagerService.shared.getTemplates()
            if client.syncedTemplateName == nil {
                client.syncedTemplateName = effectiveTemplateName
                ClientService.shared.updateClient(client)
            }
        }
        .sheet(isPresented: $isShowingFolderPicker) {
            if let template = selectedTemplate, let sourceURL = pendingImportURL {
                FolderPickerSheet(
                    templateURL: template.sourceURL,
                    fileSourceURL: sourceURL,
                    initialFolderPath: fileToReassign?.relativeFolderPath ?? "",
                    initialTargetFileName: fileToReassign?.targetFileName ?? ""
                ) { relativePath, targetName in
                    if let reassigning = fileToReassign {
                        // Mise à jour de l'emplacement d'un fichier existant
                        ClientService.shared.updateCustomFile(
                            for: &client,
                            fileId: reassigning.id,
                            newRelativeFolderPath: relativePath,
                            newTargetFileName: targetName
                        )
                    } else {
                        // Ajout d'un nouveau fichier
                        _ = ClientService.shared.addCustomFile(
                            for: &client,
                            from: sourceURL,
                            relativeFolderPath: relativePath,
                            targetFileName: targetName
                        )
                    }
                    onClientUpdated()
                    fileToReassign = nil
                    pendingImportURL = nil
                }
            }
        }
        .sheet(isPresented: $isShowingBatchFolderPicker) {
            if let template = selectedTemplate, !pendingImportURLs.isEmpty {
                BatchFolderPickerSheet(
                    templateURL: template.sourceURL,
                    fileSourceURLs: pendingImportURLs
                ) { imports in
                    for item in imports {
                        _ = ClientService.shared.addCustomFile(
                            for: &client,
                            from: item.sourceURL,
                            relativeFolderPath: item.relativeFolderPath,
                            targetFileName: item.targetFileName
                        )
                    }
                    onClientUpdated()
                    pendingImportURLs = []
                }
            }
        }
        .alert(
            "Supprimer le fichier personnalisé ?",
            isPresented: $showDeleteConfirmation,
            presenting: fileToDelete
        ) { customFile in
            Button("Supprimer", role: .destructive) {
                deleteCustomFile(customFile)
                fileToDelete = nil
            }
            Button("Annuler", role: .cancel) {
                fileToDelete = nil
            }
        } message: { customFile in
            Text("Voulez-vous vraiment supprimer « \(customFile.targetFileName) » ? Le fichier ne sera plus ajouté aux futurs projets de ce client.")
        }
    }
    
    // MARK: - Actions
    
    private func startFileImport() {
        fileToReassign = nil
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Sélectionner"
        panel.message = "Choisissez un ou plusieurs fichiers (captures, After Effects, Première, Photoshop, logos...)"
        
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            if panel.urls.count == 1, let url = panel.urls.first {
                pendingImportURL = url
                isShowingFolderPicker = true
            } else {
                pendingImportURLs = panel.urls
                isShowingBatchFolderPicker = true
            }
        }
    }
    
    private func reassignFile(_ customFile: ClientCustomFile) {
        fileToReassign = customFile
        let storedURL = ClientService.shared.getStoredFileURL(for: client, customFile: customFile)
        pendingImportURL = storedURL
        isShowingFolderPicker = true
    }
    
    private func deleteCustomFile(_ customFile: ClientCustomFile) {
        ClientService.shared.removeCustomFile(for: &client, fileId: customFile.id)
        onClientUpdated()
    }
    
    private func revealStoredFile(_ customFile: ClientCustomFile) {
        let storedURL = ClientService.shared.getStoredFileURL(for: client, customFile: customFile)
        NSWorkspace.shared.selectFile(storedURL.path, inFileViewerRootedAtPath: storedURL.deletingLastPathComponent().path)
    }
}

fileprivate extension NSImage {
    func resizedForSyncList() -> NSImage {
        let copy = self.copy() as! NSImage
        copy.size = NSSize(width: 32, height: 32)
        return copy
    }
}
