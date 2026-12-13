#!/usr/bin/env bash

set -euo pipefail

podman run --rm -v "$PWD:/app" -w /app docker.io/oven/bun:1 bun run prod

if ! grep -q '"js/app-' public/bun-manifest.json; then
    echo 'Assets are not production assets; aborting deployment.' >&2
    exit 1
fi

build_folder=build_scripts/bin
script=build_scripts/bin/crystal_build_arm64_binary

[ -e "$script" ] || git submodule update --init --recursive

# 平时升级子模块运行这个，然后提交 commit
# git submodule update --remote build_scripts

"$script" --release
"$build_folder/crystal_package_image" bin/crystal_china ghcr.io/crystal-china/website:latest

# 保留远端同名的未压缩归档，供下次 rsync 增量传输使用。
rm -f -- bin/crystal-china.tar
podman save -o bin/crystal-china.tar ghcr.io/crystal-china/website:latest
ssh crystal_china 'mkdir -p ~/apps/crystal_china_production/bin'

rsync -vz --progress --stats bin/crystal-china.tar crystal_china:apps/crystal_china_production/bin/crystal-china.tar

ssh crystal_china 'podman load -i ~/apps/crystal_china_production/bin/crystal-china.tar'

# podman save ghcr.io/crystal-china/website:latest | ssh pi 'podman load'

# podman image scp ghcr.io/crystal-china/website:latest pi::

cat <<'EOF'

For future deployments and updates:

Add the following alias to ~/.bashrc:

alias crystal_china='podman run --rm --pod systemd-crystal_china --env-file "$HOME/apps/crystal_china_production/.env" -v "$HOME/apps/crystal_china_production/public:/app/public:rw" ghcr.io/crystal-china/website:latest'

Reload your shell configuration:
  source ~/.bashrc

1. Run database migrations:
   crystal_china db.migrate

2. List available tasks and usage:
   crystal_china --help

3. Restart the entire pod after deployment:
   systemctl --user restart crystal_china-pod.service

EOF
