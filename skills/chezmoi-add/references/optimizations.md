# Optimizations to offer

Read this at the end of an add. Each entry starts with its **trigger**: what in the survey or the add makes it
relevant. Offer only entries whose trigger fired, best two or three, one line each with the reason. Apply none without
the user's yes, and never change their git remote, push settings, or encryption setup on your own.

## Safety

- **`add.secrets = "error"`**. Trigger: the config does not set `add.secrets`. `chezmoi add` then refuses a file its
  secret scanner flags instead of warning and adding it anyway:

  ```toml
  [add]
      secrets = "error"
  ```

- **Secret scan in the source repo.** Trigger: `gitleaks` or `trufflehog` is installed and the source repo has no
  pre-commit hook. A `gitleaks` pre-commit hook in the source dir catches a secret before it is committed, including
  edits made with `chezmoi edit` or by hand.

- **Private remote, cautious auto-push.** Trigger: `git.autoPush` is on, or the user asks for it. Confirm the remote is
  private; `autoPush` publishes every add immediately, including a mistake.

- **Config file mode.** Trigger: the survey shows the chezmoi config is more open than `0600` and has a `[data]`
  section. `chmod 600` it.

## Per-machine data

- **`.chezmoi.toml.tmpl` with `prompt*Once`.** Trigger: templates branch on `.chezmoi.hostname`, or the add needed a
  value that differs per machine (email, work/personal, headless). Move the choice into the config template so each
  machine answers once at `chezmoi init`:

  ```text
  {{- $email := promptStringOnce . "email" "Email address" -}}
  {{- $kind := promptChoiceOnce . "kind" "Machine kind" (list "personal" "work") -}}
  {{- $headless := promptBoolOnce . "headless" "Headless (no GUI)" -}}

  [data]
      email = {{ $email | quote }}
      work = {{ eq $kind "work" }}
      headless = {{ $headless }}
  ```

  Test it with `chezmoi execute-template --init --promptString "Email address=me@example.com" < .chezmoi.toml.tmpl`.

- **`.chezmoidata/` for shared data.** Trigger: several templates repeat the same lists or values (package lists, font
  names, color schemes). Put them in `.chezmoidata/<name>.yaml`; templates read them as `.<key>`.

- **`.chezmoitemplates/` for shared fragments.** Trigger: two managed files carry the same block (an alias set, a
  color theme, a shared SSH host block).

## Repo layout

- **`.chezmoiroot`.** Trigger: the source repo root holds a README, LICENSE, CI config, or docs that chezmoi has to
  ignore. A `.chezmoiroot` file containing `home` makes `home/` the source state, so repo files stay out of it (move
  `.chezmoi.*.tmpl` and the other special files into `home/` too).

- **Externals instead of vendored plugins.** Trigger: the add touched a plugin directory (oh-my-zsh, tmux `tpm`, vim
  or zsh plugins, a cloned theme). Declare it in `.chezmoiexternal.toml` rather than committing it:

  ```toml
  [".oh-my-zsh"]
      type = "archive"
      url = "https://github.com/ohmyzsh/ohmyzsh/archive/master.tar.gz"
      exact = true
      stripComponents = 1
      refreshPeriod = "168h"
  ```

  Pin a tag URL (no `refreshPeriod`) for reproducibility; turn off the plugin's own auto-update to avoid drift.
  Refresh with `chezmoi --refresh-externals apply`.

- **`exact_` for directories the user owns completely.** Trigger: a managed directory keeps collecting stale files the
  user deleted from the repo. Only on leaf directories; never on `~/.config` or `~`.

- **`.chezmoiremove`.** Trigger: the user renamed or retired a managed file and the old copy lingers on other
  machines. List the old target path; check with `chezmoi apply --dry-run --verbose` first.

## Scripts

- **Declarative packages.** Trigger: the add included a shell rc or tool config that assumes tools are installed, or
  the repo has a Brewfile or package list. Put the list in `.chezmoidata/packages.yaml` and install it from a
  `run_onchange_` script, which re-runs only when the rendered list changes:

  ```text
  {{- if eq .chezmoi.os "darwin" -}}
  #!/bin/bash
  brew bundle --file=/dev/stdin <<EOF
  {{ range .packages.darwin.brews -}}
  brew {{ . | quote }}
  {{ end -}}
  {{ range .packages.darwin.casks -}}
  cask {{ . | quote }}
  {{ end -}}
  EOF
  {{ end -}}
  ```

  (`.chezmoiscripts/run_onchange_install-packages.sh.tmpl`; an empty render skips the script on other OSes.)

- **Re-run on change with a hash.** Trigger: a managed file needs a reload or import after it changes (dconf, launchd
  plists, `fc-cache`, `bat cache --build`). Put `# hash: {{ include "dot_config/foo/bar" | sha256sum }}` in a
  `run_onchange_after_` script; editing the file changes the script, which re-runs it.

- Scripts must be idempotent and need a `#!` line. `run_once_` runs once per content hash; `run_onchange_` whenever
  the rendered content changes; `before_`/`after_` order them around file updates.

## Daily workflow

- **`edit.apply = true`** (or `chezmoi edit --apply`, `--watch`). Trigger: the user edits managed files via
  `chezmoi edit` and forgets to apply.

- **Drift handling.** Trigger: `chezmoi status` shows targets modified outside chezmoi. `chezmoi re-add` pulls plain
  files back into the source; for templates, `chezmoi merge <target>` opens a three-way merge; `chezmoi apply
  --interactive` asks per file.

- **`git.autoCommit = true`.** Trigger: the source repo has a pile of uncommitted changes. Each `add`/`edit` then
  commits itself; pair it with `git.commitMessageTemplate` if the user wants message control.

- **Better diffs.** Trigger: `delta` is installed: `diff.pager = "delta"`. On macOS with managed plists, a `textconv`
  entry makes binary plists diffable:

  ```toml
  [[textconv]]
      pattern = "**/*.plist"
      command = "plutil"
      args = ["-convert", "xml1", "-o", "-", "-"]
  ```

  `diff.exclude = ["scripts"]` hides script bodies from `chezmoi diff`.

- **Find what is not managed yet.** Trigger: the user wants to bring more of their setup in. `chezmoi unmanaged` in a
  directory (for example `~/.config`) lists candidates; `chezmoi managed` lists what is already in.

- **Health check.** Trigger: anything behaved unexpectedly. `chezmoi doctor` checks the setup; `chezmoi verify` exits
  non-zero when any target differs from the source state.

## New machines

- **One-line bootstrap.** Trigger: the user mentions setting up another machine. `sh -c "$(curl -fsLS
  get.chezmoi.io)" -- init --apply <github-user>` installs chezmoi, clones, and applies. On a machine that needs a
  password manager or the age identity first, add a `run_once_before_` script that checks for it and explains what to
  do.
- **`.chezmoiversion`.** Trigger: templates use a function or attribute added in a recent chezmoi release. A
  `.chezmoiversion` file holding the minimum version makes older installs fail clearly instead of mid-apply.
