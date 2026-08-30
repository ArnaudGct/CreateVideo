import SwiftUI
import AppKit

public struct FolderItem: Identifiable, Hashable {
    public var id: String { relativePath }
    public let name: String
    public let relativePath: String // "" pour la racine, "Projet - After Effects", "2 - Médias/Logos", etc.
    public var children: [FolderItem]
}

public struct FolderPickerSheet: View {
    let templateURL: URL
    let fileSourceURL: URL
    let initialFolderPath: String
    let initialTargetFileName: String
    let onConfirm: (_ relativeFolderPath: String, _ targetFileName: String) -> Void
    @Environment(\.dismiss) var dismiss
    
    @State private var folderTree: [FolderItem] = []
    @State private var selectedFolderPath: String = ""
    @State private var useTemplateTokenName: Bool = true
    @State private var customFileName: String = ""
    @State private var expandedFolders: Set<String> = []
    
    private var fileExtension: String {
        fileSourceURL.pathExtension
    }
    
    public init(
        templateURL: URL,
        fileSourceURL: URL,
        initialFolderPath: String = "",
        initialTargetFileName: String = "",
        onConfirm: @escaping (_ relativeFolderPath: String, _ targetFileName: String) -> Void
    ) {
        self.templateURL = templateURL
        self.fileSourceURL = fileSourceURL
        self.initialFolderPath = initialFolderPath
        self.initialTargetFileName = initialTargetFileName
        self.onConfirm = onConfirm
    }
    
    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            VStack(alignment: .leading, spacing: 4) {
                Text("Emplacement dans le template")
                    .font(.headline)
                Text("Choisissez dans quel dossier du template vous souhaitez enregistrer ce fichier.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(16)
            .background(Color(nsColor: .windowBackgroundColor))
            
            Divider()
            
            // Fichier source
            HStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFileType: fileExtension).resizedForPicker())
                    .resizable()
                    .scaledToFit()
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(fileSourceURL.lastPathComponent)
                        .font(.body.weight(.semibold))
                    Text("Fichier à injecter dans la structure")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.accentColor.opacity(0.06))
            
            Divider()
            
            // Arborescence des dossiers
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    // Option Racine
                    HStack(spacing: 6) {
                        Image(systemName: "folder")
                            .foregroundColor(.accentColor)
                        Text("(Racine du projet)")
                            .font(.system(.body, weight: selectedFolderPath.isEmpty ? .bold : .regular))
                            .foregroundColor(selectedFolderPath.isEmpty ? .white : .primary)
                        Spacer()
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 8)
                    .background(selectedFolderPath.isEmpty ? Color.accentColor : Color.clear)
                    .cornerRadius(6)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        selectedFolderPath = ""
                    }
                    
                    // Liste récursive des dossiers
                    ForEach(folderTree) { item in
                        FolderRow(
                            item: item,
                            selectedPath: $selectedFolderPath,
                            expandedFolders: $expandedFolders
                        )
                    }
                }
                .padding(12)
            }
            .background(Color(nsColor: .controlBackgroundColor))
            
            Divider()
            
            // Options de nom de fichier
            VStack(alignment: .leading, spacing: 10) {
                Text("Nom du fichier généré dans le projet")
                    .font(.subheadline.bold())
                
                let defaultTemplateName = fileExtension.isEmpty ? "[template]" : "[template].\(fileExtension)"
                
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        useTemplateTokenName = true
                    } label: {
                        HStack {
                            Image(systemName: useTemplateTokenName ? "largecircle.fill.circle" : "circle")
                                .foregroundColor(.accentColor)
                            Text("Renommer automatiquement avec le nom du projet (\(defaultTemplateName))")
                                .font(.callout)
                        }
                    }
                    .buttonStyle(.plain)
                    
                    Button {
                        useTemplateTokenName = false
                    } label: {
                        HStack {
                            Image(systemName: !useTemplateTokenName ? "largecircle.fill.circle" : "circle")
                                .foregroundColor(.accentColor)
                            Text("Conserver un nom personnalisé :")
                                .font(.callout)
                        }
                    }
                    .buttonStyle(.plain)
                    
                    if !useTemplateTokenName {
                        TextField("Nom du fichier", text: $customFileName)
                            .textFieldStyle(.roundedBorder)
                            .padding(.leading, 24)
                    }
                }
            }
            .padding(16)
            .background(Color(nsColor: .windowBackgroundColor))
            
            Divider()
            
            // Boutons d'action
            HStack {
                Button("Annuler") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                
                Spacer()
                
                Button("Confirmer") {
                    let finalName: String
                    if useTemplateTokenName {
                        finalName = fileExtension.isEmpty ? "[template]" : "[template].\(fileExtension)"
                    } else {
                        let trimmed = customFileName.trimmingCharacters(in: .whitespacesAndNewlines)
                        finalName = trimmed.isEmpty ? fileSourceURL.lastPathComponent : trimmed
                    }
                    onConfirm(selectedFolderPath, finalName)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
            .padding(16)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(width: 520, height: 580)
        .onAppear {
            folderTree = buildFolderTree(from: templateURL)
            selectedFolderPath = initialFolderPath
            
            if !initialTargetFileName.isEmpty {
                if initialTargetFileName.hasPrefix("[template]") {
                    useTemplateTokenName = true
                    customFileName = fileSourceURL.lastPathComponent
                } else {
                    useTemplateTokenName = false
                    customFileName = initialTargetFileName
                }
            } else {
                // Par défaut pour After Effects et Premiere Pro: utiliser le token [template]
                let ext = fileExtension.lowercased()
                if ext == "aep" || ext == "prproj" || ext == "c4d" || ext == "blend" {
                    useTemplateTokenName = true
                } else {
                    useTemplateTokenName = false
                }
                customFileName = fileSourceURL.lastPathComponent
            }
            
            // Auto-expand default folders like "Projet - After Effects" if matching
            if !initialFolderPath.isEmpty {
                expandedFolders.insert(initialFolderPath)
            }
        }
    }
    
    // MARK: - Construction de l'arborescence des dossiers
    
    private func buildFolderTree(from rootURL: URL) -> [FolderItem] {
        func scanDir(at url: URL, parentRelative: String) -> [FolderItem] {
            guard let contents = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles) else {
                return []
            }
            var items: [FolderItem] = []
            for child in contents {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: child.path, isDirectory: &isDir), isDir.boolValue {
                    let relative = parentRelative.isEmpty ? child.lastPathComponent : "\(parentRelative)/\(child.lastPathComponent)"
                    let subFolders = scanDir(at: child, parentRelative: relative)
                    items.append(FolderItem(name: child.lastPathComponent, relativePath: relative, children: subFolders))
                }
            }
            return items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        return scanDir(at: rootURL, parentRelative: "")
    }
}

private struct FolderRow: View {
    let item: FolderItem
    @Binding var selectedPath: String
    @Binding var expandedFolders: Set<String>
    
    var body: some View {
        let isSelected = selectedPath == item.relativePath
        
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                if !item.children.isEmpty {
                    Image(systemName: expandedFolders.contains(item.relativePath) ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(isSelected ? .white.opacity(0.8) : .secondary)
                        .frame(width: 14)
                        .onTapGesture {
                            if expandedFolders.contains(item.relativePath) {
                                expandedFolders.remove(item.relativePath)
                            } else {
                                expandedFolders.insert(item.relativePath)
                            }
                        }
                } else {
                    Spacer().frame(width: 14)
                }
                
                Image(systemName: "folder.fill")
                    .foregroundColor(isSelected ? .white : .accentColor)
                
                Text(item.name)
                    .font(.system(.body, weight: isSelected ? .semibold : .regular))
                    .foregroundColor(isSelected ? .white : .primary)
                
                Spacer()
            }
            .padding(.vertical, 5)
            .padding(.horizontal, 8)
            .background(isSelected ? Color.accentColor : Color.clear)
            .cornerRadius(6)
            .contentShape(Rectangle())
            .onTapGesture {
                selectedPath = item.relativePath
                expandedFolders.insert(item.relativePath)
            }
            
            if !item.children.isEmpty && expandedFolders.contains(item.relativePath) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(item.children) { child in
                        FolderRow(
                            item: child,
                            selectedPath: $selectedPath,
                            expandedFolders: $expandedFolders
                        )
                    }
                }
                .padding(.leading, 18)
            }
        }
    }
}

fileprivate extension NSImage {
    func resizedForPicker() -> NSImage {
        let copy = self.copy() as! NSImage
        copy.size = NSSize(width: 28, height: 28)
        return copy
    }
}
