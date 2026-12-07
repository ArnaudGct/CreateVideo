import SwiftUI

@MainActor
final class Preparation: ObservableObject {
  @Published var project: UUID?
  @Published var remoteClient: UUID?
  @Published var localClient: UUID?
  @Published var folderTitle: String?

  func selectProject(_ item: CatalogItem, catalog: CatalogStore, vm: CreateVideoViewModel) {
    if project.map(catalog.canonical) != item.id { vm.selectedClient = nil }
    folderTitle = nil
    project = item.id
    if let p = vm.parameters.first(where: { $0.isSystem && $0.id != vm.clientParameter?.id }) {
      vm.config.dynamicValues[p.id] = item.name
    }
    if let client = catalog.item(.clients, item.client_id) {
      selectRemote(client, catalog: catalog, vm: vm)
    } else {
      remoteClient = nil
      localClient = nil
      vm.updateClientInput(to: "")
    }
    vm.errorMessage = nil
    vm.lastResult = nil
  }
  func selectRemote(_ remote: CatalogItem, catalog: CatalogStore, vm: CreateVideoViewModel) {
    remoteClient = remote.id
    localClient = nil
    let local = catalog.cache.profiles[catalog.canonical(remote.id)].flatMap { id in
      vm.clients.first { $0.id == id }
    }
    var profile = local ?? Client(id: remote.id, name: remote.name)
    profile.name = remote.name
    vm.selectClient(profile)
  }
  func selectLocal(_ local: Client, vm: CreateVideoViewModel) {
    localClient = local.id
    remoteClient = nil
    project = nil
    vm.selectClient(local)
    vm.lastResult = nil
  }
  func applyRefresh(catalog: CatalogStore, vm: CreateVideoViewModel) {
    do { try catalog.reconcile(vm.clients) } catch { catalog.issue = error.localizedDescription }
    if let selected = catalog.item(.projects, project) {
      project = selected.id
      if let p = vm.parameters.first(where: { $0.isSystem && $0.id != vm.clientParameter?.id }) {
        vm.config.dynamicValues[p.id] = folderTitle ?? selected.name
      }
      if let client = catalog.item(.clients, selected.client_id) {
        selectRemote(client, catalog: catalog, vm: vm)
      } else if selected.client_id == nil, remoteClient != nil {
        remoteClient = nil
        vm.updateClientInput(to: "")
      }
    } else if let remote = catalog.item(.clients, remoteClient) {
      selectRemote(remote, catalog: catalog, vm: vm)
    } else if let id = localClient, let local = vm.clients.first(where: { $0.id == id }) {
      vm.selectClient(local)
    }
  }
  func commit(vm: CreateVideoViewModel, catalog: CatalogStore) {
    if let project, catalog.item(.projects, project) == nil {
      vm.errorMessage = "Le projet a quitté le catalogue. Choisissez une fiche."
      return
    }
    if let remote = catalog.item(.clients, remoteClient), catalog.cache.profiles[remote.id] == nil,
      vm.clients.contains(where: {
        $0.name.localizedCaseInsensitiveCompare(remote.name) == .orderedSame
      })
    {
      vm.errorMessage =
        "Plusieurs correspondances sont possibles. Rapprochez la fiche dans Clients avant de générer."
      return
    }
    if let parent = catalog.item(.projects, project)?.client_id,
      catalog.item(.clients, parent) == nil
    {
      vm.errorMessage = "Le client associé est indisponible. Actualisez le catalogue."
      return
    }
    let selected = project
    let selectedClientID = vm.selectedClient?.id
    vm.onGenerated = { [weak vm, weak self] url in
      guard let vm else { return }
      if self?.project == selected, vm.selectedClient?.id == selectedClientID,
        vm.isManualTemplateOverride
      {
        vm.resetToClientTemplate()
      }
      if let selected {
        do { try catalog.record(url, project: selected) } catch {
          vm.errorMessage = "Dossier créé. Historique indisponible : " + error.localizedDescription
        }
      }
    }
    vm.generate()
  }
}

extension Preparation {
  private struct Saved: Codable {
    let project, remoteClient, localClient: UUID?
    let config: ProjectConfiguration
    let dates: [UUID: Date]
    let folderTitle, model: String?
    let manual: Bool
  }
  func save(catalog: CatalogStore, vm: CreateVideoViewModel) {
    let saved = Saved(
      project: project, remoteClient: remoteClient, localClient: localClient, config: vm.config,
      dates: vm.dynamicDates, folderTitle: folderTitle, model: vm.selectedTemplate?.name,
      manual: vm.isManualTemplateOverride)
    if let data = try? JSONEncoder().encode(saved) {
      UserDefaults.standard.set(data, forKey: "préparation." + catalog.scope)
    }
  }
  func restore(catalog: CatalogStore, vm: CreateVideoViewModel) -> Bool {
    guard let data = UserDefaults.standard.data(forKey: "préparation." + catalog.scope),
      let saved = try? JSONDecoder().decode(Saved.self, from: data)
    else { return false }
    project = saved.project
    remoteClient = saved.remoteClient
    localClient = saved.localClient
    folderTitle = saved.folderTitle
    vm.config = saved.config
    vm.dynamicDates = saved.dates
    applyRefresh(catalog: catalog, vm: vm)
    if remoteClient == nil && localClient == nil && project == nil {
      vm.syncSelectedClientWithInput()
    }
    if let name = saved.model, let model = vm.templates.first(where: { $0.name == name }),
      saved.manual || vm.selectedClient?.structureMode == .standard || vm.selectedClient == nil
    {
      vm.selectTemplateByUser(model)
      if saved.manual {
        vm.useCustomClientStructureIfAvailable = false
        vm.isManualTemplateOverride = true
      }
    }
    return true
  }
}
