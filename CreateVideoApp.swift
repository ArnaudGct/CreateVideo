import SwiftUI
import AppKit
import CoreText

@main
struct CreateVideoApp: App {
    let startupError: String?
    init() {
        do {
            if try Workspace.installDemoIfNeeded() {
                PreferencesService.shared.lastDestinationURL = Workspace.support.appendingPathComponent("Montages")
                PreferencesService.shared.projectNameSeparator = " - "
                PreferencesService.shared.openInFinderAfterCreation = false
            }
            try Workspace.preserveLibrary(Workspace.library,backup:Workspace.support.appendingPathComponent("Avant catalogue/Bibliothèque 1.2.1"))
            try Workspace.migrateLegacyLibrary(Workspace.library)
            try ClientSources(library: Workspace.library).migrate()
            startupError = nil
        } catch { startupError = error.localizedDescription }
        if Workspace.development, let scheme = UserDefaults.standard.string(forKey:"CreateVideoAppearance") {
            NSApplication.shared.appearance = NSAppearance(named:scheme == "sombre" ? .darkAqua : .aqua)
        }
        if let font = Bundle.main.url(forResource:"Outfit",withExtension:"ttf") ?? Bundle.module.url(forResource:"Outfit",withExtension:"ttf") {
            CTFontManagerRegisterFontsForURL(font as CFURL,.process,nil)
        }
    }
    var body: some Scene {
        Window("CreateVideo",id:"principal") {
            if let startupError { Text("Préparation de la bibliothèque impossible. " + startupError).padding() }
            else { DashboardView()
                // Configuration de la fenêtre principale
                .onAppear {
                    if let window = NSApplication.shared.windows.first {
                        window.title = "CreateVideo"
                        window.center()
                    }
                }
            }
        }
        .defaultSize(width:1030,height:670)
        .commands {
            // Commandes clavier globales
            CommandMenu("Navigation") {
                Button("Créer") {
                    NotificationCenter.default.post(name: NSNotification.Name("SwitchToProjectTab"), object: nil)
                }
                .keyboardShortcut("1", modifiers: [.command])
                
                Button("Projets") { NotificationCenter.default.post(name:NSNotification.Name("SwitchToCatalogTab"),object:nil) }.keyboardShortcut("2",modifiers:.command)
                
                Button("Clients") {
                    NotificationCenter.default.post(name: NSNotification.Name("SwitchToClientsTab"), object: nil)
                }
                .keyboardShortcut("3", modifiers: [.command])
                Button("Modèles") {
                    NotificationCenter.default.post(name: NSNotification.Name("SwitchToTemplatesTab"), object: nil)
                }
                .keyboardShortcut("4", modifiers: [.command])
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
