
#!/usr/bin/env bash

set -xeuo pipefail

VERSION="${1:-latest}"
IMAGE="ghcr.io/crystal-china/website"
MANIFEST="${IMAGE}:multiarch"
ROOT=$(dirname "$(realpath -e "$0")")/..
cd "$ROOT"

hash_build_inputs() {
  find -H "$@" -type d -name .git -prune -o \( -type f -o -xtype f \) -print0 |
    LC_ALL=C sort -z |
    xargs -0 -r sha256sum |
    sha256sum | cut -d ' ' -f 1
}

if ! grep -q '"js/app-' "$ROOT/public/bun-manifest.json"; then
  echo 'Assets are not production assets; run bun run prod before publishing.' >&2
  exit 1
fi

inputs=(
  src config db tasks tasks.cr lib/* shard.yml shard.lock
  public/assets public/bun-manifest.json public/favicon.ico
  public/robots.txt public/social-preview.png
  script/crystal_publish_image.sh build_scripts/bin/crystal_package_image
)
for file in shard.override.yml build_flags.conf .env; do
  if [[ -f "$file" ]]; then
    inputs+=("$file")
  fi
done

# Build AMD64 and ARM64 images, reusing each image only while its inputs match.
for arch in amd64 arm64; do
  build_script="build_scripts/bin/crystal_build_${arch}_binary"
  inputs_hash=$(hash_build_inputs "${inputs[@]}" "$build_script")
  fingerprint=$(
    printf '%s\n' "$inputs_hash" "$(git rev-parse HEAD)" \
      "${SHARDS_TARGET:-}" "${ALPINE_VERSION:-3.24}" |
      sha256sum | cut -d ' ' -f 1
  )
  image="${IMAGE}:${arch}"
  cache_file="bin/.publish-${arch}"
  image_id=$(podman image inspect "$image" --format '{{.Id}}' 2>/dev/null || true)

  if [[ -n "$image_id" && -f "$cache_file" && "$(< "$cache_file")" == "$fingerprint $image_id" ]]; then
    printf 'Reusing %s: build inputs unchanged.\n' "$image"
    continue
  fi

  "$build_script" --release
  build_scripts/bin/crystal_package_image bin/crystal_china "$image"
  image_id=$(podman image inspect "$image" --format '{{.Id}}')
  printf '%s\n' "$fingerprint $image_id" > "$cache_file"
done

# Recreate the manifest
if podman manifest exists "$MANIFEST"; then
  podman manifest rm "$MANIFEST"
fi

podman manifest create "$MANIFEST"

for arch in amd64 arm64; do
  podman manifest add "$MANIFEST" "containers-storage:${IMAGE}:${arch}"
done

# Publish all architectures
podman manifest push --all "$MANIFEST" "docker://${IMAGE}:${VERSION}"
