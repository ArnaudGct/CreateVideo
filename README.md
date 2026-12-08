# CreateVideo pour Mac

CreateVideo prépare les dossiers d’un montage à partir d’un modèle et des fichiers propres au client. L’écran Créer affiche le projet du catalogue, le client, le modèle et les fichiers prévus avant la génération.

## Bibliothèque et catalogue

La version installée retrouve le compte et le cache de Tracker sur le Mac. La connexion manuelle se trouve dans **Réglages → Catalogue**. Le jeton reste dans le Trousseau macOS. Les correspondances Notion viennent du serveur Tracker.

Les modèles communs se trouvent dans `~/Documents/ProjectBuilderTemplates`. Les sources personnalisées sont accessibles dans `Clients/<client>/<modèle>/`. Dans la fiche client, sélectionnez un dossier dans l’arborescence, puis utilisez **Ajouter** pour y créer un sous-dossier ou y importer plusieurs fichiers. Le clic secondaire sur un fichier permet de le remplacer ou d’afficher sa source dans le Finder. **Modèles → Actions → Définir par défaut** choisit le modèle suivi par les fiches qui héritent du défaut. Les dossiers de montages existants se retrouvent sur la fiche du projet ou dans **Dossiers utilisés pour plusieurs montages** sur celle du client. La première migration conserve une copie de la bibliothèque antérieure dans le support applicatif de CreateVideo.

## Développement

`./build_and_run.sh` compile et ouvre une version de développement avec une bibliothèque fictive indépendante. `Scripts/check.sh` vérifie le catalogue, les sources et les mises à jour. `Scripts/compare-legacy.sh` compare le moteur au commit `3f4fd64` dans des dossiers temporaires. Ses arguments facultatifs sont les chemins des bibliothèques avant et après migration.

## Publier une version

1. Exécuter `./release.sh 1.3.0` en remplaçant le numéro par celui de la version à publier.
2. Créer une release GitHub avec le tag correspondant, par exemple `v1.3.0`, puis joindre `CreateVideo-v1.3.0.dmg`.
3. Publier la release et vérifier que le workflow **Distribution macOS** a synchronisé la même version et la même empreinte SHA-256 sur Tracker.

CreateVideo vérifie les mises à jour au lancement. **Réglages → Général → Mises à jour** affiche la version installée. Le bouton **Rechercher les mises à jour** et la commande du menu CreateVideo ouvrent la même alerte. Comme dans Tracker, **Plus tard** reporte le rappel pour cette version de 24 heures. Une recherche manuelle permet de la retrouver immédiatement.

Au clic sur **Télécharger la mise à jour**, CreateVideo vérifie à nouveau la disponibilité du DMG public et l’ouvre dans le navigateur. Si la release GitHub est privée ou inaccessible, l’application utilise le manifeste et le téléchargement du serveur Tracker. Ce téléchargement nécessite une session Tracker connectée. Le workflow utilise le secret de publication `CREATEVIDEO_PUBLISH_KEY`.

Le script utilise une identité Developer ID si la variable `DEVELOPER_ID_APPLICATION` est définie. À défaut, il applique une signature locale. La notarisation Apple est une étape distincte.
