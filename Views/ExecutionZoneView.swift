import SwiftUI

public struct ExecutionZoneView: View {
    @ObservedObject var viewModel: CreateVideoViewModel
    var onNavigateToTemplates: (() -> Void)? = nil
    var onNavigateToClients: (() -> Void)? = nil
    
    @State private var isShowingParametersConfig = false
    @State private var clientForStructureSheet: Client? = nil
    @State private var searchText: String = ""
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    
    public init(
        viewModel: CreateVideoViewModel,
        onNavigateToTemplates: (() -> Void)? = nil,
        onNavigateToClients: (() -> Void)? = nil
    ) {
        self.viewModel = viewModel
        self.onNavigateToTemplates = onNavigateToTemplates
        self.onNavigateToClients = onNavigateToClients
    }
    
    private var filteredTemplates: [Template] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return viewModel.templates
        }
        return viewModel.templates.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }
    
    public var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            // Colonne de gauche : Templates
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("Templates")
                        .font(.headline)
                    Text("\(viewModel.templates.count)")
                        .font(.caption).bold()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.15))
                        .clipShape(Capsule())
                    Spacer()
                    if let onNavigateToTemplates = onNavigateToTemplates {
                        Button(action: onNavigateToTemplates) {
                            Label("Base Templates", systemImage: "square.grid.2x2")
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.accentColor)
                    }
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
                
                ScrollView {
                    VStack(spacing: 2) {
                        // Rangée spéciale Arborescence sur-mesure si client en mode libre
                        if let client = viewModel.selectedClient, client.structureMode == .fullyCustom {
                            let isCustomSelected = viewModel.useCustomClientStructureIfAvailable && !viewModel.isManualTemplateOverride
                            HStack(spacing: 8) {
                                Image(systemName: "folder.badge.gearshape.fill")
                                    .foregroundColor(isCustomSelected ? .white : .accentColor)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Structure personnalisée")
                                        .font(.system(.body, weight: isCustomSelected ? .semibold : .regular))
                                    Text(client.name)
                                        .font(.caption2)
                                        .opacity(isCustomSelected ? 0.9 : 0.6)
                                }
                                .foregroundColor(isCustomSelected ? .white : .primary)
                                Spacer()
                            }
                            .padding(.vertical, 7)
                            .padding(.horizontal, 10)
                            .background(isCustomSelected ? Color.accentColor : Color.clear)
                            .cornerRadius(6)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                viewModel.selectCustomStructureByUser()
                            }
                            
                            Divider()
                                .padding(.vertical, 4)
                        }
                        
                        ForEach(filteredTemplates) { template in
                            let isClientLinked = viewModel.useCustomClientStructureIfAvailable && 
                                                 (viewModel.selectedClient?.structureMode == .templateSync && 
                                                 (viewModel.selectedClient?.syncedTemplateName ?? "Montage Vidéo").localizedCaseInsensitiveCompare(template.name) == .orderedSame)
                            let isSelected = (viewModel.selectedTemplateID == template.id && (!viewModel.isUsingCustomClientStructure || viewModel.isManualTemplateOverride))
                            
                            HStack(spacing: 8) {
                                Image(systemName: "folder.fill")
                                    .foregroundColor(isSelected ? .white : .accentColor)
                                Text(template.name)
                                    .font(.system(.body, weight: isSelected ? .semibold : .regular))
                                    .foregroundColor(isSelected ? .white : .primary)
                                Spacer()
                                if isClientLinked {
                                    Image(systemName: "link")
                                        .font(.caption2)
                                        .foregroundColor(isSelected ? .white.opacity(0.9) : .accentColor)
                                        .help("Template associé aux fichiers personnalisés de ce client")
                                }
                            }
                            .padding(.vertical, 7)
                            .padding(.horizontal, 10)
                            .background(isSelected ? Color.accentColor : Color.clear)
                            .cornerRadius(6)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                viewModel.selectTemplateByUser(template)
                            }
                        }
                    }
                    .padding(8)
                }
                .background(Color(nsColor: .controlBackgroundColor))
            }
            .navigationSplitViewColumnWidth(min: 250, ideal: 300, max: 400)
        } detail: {
            // Colonne de droite : Paramètres Dynamiques
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Nouveau Projet")
                        .font(.headline)
                    Spacer()
                    Button {
                        isShowingParametersConfig = true
                    } label: {
                        Label("Configurer", systemImage: "gearshape")
                    }
                    .controlSize(.small)
                }
                
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(viewModel.parameters) { param in
                            if param.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "client" {
                                ClientInputRow(
                                    viewModel: viewModel,
                                    param: param,
                                    onNavigateToClients: onNavigateToClients,
                                    onEditClientStructure: { client in
                                        clientForStructureSheet = client
                                    }
                                )
                            } else {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(param.name)
                                            .font(.headline)
                                        if param.isRequired {
                                            Text("*").foregroundColor(.red)
                                        }
                                    }
                                    
                                    if param.type == .date {
                                        DatePicker("", selection: Binding(
                                            get: { viewModel.dynamicDates[param.id] ?? Date() },
                                            set: { newDate in
                                                viewModel.dynamicDates[param.id] = newDate
                                                viewModel.updateDate(for: param.id, date: newDate, format: param.defaultValue)
                                            }
                                        ), displayedComponents: .date)
                                        .labelsHidden()
                                    } else {
                                        TextField("", text: Binding(
                                            get: { viewModel.config.dynamicValues[param.id] ?? "" },
                                            set: { viewModel.config.dynamicValues[param.id] = $0 }
                                        ))
                                        .textFieldStyle(.roundedBorder)
                                    }
                                }
                            }
                        }
                        
                        // Preview
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Aperçu du dossier généré :")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            
                            Text(viewModel.config.finalProjectName(using: viewModel.parameters))
                                .font(.system(.body, design: .monospaced))
                                .foregroundColor(.accentColor)
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(nsColor: .windowBackgroundColor))
                                .cornerRadius(6)
                        }
                        .padding(.top, 8)
                        
                        Divider().padding(.vertical, 8)
                        
                        // Destination
                        PathRowView(
                            title: "Dossier de Destination",
                            pathURL: viewModel.config.destinationURL,
                            action: { viewModel.selectDestination() }
                        )
                        
                    }
                    .padding(6)
                }
                
                Spacer()
                
                if let error = viewModel.errorMessage {
                    Text(error).foregroundColor(.red).font(.caption)
                }
                
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Ouvrir dans le Finder après création", isOn: $viewModel.openInFinderAfterCreation)
                        .toggleStyle(.checkbox)
                    
                    Toggle("Fermer l'application après création", isOn: $viewModel.quitAfterCreation)
                        .toggleStyle(.checkbox)
                }
                .padding(.vertical, 4)
                .font(.caption)
                .foregroundColor(.secondary)
                
                Button(action: { viewModel.generate() }) {
                    Text(viewModel.isGenerating ? "Génération..." : "Créer le projet")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(viewModel.isGenerating)
                .keyboardShortcut(.defaultAction)
            }
            .padding(24)
            .frame(minWidth: 400, maxWidth: .infinity)
        }
        .navigationSplitViewStyle(.balanced)
        .sheet(isPresented: $isShowingParametersConfig) {
            ConfigurationZoneView(viewModel: viewModel)
        }
        .sheet(item: $clientForStructureSheet) { client in
            VStack(spacing: 0) {
                ClientStructureEditorView(client: client) {
                    viewModel.loadClients()
                }
                Divider()
                HStack {
                    Spacer()
                    Button("Fermer") {
                        clientForStructureSheet = nil
                    }
                    .keyboardShortcut(.defaultAction)
                    .padding()
                }
            }
            .frame(minWidth: 650, minHeight: 500)
        }
        .onAppear {
            viewModel.loadTemplates()
            viewModel.loadClients()
            viewModel.ensureTemplateSelection()
        }
    }
}
