import SwiftUI
import AppKit

@main
struct CreateVideoApp: App {
    var body: some Scene {
        WindowGroup {
            DashboardView()
                // Configuration de la fenêtre principale
                .onAppear {
                    if let window = NSApplication.shared.windows.first {
                        window.title = "CreateVideo"
                        window.center()
                    }
                }
        }
        .commands {
            // Commandes clavier globales
            CommandMenu("Navigation") {
                Button("Créer") {
                    NotificationCenter.default.post(name: NSNotification.Name("SwitchToProjectTab"), object: nil)
                }
                .keyboardShortcut("1", modifiers: [.command])
                
                Button("Base Templates") {
                    NotificationCenter.default.post(name: NSNotification.Name("SwitchToTemplatesTab"), object: nil)
                }
                .keyboardShortcut("2", modifiers: [.command])
                
                Button("Base Clients") {
                    NotificationCenter.default.post(name: NSNotification.Name("SwitchToClientsTab"), object: nil)
                }
                .keyboardShortcut("3", modifiers: [.command])
            }
            CommandGroup(replacing: .newItem) {
                Button("Exporter toutes les données...") {
                    NotificationCenter.default.post(name: NSNotification.Name("TriggerExportBackup"), object: nil)
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                
                Button("Importer une sauvegarde...") {
                    NotificationCenter.default.post(name: NSNotification.Name("TriggerImportBackup"), object: nil)
                }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .appSettings) {
                Button("Réglages...") {
                    NotificationCenter.default.post(name: NSNotification.Name("OpenPreferences"), object: nil)
                }
                .keyboardShortcut(",", modifiers: [.command])
            }
            CommandGroup(after: .appInfo) {
                Button("Rechercher des mises à jour...") {
                    NotificationCenter.default.post(name: NSNotification.Name("CheckForUpdates"), object: nil)
                }
            }
        }
    }
}
