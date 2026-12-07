#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tempdir=$(mktemp -d)
trap 'rm -rf "$tempdir"' EXIT
if [[ -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]]; then
    export DEVELOPER_DIR=/Library/Developer/CommandLineTools
    export SDKROOT="$DEVELOPER_DIR/SDKs/MacOSX26.5.sdk"
fi
mkdir -p .build/check-modules
swiftc -module-cache-path "$PWD/.build/check-modules" -D STANDALONE_CHECKS \
  Models/{Client,GithubRelease,Template,ProjectParameter,ProjectConfiguration}.swift \
  Services/{ClientSources,UpdateManager,CatalogStore,TrackerInstallation,TrackerCatalog,TemplateEngineService,Workspace}.swift \
  Tests/{CatalogTests,Standalone}.swift -o "$tempdir/check"
"$tempdir/check"
