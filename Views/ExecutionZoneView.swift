import SwiftUI

struct ExecutionZoneView: View {
  @ObservedObject var vm: CreateVideoViewModel
  @ObservedObject var catalog: CatalogStore
  @ObservedObject var draft: Preparation
  @State private var searching = false
  @State private var newProject: FormSeed?
  @State private var naming = false
  @FocusState private var projectFocus: Bool
  var project: CatalogItem? { catalog.item(.projects, draft.project) }
  var folderName: String { vm.config.finalProjectName(using: vm.parameters) }
  var custom: Bool {
    vm.selectedClient?.structureMode == .fullyCustom && vm.useCustomClientStructureIfAvailable
      && !vm.isManualTemplateOverride
  }
  var modelTitle: String {
    custom
      ? "Structure de " + (vm.selectedClient?.name ?? "ce client")
      : (vm.selectedTemplate?.name ?? "Choisir un modèle")
  }
  private var plan: Result<FolderPlan, Error> { Result { try vm.folderPlan() } }

  var body: some View {
    VStack(spacing: 0) {
      PageBar(title: "Préparer un montage", icon: "folder.badge.plus") { Spacer() }
      GeometryReader { geo in
        ScrollView {
          let wide = geo.size.width >= 730
          let layout =
            wide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 22))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 22))
          layout {
            inputs.frame(maxWidth: .infinity, alignment: .topLeading)
            preview.frame(maxWidth: .infinity, alignment: .topLeading)
          }.padding(24)
        }
      }
      Divider()
      footer
    }.foregroundStyle(Studio.ink).background(Studio.paper).font(Studio.font(14))
      .onChange(of: searching) { open in if !open && newProject == nil { projectFocus = true } }
      .sheet(item: $newProject, onDismiss: { projectFocus = true }) { seed in
        CatalogForm(
          catalog: catalog, kind: .projects, name: seed.name, client: draft.remoteClient,
          done: { id in
            if let p = catalog.item(.projects, id) {
              draft.selectProject(p, catalog: catalog, vm: vm)
            }
          })
      }
  }
  private enum ModelChoice: Hashable {
    case profile
    case model(UUID)
  }
  private var currentModel: ModelChoice? {
    if let c = vm.selectedClient, c.structureMode != .standard, !vm.isManualTemplateOverride {
      return .profile
    }
    return vm.selectedTemplate.map { .model($0.id) }
  }
  private var modelRows: [ChoiceRow<ModelChoice>] {
    var rows = vm.templates.map { ChoiceRow(value: ModelChoice.model($0.id), title: $0.name) }
    if let client = vm.selectedClient, client.structureMode != .standard {
      rows.insert(
        ChoiceRow(
          value: .profile, title: "Configuration de " + client.name,
          detail: client.structureMode.rawValue), at: 0)
    }
    return rows
  }
  private enum ClientChoice: Hashable {
    case catalog(UUID)
    case local(UUID)
  }
  private var clientChoice: some View {
    let remote = catalog.items(.clients)
    let local = vm.clients.filter { !catalog.cache.profiles.values.contains($0.id) }
    let rows =
      remote.map { ChoiceRow(value: ClientChoice.catalog($0.id), title: $0.name) }
      + local.map { ChoiceRow(value: ClientChoice.local($0.id), title: $0.name, note: "Local") }
    let name = vm.clientParameter.flatMap { vm.config.dynamicValues[$0.id] } ?? ""
    return SearchChoice(
      title: name.isEmpty ? "Choisir un client" : name, icon: "person.2",
      prompt: "Rechercher un client", rows: rows,
      selected: draft.remoteClient.map(ClientChoice.catalog)
        ?? draft.localClient.map(ClientChoice.local), onOpen: { await catalog.refresh() },
      extraTitle: {
        $0.isEmpty
          ? (name.isEmpty ? nil : "Effacer le client") : "Utiliser « " + $0 + " » pour ce montage"
      },
      extraAction: { value in
        draft.localClient = nil
        draft.remoteClient = nil
        vm.updateClientInput(to: value)
      }
    ) { choice in
      switch choice {
      case .catalog(let id):
        if let item = catalog.item(.clients, id) {
          draft.selectRemote(item, catalog: catalog, vm: vm)
        }
      case .local(let id):
        if let item = local.first(where: { $0.id == id }) { draft.selectLocal(item, vm: vm) }
      }
    }
  }
  private var inputs: some View {
    VStack(alignment: .leading, spacing: 17) {
      VStack(alignment: .leading, spacing: 6) {
        FieldLabel("Projet du catalogue")
        ChoiceButton(title: project?.name ?? "Rechercher un projet", icon: "rectangle.stack") {
          searching = true
        }
        .focused($projectFocus).popover(isPresented: $searching) {
          CatalogSearch(
            catalog: catalog, kind: .projects, selected: project?.id,
            select: {
              draft.selectProject($0, catalog: catalog, vm: vm)
              searching = false
            },
            create: {
              searching = false
              newProject = FormSeed(name: $0)
            })
          if project != nil {
            Button("Détacher la fiche pour un montage local") {
              draft.project = nil
              draft.folderTitle = nil
              searching = false
            }
            .buttonStyle(StudioButton(primary: false)).padding(.bottom, 12)
          }
        }
        if let pending = project.flatMap({ catalog.state($0.id) }) {
          Text(pending).font(Studio.font(12)).foregroundStyle(.secondary)
        }
      }
      VStack(alignment: .leading, spacing: 6) {
        FieldLabel("Client")
        if let p = project, p.client_id != nil {
          Label(
            catalog.item(.clients, p.client_id)?.name ?? "Client indisponible",
            systemImage: "person.2"
          )
          .lineLimit(2).font(Studio.font(16, .medium)).padding(.vertical, 2)
        } else {
          clientChoice
        }
      }
      if project == nil,
        let p = vm.parameters.first(where: { $0.isSystem && $0.id != vm.clientParameter?.id })
      {
        VStack(alignment: .leading, spacing: 5) {
          FieldLabel("Nom du montage local")
          input(p)
        }
      }
      Divider()
      VStack(alignment: .leading, spacing: 6) {
        FieldLabel("Modèle pour ce montage")
        SearchChoice(
          title: modelTitle, icon: custom ? "folder.badge.gearshape" : "folder",
          prompt: "Rechercher un modèle", rows: modelRows, selected: currentModel
        ) { choice in
          switch choice {
          case .profile: vm.resetToClientTemplate()
          case .model(let id):
            if let model = vm.templates.first(where: { $0.id == id }) {
              vm.selectTemplateByUser(model)
              if vm.selectedClient?.structureMode == .templateSync {
                vm.useCustomClientStructureIfAvailable = false
                vm.isManualTemplateOverride = true
              }
            }
          }
        }
        if vm.isManualTemplateOverride {
          Text("Remplacement pour ce montage").font(Studio.font(12)).foregroundStyle(Studio.link)
        } else if let c = vm.selectedClient, c.structureMode == .templateSync {
          Text("\(c.customFiles.count) fichier(s) de \(c.name)").font(Studio.font(12))
            .foregroundStyle(.secondary)
        }
      }
      VStack(alignment: .leading, spacing: 6) {
        FieldLabel("Destination")
        Button {
          vm.selectDestination()
        } label: {
          HStack(alignment: .center) {
            Image(systemName: "externaldrive")
            destinationLabel.frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "ellipsis").accessibilityHidden(true)
          }.studioControl()
        }.buttonStyle(.plain)
          .accessibilityLabel("Destination")
          .accessibilityValue(vm.config.destinationURL?.path ?? "Choisir un dossier")
          .help(vm.config.destinationURL?.path ?? "Choisir la destination")
      }
      ForEach(vm.parameters.filter { !$0.isSystem && $0.isRequired }) { p in
        VStack(alignment: .leading) {
          FieldLabel(p.name)
          input(p)
        }
      }
      DisclosureGroup("Nommage du dossier", isExpanded: $naming) {
        VStack(alignment: .leading, spacing: 8) {
          if let p = vm.parameters.first(where: { $0.isSystem && $0.id != vm.clientParameter?.id }),
            let project
          {
            FieldLabel("Nom du montage")
            TextField(
              project.name,
              text: Binding(
                get: { vm.config.dynamicValues[p.id] ?? project.name },
                set: {
                  draft.folderTitle = $0
                  vm.config.dynamicValues[p.id] = $0
                })
            ).textFieldStyle(StudioInput())
          }
          ValueChoice(
            prompt: "Rechercher un séparateur", icon: "textformat", selection: $vm.config.separator,
            values: Array(Set(["_", "-", " - ", " _ ", vm.config.separator])).sorted()
          ) { "A" + $0 + "B" }
          ForEach(vm.parameters.filter { !$0.isSystem && !$0.isRequired }) { p in
            FieldLabel(p.name)
            input(p)
          }
        }.padding(.top, 6)
      }.font(Studio.font(13))
    }
  }
  @ViewBuilder private func input(_ p: ProjectParameter) -> some View {
    if p.type == .date {
      DatePicker(
        p.name,
        selection: Binding(
          get: { vm.dynamicDates[p.id] ?? Date() },
          set: {
            vm.dynamicDates[p.id] = $0
            vm.updateDate(for: p.id, date: $0, format: p.defaultValue)
          }), displayedComponents: .date
      ).labelsHidden().frame(minHeight: Studio.controlHeight)
    } else {
      TextField(
        p.name,
        text: Binding(
          get: { vm.config.dynamicValues[p.id] ?? "" }, set: { vm.config.dynamicValues[p.id] = $0 })
      ).textFieldStyle(StudioInput())
    }
  }
  @ViewBuilder private var destinationLabel: some View {
    if let url = vm.config.destinationURL {
      let parts = url.pathComponents.dropFirst()
      ViewThatFits(in: .horizontal) {
        Text(verbatim: url.path).fixedSize(horizontal: true, vertical: false)
        if parts.count > 4 {
          let start = parts.prefix(2).joined(separator: "/")
          let end = parts.suffix(2).joined(separator: "/")
          Text(verbatim: "/" + start + "/…/" + end).fixedSize(horizontal: true, vertical: false)
        }
        if parts.count > 3 {
          Text(verbatim: "/" + parts.prefix(2).joined(separator: "/") + "/…/" + url.lastPathComponent)
            .fixedSize(horizontal: true, vertical: false)
        }
        Text(verbatim: parts.count > 1 ? "/…/" + url.lastPathComponent : url.path)
          .truncationMode(.middle)
      }.lineLimit(1)
    } else {
      Text("Choisir un dossier").lineLimit(1)
    }
  }
  private var preview: some View {
    VStack(alignment: .leading, spacing: 0) {
      Label("Aperçu du dossier", systemImage: "sidebar.leading").font(Studio.font(16, .semibold))
        .padding(14)
      Divider()
      HStack(alignment: .top, spacing: 8) {
        Image(systemName: "folder.fill").foregroundStyle(Studio.link)
        Text(folderName).font(Studio.font(15, .semibold)).fixedSize(
          horizontal: false, vertical: true)
      }.padding(14)
      switch plan.flatMap({ plan in
        Result { try plan.entries(config: vm.config, parameters: vm.parameters) }
      }) {
      case .success(let entries):
        if entries.isEmpty {
          Text("Dossier vide").foregroundStyle(.secondary).padding(.horizontal, 14)
        }
        ForEach(entries) { entry in
          let parts = entry.path.split(separator: "/")
          HStack(spacing: 7) {
            Image(systemName: entry.directory ? "folder" : "doc").foregroundStyle(.secondary).frame(
              width: 15)
            Text(String(parts.last ?? "")).lineLimit(1).truncationMode(.middle)
            if entry.custom {
              Image(systemName: "person.crop.circle").foregroundStyle(Studio.link).help(
                "Fichier fourni par le client")
            }
          }.font(Studio.font(13)).padding(.leading, 18 + CGFloat(min(parts.count - 1, 6)) * 13)
            .padding(.trailing, 10)
            .frame(minHeight: 22, alignment: .leading).help(entry.path)
        }
      case .failure(let error):
        Text(error.localizedDescription).font(Studio.font(13)).foregroundStyle(.red).padding(
          .horizontal, 14)
      }
      Color.clear.frame(height: 13)
    }.frame(maxWidth: .infinity, alignment: .leading).background(
      Studio.panel, in: RoundedRectangle(cornerRadius: 9)
    )
    .overlay(RoundedRectangle(cornerRadius: 9).stroke(Studio.line))
  }
  private var footer: some View {
    VStack(alignment: .leading, spacing: 7) {
      if let error = vm.errorMessage {
        Label(error, systemImage: "exclamationmark.triangle").font(Studio.font(13)).foregroundStyle(
          .red)
      }
      if let result = vm.lastResult {
        HStack {
          Label("Dossier généré", systemImage: "checkmark.circle")
          Text(result.path).lineLimit(1).truncationMode(.middle).help(result.path)
          Spacer()
        }.font(Studio.font(13))
      }
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
          FieldLabel("Chemin final")
          Text(
            vm.config.destinationURL?.appendingPathComponent(folderName).path
              ?? "Choisissez une destination"
          )
          .font(Studio.font(13)).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
        }
        Spacer()
        if let result = vm.lastResult {
          Button {
            FileManagerService.shared.openInFinder(url: result)
          } label: {
            Label("Ouvrir dans le Finder", systemImage: "folder")
          }.buttonStyle(StudioButton(primary: false)).fixedSize()
        }
        Button {
          draft.commit(vm: vm, catalog: catalog)
        } label: {
          Label(
            vm.isGenerating ? "Génération…" : "Générer le dossier", systemImage: "folder.badge.plus"
          )
        }
        .buttonStyle(StudioButton(primary: true)).disabled(vm.isGenerating).keyboardShortcut(
          .return, modifiers: .command)
      }
    }.padding(.horizontal, 24).padding(.vertical, 13).background(Studio.paper)
  }
}
