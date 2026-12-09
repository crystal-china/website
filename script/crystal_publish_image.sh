
#!/usr/bin/env bash

set -xeuo pipefail

VERSION="${1:-latest}"
IMAGE="localhost/crystal-china"
MANIFEST="${IMAGE}:multiarch"
REGISTRY="ghcr.io/crystal-china/website"
ROOT=$(dirname "$(realpath -e "$0")")/..
cd "$ROOT"

if ! grep -q '"js/app-' "$ROOT/public/bun-manifest.json"; then
  echo 'Assets are not production assets; run bun run prod before publishing.' >&2
  exit 1
fi

# Build AMD64 and ARM64 images
for arch in amd64 arm64; do
  $ROOT/build_scripts/bin/crystal_build_${arch}_binary --release
  $ROOT/build_scripts/bin/crystal_package_image bin/crystal_china ${IMAGE}:${arch}
done

# Recreate the manifest
if podman manifest exists $MANIFEST; then
  podman manifest rm $MANIFEST
fi

podman manifest create $MANIFEST

for arch in amd64 arm64; do
  podman manifest add $MANIFEST containers-storage:${IMAGE}:${arch}
done

# Publish all architectures
podman manifest push --all $MANIFEST docker://${REGISTRY}:${VERSION}
