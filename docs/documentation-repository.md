# Documentation Repository

Manage documentation in a separate public Git repository, with its own commits and releases independent of Website. Use [crystal-china/docs](https://github.com/crystal-china/docs) as a reference.

## Minimal Structure

The repository root maps directly to Website's `public/markdowns`. Do not add another nested `markdowns` directory:

```text
docs-repository/
  navigation.yml
  index.md
```

`navigation.yml`:

```yaml
- path: /docs/index
  title: Documentation
```

`index.md`:

```markdown
---
title: Documentation
subtitle: Start here
---

Welcome to the documentation.
```

Commit both files and push them to the repository's default branch. This is a minimal working example.

## Clone From the Website

1. Visit `/docs/index` and sign in as the super administrator.
2. Enter a public HTTP(S) Git clone URL, such as `https://github.com/crystal-china/docs.git`.
3. Click **Save and clone** to save the URL and clone the entire repository into `public/markdowns`.

The site's default repository is shown when no URL has been configured. Explicitly clearing and saving the address does not restore the default or start a clone.

If cloning fails, an error is shown and the saved URL is retained. Nonempty directories are not overwritten or deleted, and existing repositories are not cloned again. If required files are missing, add and push them to the remote repository, then an administrator can click **Sync docs** on the setup page. The normal documentation sidebar uses the same sync button.

Sync uses the remote and branch established during cloning. After fetching updates, it resets the local branch and tracked files to match the upstream. Local commits and changes to tracked files are discarded without merging; untracked files are not removed. Changing the repository URL in site settings does not change an existing repository's remote.

For container deployments, documentation and `.git` are stored in Website's public named volume and survive Web restarts. Documentation does not need to be compiled into the application.

## Add Pages

For example, add `guide.md` at the repository root to make it available at `/docs/guide`. Add an entry to `navigation.yml` to include it in the sidebar and previous/next page navigation:

```yaml
- path: /docs/index
  title: Documentation
- path: /docs/guide
  title: User guide
```

Subdirectories are supported: `install/linux.md` maps to `/docs/install/linux`. Navigation titles and subtitles take precedence over the Markdown YAML front matter. Files not listed in navigation remain directly accessible.

You can also place these files in `public/markdowns` manually without cloning a Git repository. The website does not automatically generate or overwrite them.
