
#!/usr/bin/env bash

set -euo pipefail

VERSION="${1:-latest}"
IMAGE="ghcr.io/crystal-china/website"
MANIFEST="${IMAGE}:multiarch"
BUILD_LABEL="org.crystal-china.build-fingerprint"
ROOT=$(dirname "$(realpath -e "$0")")/..
cd "$ROOT"

step() {
  printf '\n==> %s\n\n' "$*"
}

hash_build_inputs() {
  find -H "$@" \( -type d -name .git -prune \) -o \( -type f -o -xtype f \) -print0 |
    LC_ALL=C sort -z |
    xargs -0 -r sha256sum |
    sha256sum | cut -d ' ' -f 1
}

podman run --rm -v "$PWD:/app" -w /app docker.io/oven/bun:1 bun run prod

step "Check production assets"
if ! grep -q '"js/app-' "$ROOT/public/bun-manifest.json"; then
  echo 'Assets are not production assets; run bun run prod before publishing.' >&2
  exit 1
fi

inputs=(
  src config db tasks tasks.cr lib/* shard.yml shard.lock
  public/assets public/bun-manifest.json public/favicon.ico
  public/robots.txt public/social-preview.png
  scripts/crystal_publish_image.sh build_scripts/bin/crystal_package_image
)
for file in shard.override.yml build_flags.conf .env; do
  if [[ -f "$file" ]]; then
    inputs+=("$file")
  fi
done

# Build AMD64 and ARM64 images, reusing each image only while its inputs match.
for arch in amd64 arm64; do
  step "$arch: check cached image"
  build_script="build_scripts/bin/crystal_build_${arch}_binary"
  inputs_hash=$(hash_build_inputs "${inputs[@]}" "$build_script")
  fingerprint=$(
    printf '%s\n' "$inputs_hash" "$(git rev-parse HEAD)" \
      "${SHARDS_TARGET:-}" "${ALPINE_VERSION:-3.24}" |
      sha256sum | cut -d ' ' -f 1
  )
  image="${IMAGE}:${arch}"
  cached_fingerprint=$(podman image inspect "$image" \
    --format "{{ index .Config.Labels \"$BUILD_LABEL\" }}" 2>/dev/null || true)

  if [[ "$cached_fingerprint" == "$fingerprint" ]]; then
    printf 'Reusing %s: build inputs unchanged.\n' "$image"
    continue
  fi

  step "$arch: build binary"
  "$build_script" --release
  step "$arch: package image"
  build_scripts/bin/crystal_package_image bin/crystal_china "$image" \
    --label "$BUILD_LABEL=$fingerprint"
done

# Recreate the manifest
step "Assemble multi-architecture manifest"
if podman manifest exists "$MANIFEST"; then
  podman manifest rm "$MANIFEST"
fi

podman manifest create "$MANIFEST"

for arch in amd64 arm64; do
  podman manifest add "$MANIFEST" "containers-storage:${IMAGE}:${arch}"
done

# Publish all architectures
step "Push ${IMAGE}:${VERSION}"
podman manifest push --all "$MANIFEST" "docker://${IMAGE}:${VERSION}"
step "Published ${IMAGE}:${VERSION}"
