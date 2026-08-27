# Passbar

Search your [`pass`](https://www.passwordstore.org/) store from an Omarchy
overlay and copy a password to the clipboard. Type a few characters, hit
`Enter`, paste.

![the Passbar overlay](preview.png)

## How it works

The overlay is a picker, not a password manager. It lists entry *names* by
walking `~/.password-store` for `.gpg` files — no decryption, no gpg-agent round
trip, so opening it is instant and never prompts.

Copying shells out to:

```
pass show -c <entry>
```

`pass` decrypts, pipes the first line straight into `wl-copy`, and clears the
selection after 45 seconds (`PASSWORD_STORE_CLIP_TIME`). The password goes from
gpg to the clipboard without passing through the Omarchy shell process, so it
never lands in shell memory, a QML property, or a log line. The overlay only
ever learns the entry's *name* and whether the copy succeeded.

## Install

```bash
omarchy plugin add https://github.com/epicbagel/passbar.git --enable
omarchy restart shell
```

Then put the key icon on the bar:

```bash
omarchy-shell shell putBarWidget io.github.epicbagel.passbar '{"section":"right"}'
```

If that leaves the bar unchanged — some third-party bar plugins manage their own
layout — add it to the `right` list in `~/.config/omarchy/shell.json` by hand:

```json
{ "id": "io.github.epicbagel.passbar" }
```

## Opening it

- **Bar icon** — click the key in the bar.
- **App search** — open the Omarchy menu and type `pass`. The plugin writes
  `~/.local/share/applications/passbar.desktop` on shell start, which is what
  puts it in the launcher's index; `omarchy plugin add` only copies the plugin
  folder, which no launcher searches.
- **Keybinding** — optional, add to `~/.config/hypr/bindings.lua`:

  ```lua
  o.bind("SUPER + ALT + P", "Passwords", "omarchy-shell shell toggle io.github.epicbagel.passbar")
  ```

## Keys

| Key | Does |
| --- | --- |
| any character | filter |
| `↑` `↓` / `Ctrl+P` `Ctrl+N` | move the cursor |
| `PgUp` `PgDn` `Home` `End` | jump |
| `Enter` | copy the password, close, notify |
| `Backspace` / `Ctrl+Backspace` / `Ctrl+U` | delete a character / word / all |
| `Esc` | clear the filter, or close if it's already empty |

Matching is by prefix, then substring, then subsequence — so `ghb` finds
`github.com`. A name match always beats a folder match, and entries you copied
recently break ties.

## What it writes

| Path | Why |
| --- | --- |
| `~/.local/state/passbar/recents.json` | the last 20 entries copied, to bias ranking. Entry names only — never passwords. |
| `~/.local/share/applications/passbar.desktop` | launcher integration. Written on shell start **only if it is absent** — edit it and your version stands, since the plugin will not overwrite it. To pick up a changed entry after an upgrade, delete it and restart the shell. |

`omarchy plugin remove io.github.epicbagel.passbar` leaves both behind — delete
them by hand if you want them gone.

## Requirements

`pass`, `gpg`, `wl-copy` (wl-clipboard), and `notify-send` (libnotify). A
hardware-backed GPG key works fine — the overlay closes before decryption
starts, so pinentry and the touch prompt aren't fighting an overlay holding
exclusive keyboard focus.

## Hacking

`list.sh` and `copy.sh` are the whole shell surface and both run standalone:

```bash
./list.sh | head
./copy.sh github.com/you
```

`PassSearch.js` is pure JavaScript with a CommonJS export, so ranking is
testable without launching a shell:

```bash
node -e 'const S=require("./PassSearch.js"); console.log(
  S.filterEntries(S.parseEntries(require("child_process").execSync("./list.sh").toString()), "ghb", [], 5))'
```

One gotcha while iterating: Qt caches each directory's file listing per process.
*Editing* a plugin file hot-reloads, but *adding* one to an already-loaded plugin
makes every file in that folder fail with `File name case mismatch` until you
`omarchy restart shell`. A `keepLoaded` overlay that is already instantiated also
won't re-run `Component.onCompleted` on hot-reload, so changes to the desktop
entry need a restart too.

## License

MIT
