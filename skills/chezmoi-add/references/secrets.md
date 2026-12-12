# Secret backends for chezmoi

Read this when a file carries a secret and the repo has no established secret practice. The goal is a choice the user
makes once and every later add follows.

## How to present the choice

Offer only backends the survey found installed (or that need nothing installed), as a short list: one line each with
what it is, what the template looks like, and its main cost. Put the recommendation first with one sentence on why it
fits _this_ user, then ask. Name the backend's sign-in or unlock step, since `chezmoi apply` will need it on every
machine.

## Recommendation rules

Apply in order; the first that matches is the recommendation.

1. **The user already keeps passwords in a manager whose CLI is installed** (signed-in `op`, unlocked or logged-in
   `bw`/`rbw`, a populated `pass`/`gopass` store, a configured `keepassxc` database): use that manager's template
   functions. Secrets sync through a vault the user already trusts and rotates in one place, and the repo never
   holds them, not even as ciphertext. Cost: every machine needs the CLI and an unlock before `apply`.
2. **The secret is a whole file** (SSH key, TLS cert, keystore) **and no manager is in use**: chezmoi's `age`
   encryption, which works without installing `age` (the built-in implementation lacks passphrase and SSH-key
   identities). Cost: the age identity must reach each machine out of band, and the ciphertext stays in git history
   forever, so a leaked identity means rotating every secret it protected.
3. **A few single values, one or two machines, no manager in use**: `keyring` (macOS Keychain, Secret Service on
   Linux, Windows Credential Manager). Nothing to install. Cost: set each value by hand on every machine.
4. **The app supports an include or local override file**: keep the secret in an unmanaged local file the managed
   config includes. Nothing to install, nothing for chezmoi to fetch. Cost: the local file is not synced or backed up.

When rule 1 matches but the user stores _files_ (not values), the manager's document or attachment function
(`onepasswordDocument`, `bitwardenAttachment`, `keepassxcAttachment`) still beats encryption.

Discourage, and say why if the user proposes them: plaintext secrets in the chezmoi config `[data]` (unencrypted on
disk; acceptable only with mode `0600` and the user's explicit choice), `gpg` symmetric encryption with a passphrase
stored in the config (the docs flag the plaintext risk), and `output "some-cli" ...` where a native function exists.

## Backends

`Bin` is what the survey looks for. Template snippets use placeholder names in `$CAPS`.

### Password managers

| Backend                   | Bin             | Template                                                                                     | Setup and notes                                                                                                                                                                                   |
| ------------------------- | --------------- | -------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1Password                 | `op`            | `{{ onepasswordRead "op://$VAULT/$ITEM/$FIELD" }}`; files: `{{ onepasswordDocument "$ID" }}` | `op account add`, then biometric unlock or `eval $(op signin)`. Config `[onepassword] mode = "service"` (needs `OP_SERVICE_ACCOUNT_TOKEN`) or `"connect"` for headless machines; `prompt = false` to fail instead of prompting. |
| Bitwarden                 | `bw`            | `{{ (bitwarden "item" "$NAME").login.password }}`; `{{ (bitwardenFields "item" "$NAME").$FIELD.value }}`; files: `{{ bitwardenAttachment "$FILE" "$ITEM_ID" }}` | `bw login`, `bw unlock`; config `[bitwarden] unlock = "auto"` lets chezmoi unlock when `BW_SESSION` is unset.                                                        |
| Bitwarden Secrets Manager | `bws`           | `{{ (bitwardenSecrets "$SECRET_ID" .accessToken).value }}`                                   | Machine-account token in `BWS_ACCESS_TOKEN` (keep it out of the repo).                                                                                                                            |
| rbw (Bitwarden)           | `rbw`           | `{{ rbw "$NAME" }}`; `{{ (rbwFields "$NAME").$FIELD.value }}`                                | `rbw` agent unlocks once per session.                                                                                                                                                             |
| pass                      | `pass`          | `{{ pass "$PATH" }}` (first line of `pass show`)                                             | GPG-backed store, usually git-synced itself.                                                                                                                                                      |
| gopass                    | `gopass`        | `{{ gopass "$PATH" }}`                                                                       | As pass.                                                                                                                                                                                          |
| KeePassXC                 | `keepassxc-cli` | `{{ (keepassxc "$ENTRY").Password }}`; `{{ keepassxcAttribute "$ENTRY" "$ATTR" }}`           | Config `[keepassxc] database = "~/path/db.kdbx"`; `mode = "open"` for YubiKey setups. Prompts for the DB password unless `prompt = false`.                                                        |
| Keeper                    | `keeper`        | `{{ keeperFindPassword "$PATH" }}`                                                           | Commander CLI with a persistent login; `[keeper] args = [...]`.                                                                                                                                   |
| LastPass                  | `lpass`         | `{{ (index (lastpass "$NAME") 0).password }}`                                                | `lpass login $USER`.                                                                                                                                                                              |
| Proton Pass               | `pass-cli`      | `{{ protonPass "pass://$SHARE/$ITEM/$FIELD" }}`                                              | `pass-cli login`.                                                                                                                                                                                 |
| Dashlane                  | `dcli`          | `{{ (index (dashlanePassword "$FILTER") 0).password }}`; `{{ dashlaneNote "$FILTER" }}`      |                                                                                                                                                                                                   |
| Doppler                   | `doppler`       | `{{ doppler "$SECRET" "$PROJECT" "$CONFIG" }}`                                               | `doppler login`; `[doppler] project`, `config` set defaults.                                                                                                                                      |
| HashiCorp Vault           | `vault`         | `{{ (vault "$PATH").data.data.$KEY }}`                                                       | Needs `VAULT_ADDR` and a valid `VAULT_TOKEN` at apply time. Better for team/infra secrets than personal ones.                                                                                     |
| AWS Secrets Manager       | `aws` config    | `{{ (awsSecretsManager "$NAME").$KEY }}`; `{{ awsSecretsManagerRaw "$NAME" }}`               | Uses the AWS SDK credential chain; `[awsSecretsManager] profile`, `region`.                                                                                                                       |
| Azure Key Vault           | `az`            | `{{ azureKeyVault "$NAME" "$VAULT" }}`                                                       | `az login`; needs the Key Vault Secrets User role; `[azureKeyVault] defaultVault`.                                                                                                                |
| Any other CLI             | (yours)         | `{{ secret "$ARGS" }}`, `{{ (secretJSON "$ARGS").$KEY }}`                                    | Config `[secret] command = "$BIN"`. Covers tools like `sops` (`command = "sops"`, `secret "-d" "--extract" ...`) that have no native function.                                                   |

### OS keyring (always available)

`{{ keyring "$SERVICE" "$USER" }}`, for example `token = {{ keyring "github" .github.user | quote }}`. Backed by macOS
Keychain, Secret Service (GNOME Keyring / KWallet, needs a running D-Bus session) on Linux, and Windows Credential
Manager. Store a value with `chezmoi secret keyring set --service=$SERVICE --user=$USER`; leave out `--value` so the
secret does not land in argv or shell history (have the user run it if it needs a TTY). Not synced between machines.
Not available in the official FreeBSD binaries.

### Encryption (ciphertext lives in the repo)

| Method      | Bin                     | Config                                                                                     | Notes                                                                                                                        |
| ----------- | ----------------------- | ------------------------------------------------------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------- |
| age         | built in; `age` optional | `encryption = "age"` (top level, before tables); `[age] identity = "~/.config/chezmoi/key.txt"`, `recipient = "age1..."` | Generate with `chezmoi age-keygen --output=~/.config/chezmoi/key.txt`. Multiple machines: `identities`/`recipients` lists. |
| rage        | `rage`                  | as age, plus `[age] command = "rage"`                                                      |                                                                                                                              |
| gpg         | `gpg`                   | `encryption = "gpg"`; `[gpg] recipient = "$KEY_ID"`                                        | Good fit when the user already has a GPG key on a hardware token; `symmetric = true` exists but prompts every time.          |
| transcrypt  | `transcrypt`            | `encryption = "transparent"`; `.gitattributes`: `encrypted_* filter=crypt diff=crypt merge=crypt` | Encryption happens in git filters; the working tree is plaintext.                                                     |
| git-crypt   | `git-crypt`             | `encryption = "transparent"` with git-crypt's own `.gitattributes`                         | As transcrypt. Plaintext on disk in the source dir; make sure the filter is active before the first commit.                  |

Add files with `chezmoi add --encrypt <target>`; `chezmoi edit` decrypts and re-encrypts transparently.

**Bootstrapping the age identity** is the part users forget: the identity must exist before the first `apply` on a
new machine. The chezmoi encryption FAQ's answer is to commit the identity encrypted with a passphrase:

1. In the source dir: `chezmoi age-keygen | chezmoi age encrypt --passphrase --output=key.txt.age`, and add
   `key.txt.age` to `.chezmoiignore`. Put the printed public key in `[age] recipient`.

2. Add `run_onchange_before_decrypt-private-key.sh.tmpl`:

   ```bash
   #!/bin/sh
   if [ ! -f "${HOME}/.config/chezmoi/key.txt" ]; then
     mkdir -p "${HOME}/.config/chezmoi"
     chezmoi age decrypt --output "${HOME}/.config/chezmoi/key.txt" --passphrase "{{ .chezmoi.sourceDir }}/key.txt.age"
     chmod 600 "${HOME}/.config/chezmoi/key.txt"
   fi
   ```

3. `chezmoi init --apply` on a new machine then asks for the passphrase once.

The alternative is fetching the identity from the password manager in a `run_once_before_` script. Never commit the
identity in plaintext.

## Splitting a secret into an unmanaged local file

Many configs can include another file; manage the main file and keep the secret in a local one chezmoi never sees:

- git: `[include] path = ~/.gitconfig.local`
- zsh/bash: `[[ -r ~/.zshrc.local ]] && source ~/.zshrc.local`
- SSH: `Include ~/.ssh/config.local` (at the top of `~/.ssh/config`)
- npm: per-project `.npmrc` or `NPM_TOKEN` in the environment with `//registry.npmjs.org/:_authToken=${NPM_TOKEN}`

Add the local file's target path to `.chezmoiignore` if it sits inside a managed directory, so `chezmoi unmanaged` and
`exact_` directories leave it alone.
