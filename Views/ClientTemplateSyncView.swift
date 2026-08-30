import SwiftUI
import AppKit

public struct ClientTemplateSyncView: View {
    @Binding var client: Client
    let onClientUpdated: () -> Void
    
    @State private var allTemplates: [Template] = []
    @State private var pendingImportURL: URL?
    @State private var fileToReassign: ClientCustomFile?
    @State private var isShowingFolderPicker = false
    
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
                        Text("Synchronisation de Template")
                            .font(.headline)
                        Text("Ce client hérite automatiquement de l'arborescence du template sélectionné.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    Spacer()
                    
                    Picker("Template de base :", selection: Binding(
                        get: { effectiveTemplateName },
                        set: { newName in
                            client.syncedTemplateName = newName
                            ClientService.shared.updateClient(client)
                            onClientUpdated()
                        }
                    )) {
                        ForEach(allTemplates) { tpl in
                            Text(tpl.name).tag(tpl.name)
                        }
                    }
                    .frame(width: 250)
                }
                
                // Statut de synchronisation
                HStack(spacing: 8) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .foregroundColor(.accentColor)
                    Text("Synchronisé en continu : si vous ajoutez ou supprimez des dossiers dans « \(effectiveTemplateName) », les projets de ce client s'adapteront automatiquement.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(8)
                .background(Color.accentColor.opacity(0.08))
                .cornerRadius(6)
                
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
                        Text("Par défaut, les fichiers standards de « \(effectiveTemplateName) » seront utilisés.\nVous pouvez importer un projet After Effects, Première ou tout autre asset avec vos presets.")
                            .font(.callout)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 460)
                    }
                    
                    Button(action: startFileImport) {
                        Label("Importer un fichier personnalisé...", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    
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
                                Label("Ajouter un fichier...", systemImage: "plus")
                            }
                            .controlSize(.small)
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
                                .controlSize(.small)
                                
                                Button {
                                    revealStoredFile(customFile)
                                } label: {
                                    Image(systemName: "folder")
                                }
                                .buttonStyle(.plain)
                                .help("Révéler dans le Finder")
                                
                                Button(role: .destructive) {
                                    deleteCustomFile(customFile)
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundColor(.red)
                                }
                                .buttonStyle(.plain)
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
    }
    
    // MARK: - Actions
    
    private func startFileImport() {
        fileToReassign = nil
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Sélectionner le fichier"
        panel.message = "Choisissez votre fichier (After Effects, Première, Photoshop, logo...)"
        
        if panel.runModal() == .OK, let url = panel.url {
            pendingImportURL = url
            isShowingFolderPicker = true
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
