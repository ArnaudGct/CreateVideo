import SwiftUI
import AppKit

public struct TemplateManagerView: View {
    @ObservedObject var viewModel: CreateVideoViewModel
    @State private var selectedTemplateID: UUID?
    @State private var searchText: String = ""
    @State private var editingName: String = ""
    @State private var templateToDelete: Template?
    @State private var showDeleteConfirmation = false
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    @FocusState private var isNameFocused: Bool
    @Environment(\.undoManager) var undoManager
    
    public init(viewModel: CreateVideoViewModel) {
        self.viewModel = viewModel
    }
    
    private var filteredTemplates: [Template] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return viewModel.templates
        }
        return viewModel.templates.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }
    
    private var selectedTemplate: Template? {
        viewModel.templates.first { $0.id == selectedTemplateID }
    }
    
    public var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            // Colonne de gauche : Liste des templates
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Templates")
                        .font(.headline)
                    Spacer()
                    Text("\(viewModel.templates.count)")
                        .font(.caption).bold()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.15))
                        .clipShape(Capsule())
                }
                .padding(.top, 16)
                .padding(.horizontal, 16)
                
                // Recherche
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                    TextField("Rechercher un template...", text: $searchText)
                        .textFieldStyle(.plain)
                    if !searchText.isEmpty {
                        Button(action: { searchText = "" }) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(6)
                .background(Color(nsColor: .controlBackgroundColor))
                .cornerRadius(6)
                .padding(.horizontal, 12)
                
                // Liste des templates
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(filteredTemplates) { template in
                            let isSelected = selectedTemplateID == template.id
                            HStack(spacing: 8) {
                                Image(systemName: "folder.fill")
                                    .foregroundColor(isSelected ? .white : .accentColor)
                                Text(template.name)
                                    .font(.system(.body, weight: isSelected ? .semibold : .regular))
                                    .foregroundColor(isSelected ? .white : .primary)
                                Spacer()
                            }
                            .padding(.vertical, 7)
                            .padding(.horizontal, 10)
                            .background(isSelected ? Color.accentColor : Color.clear)
                            .cornerRadius(6)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectedTemplateID = template.id
                                editingName = template.name
                            }
                        }
                    }
                    .padding(8)
                }
                .background(Color(nsColor: .controlBackgroundColor))
                
                Divider()
                
                // Barre d'outils Ajout / Suppression
                HStack(spacing: 8) {
                    Menu {
                        Button("Nouveau template vide") {
                            createNewTemplate()
                        }
                        if let selected = selectedTemplate {
                            Button("Dupliquer \"\(selected.name)\"") {
                                duplicateCurrentTemplate(selected)
                            }
                        }
                        Divider()
                        Button("Ouvrir le dossier dans le Finder") {
                            FileManagerService.shared.openInFinder(url: FileManagerService.shared.defaultTemplatesDirectory)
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
                        if let template = selectedTemplate {
                            templateToDelete = template
                            showDeleteConfirmation = true
                        }
                    }) {
                        Image(systemName: "minus")
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(selectedTemplate == nil)
                    
                    Spacer()
                }
                .padding(8)
                .background(Color(nsColor: .windowBackgroundColor))
            }
            .navigationSplitViewColumnWidth(min: 250, ideal: 300, max: 400)
        } detail: {
            // Colonne de droite : Détails et Éditeur du template
            VStack(spacing: 0) {
                if let template = selectedTemplate {
                    // Header du template sélectionné
                    HStack(spacing: 10) {
                        Image(systemName: "folder.fill")
                            .foregroundColor(.accentColor)
                            .font(.title3)
                        
                        TextField("Nom du template", text: $editingName)
                            .textFieldStyle(.roundedBorder)
                            .font(.title3.bold())
                            .focused($isNameFocused)
                            .onSubmit {
                                commitRename(for: template)
                            }
                        
                        Spacer()
                        
                        Button {
                            duplicateCurrentTemplate(template)
                        } label: {
                            Label("Dupliquer", systemImage: "doc.on.doc")
                        }
                        .controlSize(.regular)
                        
                        Button {
                            FileManagerService.shared.openInFinder(url: template.sourceURL)
                        } label: {
                            Label("Finder", systemImage: "folder")
                        }
                        .controlSize(.regular)
                    }
                    .padding(16)
                    .background(Color(nsColor: .windowBackgroundColor))
                    
                    Divider()
                    
                    // Éditeur récursif avec Drag & Drop
                    TemplateEditorView(template: template, showHeader: false)
                } else {
                    VStack(spacing: 16) {
                        Spacer()
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 48))
                            .foregroundColor(.secondary.opacity(0.6))
                        
                        Text("Sélectionnez ou créez un template")
                            .font(.headline)
                            .foregroundColor(.secondary)
                        
                        Button("Créer un nouveau template") {
                            createNewTemplate()
                        }
                        .buttonStyle(.borderedProminent)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 480, maxWidth: .infinity)
        }
        .navigationSplitViewStyle(.balanced)
        .onAppear {
            viewModel.loadTemplates()
            if selectedTemplateID == nil {
                selectedTemplateID = viewModel.templates.first?.id
                if let first = viewModel.templates.first {
                    editingName = first.name
                }
            }
        }
        .confirmationDialog(
            "Supprimer le template",
            isPresented: $showDeleteConfirmation,
            presenting: templateToDelete
        ) { template in
            Button("Supprimer \"\(template.name)\"", role: .destructive) {
                FileManagerService.shared.deleteItem(at: template.sourceURL)
                viewModel.loadTemplates()
                if selectedTemplateID == template.id {
                    selectedTemplateID = viewModel.templates.first?.id
                    if let first = viewModel.templates.first {
                        editingName = first.name
                    }
                }
            }
            Button("Annuler", role: .cancel) {}
        } message: { template in
            Text("Voulez-vous vraiment supprimer définitivement le template \"\(template.name)\" ? Cette action supprimera tous les fichiers et dossiers qu'il contient.")
        }
    }
    
    // MARK: - Actions
    
    private func createNewTemplate() {
        if let newURL = FileManagerService.shared.createTemplate(name: "Nouveau Template") {
            viewModel.loadTemplates()
            if let created = viewModel.templates.first(where: { $0.sourceURL == newURL }) {
                selectedTemplateID = created.id
                editingName = created.name
            }
        }
    }
    
    private func duplicateCurrentTemplate(_ template: Template) {
        if let newURL = FileManagerService.shared.duplicateTemplate(source: template) {
            viewModel.loadTemplates()
            if let duplicated = viewModel.templates.first(where: { $0.sourceURL == newURL }) {
                selectedTemplateID = duplicated.id
                editingName = duplicated.name
            }
        }
    }
    
    private func commitRename(for template: Template) {
        let trimmed = editingName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty && trimmed != template.name else {
            editingName = template.name
            return
        }
        
        if let newURL = FileManagerService.shared.renameItem(at: template.sourceURL, newName: trimmed, undoManager: undoManager) {
            viewModel.loadTemplates()
            if let renamed = viewModel.templates.first(where: { $0.sourceURL == newURL }) {
                selectedTemplateID = renamed.id
                editingName = renamed.name
            }
        }
    }
}
