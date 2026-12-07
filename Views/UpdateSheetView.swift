import SwiftUI

struct UpdateSheetView: View {
    @ObservedObject var updateManager: UpdateManager
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        VStack(spacing: 24) {
            // Header Icon
            ZStack {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 80, height: 80)
                
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundColor(.white)
            }
            .padding(.top, 16)
            
            // Texts
            VStack(spacing: 8) {
                Text("Nouvelle mise à jour !")
                    .font(.title)
                    .fontWeight(.bold)
                
                Text("La version \(updateManager.latestVersion) est disponible.")
                    .font(.headline)
                    .foregroundColor(.secondary)
            }
            
            // Release Notes
            ScrollView {
                VStack(alignment: .leading) {
                    Text("Nouveautés :")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(.secondary)
                        .padding(.bottom, 4)
                    
                    Text(updateManager.releaseNotes.isEmpty ? "Ouvrez le DMG téléchargé et glissez CreateVideo dans Applications." : updateManager.releaseNotes)
                        .font(.body)
                        .multilineTextAlignment(.leading)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(NSColor.controlBackgroundColor).opacity(0.5))
                .cornerRadius(12)
            }
            .frame(maxHeight: 150)
            
            // Buttons
            VStack(spacing: 12) {
                Button(action: {
                    updateManager.openUpdatePage()
                }) {
                    Text("Télécharger la mise à jour")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(StudioButton(primary: true))
                .disabled(updateManager.checking)
                
                Button(action: {
                    dismiss()
                }) {
                    Text("Plus tard")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(StudioButton(primary: false))
            }
        }
        .padding(32)
        .frame(width: 400)
    }
}
