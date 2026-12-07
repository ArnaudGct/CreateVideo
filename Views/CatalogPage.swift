import SwiftUI

struct CatalogPage: View {
  let kind: CatalogKind
  @ObservedObject var catalog: CatalogStore
  @ObservedObject var vm: CreateVideoViewModel
  let prepare: (CatalogItem) -> Void
  @State private var search = ""
  @State private var clientScope = "Tous les clients"
  @State private var projectScope = "En activité"
  @State private var clientOrder = "Nom · A à Z"
  @State private var projectOrder = "Dernière session · plus récente"
  @State private var ownerID: UUID?
  private var owner: CatalogItem? { catalog.item(.clients, ownerID) }
  @State private var filteredClient: UUID?
  @State private var detailKind: CatalogKind = .projects
  @AppStorage("catalogue.colonne.client") private var showClient = true
  @AppStorage("catalogue.colonne.temps") private var showTime = true
  @AppStorage("catalogue.colonne.statut") private var showStatus = false
  @AppStorage("catalogue.colonne.dossiers") private var showFolders = false
  @State private var columns = false
  @State private var creating = false
  @State private var detail: CatalogItem?
  @State private var editing: Client?
  @State private var localName = ""
  @State private var renamingLocal = false
  @State private var removingLocal = false
  @State private var retryIntent: CatalogIntent?
  @State private var pickLocal: UUID?
  private var projects: Bool { kind == .projects || owner != nil }
  private var creationKind: CatalogKind { projects ? .projects : .clients }
  private let byName = ["Nom · A à Z", "Nom · Z à A"]
  private let bySession = ["Dernière session · plus récente", "Dernière session · plus ancienne"]
  private let byCount = ["Le plus de projets", "Le moins de projets"]

  var body: some View {
    VStack(spacing: 0) {
      PageBar(
        title: kind == .projects ? "Projets" : "Clients",
        icon: kind == .projects ? "folder" : "person.2"
      ) {
        if detail == nil && editing == nil {
          Button {
            Task { await catalog.refresh(manual: true) }
          } label: {
            Label("Actualiser", systemImage: "arrow.clockwise")
          }
          .buttonStyle(StudioButton(primary: false)).disabled(catalog.busy).accessibilityLabel("Actualiser le catalogue")
          .help(
            "Actualiser le catalogue")
          Spacer()
          Button {
            if !projects && !catalog.connected {
              let client = ClientService.shared.createClient(
                name: search.isEmpty ? "Nouveau client" : search)
              vm.loadClients()
              editing = client
            } else {
              creating = true
            }
          } label: {
            Label(
              projects
                ? "Créer un projet"
                : (catalog.connected ? "Créer un client" : "Ajouter un client local"),
              systemImage: "plus")
          }
          .buttonStyle(StudioButton(primary: false)).disabled(projects && !catalog.connected)
        } else {
          Spacer()
        }
      }
      if let editing {
        localPage(vm.clients.first { $0.id == editing.id } ?? editing)
      } else if let detail {
        detailPage(detail)
      } else {
        if let owner {
          HStack {
            Button {
              ownerID = nil
              search = ""
              filteredClient = nil
            } label: {
              Label(owner.name, systemImage: "chevron.left")
            }.buttonStyle(.plain)
            Spacer()
            Button("Fiche client") { open(owner, kind: .clients) }.buttonStyle(
              StudioButton(primary: false))
          }.padding(.horizontal, 24).padding(.top, 12)
        }
        toolbar.padding(.horizontal, 24).padding(.vertical, 7)
        ScrollView {
          if projects { projectTable } else { clientList }
        }
      }
    }.font(Studio.font(14)).background(Studio.paper)
      .sheet(isPresented: $creating) {
        CatalogForm(
          catalog: catalog, kind: creationKind, name: search, client: owner?.id ?? filteredClient,
          done: { id in
            if let row = catalog.item(creationKind, id) { open(row, kind: creationKind) }
          })
      }
      .task { await catalog.refresh() }
  }
  private func detailPage(_ original: CatalogItem) -> some View {
    let item = catalog.item(detailKind, original.id) ?? original
    return ScrollView {
      VStack(alignment: .leading, spacing: 15) {
        Button {
          detail = nil
        } label: {
          Label(
            detailKind == .projects ? "Retour aux projets" : "Retour au client",
            systemImage: "chevron.left")
        }.buttonStyle(.plain).foregroundStyle(.secondary).keyboardShortcut(.cancelAction)
        HStack(spacing: 12) {
          Text(item.name).font(Studio.font(21, .semibold)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
          if detailKind == .clients { notionLink(item) }
        }
        if detailKind == .projects {
          Text(catalog.item(.clients, item.client_id)?.name ?? "Sans client").foregroundStyle(
            .secondary)
        }
        if let pending = catalog.state(item.id) { Text(pending).foregroundStyle(.secondary) }
        if let intent = catalog.cache.intents.first(where: {
          $0.id == item.id && $0.phase == .conflict
        }) {
          Text(intent.issue ?? "Vérifiez la fiche dans Tracker.")
          Button("Reprendre après vérification…") { retryIntent = intent }
            .buttonStyle(StudioButton(primary: false))
          let candidates = catalog.cache.rows[detailKind].filter {
            detailKind == .clients || $0.client_id == intent.client.map(catalog.canonical)
          }
          SearchChoice(
            title: "Rapprocher avec une fiche existante", icon: "link",
            prompt: "Rechercher une fiche",
            rows: candidates.map {
              ChoiceRow(value: $0, title: $0.name, detail: String($0.id.uuidString.suffix(6)))
            }
          ) { row in
            do {
              try catalog.resolve(intent, with: row)
              Task { await catalog.refresh() }
            } catch { catalog.issue = error.localizedDescription }
          }
        }
        if detailKind == .projects {
          notionLink(item)
          Text(item.is_archived == true ? "Archivé" : "En cours").foregroundStyle(.secondary)
          Divider()
          Text("Dossiers du projet sur ce Mac").font(Studio.font(16, .semibold))
          Button { chooseFolder(for: item, shared: false) } label: {
            Label("Associer un dossier existant", systemImage: "folder.badge.plus")
          }.buttonStyle(StudioButton(primary: false))
          let history = catalog.history(item.id)
          if history.isEmpty { Text("Aucun dossier associé").foregroundStyle(.secondary) }
          ScrollView {
            VStack(alignment: .leading, spacing: 8) {
              ForEach(history) { receipt in
                Button {
                  FileManagerService.shared.openInFinder(url: receipt.url)
                } label: {
                  VStack(alignment: .leading) {
                    Text(receipt.url.path).fixedSize(horizontal: false, vertical: true)
                    Text((receipt.existing == true ? "Dossier associé · " : "Généré · ") + receipt.date.formatted()).font(.caption).foregroundStyle(.secondary)
                  }
                }.buttonStyle(.plain).help(receipt.url.path)
              }
            }
          }.frame(maxHeight: history.isEmpty ? 0 : 140)
          Button("Préparer ce montage") {
            detail = nil
            prepare(item)
          }.buttonStyle(StudioButton(primary: true))
        } else {
          let local = profile(item) ?? Client(id: item.id, name: item.name)
          ClientLayoutView(vm: vm, client: local) { draft in
            if catalog.cache.profiles[catalog.canonical(item.id)] == nil { try catalog.bind(item.id, local: draft.id) }
            try ClientService.shared.persistProfile(draft)
            vm.loadClients()
          }.id(local.id)
          let available = vm.clients.filter { !catalog.cache.profiles.values.contains($0.id) }
          if profile(item) == nil && !available.isEmpty {
            DisclosureGroup("Reprendre une ancienne fiche locale") {
              SearchChoice(title: "Choisir la fiche locale", icon: "link", prompt: "Rechercher une fiche locale",
                           rows: available.map { ChoiceRow(value: $0.id, title: $0.name, detail: String($0.id.uuidString.suffix(6))) }) { id in
                pickLocal = id
              }.padding(.top, 6)
              if let match = available.first(where: { $0.id == pickLocal }) {
                Button("Associer « " + match.name + " »") {
                  do { try catalog.bind(item.id, local: match.id) } catch { catalog.issue = error.localizedDescription }
                }.buttonStyle(StudioButton(primary: false))
              }
            }
          }
        }
        let shared = catalog.workspaces(detailKind == .projects ? item.client_id : item.id)
        if detailKind == .clients || !shared.isEmpty {
          Divider()
          DisclosureGroup("Dossiers utilisés pour plusieurs montages") {
            VStack(alignment: .leading, spacing: 8) {
              ForEach(shared) { folder in
                Button { FileManagerService.shared.openInFinder(url: folder.url) } label: {
                  Label(folder.url.lastPathComponent, systemImage: "folder")
                }.buttonStyle(StudioButton(primary: false)).help(folder.url.path)
              }
              if detailKind == .clients {
                Text("Retrouvez ici un dossier existant qui regroupe plusieurs montages, par exemple les shorts de ce client.")
                  .font(Studio.font(12)).foregroundStyle(.secondary)
                Button { chooseFolder(for: item, shared: true) } label: {
                  Label("Lier un dossier existant…", systemImage: "link")
                }.buttonStyle(StudioButton(primary: false))
              }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
          }.font(Studio.font(14))
        }
      }.frame(maxWidth: .infinity, alignment: .leading).padding(24).font(Studio.font(14))
        .alert(
          "Reprendre la création ?",
          isPresented: Binding(
            get: { retryIntent != nil }, set: { if !$0 { retryIntent = nil } }),
          presenting: retryIntent
        ) { intent in
          Button("Annuler", role: .cancel) {}
          Button("Absence vérifiée, reprendre") {
            do { try catalog.retryAfterVerification(intent) } catch {
              catalog.issue = error.localizedDescription
            }
          }
        } message: { intent in
          Text(
            "Vérifiez dans Tracker et Notion que « " + intent.name
              + " » n’existe pas sous un autre nom.")
        }
    }
  }
  @ViewBuilder private func notionLink(_ item: CatalogItem) -> some View {
    if let page = item.notionPage {
      Link("Fiche Notion ↗", destination: URL(string: "https://www.notion.so/" + page.uuidString.replacingOccurrences(of: "-", with: ""))!)
        .font(Studio.font(13))
    } else if detailKind == .projects && !catalog.demo && catalog.state(item.id) == nil {
      Text("Correspondance Notion non confirmée").font(Studio.font(12)).foregroundStyle(.secondary)
    }
  }

  private func localPage(_ client: Client) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 15) {
        Button { editing = nil } label: { Label("Retour aux clients", systemImage: "chevron.left") }
          .buttonStyle(.plain).foregroundStyle(.secondary).keyboardShortcut(.cancelAction)
        HStack {
          Text(client.name).font(Studio.font(21, .semibold))
          Spacer()
          ActionMenu(title: "Actions", icon: "ellipsis.circle") {
            Button("Renommer le client…") { localName = client.name; renamingLocal = true }
            Button("Supprimer le client local…", role: .destructive) { removingLocal = true }
          }
        }
        ClientLayoutView(vm: vm, client: client) { draft in
          try ClientService.shared.persistProfile(draft)
          vm.loadClients()
        }.id(client.id)
      }.frame(maxWidth: .infinity, alignment: .leading).padding(24)
    }
    .alert("Nom du client local", isPresented: $renamingLocal) {
      TextField("Nom", text: $localName)
      Button("Annuler", role: .cancel) {}
      Button("Enregistrer") {
        var renamed = client
        renamed.name = localName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !renamed.name.isEmpty else { return }
        do { try ClientService.shared.persistProfile(renamed); vm.loadClients() }
        catch { catalog.issue = error.localizedDescription }
      }
    }
    .confirmationDialog("Supprimer ce client local et ses personnalisations ?", isPresented: $removingLocal) {
      Button("Supprimer le client local", role: .destructive) {
        ClientService.shared.deleteClient(client)
        vm.loadClients()
        editing = nil
      }
      Button("Annuler", role: .cancel) {}
    }
  }

  private func chooseFolder(for item: CatalogItem, shared: Bool) {
    guard let window = NSApp.keyWindow else { return }
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.prompt = "Associer ce dossier"
    panel.beginSheetModal(for: window) { response in
      guard response == .OK, let url = panel.url else { return }
      do {
        if shared { try catalog.attachWorkspace(url, client: item.id) }
        else { try catalog.attachFolder(url, project: item.id) }
      } catch { catalog.issue = error.localizedDescription }
    }
  }
  func profile(_ item: CatalogItem) -> Client? {
    catalog.cache.profiles[item.id].flatMap { id in vm.clients.first { $0.id == id } }
  }
  private func open(_ item: CatalogItem, kind: CatalogKind) {
    detailKind = kind
    pickLocal = nil
    detail = item
  }
  private func toolbarChoice(
    _ title: String, _ icon: String, _ prompt: String, _ binding: Binding<String>,
    _ values: [String]
  ) -> some View {
    SearchChoice(
      title: title, icon: icon, prompt: prompt,
      rows: values.map { ChoiceRow(value: $0, title: $0) },
      selected: binding.wrappedValue, compact: true
    ) { binding.wrappedValue = $0 }.fixedSize()
  }
  @ViewBuilder private var filterControls: some View {
      if projects {
        let options = ["Tous les projets", "En activité", "Archivés"]
        let clients = catalog.items(.clients)
        let choices =
          options.map { ChoiceRow(value: $0, title: $0) }
          + (owner == nil
            ? clients.map {
              ChoiceRow(value: $0.id.uuidString, title: $0.name, detail: "Client")
            } : [])
        SearchChoice(
          title: "Filtrer", icon: "line.3.horizontal.decrease", prompt: "Filtrer les projets", rows: choices,
          selected: filteredClient?.uuidString ?? projectScope, compact: true
        ) { choice in
          if let client = UUID(uuidString: choice) { filteredClient = client }
          else { projectScope = choice }
        }.fixedSize()
        if projectScope != options[0] {
          filterBadge("État · " + projectScope) { projectScope = options[0] }
        }
        if let client = catalog.item(.clients, filteredClient) {
          filterBadge(client.name) { filteredClient = nil }
        }
        toolbarChoice(
          projectOrder, "arrow.up.arrow.down", "Trier les projets", $projectOrder,
          bySession + byName)
        Button {
          columns.toggle()
        } label: {
          Label("Colonnes", systemImage: "rectangle.split.3x1").padding(.horizontal, 6).frame(
            height: Studio.controlHeight)
        }.buttonStyle(.plain).fixedSize().popover(isPresented: $columns) {
          VStack(alignment: .leading, spacing: 10) {
            Toggle("Client", isOn: $showClient)
            Toggle("Durée totale", isOn: $showTime)
            Toggle("Statut", isOn: $showStatus)
            Toggle("Dossiers générés", isOn: $showFolders)
          }.padding(14).toggleStyle(.checkbox)
        }
      } else {
        toolbarChoice(
          "Filtrer", "line.3.horizontal.decrease",
          "Filtrer les clients", $clientScope, ["Tous les clients", "Avec projets", "Sans projet"])
        if clientScope != "Tous les clients" {
          filterBadge(clientScope) { clientScope = "Tous les clients" }
        }
        toolbarChoice(
          clientOrder, "arrow.up.arrow.down", "Trier les clients", $clientOrder, byName + byCount)
      }
  }
  private func filterBadge(_ title: String, remove: @escaping () -> Void) -> some View {
    Button(action: remove) {
      HStack(spacing: 7) {
        Text(title).lineLimit(1).truncationMode(.tail)
        Image(systemName: "xmark").font(.system(size: 10, weight: .medium))
      }.padding(.horizontal, 9).frame(height: 27)
        .background(Studio.settingsPanel, in: RoundedRectangle(cornerRadius: 6))
    }.buttonStyle(.plain).accessibilityLabel("Retirer le filtre " + title)
      .help("Retirer le filtre " + title)
  }
  private var searchField: some View {
    HStack(spacing: 6) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
      TextField(projects ? "Rechercher un projet" : "Rechercher un client", text: $search)
        .textFieldStyle(.plain)
    }.font(Studio.font(14)).padding(.horizontal, 8).frame(minWidth: 150, maxWidth: 224).frame(
      height: Studio.controlHeight)
  }
  private var toolbar: some View {
    ViewThatFits(in: .horizontal) {
      HStack {
        HStack(spacing: 6) { filterControls }.fixedSize()
        Spacer(minLength: 10)
        searchField
      }
      VStack(alignment: .leading, spacing: 2) {
        ControlFlow(spacing: 6) { filterControls }
        searchField.frame(maxWidth: .infinity, alignment: .trailing)
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
  private struct ClientLine: Identifiable {
    let id: UUID, name: String, count: Int
    var remote: CatalogItem?
    var local: Client?
  }
  private var clientList: some View {
    let counts = Dictionary(grouping: catalog.items(.projects).compactMap(\.client_id), by: { $0 })
      .mapValues(\.count)
    let linked = Set(catalog.cache.profiles.values)
    let clients =
      catalog.items(.clients).map {
        ClientLine(id: $0.id, name: $0.name, count: counts[$0.id] ?? 0, remote: $0)
      }
      + vm.clients.filter { !linked.contains($0.id) }.map {
        ClientLine(id: $0.id, name: $0.name, count: 0, local: $0)
      }
    let rows = clients.filter {
      (search.isEmpty || $0.name.localizedStandardContains(search))
        && (clientScope == "Tous les clients" || ($0.count > 0) == (clientScope == "Avec projets"))
    }.sorted {
      if byCount.contains(clientOrder), $0.count != $1.count {
        return clientOrder == byCount[0] ? $0.count > $1.count : $0.count < $1.count
      }
      return ordered($0.name, $1.name, descending: clientOrder == byName[1])
    }
    return LazyVStack(alignment: .leading, spacing: 0) {
      ForEach(rows) { row in
        Button {
          if let remote = row.remote {
            ownerID = remote.id
            search = ""
            projectScope = "En activité"
            filteredClient = nil
          } else {
            editing = row.local
          }
        } label: {
          HStack(spacing: 10) {
            Image(systemName: "person.2").font(.system(size: 15))
            Text(row.name).font(Studio.font(14, .medium)).lineLimit(1)
            Spacer()
            if let state = catalog.state(row.id) { Text(state).foregroundStyle(Studio.link) }
            if row.local != nil { Text("Local") }
            Text("\(row.count) " + (row.count > 1 ? "projets" : "projet"))
          }.font(Studio.font(12)).padding(.horizontal, 6).frame(height: 42).contentShape(
            Rectangle())
        }.buttonStyle(.plain).help(row.name)
        Divider()
      }
      if rows.isEmpty { empty("Aucun client trouvé") }
    }.padding(.horizontal, 24)
  }
  private func ordered(_ lhs: String, _ rhs: String, descending: Bool) -> Bool {
    let order = lhs.localizedStandardCompare(rhs)
    return descending ? order == .orderedDescending : order == .orderedAscending
  }
  private var projectTable: some View {
    let clients = Dictionary(
      catalog.items(.clients).map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    let rows = catalog.items(.projects).filter { row in
      (owner == nil || owner?.id == row.client_id)
        && (filteredClient == nil || filteredClient.map(catalog.canonical) == row.client_id)
        && (projectScope == "Tous les projets"
          || (row.is_archived == true) == (projectScope == "Archivés"))
        && (search.isEmpty || row.name.localizedStandardContains(search)
          || row.client_id.flatMap { clients[$0] }?.localizedStandardContains(search) == true)
    }.sorted { lhs, rhs in
      if bySession.contains(projectOrder), lhs.last_worked_at != rhs.last_worked_at {
        guard let a = lhs.last_worked_at else { return false }
        guard let b = rhs.last_worked_at else { return true }
        return projectOrder == bySession[0] ? a > b : a < b
      }
      return ordered(lhs.name, rhs.name, descending: projectOrder == byName[1])
    }
    return VStack(alignment: .leading, spacing: 0) {
      Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
        GridRow {
          heading("Dénomination").frame(maxWidth: .infinity, alignment: .leading)
          if showClient { heading("Client").frame(minWidth: 105, alignment: .leading) }
          if showTime { heading("Durée totale").frame(minWidth: 78, alignment: .leading) }
          if showStatus { heading("Statut") }
          if showFolders { heading("Dossiers") }
        }
        Divider().gridCellUnsizedAxes(.horizontal)
        ForEach(rows) { row in
          GridRow {
            Button {
              open(row, kind: .projects)
            } label: {
              HStack(spacing: 10) {
                Circle().fill(row.projectColor).frame(width: 8, height: 8)
                Text(row.name).font(Studio.font(14, .medium)).lineLimit(1)
                if let state = catalog.state(row.id) {
                  Text(state).font(Studio.font(12)).foregroundStyle(Studio.link)
                }
              }.padding(.horizontal, 6).frame(maxWidth: .infinity, alignment: .leading).frame(
                height: 44
              ).contentShape(Rectangle())
            }.buttonStyle(.plain).help(row.name)
            if showClient { cell(row.client_id.flatMap { clients[$0] } ?? "—") }
            if showTime {
              cell(
                row.spent_time.map { String(format: "%d h %02d", $0 / 3600, $0 % 3600 / 60) } ?? "—"
              )
            }
            if showStatus { cell(row.is_archived == true ? "Archivé" : "Actif") }
            if showFolders { cell(String(catalog.history(row.id).count)) }
          }
          Divider().gridCellUnsizedAxes(.horizontal)
        }
      }
      if rows.isEmpty { empty("Aucun projet correspondant") }
    }.padding(.horizontal, 24)
  }
  private func cell(_ text: String) -> some View {
    Text(text).font(Studio.font(13)).lineLimit(1).help(text).padding(.horizontal, 10)
  }
  private func heading(_ text: String) -> some View {
    Text(text).font(Studio.font(12)).foregroundStyle(.secondary).fixedSize().padding(10)
  }
  private func empty(_ text: String) -> some View {
    Text(text).font(Studio.font(13)).foregroundStyle(.secondary).padding(.vertical, 18)
  }
}

extension CatalogItem {
  fileprivate var projectColor: Color {
    guard let color, color.count == 7, color.first == "#",
      let hex = Int(color.dropFirst(), radix: 16)
    else { return Studio.primary }
    return Studio.color(hex, hex)
  }
}
