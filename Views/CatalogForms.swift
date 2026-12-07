import SwiftUI

struct FormSeed: Identifiable {
  let id = UUID()
  let name: String
}

struct CatalogSearch: View {
  @ObservedObject var catalog: CatalogStore
  let kind: CatalogKind
  var selected: UUID? = nil
  var select: (CatalogItem) -> Void
  var create: (String) -> Void
  var body: some View {
    SearchList(
      prompt: kind == .clients ? "Rechercher un client" : "Rechercher un projet ou son client",
      rows: catalog.items(kind).map {
        ChoiceRow(
          value: $0.id, title: $0.name,
          detail: kind == .projects
            ? catalog.item(.clients, $0.client_id)?.name ?? "Sans client" : "",
          note: $0.is_archived == true ? "Archivé" : "")
      }, selected: selected,
      extraTitle: { term in
        guard catalog.connected else { return nil }
        return term.isEmpty
          ? (kind == .projects ? "Créer une fiche projet" : "Créer un client") : "Créer « \(term) »"
      }, extraAction: create
    ) { id in
      if let item = catalog.item(kind, id) { select(item) }
    }.task { await catalog.refresh() }
  }
}

struct CatalogForm: View {
  @ObservedObject var catalog: CatalogStore
  let kind: CatalogKind
  @State var name: String
  @State var client: UUID?
  let done: (UUID) -> Void
  @Environment(\.dismiss) private var dismiss
  @FocusState private var focus: Bool
  @FocusState private var clientFocus: Bool
  @State private var choosing = false
  @State private var newClient: FormSeed?
  @State private var error: String?
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(kind == .projects ? "Créer la fiche projet" : "Créer un client").font(
        Studio.font(23, .semibold))
      VStack(alignment: .leading, spacing: 5) {
        FieldLabel(kind == .projects ? "Nom du projet" : "Nom du client")
        TextField(kind == .projects ? "Nom du projet" : "Nom du client", text: $name)
          .textFieldStyle(StudioInput()).focused($focus)
      }
      if kind == .projects {
        VStack(alignment: .leading, spacing: 5) {
          FieldLabel("Client")
          ChoiceButton(
            title: catalog.item(.clients, client)?.name ?? "Choisir un client", icon: "person.2"
          ) { choosing = true }
          .focused($clientFocus)
          .popover(isPresented: $choosing) {
            CatalogSearch(
              catalog: catalog, kind: .clients, selected: client,
              select: {
                client = $0.id
                choosing = false
              },
              create: {
                choosing = false
                newClient = FormSeed(name: $0)
              })
          }
        }
      }
      if let error { Text(error).font(.callout).foregroundStyle(.red) }
      HStack {
        Spacer()
        Button("Annuler") { dismiss() }.buttonStyle(StudioButton(primary: false)).keyboardShortcut(
          .cancelAction)
        Button(kind == .projects ? "Créer la fiche projet" : "Créer le client") {
          do {
            let id = try catalog.enqueue(kind, name: name, client: client)
            dismiss()
            done(id)
          } catch { self.error = error.localizedDescription }
        }.buttonStyle(StudioButton(primary: true)).keyboardShortcut(.defaultAction)
          .disabled(
            name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              || (kind == .projects && client == nil))
      }
    }.padding(24).frame(width: 410).font(Studio.font(14))
      .onAppear { focus = true }
      .sheet(item: $newClient, onDismiss: { clientFocus = true }) { seed in
        CatalogForm(catalog: catalog, kind: .clients, name: seed.name, done: { client = $0 })
      }
  }
}
