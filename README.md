# The website for https://crystal-china.org

# Development

## Development dependencies

- Crystal and Shards
- [Lucky CLI](https://luckyframework.org/guides/getting-started/installing)
- PostgreSQL client tools
- Bun
- Podman (required by the scripts; Docker compatibility is not guaranteed)

## Running locally

1. Install [Crystal](https://crystal-lang.org/install/) and the development dependencies above.

2. From the project root, start PostgreSQL with PGroonga and initialize the app:

   ```bash
   script/deps.sh
   crystal run script/setup.cr
   ```
3. Run `lucky dev` to start the app

# Deployment

## One-command deployment (recommended)

Requires Linux, systemd, Bash, curl and Podman 5.8.6 or newer.

1. Run on the server as a non-root user:

   ```bash
   bash <(curl -fsSL https://raw.githubusercontent.com/crystal-china/website/master/script/install.sh)
   ```

2. At `Install or update ...?`, enter `y`. Enter your sudo password if requested.

3. At `Site URL`, enter your full site URL, for example `https://community.example.com`.

4. At `PostgreSQL password`, enter a password or press Enter to generate one.

5. At `Super admin email`, enter your email or press Enter to skip account creation. The super admin controls site settings and is the only user who can grant or revoke administrator roles. If you enter an email, enter an initial login password at `Super admin password`; password input is hidden.

   Except for the super admin password, which is used only to create the initial account, all configuration values entered above are saved in `~/apps/crystal_china_production/.env`.

6. Wait for the completion message (the port may differ):

   ```text
   Crystal China is running at http://127.0.0.1:5000.
   ```

7. Configure HTTPS for your site URL and point the reverse proxy at the printed address. Open your site in the browser.

8. Sign in with the super admin email and password entered above. If you skipped account creation, register an account first, set its email as `SUPER_ADMIN_EMAIL` in `.env`, then restart Web:

   ```bash
   systemctl --user restart crystal_china_web.service
   ```

9. Open **Admin > Site settings** to configure the site name, branding, SMTP and sender address. Customize forum categories in **Admin > Nodes**.

10. After other users register, open **Admin > Users** and select **Make administrator** for users who should help manage the site.

## Rootless Podman Quadlet

**No local Crystal, Shards or Bun installation is needed for deployment only; Podman runs them all in containers.** Building images locally requires the basic Linux tools and cross-architecture emulation shown below.

Frontend assets are embedded in the static binary. Markdown files remain external and can be updated without rebuilding.

The one-command installer pulls the AMD64 or ARM64 image from `ghcr.io/crystal-china/website` without a local build or project checkout. It enables user services at boot, selects an available host port starting at 5000, and preserves that port on updates.

Existing configuration is preserved on subsequent runs.

The installer checks `~/.bashrc` for the `crystal_china_task` alias:

- If the alias does not exist, it runs `db.migrate` and `db.seed.required_data`, then saves the alias after both tasks succeed.
- If the alias exists, it pulls the latest application image and restarts Web. It does not run initialization or migration tasks.

Run upgrade migrations manually:

```bash
crystal_china_task db.migrate.one # Run source ~/.bashrc if necessary
```

For non-interactive setup, set `SUPER_ADMIN_EMAIL` and `SUPER_ADMIN_PASSWORD`.

The following manual deployment example builds on AMD64 Arch Linux and deploys to an ARM64 Raspberry Pi 5 running Debian 13 with systemd, reachable with `ssh pi`.

1. Install the build tools and Podman with ARM64 emulation on the local development machine:

   ```bash
   sudo pacman -Syu --needed podman qemu-user-static qemu-user-static-binfmt binutils
   sudo systemctl restart systemd-binfmt.service
   mkdir -p ~/.config/containers/registries.conf.d
   printf '%s\n' 'unqualified-search-registries = ["docker.io"]' > ~/.config/containers/registries.conf.d/10-docker-io.conf
   podman run --rm --platform linux/arm64 docker.io/library/alpine:3.24 uname -m
   ```

   The last command should print `aarch64`. For rootless user setup, see [ArchWiki: Podman](https://wiki.archlinux.org/title/Podman#Rootless_Podman).

2. Connect with `ssh pi` and install Podman 5.8.6 or newer. On Debian 13, use the [community APT repository](https://github.com/podman-container-tools-community/distribution#debian-and-ubuntu) for a version that supports `.quadlets`:

   ```bash
   sudo apt update
   sudo apt install -y ca-certificates curl
   curl -fsSL https://podman-container-tools-community.github.io/distribution/apt/packages.sources \
     | sudo tee /etc/apt/sources.list.d/podman-container-tools-community.sources
   sudo apt update
   sudo apt install -y podman
   podman --version
   exit
   ```

3. On the local machine, clone the project and its submodules, install dependencies, and build the frontend:

   ```bash
   git clone --recurse-submodules https://github.com/crystal-china/website.git
   cd website
   build_scripts/bin/crystal_build_arm64_binary --deps-only # Install Shards dependencies into lib/.
   podman run --rm -v "$PWD:/app" -w /app docker.io/oven/bun:1 bun install --frozen-lockfile
   podman run --rm -v "$PWD:/app" -w /app docker.io/oven/bun:1 bun run prod
   ```

4. The script uses `shards build` to cross-compile the static ARM64 application binary:

   ```bash
   build_scripts/bin/crystal_build_arm64_binary --release # Generates bin/crystal_china
   ```

5. Run `bin/crystal_china -h` on the Pi to list the available tasks.

   For an AMD64 target, replace the two build commands in steps 3-4 with:

   ```bash
   build_scripts/bin/crystal_build_amd64_binary --deps-only
   build_scripts/bin/crystal_build_amd64_binary --release
   ```

   ARM64 emulation and its verification in step 1 can be skipped. The packaging command in step 6 automatically detects the binary's architecture.

6. Package and transfer the application image for Quadlet deployment.

   Create a local container image containing `bin/crystal_china`, timezone data and CA certificates:

   ```bash
   build_scripts/bin/crystal_package_image bin/crystal_china ghcr.io/crystal-china/website:latest
   ```

   Transfer the image to the Pi's Podman storage over SSH:

   ```bash
   podman save ghcr.io/crystal-china/website:latest | ssh pi 'podman load'
   ```

   Alternatively, copy `bin/crystal_china` directly to the Pi without packaging an image. See [Native binary deployment](#native-binary-deployment).

7. Create the runtime directories on the Pi:

   ```bash
   ssh pi 'mkdir -p ~/apps/crystal_china_production/bin ~/apps/crystal_china_production/public ~/apps/crystal_china_production/script ~/.config/containers/systemd'
   ```

   Copy these files from the local project directory to the Pi. The optional Patchy uploader is excluded:

   ```bash
   scp -p bin/crystal_china pi:apps/crystal_china_production/bin/
   scp -pr public/markdowns pi:apps/crystal_china_production/public/
   scp -p .env.sample pi:apps/crystal_china_production/
   scp -p podman/crystal_china.quadlets pi:apps/crystal_china_production/
   ```

8. On the Pi, create `~/apps/crystal_china_production/.env`, for example:

   ```dotenv
   LUCKY_ENV=production
   POSTGRES_HOST=127.0.0.1
   POSTGRES_PORT=5432
   POSTGRES_DB=crystal_china_production
   POSTGRES_USER=postgres
   POSTGRES_PASSWORD=CHANGE_ME
   SECRET_KEY_BASE=REPLACE_WITH_A_NEW_RANDOM_SECRET
   HOST=0.0.0.0
   PORT=5000
   APP_DOMAIN=https://community.example.com
   ASSET_HOST=https://assets.crystal-china.org
   SUPER_ADMIN_EMAIL=
   TZ=Asia/Shanghai
   ```

   Generate a new `SECRET_KEY_BASE` and copy it into `.env`:

   ```bash
   od -An -N16 -tx1 /dev/urandom | tr -d ' \n'
   ```

   Replace the example values. The application and PostgreSQL container share this `.env` file.

9. On the Pi, start the pod and initialize the database before allowing public access. PostgreSQL creates `crystal_china_production` automatically from `POSTGRES_DB` on its first start:

   ```bash
   sudo loginctl enable-linger "$USER"
   cd ~/apps/crystal_china_production

   podman quadlet install --replace crystal_china.quadlets
   systemctl --user start crystal_china-pod.service
   systemctl --user start crystal_china_pg.service
   systemctl --user start crystal_china_web.service

   alias crystal_china_task='podman run --rm --pull=never --pod systemd-crystal_china \
     --env-file "$HOME/apps/crystal_china_production/.env" --env SUPER_ADMIN_PASSWORD \
     --volume "$HOME/apps/crystal_china_production/public:/app/public:rw,Z" \
     --tmpfs /tmp:rw,mode=1777 ghcr.io/crystal-china/website:latest'

   crystal_china_task db.migrate &&
     crystal_china_task db.seed.required_data &&
     crystal_china_task db.sync_doc_content &&
     systemctl --user restart crystal_china_web.service
   ```

   `podman quadlet install` splits the bundle into individual configuration files and reloads systemd automatically.

   Redis starts with the pod when its Quadlet is installed, but is not required by Web.

   Web shows setup instructions until initialization finishes and Web is restarted.

10. Check that the pod and Web service are running:

    ```bash
    systemctl --user status crystal_china-pod.service crystal_china_web.service --no-pager
    ```

The website listens at `http://127.0.0.1:5000` on the Pi. Logs: `journalctl --user -u crystal_china_web.service -n 100 --no-pager`.

PostgreSQL data lives in the `crystal_china_pgdata` volume. Uploads additionally require [Patchy](podman/containers/systemd/crystal_china_patchy.container) and adapting the upload domain in [upload.cr](src/actions/upload.cr).

## Native binary deployment

Run the application directly on the Pi, keeping its dependencies in the Quadlet pod above.

1. Follow steps 1-5 above to build the application binary. Skip image packaging and transfer in step 6.

2. Reuse steps 7-9 for runtime files, environment configuration and database initialization, with these changes:

   Before running step 9, edit the copied `crystal_china.quadlets`: remove the final `# FileName=crystal_china_web` section and its preceding `---`. Replace `PublishPort=127.0.0.1:5000:5000` in the Pod section with these mappings for the host application:

   ```ini
   PublishPort=127.0.0.1:5432:5432
   PublishPort=127.0.0.1:6379:6379
   ```

   In step 9, omit the container task alias and the commands involving `crystal_china_web.service`; run tasks with `bin/crystal_china TASK` instead.

   Set `HOST=127.0.0.1` in the application's `.env` when using a reverse proxy on the same machine.

3. On the local machine, copy the [systemd service example](podman/old_systemd_services/user/crystal_china.service) to the Pi:

   ```bash
   ssh pi 'mkdir -p ~/.config/systemd/user'
   scp -p podman/old_systemd_services/user/crystal_china.service pi:.config/systemd/user/
   ```

4. On the Pi, enable and start the service:

   ```bash
   systemctl --user daemon-reload
   systemctl --user enable --now crystal_china.service
   ```

Logs: `journalctl --user -u crystal_china.service -f`.

## Updating documentation

1. Edit files under `public/markdowns/` and update `navigation.yml` when the page should appear in the Sidebar and Pager.
2. Synchronize the directory with `rsync -a public/markdowns/ .../public/markdowns/`. Manually delete obsolete `.md` files from the server.
3. Run `crystal_china_task db.sync_doc_content` on the server using the alias above (`bin/crystal_china db.sync_doc_content` for native deployments) to update searchable content and remove deleted documents from search. No rebuild or restart is needed.

A Markdown file omitted from `navigation.yml` remains directly accessible and searchable, but it will not appear in the Sidebar or Pager. Visiting a document also syncs its content into the search index.

# Project Notes

- [开发示例数据](docs/sample_data.md)
- [主题未读](docs/topic_unread.md)
- [主题引用](docs/topic_references.md)
- [通知与关注](docs/通知.md)
- [分页计数与公共条数](docs/topic_counters.md)
- [评论删除、撤回与长正文预览](docs/comment_removal.md)
- [用户事件与账户设置](docs/user_events.md)
- [国际化与时区](docs/i18n.md)
- [组件的 current_user](docs/component_context.md)
- [主题草稿](docs/主题草稿.md)
- [正文 HTML](docs/正文HTML.md)
- [用户名与提及](docs/用户名与提及.md)

# Contributing

1. Fork it (<https://github.com/zw963/website/fork>)
2. Create your feature branch (`git checkout -b my-new-feature`)
3. Commit your changes (`git commit -am 'Add some feature'`)
4. Push to the branch (`git push origin my-new-feature`)
5. Create a new Pull Request

# Contributors

- [Billy.Zheng](https://github.com/zw963) - creator and maintainer
