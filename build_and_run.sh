#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
Scripts/development.sh
open Livraison/CreateVideo.app
