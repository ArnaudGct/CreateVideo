import SwiftUI

struct ClientLayoutView: View {
    @ObservedObject var vm: CreateVideoViewModel
    let client: Client
    let save: (Client) throws -> Void

    @State private var entries: [FolderPlan.Entry] = []
    @State private var expanded = Set<String>()
    @State private var children: [String: [FolderPlan.Entry]] = [:]
    @State private var sourceCounts: [String: Int] = [:]
    @State private var selected = ""
    @State private var issue: String?
    @State private var treeError: String?
    @State private var addingFolder = false
    @State private var folderName = ""
    @State private var removing: String?

    private var modelRows: [ChoiceRow<ClientBaseModel>] {
        var rows = [ChoiceRow(value: ClientBaseModel.applicationDefault, title: "Suivre le modèle par défaut",
                              detail: vm.defaultTemplate?.name ?? "Aucun modèle")]
        rows += vm.templates.map { ChoiceRow(value: .named($0.name), title: $0.name) }
        if client.structureMode == .fullyCustom {
            rows.append(ChoiceRow(value: .originalStructure, title: "Structure d’origine de " + client.name))
        }
        return rows
    }

    private var modelTitle: String {
        switch client.baseModel {
        case .applicationDefault: return (vm.defaultTemplate?.name ?? "Aucun modèle") + " · Par défaut"
        case .named(let name): return name
        case .originalStructure: return "Structure d’origine de " + client.name
        }
    }

    private var selection: FolderPlan.Entry? { entries.first { $0.path == selected } }
    private var target: String {
        guard let selection else { return "" }
        return selection.directory ? selected : parent(selected)
    }
    private func parent(_ path: String) -> String { (path as NSString).deletingLastPathComponent }
    private func name(_ path: String) -> String { (path as NSString).lastPathComponent }
    private func child(_ value: String) -> String { target.isEmpty ? value : target + "/" + value }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Structure des montages").font(Studio.font(17, .semibold))
            FieldLabel("Modèle de base")
            SearchChoice(title: modelTitle, icon: "square.stack.3d.up", prompt: "Rechercher un modèle de base",
                         rows: modelRows, selected: client.baseModel) { base in
                guard base != client.baseModel else { return }
                change { draft in
                    draft.layout.base = base
                    _ = try vm.plan(for: draft).sourceEntries()
                }
            }.frame(maxWidth: 390)
            VStack(alignment: .leading, spacing: 0) {
                if let treeError {
                    Text(treeError).foregroundStyle(.secondary).padding(12)
                } else {
                    ScrollViewReader { reader in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 1) {
                                row("", directory: true, depth: 0)
                                ForEach(visible) { entry in
                                    row(entry.path, directory: entry.directory,
                                        depth: entry.path.split(separator: "/").count)
                                }
                            }.padding(6)
                        }
                        .frame(height: min(320, CGFloat(visible.count + 1) * 29 + 12))
                        .onChange(of: selected) { reader.scrollTo($0) }
                    }
                }
                Divider()
                HStack(spacing: 8) {
                    ActionMenu(title: "Ajouter", icon: "plus") {
                        Button("Nouveau dossier…") { folderName = ""; addingFolder = true }
                        Button("Ajouter des fichiers…") { importFiles() }
                    }.disabled(treeError != nil)
                    Button { removing = selection?.path } label: { Label("Retirer", systemImage: "minus") }
                        .buttonStyle(StudioButton(primary: false)).disabled(selection == nil)
                    Spacer(minLength: 0)
                    if !client.layout.removed.isEmpty {
                        ActionMenu(title: "Rétablir", icon: "arrow.uturn.backward") {
                            ForEach(client.layout.removed, id: \.self) { path in
                                Button(path) { change { $0.layout.removed.removeAll { $0 == path } } }
                            }
                        }
                    }
                }.padding(8)
            }
            .background(Studio.paper)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.25)))
            Text(target.isEmpty ? "Les ajouts iront à la racine du montage." : "Ajouter dans « " + target + " ».")
                .font(Studio.font(12)).foregroundStyle(.secondary)
        }
        .onAppear {
            reload()
            if let folder = client.layoutFiles.first?.relativeFolderPath.split(separator: "/").first {
                expanded.insert(String(folder))
            }
        }
        .onChange(of: client) { updated in reload(for: updated) }
        .onChange(of: vm.templates) { _ in reload() }
        .onChange(of: vm.preferredModelName) { _ in reload() }
        .sheet(isPresented: $addingFolder) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Nouveau dossier").font(Studio.font(20, .semibold))
                Text(target.isEmpty ? "À la racine du montage" : "Dans " + target).foregroundStyle(.secondary)
                TextField("Nom du dossier", text: $folderName).textFieldStyle(StudioInput())
                    .onSubmit { createFolder() }
                HStack {
                    Spacer()
                    Button("Annuler") { addingFolder = false }.buttonStyle(StudioButton(primary: false)).keyboardShortcut(.cancelAction)
                    Button("Ajouter") { createFolder() }.buttonStyle(StudioButton(primary: true))
                        .disabled(!canCreateFolder).keyboardShortcut(.defaultAction)
                }
                if !folderName.isEmpty && !canCreateFolder {
                    Text("Choisissez un nom disponible, sans barre oblique ni point initial.").font(Studio.font(12))
                }
            }.padding(20).frame(width: 360)
        }
        .alert("Retirer cet élément des montages de " + client.name + " ?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { path in
                Button("Retirer", role: .destructive) { remove(path) }
                Button("Annuler", role: .cancel) {}
            } message: { path in Text("« " + path + " » sera retiré des prochains montages de ce client.") }
        .alert("Modification impossible", isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })) {
            Button("Fermer") {}
        } message: { Text(issue ?? "") }
    }

    private var visible: [FolderPlan.Entry] {
        func rows(in folder: String) -> [FolderPlan.Entry] {
            var result: [FolderPlan.Entry] = []
            for entry in children[folder] ?? [] {
                result.append(entry)
                if entry.directory && expanded.contains(entry.path) { result += rows(in: entry.path) }
            }
            return result
        }
        return rows(in: "")
    }

    private func row(_ path: String, directory: Bool, depth: Int) -> some View {
        let title = path.isEmpty ? "Racine du montage" : name(path)
        let hasChildren = directory && !path.isEmpty && children[path] != nil
        return HStack(spacing: 4) {
            if hasChildren {
                Button {
                    if !expanded.insert(path).inserted { expanded.remove(path) }
                    selected = path
                } label: {
                    Image(systemName: expanded.contains(path) ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold)).frame(width: 18, height: 24)
                }.buttonStyle(.plain).accessibilityLabel((expanded.contains(path) ? "Replier " : "Déplier ") + title)
            } else { Color.clear.frame(width: 18) }
            Button {
                selected = path
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: directory ? "folder" : "doc").foregroundStyle(directory ? Studio.link : Color.secondary)
                    Text(title).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    if let count = sourceCounts[path], !path.isEmpty {
                        if directory {
                            Text(String(count) + (count > 1 ? " fichiers client" : " fichier client"))
                                .font(Studio.font(12)).foregroundStyle(.secondary)
                        } else {
                            Image(systemName: "person.crop.circle").foregroundStyle(Studio.link)
                                .accessibilityLabel("Source du client")
                        }
                    }
                }.contentShape(Rectangle()).frame(minHeight: 28)
            }.buttonStyle(.plain).accessibilityLabel(title)
                .accessibilityAddTraits(selected == path ? .isSelected : [])
        }
        .padding(.leading, CGFloat(depth) * 13 + 3).padding(.trailing, 8)
        .background(selected == path ? Studio.link.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
        .contextMenu {
            if directory {
                Button("Ajouter des fichiers ici…") { selected = path; importFiles(in: path) }
            } else {
                Button("Remplacer le fichier…") { selected = path; importFiles(in: parent(path), replacing: name(path)) }
            }
            if let url = sourceURL(path), FileManager.default.fileExists(atPath: url.path) {
                Button("Afficher la source dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
            if !path.isEmpty { Button("Retirer du montage…", role: .destructive) { removing = path } }
        }.id(path)
    }

    private func sourceURL(_ path: String) -> URL? {
        if let file = client.layoutFiles.last(where: { $0.fullRelativePath == path }) {
            return ClientService.shared.getStoredFileURL(for: client, customFile: file)
        }
        return (try? vm.plan(for: client))?.template.sourceURL.appendingPathComponent(path)
    }

    private func reload(for updated: Client? = nil) {
        do {
            let profile = updated ?? client
            entries = try vm.plan(for: profile).sourceEntries()
            children = Dictionary(grouping: entries, by: { parent($0.path) }).mapValues { siblings in
                siblings.sorted { lhs, rhs in
                    if lhs.directory != rhs.directory { return lhs.directory }
                    return name(lhs.path).localizedStandardCompare(name(rhs.path)) == .orderedAscending
                }
            }
            sourceCounts = [:]
            for file in Set(profile.layoutFiles.map(\.fullRelativePath)) {
                var path = file
                while !path.isEmpty {
                    sourceCounts[path, default: 0] += 1
                    path = parent(path)
                }
            }
            treeError = nil
        } catch { entries = []; children = [:]; sourceCounts = [:]; treeError = error.localizedDescription }
        if !entries.contains(where: { $0.path == selected }) { selected = "" }
    }

    @discardableResult private func change(_ edit: (inout Client) throws -> Void) -> Bool {
        do {
            var draft = client
            try edit(&draft)
            try save(draft)
            reload(for: draft)
            return true
        } catch { issue = error.localizedDescription; return false }
    }

    private var cleanName: String { folderName.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canCreateFolder: Bool {
        !cleanName.isEmpty && !cleanName.hasPrefix(".") && !cleanName.contains("/") && !cleanName.contains(":")
            && !entries.contains { $0.path.localizedCaseInsensitiveCompare(child(cleanName)) == .orderedSame }
    }
    private func createFolder() {
        guard canCreateFolder else { return }
        let path = child(cleanName)
        if change({ $0.layout.folders.append(path) }) {
            expanded.insert(target)
            selected = path
            addingFolder = false
        }
    }
    private func remove(_ path: String) {
        let matches: (String) -> Bool = { $0 == path || $0.hasPrefix(path + "/") }
        let inBase = (try? vm.plan(for: client)).map { FileManager.default.fileExists(atPath: $0.template.sourceURL.appendingPathComponent(path).path) } ?? false
        if change({ draft in
            draft.layout.folders.removeAll(where: matches)
            draft.layout.files.removeAll { matches($0.fullRelativePath) }
            if draft.structureMode == .templateSync { draft.customFiles.removeAll { matches($0.fullRelativePath) } }
            if inBase {
                draft.layout.removed.removeAll(where: matches)
                draft.layout.removed.append(path)
            }
        }) { selected = parent(path) }
    }
    private func importFiles(in destination: String? = nil, replacing: String? = nil) {
        let folder = destination ?? target
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = replacing == nil
        panel.prompt = replacing == nil ? "Ajouter" : "Remplacer"
        panel.message = folder.isEmpty ? "À la racine du montage de " + client.name : "Dans " + folder + " pour " + client.name
        guard let window = NSApp.mainWindow else { return }
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, !panel.urls.isEmpty else { return }
            insertFiles(panel.urls, into: folder, replacing: replacing)
        }
    }

    private func insertFiles(_ urls: [URL], into folder: String, replacing: String?) {
        var copied: [URL] = []
        let saved = change { draft in
            let model = try vm.plan(for: draft).template.name
            let used = Set(entries.filter { parent($0.path) == folder }.map { name($0.path) })
            copied = try ClientService.shared.stageFiles(urls, in: folder, replacing: replacing, model: model,
                                                        client: &draft, occupied: used)
        }
        if saved { expanded.insert(folder); selected = folder }
        else { for url in copied { try? FileManager.default.removeItem(at: url) } }
    }
}
