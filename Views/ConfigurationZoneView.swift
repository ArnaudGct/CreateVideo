import SwiftUI

public struct ConfigurationZoneView: View {
    @ObservedObject var viewModel: CreateVideoViewModel
    @State private var selectedParam: ProjectParameter.ID?
    @Environment(\.dismiss) var dismiss
    
    public init(viewModel: CreateVideoViewModel) {
        self.viewModel = viewModel
    }
    
    public var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // En-tête
            VStack(alignment: .leading, spacing: 4) {
                Text("Champs de nommage")
                    .font(Studio.font(21, .semibold))
                Text("Le nom du dossier reprend ces champs dans l’ordre du tableau.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            // Aperçu & Séparateur
            VStack(alignment: .leading, spacing: 8) {
                Text("Aperçu du nom du dossier")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Text(viewModel.config.finalProjectName(using: viewModel.parameters))
                    .font(.system(.body, design: .monospaced))
                    .foregroundColor(.accentColor)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .cornerRadius(6)
                
                HStack {
                    Text("Séparateur")
                    ValueChoice(prompt: "Rechercher un séparateur", icon: "textformat", selection: $viewModel.projectNameSeparator,
                                values: [" - ", " _ ", "-", "_"]) { "A" + $0 + "B" }
                    .frame(width: 200)
                }
            }
            .padding(.vertical, 4)
            
            // Table des paramètres
            Table(viewModel.parameters, selection: $selectedParam) {
                TableColumn("Nom") { param in
                    HStack(spacing: 6) {
                        if param.isSystem {
                            Image(systemName: "lock.fill")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        Text(param.name)
                        if param.isSystem {
                            Text("Système")
                                .font(.system(size: 9, weight: .semibold))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Color.accentColor.opacity(0.15))
                                .foregroundColor(.accentColor)
                                .cornerRadius(3)
                        }
                    }
                }
                TableColumn("Type") { param in
                    Text(param.type.rawValue)
                }
                TableColumn("Requis") { param in
                    Text(param.isRequired ? "Oui" : "Non")
                }
            }
            .frame(minHeight: 180)
            .background(Color(nsColor: .windowBackgroundColor))
            
            // Toolbar Ajout / Suppression / Déplacement
            parametersToolbar
            
            // Éditeur du paramètre sélectionné
            if let id = selectedParam, let index = viewModel.parameters.firstIndex(where: { $0.id == id }) {
                parameterEditor(index: index)
            }
            
            Spacer(minLength: 8)
            
            // Bouton Terminer
            HStack {
                Spacer()
                Button("Terminer") {
                    dismiss()
                }
                .buttonStyle(StudioButton(primary: false))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(minWidth: 620, minHeight: 520)
        .font(Studio.font(14))
    }
    
    // MARK: - Subviews
    
    private var parametersToolbar: some View {
        let selectedParamObj = viewModel.parameters.first(where: { $0.id == selectedParam })
        let isSystemParam = selectedParamObj?.isSystem ?? false
        
        return HStack {
            Button(action: {
                let newParam = ProjectParameter(name: "Nouveau Champ")
                viewModel.parameters.append(newParam)
                selectedParam = newParam.id
                PreferencesService.shared.customParameters = viewModel.parameters
            }) {
                Label("Ajouter", systemImage: "plus")
            }
            .buttonStyle(StudioButton(primary: false))
            
            Button(action: {
                if let idToRemove = selectedParam, !isSystemParam {
                    selectedParam = nil
                    DispatchQueue.main.async {
                        viewModel.parameters.removeAll { $0.id == idToRemove }
                        PreferencesService.shared.customParameters = viewModel.parameters
                    }
                }
            }) {
                Label("Supprimer", systemImage: "trash")
            }
            .buttonStyle(StudioButton(primary: false))
            .disabled(selectedParam == nil || isSystemParam)
            
            Divider()
                .frame(height: 16)
            
            Button(action: {
                if let idToMove = selectedParam,
                   let index = viewModel.parameters.firstIndex(where: { $0.id == idToMove }),
                   index > 0 {
                    viewModel.parameters.swapAt(index, index - 1)
                    PreferencesService.shared.customParameters = viewModel.parameters
                }
            }) {
                Label("Monter", systemImage: "arrow.up")
            }
            .buttonStyle(StudioButton(primary: false))
            .disabled(selectedParam == nil || viewModel.parameters.first?.id == selectedParam)
            
            Button(action: {
                if let idToMove = selectedParam,
                   let index = viewModel.parameters.firstIndex(where: { $0.id == idToMove }),
                   index < viewModel.parameters.count - 1 {
                    viewModel.parameters.swapAt(index, index + 1)
                    PreferencesService.shared.customParameters = viewModel.parameters
                }
            }) {
                Label("Descendre", systemImage: "arrow.down")
            }
            .buttonStyle(StudioButton(primary: false))
            .disabled(selectedParam == nil || viewModel.parameters.last?.id == selectedParam)
            
            Spacer()
        }
        .padding(.top, 4)
    }
    
    @ViewBuilder
    private func parameterEditor(index: Int) -> some View {
        let currentParam = viewModel.parameters[index]
        
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Édition du champ")
                    .font(.subheadline).bold()
                if currentParam.isSystem {
                    Text("(Champ Système Permanent)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            
            if currentParam.isSystem {
                Text("Ce champ est indispensable au fonctionnement des projets et de la base clients. Il est obligatoirement requis et ne peut être supprimé.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(8)
                    .background(Color.accentColor.opacity(0.08))
                    .cornerRadius(6)
            }
            
            Form {
                TextField("Nom", text: Binding(
                    get: { viewModel.parameters[index].name },
                    set: { 
                        if !currentParam.isSystem {
                            viewModel.parameters[index].name = $0
                            PreferencesService.shared.customParameters = viewModel.parameters
                        }
                    }
                ))
                .textFieldStyle(StudioInput())
                .disabled(currentParam.isSystem)
                
                LabeledContent("Type") {
                    HStack {
                        ValueChoice(prompt: "Rechercher un type", icon: "character", selection: Binding(
                            get: { viewModel.parameters[index].type },
                            set: {
                                viewModel.parameters[index].type = $0
                                if $0 == .date {
                                    viewModel.parameters[index].defaultValue = "yyyy-MM-dd"
                                } else {
                                    viewModel.parameters[index].defaultValue = ""
                                }
                                PreferencesService.shared.customParameters = viewModel.parameters
                            }
                        ), values: ParameterType.allCases) { $0.rawValue }
                        .disabled(currentParam.isSystem)
                        
                        if viewModel.parameters[index].type == .date {
                            ValueChoice(prompt: "Rechercher un format de date", icon: "calendar", selection: Binding(
                                get: { viewModel.parameters[index].defaultValue },
                                set: { 
                                    viewModel.parameters[index].defaultValue = $0
                                    PreferencesService.shared.customParameters = viewModel.parameters
                                }
                            ), values: ["yyyy-MM-dd", "dd-MM-yyyy", "MM-dd-yyyy", "yyyyMMdd", "ddMMyyyy", "yy-MM-dd", "dd-MM-yy"]) { $0 }
                        }
                    }
                }
                
                Toggle("Requis (obligatoire)", isOn: Binding(
                    get: { currentParam.isSystem ? true : viewModel.parameters[index].isRequired },
                    set: { 
                        if !currentParam.isSystem {
                            viewModel.parameters[index].isRequired = $0
                            PreferencesService.shared.customParameters = viewModel.parameters
                        }
                    }
                ))
                .disabled(currentParam.isSystem)
            }
            .padding(.horizontal, 8)
        }
        .padding()
        .background(Color(nsColor: .windowBackgroundColor))
        .cornerRadius(8)
    }
}
