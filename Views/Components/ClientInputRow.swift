import SwiftUI

public struct ClientInputRow: View {
    @ObservedObject var viewModel: CreateVideoViewModel
    let param: ProjectParameter
    let onNavigateToClients: (() -> Void)?
    let onEditClientStructure: ((Client) -> Void)?
    
    @FocusState private var isFieldFocused: Bool
    
    private var currentText: String {
        viewModel.config.dynamicValues[param.id] ?? ""
    }
    
    private var trimmedText: String {
        currentText.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    private var filteredClients: [Client] {
        if trimmedText.isEmpty {
            return viewModel.clients
        }
        return viewModel.clients.filter { $0.name.localizedCaseInsensitiveContains(trimmedText) }
    }
    
    private var exactMatchExists: Bool {
        let lower = trimmedText.lowercased()
        return viewModel.clients.contains { $0.name.lowercased() == lower }
    }
    
    private var shouldShowSuggestions: Bool {
        guard isFieldFocused else { return false }
        guard !trimmedText.isEmpty else { return false }
        
        // Si le client sélectionné correspond déjà exactement au texte tapé, pas besoin de popover
        if let selected = viewModel.selectedClient, selected.name.lowercased() == trimmedText.lowercased() {
            return false
        }
        return true
    }
    
    public init(
        viewModel: CreateVideoViewModel,
        param: ProjectParameter,
        onNavigateToClients: (() -> Void)? = nil,
        onEditClientStructure: ((Client) -> Void)? = nil
    ) {
        self.viewModel = viewModel
        self.param = param
        self.onNavigateToClients = onNavigateToClients
        self.onEditClientStructure = onEditClientStructure
    }
    
    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Label & Lien Base Clients
            HStack {
                HStack(spacing: 4) {
                    Text(param.name)
                        .font(.headline)
                    if param.isRequired {
                        Text("*").foregroundColor(.red)
                    }
                }
                
                Spacer()
                
                if let onNavigateToClients = onNavigateToClients {
                    Button(action: onNavigateToClients) {
                        Label("Base Clients", systemImage: "person.2")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.accentColor)
                }
            }
            
            // Champ de saisie avec bouton de vidage et menu déroulant
            HStack(spacing: 8) {
                HStack {
                    Image(systemName: "person")
                        .foregroundColor(isFieldFocused ? .accentColor : .secondary)
                        .font(.system(size: 13))
                    
                    TextField("Taper pour rechercher ou créer un client...", text: Binding(
                        get: { viewModel.config.dynamicValues[param.id] ?? "" },
                        set: { newValue in
                            viewModel.updateClientInput(to: newValue)
                        }
                    ))
                    .textFieldStyle(.plain)
                    .focused($isFieldFocused)
                    .onSubmit {
                        handleReturnSubmit()
                    }
                    
                    if !currentText.isEmpty {
                        Button(action: {
                            viewModel.updateClientInput(to: "")
                            viewModel.selectedClient = nil
                        }) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                                .font(.system(size: 12))
                        }
                        .buttonStyle(.plain)
                        .help("Effacer")
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color(nsColor: .controlBackgroundColor))
                .cornerRadius(6)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(isFieldFocused ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: 1)
                )
                
                // Menu déroulant de secours (affiche tous les clients)
                Menu {
                    if viewModel.clients.isEmpty {
                        Text("Aucun client enregistré")
                    } else {
                        Section("Tous les clients enregistrés") {
                            ForEach(viewModel.clients) { client in
                                Button {
                                    viewModel.selectClient(client)
                                    isFieldFocused = false
                                } label: {
                                    HStack {
                                        Text(client.name)
                                        if client.structureMode == .templateSync {
                                            Text("⚡")
                                        }
                                    }
                                }
                            }
                        }
                    }
                    
                    if !trimmedText.isEmpty && !exactMatchExists {
                        Divider()
                        Button {
                            _ = viewModel.quickCreateClient(name: trimmedText)
                            isFieldFocused = false
                        } label: {
                            Label("Enregistrer \"\(trimmedText)\" comme nouveau client", systemImage: "plus.circle")
                        }
                    }
                } label: {
                    Image(systemName: "chevron.down.circle")
                        .foregroundColor(.secondary)
                }
                .menuIndicator(.hidden)
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            
            // Panneau d'autocomplétion dynamique en temps réel
            if shouldShowSuggestions {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Suggestions (\(filteredClients.count))")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.secondary)
                        Spacer()
                        Button(action: { isFieldFocused = false }) {
                            Image(systemName: "xmark")
                                .font(.system(size: 9))
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                    
                    // Liste des clients correspondants
                    if !filteredClients.isEmpty {
                        ScrollView {
                            VStack(spacing: 1) {
                                ForEach(filteredClients) { client in
                                    SuggestionRow(client: client) {
                                        viewModel.selectClient(client)
                                        isFieldFocused = false
                                    }
                                }
                            }
                        }
                        .frame(maxHeight: min(CGFloat(filteredClients.count * 36), 180))
                    }
                    
                    // Option d'enregistrement rapide si le nom n'existe pas exactement
                    if !exactMatchExists {
                        if !filteredClients.isEmpty {
                            Divider()
                        }
                        CreateNewClientSuggestionRow(name: trimmedText) {
                            let created = viewModel.quickCreateClient(name: trimmedText)
                            viewModel.selectClient(created)
                            isFieldFocused = false
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
                .cornerRadius(8)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.accentColor.opacity(0.35), lineWidth: 1.5)
                )
                .shadow(color: Color.black.opacity(0.12), radius: 6, x: 0, y: 3)
                .padding(.top, 2)
            }
            
            // Statut du client sélectionné
            if let client = viewModel.selectedClient {
                switch client.structureMode {
                case .templateSync:
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: "link")
                                .foregroundColor(.accentColor)
                                .font(.system(size: 12, weight: .semibold))
                            
                            let count = client.customFiles.count
                            let countSuffix = count > 0 ? " (\(count) fichier\(count > 1 ? "s" : "") personnalisé\(count > 1 ? "s" : ""))" : ""
                            Text("Lié avec « \(client.syncedTemplateName ?? "Montage Vidéo") »\(countSuffix)")
                                .font(.caption.bold())
                                .foregroundColor(.primary)
                            
                            Spacer()
                            
                            if let onNavigateToClients = onNavigateToClients {
                                Button("Gérer") {
                                    onNavigateToClients()
                                }
                                .font(.caption)
                                .buttonStyle(.plain)
                                .foregroundColor(.accentColor)
                            }
                        }
                        
                        Toggle("Appliquer les fichiers personnalisés pour ce projet", isOn: Binding(
                            get: { viewModel.useCustomClientStructureIfAvailable },
                            set: { newValue in
                                viewModel.useCustomClientStructureIfAvailable = newValue
                                if newValue {
                                    viewModel.resetToClientTemplate()
                                }
                            }
                        ))
                        .toggleStyle(.checkbox)
                        .font(.caption)
                    }
                    .padding(8)
                    .background(Color.accentColor.opacity(0.08))
                    .cornerRadius(6)
                    
                case .fullyCustom:
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: "folder.badge.gearshape")
                                .foregroundColor(.accentColor)
                                .font(.system(size: 12, weight: .semibold))
                            
                            Text("Lié avec la structure personnalisée de ce client")
                                .font(.caption.bold())
                                .foregroundColor(.primary)
                            
                            Spacer()
                            
                            if let onEdit = onEditClientStructure {
                                Button("Modifier") {
                                    onEdit(client)
                                }
                                .font(.caption)
                                .buttonStyle(.plain)
                                .foregroundColor(.accentColor)
                            }
                        }
                        
                        Toggle("Appliquer la structure personnalisée pour ce projet", isOn: Binding(
                            get: { viewModel.useCustomClientStructureIfAvailable },
                            set: { newValue in
                                viewModel.useCustomClientStructureIfAvailable = newValue
                                if newValue {
                                    viewModel.resetToClientTemplate()
                                }
                            }
                        ))
                        .toggleStyle(.checkbox)
                        .font(.caption)
                    }
                    .padding(8)
                    .background(Color.accentColor.opacity(0.08))
                    .cornerRadius(6)
                    
                case .standard:
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.accentColor)
                            .font(.caption)
                        Text("Client reconnu dans la base")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        Spacer()
                        
                        if let onNavigateToClients = onNavigateToClients {
                            Button("Configurer...") {
                                onNavigateToClients()
                            }
                            .font(.caption)
                            .buttonStyle(.plain)
                            .foregroundColor(.accentColor)
                        }
                    }
                    .padding(.vertical, 2)
                }
            } else if !trimmedText.isEmpty && !shouldShowSuggestions {
                // Client pas encore dans la base et panneau fermé
                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                        .foregroundColor(.secondary)
                        .font(.caption)
                    Text("Nouveau client non enregistré")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Spacer()
                    
                    Button("+ Enregistrer dans la base") {
                        let created = viewModel.quickCreateClient(name: trimmedText)
                        viewModel.selectClient(created)
                    }
                    .font(.caption)
                    .buttonStyle(.plain)
                    .foregroundColor(.accentColor)
                }
                .padding(.vertical, 2)
            }
        }
    }
    
    // MARK: - Validation touche Entrée
    private func handleReturnSubmit() {
        guard !trimmedText.isEmpty else { return }
        
        if let firstMatch = filteredClients.first {
            viewModel.selectClient(firstMatch)
            isFieldFocused = false
        } else if !exactMatchExists {
            let created = viewModel.quickCreateClient(name: trimmedText)
            viewModel.selectClient(created)
            isFieldFocused = false
        }
    }
}

// MARK: - Ligne de suggestion de client
private struct SuggestionRow: View {
    let client: Client
    let onSelect: () -> Void
    @State private var isHovered = false
    
    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 8) {
                Image(systemName: "person.circle.fill")
                    .foregroundColor(isHovered ? .accentColor : .secondary)
                    .font(.system(size: 16))
                
                Text(client.name)
                    .font(.body.weight(.medium))
                    .foregroundColor(isHovered ? .accentColor : .primary)
                
                Spacer()
                
                switch client.structureMode {
                case .templateSync:
                    HStack(spacing: 3) {
                        Image(systemName: "doc.badge.plus")
                        Text("Fichiers personnalisés")
                    }
                    .font(.system(size: 10, weight: .medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.12))
                    .foregroundColor(.accentColor)
                    .cornerRadius(4)
                    
                case .fullyCustom:
                    HStack(spacing: 3) {
                        Image(systemName: "folder.badge.gearshape")
                        Text("Personnalisée")
                    }
                    .font(.system(size: 10, weight: .medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.12))
                    .foregroundColor(.accentColor)
                    .cornerRadius(4)
                    
                case .standard:
                    Text("Par défaut")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(isHovered ? Color.accentColor.opacity(0.1) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

// MARK: - Ligne de création rapide d'un nouveau client (DA Bleue)
private struct CreateNewClientSuggestionRow: View {
    let name: String
    let onCreate: () -> Void
    @State private var isHovered = false
    
    var body: some View {
        Button(action: onCreate) {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill")
                    .foregroundColor(.accentColor)
                    .font(.system(size: 16))
                
                HStack(spacing: 3) {
                    Text("Enregistrer")
                        .foregroundColor(.primary)
                    Text("\"\(name)\"")
                        .fontWeight(.bold)
                        .foregroundColor(.accentColor)
                    Text("comme nouveau client")
                        .foregroundColor(.primary)
                }
                .font(.callout)
                
                Spacer()
                
                Image(systemName: "return")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .padding(4)
                    .background(Color.secondary.opacity(0.15))
                    .cornerRadius(4)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(isHovered ? Color.accentColor.opacity(0.12) : Color.accentColor.opacity(0.06))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}
