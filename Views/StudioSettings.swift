import SwiftUI

struct StudioSettings: View {
  @ObservedObject var vm: CreateVideoViewModel
  @ObservedObject var catalog: CatalogStore
  @ObservedObject var updates: UpdateManager
  enum Section: Hashable { case general, catalog, backups }
  @Binding var section: Section
  @State private var naming = false
  @State private var connecting = false
  @State private var address = ""
  @State private var organization = ""
  @State private var token = ""
  @State private var message = ""

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        Text("Réglages").font(Studio.font(30, .semibold)).tracking(-0.6)
          .accessibilityAddTraits(.isHeader)
        StudioSegments(title: "Section des réglages", selection: $section, options: [
          SegmentOption(.general, "Général", icon: "gearshape"),
          SegmentOption(.catalog, "Catalogue", icon: "books.vertical"),
          SegmentOption(.backups, "Sauvegardes", icon: "externaldrive")
        ])
        switch section {
        case .general:
          StudioSettingsSection("Après la génération") {
            Toggle("Ouvrir le dossier dans le Finder", isOn: $vm.openInFinderAfterCreation)
            Toggle("Fermer CreateVideo après la génération", isOn: $vm.quitAfterCreation)
          }
          StudioSettingsSection("Mises à jour") {
            Text(verbatim: "Version installée : \(updates.installed)")
            Button("Rechercher les mises à jour") {
              Task { await updates.check(manual: true) }
            }
            .buttonStyle(StudioButton(primary: false))
            .disabled(updates.checking)
          }
          StudioSettingsSection("Nommage par défaut") {
            Button { naming = true } label: {
              Label("Configurer les champs et leur ordre", systemImage: "slider.horizontal.3")
            }.buttonStyle(StudioButton(primary: false))
          }
        case .catalog:
          StudioSettingsSection("Connexion à Tracker") {
            if catalog.demo {
              Text("Cet espace utilise le catalogue de démonstration.").foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 5) {
              FieldLabel("Adresse du serveur")
              TextField("https://tracker.arnaudgct.fr", text: $address)
            }
            VStack(alignment: .leading, spacing: 5) {
              FieldLabel("Organisation")
              TextField("UUID de l’organisation Tracker", text: $organization)
            }
            VStack(alignment: .leading, spacing: 5) {
              FieldLabel("Jeton API Tracker · Trousseau macOS")
              SecureField("Jeton d’accès", text: $token)
            }
            Button(connecting ? "Connexion…" : "Connecter le catalogue", action: connect)
              .buttonStyle(StudioButton(primary: true))
              .disabled(connecting || catalog.busy || address.isEmpty || organization.isEmpty || token.isEmpty)
            if !message.isEmpty { Text(message).textSelection(.enabled) }
            if let issue = catalog.issue { Text(issue).foregroundStyle(.secondary).textSelection(.enabled) }
            if let date = catalog.cache.refreshed {
              Text("Dernière lecture · " + date.formatted()).foregroundStyle(.secondary)
            }
          }
        case .backups: SettingsView(viewModel: vm)
        }
      }.frame(maxWidth: .infinity, alignment: .leading).padding(26)
    }.background(Studio.paper).font(Studio.font(14)).textFieldStyle(StudioInput())
      .toggleStyle(.switch)
      .onAppear {
        address = catalog.account?.address.absoluteString ?? "https://tracker.arnaudgct.fr"
        organization = catalog.account?.organization.uuidString ?? ""
      }
      .sheet(isPresented: $naming) { ConfigurationZoneView(viewModel: vm) }
  }

  private func connect() {
    connecting = true
    Task {
      defer { connecting = false }
      do {
        try await catalog.connect(TrackerAccount(address: address, organization: organization), token: token)
        token = ""
        message = "Catalogue connecté."
      } catch { message = error.localizedDescription }
    }
  }
}

struct StudioSettingsSection<Content: View>: View {
  let title: String
  @ViewBuilder let content: Content
  init(_ title: String, @ViewBuilder content: () -> Content) {
    self.title = title
    self.content = content()
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(Studio.font(14, .semibold)).accessibilityAddTraits(.isHeader)
      VStack(alignment: .leading, spacing: 12) { content }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Studio.settingsPanel, in: RoundedRectangle(cornerRadius: 10))
    }
  }
}
