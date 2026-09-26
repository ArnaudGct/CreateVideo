import SwiftUI
import AppKit

public struct ClientStructureEditorView: View {
    let client: Client
    let onStructureChanged: (() -> Void)?
    
    @State private var nodes: [FileNode] = []
    @State private var selectedNodeId: URL?
    @State private var renamingNodeId: URL?
    @State private var newName: String = ""
    @State private var expandedNodes: Set<URL> = []
    @State private var itemToDelete: URL?
    @State private var showDeleteConfirmation = false
    @Environment(\.undoManager) var undoManager
    
    private var clientFolderURL: URL {
        ClientService.shared.customStructureURL(for: client)
    }
    
    public init(client: Client, onStructureChanged: (() -> Void)? = nil) {
        self.client = client
        self.onStructureChanged = onStructureChanged
    }
    
    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header Bar
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Structure personnalisée")
                        .font(.headline)
                    Text("Dossiers et fichiers sources dédiés à \(client.name)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                // Cloner depuis un template
                Menu {
                    ForEach(FileManagerService.shared.getTemplates()) { tpl in
                        Button("Remplacer par '\(tpl.name)'") {
                            ClientService.shared.resetCustomStructure(for: client, fromTemplate: tpl.sourceURL)
                            refreshTree()
                            onStructureChanged?()
                        }
                    }
                } label: {
                    Label("Réinitialiser depuis un template", systemImage: "arrow.triangle.2.circlepath")
                }
                .controlSize(.small)
                
                Button(action: importExternalFile) {
                    Label("Importer un fichier...", systemImage: "square.and.arrow.down")
                }
                .controlSize(.small)
                
                Button("Ouvrir dans le Finder") {
                    FileManagerService.shared.openInFinder(url: clientFolderURL)
                }
                .buttonStyle(.plain)
                .foregroundColor(.accentColor)
                .font(.callout)
            }
            .padding(14)
            .background(Color(nsColor: .windowBackgroundColor))
            
            Divider()
            
            // Notice / Astuce Preset
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundColor(.secondary)
                Text("Vous pouvez importer vos projets After Effects (.aep) ou Première (.prproj) contenant vos presets. Les jetons [template] ou [Nom du Projet] seront remplacés automatiquement.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            
            Divider()
            
            // File Tree
            if nodes.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "folder.badge.questionmark")
                        .font(.system(size: 40))
                        .foregroundColor(.secondary)
                    Text("Aucun fichier ou dossier dans cette structure.")
                        .foregroundColor(.secondary)
                    
                    Button("Initialiser avec le template par défaut") {
                        ClientService.shared.initializeCustomStructure(for: client)
                        refreshTree()
                        onStructureChanged?()
                    }
                    .buttonStyle(.borderedProminent)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: $selectedNodeId) {
                    ForEach(nodes) { node in
                        ClientNodeRow(
                            node: node,
                            clientFolderURL: clientFolderURL,
                            selectedNodeId: $selectedNodeId,
                            renamingNodeId: $renamingNodeId,
                            newName: $newName,
                            expandedNodes: $expandedNodes,
                            commitRenameAction: commitRename,
                            createItemAction: createItem,
                            deleteItemAction: deleteItem,
                            importFileAction: importFileToTarget,
                            moveItemAction: moveItem
                        )
                        .padding(.vertical, 2)
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .dropDestination(for: URL.self) { items, _ in
                    guard let draggedURL = items.first else { return false }
                    moveItem(sourceURL: draggedURL, destinationFolder: clientFolderURL)
                    return true
                }
                .onDeleteCommand {
                    if let url = selectedNodeId {
                        deleteItem(at: url)
                    }
                }
                .background(
                    Button("") {
                        if let id = selectedNodeId {
                            let node = findNode(id: id, in: nodes)
                            if let node = node {
                                renamingNodeId = node.url
                                newName = node.name
                            }
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .opacity(0)
                )
            }
            
            Divider()
            
            // Bottom Toolbar
            HStack(spacing: 12) {
                Menu {
                    Button(action: { createItem(type: .folder, in: selectedNodeUrl) }) {
                        Label("Nouveau Dossier", systemImage: "folder.badge.plus")
                    }
                    
                    Button(action: importExternalFile) {
                        Label("Importer un fichier After Effects / Premiere...", systemImage: "square.and.arrow.down")
                    }
                    
                    Divider()
                    
                    FileCreationGroup { ext in
                        createItem(type: .file(ext), in: selectedNodeUrl)
                    }
                } label: {
                    Image(systemName: "plus")
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .menuIndicator(.hidden)
                .menuStyle(.borderlessButton)
                .fixedSize()
                
                Button(action: {
                    if let url = selectedNodeId {
                        deleteItem(at: url)
                    }
                }) {
                    Image(systemName: "minus")
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(selectedNodeId == nil)
                
                Spacer()
                
                if let count = countFilesAndFolders() {
                    Text("\(count.folders) dossiers, \(count.files) fichiers")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .padding(8)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .background(Color(nsColor: .textBackgroundColor))
        .onAppear {
            if !ClientService.shared.hasCustomStructure(for: client) {
                ClientService.shared.initializeCustomStructure(for: client)
            }
            refreshTree()
        }
        .onChange(of: client) { _ in
            selectedNodeId = nil
            renamingNodeId = nil
            expandedNodes.removeAll()
            refreshTree()
        }
        .alert("Supprimer cet élément ?", isPresented: $showDeleteConfirmation) {
            Button("Supprimer", role: .destructive) {
                if let url = itemToDelete {
                    performDelete(at: url)
                }
                itemToDelete = nil
            }
            Button("Annuler", role: .cancel) {
                itemToDelete = nil
            }
        } message: {
            if let url = itemToDelete {
                Text("Voulez-vous vraiment supprimer « \(url.lastPathComponent) » ?\(isDirectory(url) ? " Tout son contenu sera également supprimé." : "")")
            }
        }
    }
    
    // MARK: - Actions & Helpers
    
    private var selectedNodeUrl: URL? {
        guard let id = selectedNodeId else { return nil }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: id.path, isDirectory: &isDir), isDir.boolValue {
            return id
        } else {
            return id.deletingLastPathComponent()
        }
    }
    
    internal enum CreateType {
        case folder
        case file(String)
    }
    
    private func createItem(type: CreateType, in parent: URL?) {
        let destination = parent ?? clientFolderURL
        var createdURL: URL?
        
        switch type {
        case .folder:
            createdURL = FileManagerService.shared.createFolder(at: destination, undoManager: undoManager)
        case .file(let ext):
            createdURL = FileManagerService.shared.createFile(at: destination, name: "[template]", extension: ext, undoManager: undoManager)
        }
        
        expandedNodes.insert(destination)
        refreshTree()
        
        if let newURL = createdURL {
            selectedNodeId = newURL
        }
        onStructureChanged?()
    }
    
    private func moveItem(sourceURL: URL, destinationFolder: URL) {
        if let _ = FileManagerService.shared.moveItem(at: sourceURL, to: destinationFolder, undoManager: undoManager) {
            expandedNodes.insert(destinationFolder)
            refreshTree()
            onStructureChanged?()
        }
    }
    
    private func deleteItem(at url: URL) {
        itemToDelete = url
        showDeleteConfirmation = true
    }

    private func performDelete(at url: URL) {
        FileManagerService.shared.deleteItem(at: url, undoManager: undoManager)
        if selectedNodeId == url {
            selectedNodeId = nil
        }
        refreshTree()
        onStructureChanged?()
    }

    private func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
    
    private func refreshTree() {
        if let tree = FileManagerService.shared.getTree(for: clientFolderURL) {
            self.nodes = tree
        } else {
            self.nodes = []
        }
    }
    
    private func findNode(id: URL, in nodes: [FileNode]) -> FileNode? {
        for node in nodes {
            if node.id == id { return node }
            if let children = node.children, let found = findNode(id: id, in: children) {
                return found
            }
        }
        return nil
    }
    
    private func commitRename(for node: FileNode) {
        var finalName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        if finalName.isEmpty {
            finalName = node.isDirectory ? "Nouveau Dossier" : "Nouveau Fichier"
        }
        
        if finalName != node.name {
            if let newURL = FileManagerService.shared.renameItem(at: node.url, newName: finalName, undoManager: undoManager) {
                if selectedNodeId == node.id {
                    selectedNodeId = newURL
                }
            }
        }
        renamingNodeId = nil
        refreshTree()
        onStructureChanged?()
    }
    
    private func importExternalFile() {
        importFileToTarget(selectedNodeUrl ?? clientFolderURL)
    }
    
    private func importFileToTarget(_ targetURL: URL) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Importer dans le client"
        panel.message = "Sélectionnez le ou les fichiers à importer (After Effects, Premiere, presets, etc.)"
        
        if panel.runModal() == .OK {
            var destination = targetURL
            var isDir: ObjCBool = false
            if !FileManager.default.fileExists(atPath: destination.path, isDirectory: &isDir) || !isDir.boolValue {
                destination = destination.deletingLastPathComponent()
            }
            
            for sourceURL in panel.urls {
                _ = ClientService.shared.importFile(from: sourceURL, to: destination)
            }
            expandedNodes.insert(destination)
            refreshTree()
            onStructureChanged?()
        }
    }
    
    private func countFilesAndFolders() -> (folders: Int, files: Int)? {
        var folders = 0
        var files = 0
        
        func count(in nodes: [FileNode]) {
            for node in nodes {
                if node.isDirectory {
                    folders += 1
                    if let children = node.children {
                        count(in: children)
                    }
                } else {
                    files += 1
                }
            }
        }
        count(in: nodes)
        return (folders, files)
    }
}

// Ligne récursive d'arborescence pour Client
private struct ClientNodeRow: View {
    let node: FileNode
    let clientFolderURL: URL
    @Binding var selectedNodeId: URL?
    @Binding var renamingNodeId: URL?
    @Binding var newName: String
    @Binding var expandedNodes: Set<URL>
    
    @FocusState private var isFocused: Bool
    @State private var isDropTarget: Bool = false
    
    let commitRenameAction: (FileNode) -> Void
    let createItemAction: (ClientStructureEditorView.CreateType, URL?) -> Void
    let deleteItemAction: (URL) -> Void
    let importFileAction: (URL) -> Void
    let moveItemAction: (URL, URL) -> Void
    
    var body: some View {
        if let children = node.children, !children.isEmpty {
            DisclosureGroup(isExpanded: Binding(
                get: { expandedNodes.contains(node.url) },
                set: { isExpanded in
                    if isExpanded { expandedNodes.insert(node.url) }
                    else { expandedNodes.remove(node.url) }
                }
            )) {
                ForEach(children) { child in
                    ClientNodeRow(
                        node: child,
                        clientFolderURL: clientFolderURL,
                        selectedNodeId: $selectedNodeId,
                        renamingNodeId: $renamingNodeId,
                        newName: $newName,
                        expandedNodes: $expandedNodes,
                        commitRenameAction: commitRenameAction,
                        createItemAction: createItemAction,
                        deleteItemAction: deleteItemAction,
                        importFileAction: importFileAction,
                        moveItemAction: moveItemAction
                    )
                }
            } label: {
                nodeContent
            }
        } else {
            nodeContent
        }
    }
    
    @ViewBuilder
    var nodeContent: some View {
        HStack(spacing: 6) {
            if node.isDirectory {
                Image(systemName: "folder.fill")
                    .foregroundColor(.accentColor)
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFileType: node.url.pathExtension).resizedForClientMenu())
                    .resizable()
                    .scaledToFit()
                    .frame(width: 18, height: 18)
            }
            
            if renamingNodeId == node.id {
                TextField("Nom", text: $newName)
                    .textFieldStyle(.plain)
                    .padding(2)
                    .background(Color(nsColor: .textBackgroundColor))
                    .cornerRadius(4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(Color.accentColor, lineWidth: 2)
                    )
                    .focused($isFocused)
                    .onAppear {
                        newName = node.name
                        DispatchQueue.main.async {
                            isFocused = true
                        }
                    }
                    .onChange(of: isFocused) { focused in
                        if !focused && renamingNodeId == node.id {
                            commitRenameAction(node)
                        }
                    }
                    .onSubmit {
                        commitRenameAction(node)
                    }
            } else {
                Text(node.name)
                    .font(.system(.body, design: .default))
            }
            Spacer()
        }
        .tag(node.url)
        .contentShape(Rectangle())
        .draggable(node.url)
        .modifier(ClientDropModifier(node: node, isDropTarget: $isDropTarget, moveItemAction: moveItemAction))
        .contextMenu {
            if node.isDirectory {
                Button(action: { importFileAction(node.url) }) {
                    Label("Importer un fichier ici...", systemImage: "square.and.arrow.down")
                }
                Divider()
                Button(action: { createItemAction(.folder, node.url) }) {
                    Label("Nouveau Dossier", systemImage: "folder.badge.plus")
                }
                FileCreationGroup { ext in
                    createItemAction(.file(ext), node.url)
                }
                Divider()
            }
            Button("Renommer") {
                selectedNodeId = node.url
                renamingNodeId = node.url
                newName = node.name
            }
            if node.url.deletingLastPathComponent().standardizedFileURL != clientFolderURL.standardizedFileURL {
                Button("Déplacer à la racine") {
                    moveItemAction(node.url, clientFolderURL)
                }
            }
            Button("Supprimer", role: .destructive) {
                deleteItemAction(node.url)
            }
        }
    }
}

private struct ClientDropModifier: ViewModifier {
    let node: FileNode
    @Binding var isDropTarget: Bool
    let moveItemAction: (URL, URL) -> Void
    
    func body(content: Content) -> some View {
        if node.isDirectory {
            content
                .dropDestination(for: URL.self) { items, _ in
                    guard let draggedURL = items.first else { return false }
                    moveItemAction(draggedURL, node.url)
                    return true
                } isTargeted: { targeted in
                    isDropTarget = targeted
                }
                .background(isDropTarget ? Color.accentColor.opacity(0.2) : Color.clear)
                .cornerRadius(4)
        } else {
            content
        }
    }
}

private struct FileCreationGroup: View {
    let onSelect: (String) -> Void
    
    var body: some View {
        Group {
            fileButton("Fichier After Effects (.aep)", ext: "aep")
            fileButton("Fichier Premiere Pro (.prproj)", ext: "prproj")
            fileButton("Fichier Illustrator (.ai)", ext: "ai")
            fileButton("Fichier Photoshop (.psd)", ext: "psd")
            fileButton("Fichier Cinema 4D (.c4d)", ext: "c4d")
            fileButton("Fichier Blender (.blend)", ext: "blend")
            fileButton("Fichier Texte (.txt)", ext: "txt")
        }
    }
    
    @ViewBuilder
    private func fileButton(_ title: String, ext: String) -> some View {
        Button(action: { onSelect(ext) }) {
            Label {
                Text(title)
            } icon: {
                Image(nsImage: NSWorkspace.shared.icon(forFileType: ext).resizedForClientMenu())
            }
        }
    }
}

fileprivate extension NSImage {
    func resizedForClientMenu() -> NSImage {
        let copy = self.copy() as! NSImage
        copy.size = NSSize(width: 18, height: 18)
        return copy
    }
}
