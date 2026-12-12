---
name: chezmoi-add
description: Add files to a chezmoi dotfiles repo the right way, turning machine-specific paths and platform-specific locations into templates and keeping secrets out of the repo through the user's established secret store. Use when the user wants to add, track, manage, or sync a dotfile or config file with chezmoi, put a file "in my dotfiles", or make a config work across their machines.
compatibility: Requires chezmoi and git. Template and secret examples assume a POSIX shell; Windows targets are covered by the templating reference.
---

# Add files to chezmoi

The job is a **faithful add**: each file lands in the chezmoi source state so that `chezmoi apply` on _this_ machine
reproduces it byte for byte, on the user's _other_ machines produces the right variant, and the git repo holds no
secret. Three properties decide every file's shape: whether it carries a **secret**, whether its content is
**machine-specific** (paths, usernames, hostnames, arch, tool prefixes), and whether its **location** is
platform-specific.

## Redact

Never print, echo, or quote a secret value: write `<REDACTED>` in its place when showing file content, diffs, or command
output. Never pass a secret as a command-line argument (it lands in shell history and `ps`); use the backend's own
prompt instead (for example `chezmoi secret keyring set`, `op item create` interactively).

## Workflow

### 1. Survey

Run the bundled read-only survey with the files to add (`<skill-dir>` is this skill's directory):

```bash
bash <skill-dir>/scripts/survey.sh ~/.gitconfig ~/.config/foo/config.toml
```

It reports the source dir and git remote, the config file's keys (no values), the repo's **established secret
practice** (`encryption` setting, `encrypted_` files, password-manager functions already used in templates, git-crypt /
transcrypt), data keys available to templates, special files (`.chezmoiignore`, `.chezmoitemplates/`, ...), the secret
backends installed on this machine, and for each target whether it is already managed.

Stop and tell the user if chezmoi is missing or has no source dir (`chezmoi init` is theirs to run). If a target is
**already managed**, this is an update, not an add: edit its source file (`chezmoi source-path <target>`) or, for a
non-template file, `chezmoi re-add <target>`. `chezmoi add` on a managed template replaces the template with the
rendered file and loses its logic.

Done when you know the established secret practice (or that none exists) and the managed state of every target.

### 2. Classify each file

Read every file in full, then record for each one:

1. **Secrets.** Look for private keys (`BEGIN ... PRIVATE KEY`), tokens and API keys (`ghp_`, `gho_`, `github_pat_`,
   `xox[bp]-`, `sk-`, `AKIA`, `glpat-`, JWTs), `password`/`passwd`/`secret`/`token`/`api_key`/`auth`/`_authToken`/
   `Authorization` values, credentials embedded in URLs (`https://user:pass@`), and cookie or session values. If
   `gitleaks` or `trufflehog` is installed, run it on the file too. A value that _names_ a secret (an `op://` reference,
   an env var name) is not one.
2. **Machine-specific content.** Absolute home paths (`/Users/<name>`, `/home/<name>`, `C:\Users\<name>`), the
   username, the hostname, arch-dependent prefixes (`/opt/homebrew` vs `/usr/local` vs `/home/linuxbrew/.linuxbrew`),
   OS-only settings (macOS `UseKeychain`, Linux-only fonts or paths), work-vs-personal identities (email, signing key).
3. **Platform-specific location.** The target path itself differs per OS: `~/Library/Application Support/...` and
   `~/Library/Preferences/...` (macOS), `~/.config/...` (Linux, sometimes macOS), `AppData/Roaming/...` (Windows).
   Find out where the same app keeps the file on the user's other platforms; ask which platforms they run if the survey
   and the conversation do not say.
4. **Ownership.** Does the app rewrite this file itself (GUI settings, files with timestamps or window state, plists)?
   Is it state or cache rather than config (histories, lock files, `*.db`, caches, session files)?

**Known secret carriers**: treat these as containing secrets until you have read them and proven otherwise:
`~/.ssh/id_*` (not `*.pub`), `~/.netrc`, `~/.git-credentials`, `~/.npmrc`, `~/.pypirc`, `~/.docker/config.json`,
`~/.aws/credentials`, `~/.kube/config`, `~/.config/gh/hosts.yml`, `~/.config/rclone/rclone.conf`, `~/.gnupg/`, any
`*.env` or `.env*`, and shell rc files that `export` a `*_TOKEN`/`*_KEY`.

Done when every file has a recorded answer to all four questions.

### 3. Choose the shape

Pick the shape per file from its classification; a file can need several rows at once (a template that is also
`private_` and pulls a secret from a password manager).

| Finding                                       | Shape                                                                                                               |
| --------------------------------------------- | ------------------------------------------------------------------------------------------------------------------- |
| Nothing machine-specific, no secret           | Plain file: `chezmoi add <target>`                                                                                  |
| Machine-specific content                      | Template (`.tmpl`) using `.chezmoi.*` variables or data keys                                                        |
| Same content, different location per OS       | Shared template in `.chezmoitemplates/`, one thin target per OS, `.chezmoiignore` per OS                            |
| Completely different file per OS              | One `.tmpl` target that branches on `.chezmoi.os` and `include`s per-OS variants                                     |
| App rewrites the file; you own only some keys | `modify_` template that edits keys in the live file                                                                 |
| Seed once, then the app owns it               | `create_` prefix                                                                                                    |
| Mode 0600/0700 or holds secret references     | `private_` (`chezmoi add` keeps existing permissions automatically; `chattr +private` otherwise)                    |
| Executable                                    | `executable_` (also set by `chezmoi add` from the current mode)                                                     |
| Secret values inside config                   | Template whose secret values come from the chosen backend (step 4)                                                  |
| Whole file is a secret (key, cert, keystore)  | `encrypted_` via the repo's encryption, or a password-manager document/attachment function (step 4)                 |
| State, cache, or history                      | Do not add. Offer a `.chezmoiignore` entry if it lives inside a managed directory                                    |

Read [references/templating.md](references/templating.md) before writing any template, `.chezmoiignore` entry, or
`modify_` file: it has the variable list, the per-OS location pattern, path idioms, and the escaping rules.

Prefer no template when the consuming program already expands `~`, `$HOME`, or env vars: rewriting
`/Users/alice/bin` as `~/bin` (when the app supports it) is simpler than `{{ .chezmoi.homeDir }}/bin`. Prefer a
semantic data key (`.work`, `.headless`, `.email`) set once per machine over hostname lists scattered across
templates.

### 4. Handle secrets

Skip this step when no file carries a secret.

1. **Established practice exists** (the survey found an `encryption` setting, `encrypted_` files, or a password-manager
   function in use): use it, matching how existing templates call it. Tell the user which practice you followed.
2. **No established practice**: stop and ask. Present only the options whose tools the survey found on this machine,
   plus the always-available ones (macOS Keychain or Secret Service via `keyring`, chezmoi's built-in `age`, and
   splitting the secret into an unmanaged local file), with one specific recommendation and the reason it fits this
   user. Read [references/secrets.md](references/secrets.md) for each backend's template function, setup, trade-offs,
   and the recommendation rules.
3. Until the user chooses, add only the files that carry no secret. Never commit a secret "for now".

After the user chooses, store each secret in the backend through its own interactive prompt (or have the user do it),
reference it from the template, and offer to set `add.secrets = "error"` in the chezmoi config so future adds fail
loudly.

Done when every secret value lives outside the source repo (or only as `encrypted_` ciphertext) and every template
references it.

### 5. Add

- Plain files: `chezmoi add --secrets=error <target>`.
- Templates: `chezmoi add --template --secrets=error <target>`, then edit the source file
  (`chezmoi source-path <target>`) to replace the machine-specific and secret values. To add a secret-bearing file,
  write its source `.tmpl` directly instead, so the plaintext never touches the source dir.
- Avoid `--autotemplate`: it substitutes every occurrence of each data value greedily (an email that also appears in a
  URL, a username that is also a directory name) and needs a line-by-line review anyway.
- Encrypted files: `chezmoi add --encrypt <target>` (requires the `encryption` config).
- Directories: add files individually, or `chezmoi add <dir>` after excluding state and caches. Use `--exact` only on
  a leaf directory the user wants pruned, never on `~/.config` or another shared parent: chezmoi then deletes every
  unmanaged sibling on apply.
- Hand-written source files use the attribute order from the docs, prefix first:
  `encrypted_`, `private_`, `readonly_`, `empty_`, `executable_`, `dot_` for files; `create_` or `modify_` lead when
  present; `.tmpl` is the one suffix.

### 6. Verify

For every target:

1. `chezmoi diff <target>` prints nothing: the source renders to exactly the file on disk. A non-empty diff means the
   template is wrong for this machine; fix it, never "fix" the live file.
2. For templates, `chezmoi cat <target>` renders cleanly. chezmoi cannot render as another OS, so for each other
   platform you claim to support, substitute the variable in a copy and render that:
   `sed 's/\.chezmoi\.os/"linux"/g' "$(chezmoi source-path <target>)" | chezmoi execute-template` (same for
   `.chezmoi.arch` or a data key; redact secrets in what you show). Shared templates reached through `template` still
   see the real OS, so check their branches by eye and say so.
3. `chezmoi ignored` lists each per-OS target that belongs on another platform, and not the one for this platform.
4. The source repo's pending change holds no secret: run `git -C "$(chezmoi source-path)" diff` and `git status`, read
   the new files, and run `gitleaks` / `trufflehog` on the source dir when installed.

Done when all four hold for every file. Commit only if the user asked, or if `git.autoCommit` is already on; push only
if the user asked.

### 7. Recommend

Read [references/optimizations.md](references/optimizations.md) and match its triggers against what the survey and
this add revealed. Offer the two or three that fit best, each in one line with the reason; apply none without the
user's yes.

## Gotchas

- `.chezmoiignore` lists **target** paths (`.config/foo/config.toml`), not source names (`dot_config/...`), and is
  itself a template. Its idiom is "ignore where it does not belong": `{{ if ne .chezmoi.os "darwin" }}`.
- `{{ template "name" . }}` needs the trailing `.`; without it the shared template sees no data and `.chezmoi.os` is
  empty.
- A template that renders to empty or whitespace **deletes** the target on apply unless the source has `empty_`.
- `output`, `lookPath`, and `stat` run on every `apply`, `diff`, and `status`, and the result varies by machine. Use
  them for detection only, keep the commands fast, and never call a password-manager CLI through `output` when chezmoi
  has a function for it.
- A file that already contains `{{` (Go, Helm, Jinja, Handlebars configs) breaks as a template: change the delimiters
  with a first-line `chezmoi:template:left-delimiter=` directive or escape each one as `{{ "{{" }}`. See the templating
  reference.
- `chezmoi re-add` skips templates by design; `chezmoi add` overwrites them. Edit templates in the source dir.
- `chezmoi edit` and `chezmoi add` change only the source state; nothing reaches other machines until it is committed,
  pushed, and `chezmoi update` runs there.
