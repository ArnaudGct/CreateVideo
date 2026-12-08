import SwiftUI
import AppKit

public struct ClientDatabaseView: View {
    @ObservedObject var viewModel: CreateVideoViewModel
    @State private var selectedClientID: UUID?
    @State private var searchText: String = ""
    @State private var showDeleteConfirmation = false
    @State private var clientToDelete: Client?
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    
    public init(viewModel: CreateVideoViewModel) {
        self.viewModel = viewModel
    }
    
    private var filteredClients: [Client] {
        let list = viewModel.clients
        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return list
        }
        return list.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }
    
    private var selectedClient: Client? {
        viewModel.clients.first { $0.id == selectedClientID }
    }
    
    public var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            // Colonne de gauche : Liste des clients
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Clients")
                        .font(.headline)
                    Spacer()
                    Text("\(viewModel.clients.count)")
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
                    TextField("Rechercher...", text: $searchText)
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
                
                // Liste des clients
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(filteredClients) { client in
                            let isSelected = selectedClientID == client.id
                            HStack(alignment: .center, spacing: 8) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(client.name)
                                        .font(.system(.body, weight: isSelected ? .semibold : .regular))
                                        .foregroundColor(isSelected ? .white : .primary)
                                    
                                    switch client.structureMode {
                                    case .templateSync:
                                        HStack(spacing: 4) {
                                            Image(systemName: "doc.badge.plus")
                                                .font(.system(size: 9))
                                            Text(client.customFiles.isEmpty ? "Fichiers personnalisés" : "Fichiers personnalisés (\(client.customFiles.count))")
                                                .font(.system(size: 10, weight: .medium))
                                        }
                                        .foregroundColor(isSelected ? .white.opacity(0.9) : .accentColor)
                                    case .fullyCustom:
                                        HStack(spacing: 4) {
                                            Image(systemName: "folder.badge.gearshape")
                                                .font(.system(size: 9))
                                            Text("Structure personnalisée")
                                                .font(.system(size: 10, weight: .medium))
                                        }
                                        .foregroundColor(isSelected ? .white.opacity(0.9) : .accentColor)
                                    case .standard:
                                        Text("Template par défaut")
                                            .font(.system(size: 10))
                                            .foregroundColor(isSelected ? .white.opacity(0.7) : .secondary)
                                    }
                                }
                                
                                Spacer()
                            }
                            .padding(.vertical, 7)
                            .padding(.horizontal, 10)
                            .background(isSelected ? Color.accentColor : Color.clear)
                            .cornerRadius(6)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectedClientID = client.id
                            }
                        }
                    }
                    .padding(8)
                }
                .background(Color(nsColor: .controlBackgroundColor))
                
                Divider()
                
                // Barre d'outils Ajout / Suppression
                HStack(spacing: 8) {
                    Button(action: addNewClient) {
                        Image(systemName: "plus")
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    
                    Button(action: {
                        if let client = selectedClient {
                            clientToDelete = client
                            showDeleteConfirmation = true
                        }
                    }) {
                        Image(systemName: "minus")
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(selectedClient == nil)
                    
                    Spacer()
                }
                .padding(8)
                .background(Color(nsColor: .windowBackgroundColor))
            }
            .navigationSplitViewColumnWidth(min: 250, ideal: 300, max: 400)
        } detail: {
            // Colonne de droite : Détails et structure du client
            VStack(spacing: 0) {
                if let client = selectedClient, let index = viewModel.clients.firstIndex(where: { $0.id == client.id }) {
                    clientDetailsView(for: $viewModel.clients[index])
                } else {
                    VStack(spacing: 16) {
                        Spacer()
                        Image(systemName: "person.crop.rectangle.stack")
                            .font(.system(size: 48))
                            .foregroundColor(.secondary.opacity(0.6))
                        
                        Text("Sélectionnez ou créez un client")
                            .font(.headline)
                            .foregroundColor(.secondary)
                        
                        Button("Ajouter un nouveau client") {
                            addNewClient()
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
            viewModel.loadClients()
            if let activeId = viewModel.selectedClient?.id, viewModel.clients.contains(where: { $0.id == activeId }) {
                selectedClientID = activeId
            } else if selectedClientID == nil || !viewModel.clients.contains(where: { $0.id == selectedClientID }) {
                selectedClientID = viewModel.clients.first?.id
            }
        }
        .confirmationDialog(
            "Supprimer le client",
            isPresented: $showDeleteConfirmation,
            presenting: clientToDelete
        ) { client in
            Button("Supprimer '\(client.name)'", role: .destructive) {
                deleteSelectedClient(client)
            }
            Button("Annuler", role: .cancel) {}
        } message: { client in
            Text("Voulez-vous vraiment supprimer ce client ? Tous ses fichiers et configurations personnalisées seront supprimés.")
        }
    }
    
    // MARK: - Vue de détails du client
    
    @ViewBuilder
    private func clientDetailsView(for clientBinding: Binding<Client>) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Fiche Client : Nom + Sélecteur de Mode
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nom du Client")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    TextField("Nom du client", text: clientBinding.name)
                        .textFieldStyle(.roundedBorder)
                        .font(.title3.bold())
                        .onChange(of: clientBinding.wrappedValue.name) { _ in
                            saveClient(clientBinding.wrappedValue)
                        }
                }
                
                // Sélecteur de Mode (Standard / Synchronisé / Libre)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Mode de structure")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    StudioSegments(title: "Mode de structure", selection: clientBinding.structureMode, options: [
                        SegmentOption(.standard, ClientStructureMode.standard.rawValue, icon: "folder"),
                        SegmentOption(.templateSync, ClientStructureMode.templateSync.rawValue, icon: "doc.on.doc"),
                        SegmentOption(.fullyCustom, ClientStructureMode.fullyCustom.rawValue, icon: "folder.badge.gearshape")
                    ])
                    .onChange(of: clientBinding.wrappedValue.structureMode) { newMode in
                        if newMode == .templateSync && clientBinding.wrappedValue.syncedTemplateName == nil {
                            let defaultTpl = FileManagerService.shared.getTemplates().first(where: { $0.name.lowercased().contains("montage") }) ?? FileManagerService.shared.getTemplates().first
                            clientBinding.wrappedValue.syncedTemplateName = defaultTpl?.name ?? "Montage Vidéo"
                        }
                        if newMode == .fullyCustom && !ClientService.shared.hasCustomStructure(for: clientBinding.wrappedValue) {
                            ClientService.shared.initializeCustomStructure(for: clientBinding.wrappedValue)
                        }
                        saveClient(clientBinding.wrappedValue)
                    }
                }
            }
            .padding(16)
            .background(Color(nsColor: .windowBackgroundColor))
            
            Divider()
            
            // Contenu selon le mode sélectionné
            switch clientBinding.wrappedValue.structureMode {
            case .templateSync:
                ClientTemplateSyncView(client: clientBinding) {
                    saveClient(clientBinding.wrappedValue)
                }
                
            case .fullyCustom:
                ClientStructureEditorView(client: clientBinding.wrappedValue) {
                    saveClient(clientBinding.wrappedValue)
                }
                
            case .standard:
                VStack(spacing: 20) {
                    Spacer()
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 44))
                        .foregroundColor(.secondary.opacity(0.6))
                    
                    VStack(spacing: 6) {
                        Text("Structure par défaut")
                            .font(.headline)
                        Text("Ce client utilise directement le template global sélectionné lors de la création du projet, sans aucune modification.")
                            .font(.callout)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 420)
                    }
                    
                    VStack(spacing: 10) {
                        Button {
                            clientBinding.wrappedValue.structureMode = .templateSync
                            if clientBinding.wrappedValue.syncedTemplateName == nil {
                                let defaultTpl = FileManagerService.shared.getTemplates().first(where: { $0.name.lowercased().contains("montage") }) ?? FileManagerService.shared.getTemplates().first
                                clientBinding.wrappedValue.syncedTemplateName = defaultTpl?.name ?? "Montage Vidéo"
                            }
                            saveClient(clientBinding.wrappedValue)
                        } label: {
                            Label("Ajouter des fichiers personnalisés", systemImage: "doc.badge.plus")
                                .frame(minWidth: 320)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.regular)
                        
                        Button {
                            clientBinding.wrappedValue.structureMode = .fullyCustom
                            if !ClientService.shared.hasCustomStructure(for: clientBinding.wrappedValue) {
                                ClientService.shared.initializeCustomStructure(for: clientBinding.wrappedValue)
                            }
                            saveClient(clientBinding.wrappedValue)
                        } label: {
                            Label("Créer une structure personnalisée", systemImage: "folder.badge.gearshape")
                                .frame(minWidth: 320)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                    }
                    
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor))
            }
        }
    }
    
    // MARK: - Helpers
    
    private func saveClient(_ client: Client) {
        ClientService.shared.updateClient(client)
        viewModel.syncSelectedClientWithInput()
    }
    
    private func addNewClient() {
        let newClient = ClientService.shared.createClient(name: "Nouveau Client")
        viewModel.loadClients()
        selectedClientID = newClient.id
    }
    
    private func deleteSelectedClient(_ client: Client) {
        ClientService.shared.deleteClient(client)
        viewModel.loadClients()
        if selectedClientID == client.id {
            selectedClientID = viewModel.clients.first?.id
        }
    }
}
