#if STANDALONE_CHECKS
  import Foundation

  // Run the same regression cases on a Mac with only the Command Line Tools.
  @main struct Check {
    @MainActor static func main() async throws {
      let suite = CatalogTests()
      try await suite.testDistributionAndOrganizedFiles()
      print("OK · DMG public, repli privé et source Finder modifiable après migration")
      try await suite.testUpdatePromptRechecksVisibilityAndDefersOnlyOfferedVersion()
      print("OK · Alerte de mise à jour, report et passage de GitHub public au téléchargement Tracker au clic")
      try await suite.testOfflineNestedQueueLostReplyAndRelaunch()
      print("OK · Création imbriquée hors ligne, redémarrage, réponse perdue et déduplication")
      try await suite.testUncertainResultDoesNotPostAgain()
      print("OK · Conflit explicite et rapprochement sans nouvel envoi")
      try await suite.testRenameAndArchivePreserveFolderAndLocalIdentity()
      print("OK · Requête groupée, renommage, archive, historique et UUID local")
      try await suite.testHomonymsRequireExplicitAssociation()
      print("OK · Rapprochement explicite des homonymes")
      try suite.testLegacyDataAndReversibleBackup()
      print("OK · Ancien JSON et copie de retour arrière")
      try await suite.testEditedClientTreeMatchesGeneratedFiles()
      print("OK · Arborescence client, multi-import, retrait, remplacement et modèle intact")
      try await suite.testFailureAndCollisionLeaveDestinationIntact()
      print("OK · Source requise absente et collision sans modification du dossier")
    }
  }
#endif
