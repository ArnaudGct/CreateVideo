"""Install fictional 1.2.1 data into an empty development workspace."""
from pathlib import Path
import json
import shutil
import sys
import uuid

root = Path(sys.argv[1])
root.mkdir(parents=True, exist_ok=True)
library = root / "Modeles"
if library.exists():
    raise SystemExit("Ce jeu de données existe déjà.")
library.mkdir()
source = Path(__file__).resolve().parents[1] / "Resources/Template_Montage_Video"
shutil.copytree(source, library / "Montage Vidéo", ignore=shutil.ignore_patterns(".DS_Store"))
(library / "Format vertical").mkdir()
(library / "Format vertical" / "[template].txt").write_text("Format vertical\n")
meta = library / ".clients_data"
meta.mkdir()
clients, projects = [], []
def stable(key):
    return str(uuid.uuid5(uuid.NAMESPACE_URL, "createvideo.demo/" + key)).upper()

for name, mode, film in [
    ("Atelier Rivage", "Par défaut", "Portrait de saison"),
    ("Maison Sillage", "Fichiers personnalisés", "Collection hiver"),
    ("Studio Ondine", "Structure personnalisée", "Film manifeste")
]:
    cid = stable(name)
    files = []
    if mode == "Fichiers personnalisés":
        target = meta / "files" / cid
        target.mkdir(parents=True)
        (target / "charte.txt").write_text("Palette de démonstration — Sillage\n")
        files.append(dict(id=stable("charte"), originalFileName="Charte.txt", relativeFolderPath="2 - Médias",
                          targetFileName="Charte [Client].txt", storedFileName="charte.txt", addedAt=0))
    if mode == "Structure personnalisée":
        folder = meta / "structures" / cid / "Habillage [Client]"
        folder.mkdir(parents=True)
        (folder / "[template].txt").write_text("Générique Ondine\n")
        (meta / "structures" / cid / "Exports").mkdir()
    clients.append(dict(id=cid, name=name, notes="Fiche de démonstration", structureMode=mode,
                        customFiles=files, syncedTemplateName="Montage Vidéo", createdAt=0, updatedAt=0))
    projects.append(dict(id=stable(film), name=film, client_id=stable("distant/"+name), is_archived=False))
(meta / "clients.json").write_text(json.dumps(clients, ensure_ascii=False))
projects.append(dict(id=stable("archive"),name="Portrait de printemps",client_id=projects[0]["client_id"],is_archived=True))
for project, color, seconds, last_session in zip(projects,
        ["#5975BF", "#B77238", "#798955", "#5975BF"], [4500, 9000, 11100, 5400],
        ["2026-12-05", "2026-12-04", "2026-12-03", "2026-04-15"]):
    project.update(color=color, spent_time=seconds, last_worked_at=last_session + "T12:00:00Z")
(root / "catalogue-demo.json").write_text(json.dumps(dict(clients=[dict(id=stable("distant/"+c["name"]),name=c["name"]) for c in clients],projects=projects),ensure_ascii=False,indent=2))
(root / "Montages").mkdir(exist_ok=True)
