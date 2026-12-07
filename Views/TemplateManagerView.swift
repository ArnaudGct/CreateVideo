import SwiftUI
import AppKit

public struct TemplateManagerView: View {
    @ObservedObject var viewModel: CreateVideoViewModel
    @State private var selectedTemplateID: UUID?
    @State private var editingName: String = ""
    @State private var templateToDelete: Template?
    @State private var showDeleteConfirmation = false
    @FocusState private var isNameFocused: Bool
    @State private var renaming = false
    @Environment(\.undoManager) var undoManager
    
    public init(viewModel: CreateVideoViewModel) {
        self.viewModel = viewModel
    }
    
    private var selectedTemplate: Template? {
        viewModel.templates.first { $0.id == selectedTemplateID }
    }
    
    public var body: some View {
        VStack(spacing:0) {
            PageBar(title:"Modèles", icon: "square.stack.3d.up") {
                Spacer()
                Button { createNewTemplate() } label: { Label("Nouveau modèle",systemImage:"plus") }.buttonStyle(StudioButton(primary:false))
            }
            HStack(spacing:12) {
                SearchChoice(title: selectedTemplate?.name ?? "Choisir un modèle", icon: "folder",
                             prompt: "Rechercher un modèle", rows: viewModel.templates.map { ChoiceRow(value: $0.id, title: $0.name) },
                             selected: selectedTemplateID) { id in
                    selectedTemplateID = id
                    editingName = viewModel.templates.first { $0.id == id }?.name ?? ""
                }.frame(maxWidth: 350)
                ActionMenu(title: "Actions", icon: "ellipsis.circle") {
                    if let template = selectedTemplate {
                        Button("Renommer") { renaming = true }
                        Button("Dupliquer") { duplicateCurrentTemplate(template) }
                        Button("Afficher dans le Finder") { FileManagerService.shared.openInFinder(url:template.sourceURL) }
                        Button("Supprimer…",role:.destructive) { templateToDelete = template; showDeleteConfirmation = true }
                        Divider()
                    }
                    Button("Ouvrir la bibliothèque") { FileManagerService.shared.openInFinder(url:FileManagerService.shared.defaultTemplatesDirectory) }
                }
                Spacer()
            }.padding(.horizontal,24).padding(.vertical,12)
            Divider()
            if let template = selectedTemplate {
                if renaming {
                    TextField("Nom du modèle",text:$editingName).focused($isNameFocused).textFieldStyle(StudioInput())
                        .onAppear { isNameFocused = true }.onExitCommand { renaming = false }
                        .onSubmit { commitRename(for:template); renaming = false }.padding(.horizontal,24)
                }
                TemplateEditorView(template:template,showHeader:false).id(template.sourceURL)
            } else {
                Text("Aucun modèle dans la bibliothèque").foregroundStyle(.secondary).padding(24)
                Spacer()
            }
        }.background(Studio.paper).font(Studio.font(14))
        .onAppear {
            viewModel.loadTemplates()
            let initial = viewModel.selectedTemplate ?? viewModel.templates.first
            selectedTemplateID = initial?.id
            editingName = initial?.name ?? ""
        }
        .confirmationDialog(
            "Supprimer le modèle",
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
            Text("Voulez-vous vraiment mettre à la corbeille le modèle \"\(template.name)\" ? Cette action supprimera tous les fichiers et dossiers qu'il contient.")
        }
    }
    
    // MARK: - Actions
    
    private func selectSavedTemplate(at url: URL) {
        viewModel.loadTemplates()
        let saved = viewModel.templates.first { $0.name == url.lastPathComponent }
        selectedTemplateID = saved?.id
        editingName = saved?.name ?? ""
    }

    private func createNewTemplate() {
        if let newURL = FileManagerService.shared.createTemplate(name: "Nouveau modèle") {
            selectSavedTemplate(at: newURL)
        }
    }
    
    private func duplicateCurrentTemplate(_ template: Template) {
        if let newURL = FileManagerService.shared.duplicateTemplate(source: template) {
            selectSavedTemplate(at: newURL)
        }
    }
    
    private func commitRename(for template: Template) {
        let trimmed = editingName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty && trimmed != template.name else {
            editingName = template.name
            return
        }
        
        if let newURL = FileManagerService.shared.renameItem(at: template.sourceURL, newName: trimmed, undoManager: undoManager) {
            selectSavedTemplate(at: newURL)
        }
    }
}
