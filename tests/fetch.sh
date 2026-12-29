#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

fetch() {
  local name=$1 tree=$2 file=$3 digest=$4
  mkdir -p "$work/$name"
  curl -fsSL --retry 3 --max-time 60 \
    "https://raw.githubusercontent.com/smithersai/$tree/packages/smithers/ui/ui-css/src/$file" \
    -o "$work/$name/$file"
  echo "$digest  $work/$name/$file" | sha256sum -c -
}

# Fetch both packages independently, including their distinct color tokens.
snapshot() {
  fetch "$1" "$2" status.ts ea5ead1a7bb62cfde02c0263c525b284179ec6ea3dc57ec87bcbd739e47d2d07
  fetch "$1" "$2" tokens.ts "$3"
}
snapshot gui gui/f817b76b0e62948453e9c4d2ae004566432ecb16/web e5910cb157c6b5e8a3526d24b2116c43deaaf2a83819759365eea5c85c6644b6
snapshot smithers smithers/649509a47ffd86f4ecbdc18cea1656f85df31828 4687beb12ca1325dadc9645ac4d7e4db689f2c73e3e5b5601e9b9366c9b16793

mkdir -p reference
cp -R "$work/gui" "$work/smithers" reference/
