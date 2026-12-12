#!/usr/bin/env bash
# Read-only survey of a chezmoi setup, for the chezmoi-add skill.
#
# Prints: the chezmoi version, source and config paths, the repo's established secret practice (encryption setting,
# encrypted_ files, password-manager template functions in use, transparent git encryption), the data keys templates
# can use (names only), the special files present, and which secret backends this machine has installed.
#
# It never prints a secret value: config lines are reduced to key names or section headers, and `chezmoi data` is
# reduced to its top-level key names. It changes nothing.
#
# Usage: survey.sh [TARGET_FILE...]   (each target is also checked for managed state and platform-specific location)

set -uo pipefail

section() { printf '\n== %s ==\n' "$1"; }
have() { command -v "$1" >/dev/null 2>&1; }

section "chezmoi"
if ! have chezmoi; then
  echo "chezmoi: NOT INSTALLED (stop and ask the user to install it: https://www.chezmoi.io/install/)"
  exit 0
fi
chezmoi --version
src="$(chezmoi source-path 2>/dev/null || true)"
echo "source dir: ${src:-<none: run 'chezmoi init' first>}"
if [[ -n "$src" && -d "$src" ]]; then
  worktree="$(git -C "$src" rev-parse --show-toplevel 2>/dev/null || true)"
  echo "git worktree: ${worktree:-<not a git repo>}"
  if [[ -n "$worktree" ]]; then
    echo "git remote(s):"
    git -C "$worktree" remote -v 2>/dev/null | awk '{print "  " $1 " " $2}' | sort -u
    echo "uncommitted changes: $(git -C "$worktree" status --porcelain 2>/dev/null | wc -l | tr -d ' ')"
  fi
fi

cfg=""
for ext in toml yaml json jsonc; do
  f="${XDG_CONFIG_HOME:-$HOME/.config}/chezmoi/chezmoi.$ext"
  [[ -f "$f" ]] && cfg="$f" && break
done
echo "config file: ${cfg:-<none>}"
if [[ -n "$cfg" ]]; then
  echo "config mode: $(stat -f '%Lp' "$cfg" 2>/dev/null || stat -c '%a' "$cfg" 2>/dev/null)"
  echo "config keys and sections (values omitted):"
  # TOML/YAML: print section headers and key names only, never values.
  grep -E '^[[:space:]]*(\[[^]]+\]|[A-Za-z0-9_.-]+[[:space:]]*[=:])' "$cfg" | sed -E 's/[[:space:]]*[=:].*$//; s/^/  /'
fi

section "Established secret practice"
if [[ -n "$cfg" ]]; then
  enc="$(grep -E '^[[:space:]]*encryption[[:space:]]*[=:]' "$cfg" | head -1 | sed -E 's/.*[=:][[:space:]]*//; s/["'\'']//g')"
  echo "encryption setting: ${enc:-<none>}"
  grep -qE 'add\.secrets|^[[:space:]]*secrets[[:space:]]*[=:]' "$cfg" && echo "add.secrets is configured"
  for pm in onepassword bitwarden keepassxc keeper doppler awsSecretsManager azureKeyVault secret pass gopass lastpass vault protonPass; do
    grep -qE "^[[:space:]]*\[$pm\]|^[[:space:]]*$pm:" "$cfg" && echo "config section for password manager: $pm"
  done
fi
if [[ -n "$src" && -d "$src" ]]; then
  n_enc="$(find "$src" -name 'encrypted_*' -not -path '*/.git/*' 2>/dev/null | wc -l | tr -d ' ')"
  echo "encrypted_ files in source: $n_enc"
  echo "secret template functions in use (occurrences, function):"
  funcs='onepassword|onepasswordRead|onepasswordDocument|onepasswordDetailsFields|onepasswordItemFields|bitwarden|bitwardenFields|bitwardenAttachment|bitwardenAttachmentByRef|bitwardenSecrets|rbw|rbwFields|keepassxc|keepassxcAttribute|keepassxcAttachment|keeper|keeperFindPassword|keeperDataFields|keyring|pass|passFields|passRaw|gopass|gopassRaw|lastpass|lastpassRaw|vault|doppler|dopplerProjectJson|dashlanePassword|dashlaneNote|protonPass|protonPassJSON|awsSecretsManager|awsSecretsManagerRaw|azureKeyVault|secret|secretJSON|passhole|ejsonDecrypt|ejsonDecryptWithKey'
  found="$(grep -rhoE '\{\{[^}]*\}\}' "$src" --exclude-dir=.git 2>/dev/null \
    | grep -owE "($funcs)" | sort | uniq -c | sort -rn)"
  echo "${found:-  <none>}"
  if [[ -f "$src/.gitattributes" ]] && grep -qE 'filter=(crypt|git-crypt)' "$src/.gitattributes"; then
    echo "transparent git encryption in .gitattributes: $(grep -oE 'filter=(crypt|git-crypt)' "$src/.gitattributes" | sort -u | tr '\n' ' ')"
  fi
  for doc in README.md AGENTS.md CLAUDE.md; do
    [[ -f "$src/$doc" ]] && grep -qiE 'secret|encrypt|password|1password|bitwarden|age|gpg' "$src/$doc" \
      && echo "$doc in source dir mentions secrets: read it"
  done
fi

section "Template data keys (names only)"
if have jq; then
  chezmoi data --format=json 2>/dev/null | jq -r 'del(.chezmoi) | keys[]' 2>/dev/null | sed 's/^/  /'
else
  echo "  <jq not installed: run 'chezmoi data' yourself and read only the key names>"
fi
echo "os/arch/hostname: $(chezmoi execute-template '{{ .chezmoi.os }}/{{ .chezmoi.arch }}/{{ .chezmoi.hostname }}' 2>/dev/null)"

section "Special files in source"
if [[ -n "$src" && -d "$src" ]]; then
  [[ -n "${worktree:-}" && -f "$worktree/.chezmoiroot" ]] && echo ".chezmoiroot -> $(cat "$worktree/.chezmoiroot")"
  for f in "$src"/.chezmoi*; do
    [[ -e "$f" ]] && echo "  $(basename "$f")$([[ -d "$f" ]] && echo /)"
  done
  ls "$src"/.chezmoiscripts >/dev/null 2>&1 && echo "  .chezmoiscripts/ present"
fi

section "Secret backends installed on this machine"
for bin in op bw bws rbw pass gopass keepassxc-cli keeper lpass vault doppler pass-cli ph dcli aws az age rage gpg git-crypt transcrypt sops gitleaks trufflehog; do
  have "$bin" && echo "  $bin: $(command -v "$bin")"
done
case "$(uname -s)" in
  Darwin) echo "  keyring: macOS Keychain (always available via chezmoi's keyring function)" ;;
  Linux) have secret-tool && echo "  keyring: Secret Service (secret-tool found)" ;;
esac
if have op; then
  if op account list >/dev/null 2>&1; then echo "  op: has a configured account"; else echo "  op: no account configured"; fi
fi
if have bw && have jq; then
  echo "  bw status: $(bw status 2>/dev/null | jq -r .status)"
fi

if [[ $# -gt 0 ]]; then
  section "Targets"
  for t in "$@"; do
    echo "-- $t"
    [[ -e "$t" ]] || { echo "  does not exist"; continue; }
    if sp="$(chezmoi source-path "$t" 2>/dev/null)"; then
      echo "  ALREADY MANAGED: $sp"
    else
      echo "  not managed"
    fi
    case "$t" in
      "$HOME/Library/"*) echo "  platform-specific location: macOS (~/Library)" ;;
      "$HOME/AppData/"*) echo "  platform-specific location: Windows (AppData)" ;;
      "$HOME/.config/"*) [[ "$(uname -s)" == Darwin ]] && echo "  note: ~/.config on macOS; on Linux the app may use the same path" ;;
    esac
    [[ -f "$t" ]] && echo "  mode: $(stat -f '%Lp' "$t" 2>/dev/null || stat -c '%a' "$t" 2>/dev/null)"
  done
fi
