import SwiftUI
import AppKit

public struct FolderItem: Identifiable, Hashable {
    public var id: String { relativePath }
    public let name: String
    public let relativePath: String // "" pour la racine, "Projet - After Effects", "2 - Médias/Logos", etc.
    public var children: [FolderItem]
}

public struct BatchFileImport: Identifiable {
    public let id = UUID()
    public let sourceURL: URL
    public let relativeFolderPath: String
    public let targetFileName: String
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
                .buttonStyle(StudioButton(primary: false)).keyboardShortcut(.cancelAction)
                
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
                .buttonStyle(StudioButton(primary: true))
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

public struct BatchFolderPickerSheet: View {
    private struct PendingFile: Identifiable {
        let id = UUID()
        let sourceURL: URL
        var relativeFolderPath: String = ""
        var targetFileName: String

        init(sourceURL: URL) {
            self.sourceURL = sourceURL
            self.targetFileName = sourceURL.lastPathComponent
        }
    }

    let templateURL: URL
    let onConfirm: ([BatchFileImport]) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var files: [PendingFile]
    @State private var selectedIndex = 0
    @State private var folderTree: [FolderItem] = []
    @State private var expandedFolders: Set<String> = []
    @State private var applyFolderToAll = true

    public init(
        templateURL: URL,
        fileSourceURLs: [URL],
        onConfirm: @escaping ([BatchFileImport]) -> Void
    ) {
        self.templateURL = templateURL
        self.onConfirm = onConfirm
        self._files = State(initialValue: fileSourceURLs.map(PendingFile.init))
    }

    private var selectedFolderPath: Binding<String> {
        Binding(
            get: { files.indices.contains(selectedIndex) ? files[selectedIndex].relativeFolderPath : "" },
            set: { newValue in
                guard files.indices.contains(selectedIndex) else { return }
                if applyFolderToAll {
                    for index in files.indices {
                        files[index].relativeFolderPath = newValue
                    }
                } else {
                    files[selectedIndex].relativeFolderPath = newValue
                }
            }
        )
    }

    private var selectedTargetName: Binding<String> {
        Binding(
            get: { files.indices.contains(selectedIndex) ? files[selectedIndex].targetFileName : "" },
            set: { newValue in
                guard files.indices.contains(selectedIndex) else { return }
                files[selectedIndex].targetFileName = newValue
            }
        )
    }

    private var currentFile: PendingFile? {
        files.indices.contains(selectedIndex) ? files[selectedIndex] : nil
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Classer \(files.count) fichiers")
                    .font(.headline)
                Text("Choisissez un dossier commun, ou classez chaque fichier séparément avec Suivant.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(16)

            Divider()

            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("FICHIERS SÉLECTIONNÉS")
                        .font(.caption2.bold())
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.top, 12)

                    ScrollView {
                        VStack(spacing: 4) {
                            ForEach(Array(files.enumerated()), id: \.element.id) { index, item in
                                Button {
                                    selectedIndex = index
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(nsImage: NSWorkspace.shared.icon(forFileType: item.sourceURL.pathExtension).resizedForPicker())
                                            .resizable()
                                            .scaledToFit()
                                            .frame(width: 24, height: 24)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.sourceURL.lastPathComponent)
                                                .lineLimit(1)
                                            Text(item.relativeFolderPath.isEmpty ? "Racine" : item.relativeFolderPath)
                                                .font(.caption2)
                                                .foregroundColor(index == selectedIndex ? .white.opacity(0.8) : .secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                    }
                                    .padding(8)
                                    .background(index == selectedIndex ? Color.accentColor : Color.clear)
                                    .foregroundColor(index == selectedIndex ? .white : .primary)
                                    .cornerRadius(6)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 8)
                    }
                }
                .frame(width: 250)
                .background(Color(nsColor: .windowBackgroundColor))

                Divider()

                VStack(alignment: .leading, spacing: 0) {
                    if let currentFile {
                        HStack(spacing: 10) {
                            Image(nsImage: NSWorkspace.shared.icon(forFileType: currentFile.sourceURL.pathExtension).resizedForPicker())
                                .resizable()
                                .scaledToFit()
                                .frame(width: 28, height: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(currentFile.sourceURL.lastPathComponent)
                                    .font(.body.weight(.semibold))
                                Text("Fichier \(selectedIndex + 1) sur \(files.count)")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                        }
                        .padding(12)
                        .background(Color.accentColor.opacity(0.06))
                    }

                    ValueChoice(prompt: "Affecter le dossier à", icon: "doc.on.doc", selection: $applyFolderToAll,
                                values: [true, false]) { $0 ? "Tous les fichiers" : "Ce fichier uniquement" }
                    .padding(12)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            folderChoice(name: "(Racine du projet)", path: "")
                            ForEach(folderTree) { item in
                                FolderRow(
                                    item: item,
                                    selectedPath: selectedFolderPath,
                                    expandedFolders: $expandedFolders
                                )
                            }
                        }
                        .padding(12)
                    }
                    .background(Color(nsColor: .controlBackgroundColor))

                    Divider()

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Nom généré")
                                .font(.subheadline.bold())
                            Spacer()
                            if let currentFile {
                                Button("Nom du projet") {
                                    let ext = currentFile.sourceURL.pathExtension
                                    files[selectedIndex].targetFileName = ext.isEmpty ? "[template]" : "[template].\(ext)"
                                }
                                .buttonStyle(StudioButton(primary: false))
                                .help("Renommer automatiquement ce fichier avec le nom du projet")
                            }
                        }
                        TextField("Nom du fichier", text: selectedTargetName)
                            .textFieldStyle(.roundedBorder)
                    }
                    .padding(12)
                }
            }

            Divider()

            HStack {
                Button("Annuler") { dismiss() }
                    .buttonStyle(StudioButton(primary: false)).keyboardShortcut(.cancelAction)

                Spacer()

                Button("Précédent") {
                    selectedIndex = max(0, selectedIndex - 1)
                }
                .buttonStyle(StudioButton(primary: false)).disabled(selectedIndex == 0)

                Button("Suivant") {
                    selectedIndex = min(files.count - 1, selectedIndex + 1)
                }
                .buttonStyle(StudioButton(primary: false)).disabled(selectedIndex >= files.count - 1)

                Button("Importer les \(files.count) fichiers") {
                    let imports = files.map {
                        BatchFileImport(
                            sourceURL: $0.sourceURL,
                            relativeFolderPath: $0.relativeFolderPath,
                            targetFileName: $0.targetFileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? $0.sourceURL.lastPathComponent
                                : $0.targetFileName
                        )
                    }
                    onConfirm(imports)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(StudioButton(primary: true))
            }
            .padding(16)
        }
        .frame(width: 760, height: 640)
        .onAppear {
            folderTree = buildFolderTree(from: templateURL)
        }
    }

    private func folderChoice(name: String, path: String) -> some View {
        let isSelected = selectedFolderPath.wrappedValue == path
        return HStack(spacing: 6) {
            Image(systemName: "folder")
                .foregroundColor(isSelected ? .white : .accentColor)
            Text(name)
                .font(.system(.body, weight: isSelected ? .bold : .regular))
            Spacer()
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(isSelected ? Color.accentColor : Color.clear)
        .foregroundColor(isSelected ? .white : .primary)
        .cornerRadius(6)
        .contentShape(Rectangle())
        .onTapGesture {
            selectedFolderPath.wrappedValue = path
        }
    }

    private func buildFolderTree(from rootURL: URL) -> [FolderItem] {
        func scanDir(at url: URL, parentRelative: String) -> [FolderItem] {
            guard let contents = try? FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: .skipsHiddenFiles
            ) else { return [] }

            return contents.compactMap { child in
                var isDirectory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: child.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                    return nil
                }
                let relative = parentRelative.isEmpty
                    ? child.lastPathComponent
                    : "\(parentRelative)/\(child.lastPathComponent)"
                return FolderItem(
                    name: child.lastPathComponent,
                    relativePath: relative,
                    children: scanDir(at: child, parentRelative: relative)
                )
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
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
