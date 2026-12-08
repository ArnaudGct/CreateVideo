import AppKit
import SwiftUI

struct UpdatePrompt: ViewModifier {
    @ObservedObject var updates: UpdateManager

    func body(content: Content) -> some View {
        content.alert(item: $updates.notice) { notice in
            switch notice {
            case .available(let version):
                return Alert(
                    title: Text("Mise à jour de CreateVideo"),
                    message: Text(verbatim: "La version " + version.text + " est disponible. Version installée : " + updates.installed + "."),
                    primaryButton: .default(Text("Télécharger la mise à jour")) {
                        Task { await updates.downloadLatest(offered: version) { NSWorkspace.shared.open($0) } }
                    },
                    secondaryButton: .cancel(Text("Plus tard")) { updates.remindLater(version) })
            case .current:
                return Alert(title: Text("CreateVideo est à jour"),
                             message: Text(verbatim: "Version installée : " + updates.installed))
            case .noRelease:
                return Alert(title: Text("Aucune version stable disponible"))
            case .downloadFailed:
                return Alert(title: Text("Impossible d’ouvrir le téléchargement"),
                             message: Text("Réessaie depuis les réglages de CreateVideo."))
            case .unavailable:
                return Alert(title: Text("Vérification indisponible"),
                             message: Text("Vérifie ta connexion et réessaie."))
            }
        }
    }
}
