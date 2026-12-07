#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tempdir=$(mktemp -d)
trap 'rm -rf "$tempdir"' EXIT
if [[ -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]]; then
    export DEVELOPER_DIR=/Library/Developer/CommandLineTools
    export SDKROOT="$DEVELOPER_DIR/SDKs/MacOSX26.5.sdk"
fi
mkdir -p .build/check-modules "$tempdir/legacy"
for f in Models/{Client,Template,ProjectConfiguration,ProjectParameter}.swift Services/TemplateEngineService.swift; do
    git show "3f4fd64:$f" > "$tempdir/legacy/${f##*/}"
done
swiftc -module-cache-path "$PWD/.build/check-modules" Scripts/Replay.swift "$tempdir"/legacy/*.swift -o "$tempdir/avant"
swiftc -D ORGANIZED_SOURCES -module-cache-path "$PWD/.build/check-modules" Services/ClientSources.swift Scripts/Replay.swift Models/{Client,Template,ProjectConfiguration,ProjectParameter}.swift Services/TemplateEngineService.swift -o "$tempdir/apres"
if [[ $# -eq 0 ]]; then
    python3 Scripts/demo.py "$tempdir/démo"
    library="$tempdir/démo/Modeles"
else
    library="$1"
fi
"$tempdir/avant" "$library" "$tempdir/reference"
"$tempdir/apres" "${2:-$library}" "$tempdir/resultat"
python3 - "$tempdir/reference" "$tempdir/resultat" <<'PY'
from pathlib import Path
import hashlib,sys
def tree(root):
    entries={}
    for p in root.rglob('*'):
        if p.is_symlink(): value=('lien',p.readlink())
        elif p.is_dir(): value=('dossier',None)
        else:
            h=hashlib.sha256()
            with p.open('rb') as f:
                for block in iter(lambda:f.read(1024*1024),b''): h.update(block)
            value=('fichier',h.digest())
        entries[p.relative_to(root)]=value
    return entries
a,b=map(lambda x:tree(Path(x)),sys.argv[1:])
assert a==b, "Différence de chemin, de type ou de contenu"
print(f"Identiques : {len(a)} chemins, dont {sum(v[0]=='fichier' for v in a.values())} fichiers vérifiés par SHA-256.")
PY
