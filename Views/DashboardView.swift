import SwiftUI

public enum NavigationTab: String, CaseIterable, Identifiable {
    case project = "Créer"
    case templates = "Templates"
    case clients = "Clients"
    
    public var id: String { self.rawValue }
}

public struct DashboardView: View {
    @StateObject private var viewModel = CreateVideoViewModel()
    @StateObject private var updateManager = UpdateManager(repoName: "ArnaudGct/CreateVideo")
    @State private var currentTab: NavigationTab = .project
    
    public init() {}
    
    public var body: some View {
        VStack(spacing: 0) {
            switch currentTab {
            case .project:
                ExecutionZoneView(
                    viewModel: viewModel,
                    onNavigateToTemplates: {
                        currentTab = .templates
                    },
                    onNavigateToClients: {
                        currentTab = .clients
                    }
                )
            case .templates:
                TemplateManagerView(viewModel: viewModel)
            case .clients:
                ClientDatabaseView(viewModel: viewModel)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transaction { transaction in
            transaction.animation = nil
        }
        .frame(minWidth: 920, minHeight: 640)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("", selection: $currentTab) {
                    Text("Créer").tag(NavigationTab.project)
                    Text("Templates").tag(NavigationTab.templates)
                    Text("Clients").tag(NavigationTab.clients)
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
        .onAppear {
            updateManager.checkForUpdates()
        }
        .sheet(isPresented: $updateManager.showUpdateSheet) {
            UpdateSheetView(updateManager: updateManager)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("CheckForUpdates"))) { _ in
            updateManager.checkForUpdates(isManualCheck: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("SwitchToProjectTab"))) { _ in
            currentTab = .project
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("SwitchToTemplatesTab"))) { _ in
            currentTab = .templates
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("SwitchToClientsTab"))) { _ in
            currentTab = .clients
        }
    }
}
