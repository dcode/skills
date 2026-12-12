# Templating machine-specific files

Read this before writing a template, a `.chezmoiignore` entry, or a `modify_` file. chezmoi templates are Go
`text/template` with the sprig functions; a source file is a template when its name ends in `.tmpl` or it lives in
`.chezmoitemplates/`.

## Variables

Run `chezmoi data` to see every value on this machine (it can include secrets from `[data]`: read, do not paste).

| Variable                                 | Value                                                                                           |
| ---------------------------------------- | ----------------------------------------------------------------------------------------------- |
| `.chezmoi.os`                            | `darwin`, `linux`, `windows`, `freebsd`, ...                                                    |
| `.chezmoi.arch`                          | `amd64`, `arm64`, ...                                                                           |
| `.chezmoi.hostname`                      | hostname up to the first dot (`.chezmoi.fqdnHostname` for all of it)                           |
| `.chezmoi.homeDir`                       | home directory, forward slashes even on Windows (`.chezmoi.rawHomeDir` keeps backslashes)       |
| `.chezmoi.username`, `.chezmoi.group`    | current user and group                                                                          |
| `.chezmoi.osRelease`                     | Linux only: `/etc/os-release` fields, e.g. `.chezmoi.osRelease.id` (`ubuntu`, `fedora`)         |
| `.chezmoi.kernel`                        | Linux only: `/proc/sys/kernel`; WSL shows `microsoft` in `.chezmoi.kernel.osrelease`            |
| `.chezmoi.sourceDir`, `.chezmoi.targetFile` | source dir; absolute target path of the file being rendered                                  |
| `.<key>`                                 | user data: `.chezmoidata.*` files in the source, then `[data]` in the config (config wins)     |

Guard Linux-only variables with `{{ if eq .chezmoi.os "linux" }}`: on macOS they are absent, and a missing key is an
error by default.

Functions worth knowing: `joinPath` (variadic, OS separator), `lookPath "bin"` (path or empty), `stat "path"` (false
if absent), `output "cmd" "arg"` (stdout; runs on every apply), `include "file"` (raw contents, path relative to the
source dir), `includeTemplate "file" .`, `template "name" .`, `quote`, `trim`, `default`, `fromJson`, `toPrettyJson`,
`setValueAtPath`.

## Machine-specific content: idioms

Each block shows the line as found, then as a template.

Home directory:

```text
path = /Users/alice/code/scripts
path = {{ .chezmoi.homeDir }}/code/scripts
```

Homebrew prefix (differs by OS and arch). Detect, do not hard-code:

```text
{{- $brew := "" -}}
{{- if eq .chezmoi.os "darwin" -}}
{{-   $brew = ternary "/opt/homebrew" "/usr/local" (eq .chezmoi.arch "arm64") -}}
{{- else if stat "/home/linuxbrew/.linuxbrew" -}}
{{-   $brew = "/home/linuxbrew/.linuxbrew" -}}
{{- end }}
{{- if $brew }}
eval "$({{ $brew }}/bin/brew shellenv)"
{{- end }}
```

OS-only settings:

```text
Host *
  AddKeysToAgent yes
{{- if eq .chezmoi.os "darwin" }}
  UseKeychain yes
{{- end }}
```

Work vs personal identity. Prefer a data key set once per machine (see `promptChoiceOnce` in the optimizations
reference) to hostname lists:

```text
[user]
  email = {{ .email | quote }}
{{- if .work }}
  signingkey = {{ .work_signing_key }}
{{- end }}
```

Optional tool present:

```text
{{- if lookPath "delta" }}
[core]
  pager = delta
{{- end }}
```

Whitespace: `{{-` and `-}}` trim the newline beside them. After rendering, `chezmoi diff <target>` must be empty; a
diff of one blank line is almost always a missing or extra `-`.

## Same file, different location per OS

Use when the content is shared but the app reads it from a different path on each OS. Example, VS Code user settings:

| OS      | Target                                                     |
| ------- | ---------------------------------------------------------- |
| macOS   | `~/Library/Application Support/Code/User/settings.json`    |
| Linux   | `~/.config/Code/User/settings.json`                        |
| Windows | `~/AppData/Roaming/Code/User/settings.json`                |

1. Shared content, templated only where the content itself varies:
   `.chezmoitemplates/vscode-settings.json`

2. One thin source file per OS, each holding only `{{- template "vscode-settings.json" . -}}`:
   - `private_Library/private_Application Support/Code/User/settings.json.tmpl`
   - `dot_config/Code/User/settings.json.tmpl`
   - `AppData/Roaming/Code/User/settings.json.tmpl`

   Match each directory's attributes to what `chezmoi add` would produce on that OS (`~/Library` is `0700` on macOS,
   hence `private_`); when in doubt, `chezmoi add` the real file on this OS and then move its content into
   `.chezmoitemplates/`.

3. `.chezmoiignore`, so each target exists only where it belongs:

   ```text
   {{ if ne .chezmoi.os "darwin" }}
   Library/Application Support/Code/User/settings.json
   {{ end }}
   {{ if ne .chezmoi.os "linux" }}
   .config/Code/User/settings.json
   {{ end }}
   {{ if ne .chezmoi.os "windows" }}
   AppData/Roaming/Code/User/settings.json
   {{ end }}
   ```

The trailing `.` in `template "name" .` passes the data; without it the shared template sees nothing.

## Completely different file per OS

Keep the variants as raw files whose names start with `.` (chezmoi does not treat those as targets) and pick one:

```text
{{- if eq .chezmoi.os "darwin" -}}
{{-   include ".bashrc_darwin" -}}
{{- else if eq .chezmoi.os "linux" -}}
{{-   include ".bashrc_linux" -}}
{{- end -}}
```

If the variants need templating themselves, put them in `.chezmoitemplates/` and use `template "bashrc_darwin" .`.

## `.chezmoiignore` rules

- Patterns match **target** paths relative to the destination (`.config/foo`, not `dot_config/foo`), with doublestar
  globs: `*.txt` (top level only), `*/*.txt` (one level down), `dir/` (the directory), `dir/**` (its contents).
- `!pattern` negates; an exclude beats an include.
- `#` starts a comment (mid-line only after whitespace).
- It is always a template, with or without `.tmpl`. A `.chezmoiignore` in a source subdirectory applies only there.
- Check the result with `chezmoi ignored`.

## Files the app rewrites: `modify_`

When the app also writes the file (GUI settings, JSON with window state), manage only your keys. A `modify_` source
file containing `chezmoi:modify-template` is a template that receives the current target as `.chezmoi.stdin`; the
marker lines are removed. It takes no `.tmpl` suffix.

`modify_dot_config/app/private_settings.json`:

```text
{{- /* chezmoi:modify-template */ -}}
{{ .chezmoi.stdin | default "{}" | fromJson
   | setValueAtPath "editor.fontSize" 14
   | setValueAtPath "telemetry.enabled" false
   | toPrettyJson }}
```

The `default "{}"` covers a target that does not exist yet (stdin is empty). For JSON with comments (VS Code), use
`fromJsonc` instead of `fromJson`, or the `*ValueAtPathJsonc` functions, which keep the comments. Key order and
formatting follow `toPrettyJson`, so the first apply may reformat the file: say so to the user.

## Seed once: `create_`

`create_dot_config/app/config.toml` writes the file only when it is absent and never touches it again. Use it for
defaults the user then edits in place, where drift is expected and fine.

## Files that already contain `{{`

Go, Helm, Jinja, Handlebars, and some prompt themes use `{{` themselves. Either escape each occurrence as
`{{ "{{" }}` / `{{ "}}" }}`, or change the delimiters for the file with a directive line, which chezmoi removes from
the output:

```text
# chezmoi:template:left-delimiter="[[" right-delimiter="]]"
email = [[ .email | quote ]]
```

Other directives on the same pattern: `missing-key=zero` (missing data renders empty instead of failing),
`line-endings=crlf`, `encoding=utf-16-le`.
