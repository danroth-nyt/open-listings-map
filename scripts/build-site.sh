#!/usr/bin/env bash
# Builds the GitHub Pages folder (_site) and writes config.js with the
# Mapbox key from MAPBOX_TOKEN, so the key never sits in git.
# Used by the "Deploy map to Pages" workflow, and by CI with a dummy key.
set -euo pipefail

if [ -z "${MAPBOX_TOKEN:-}" ]; then
  echo "::error::MAPBOX_TOKEN secret is not set"
  exit 1
fi

rm -rf _site
mkdir -p _site
cp index.html map.html _site/
printf 'window.MAP_CONFIG = { mapboxToken: %s };\n' "\"$MAPBOX_TOKEN\"" > _site/config.js
