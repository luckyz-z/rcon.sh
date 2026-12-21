# rcon.sh

heh. luckyz owns this AURAFUL domain.

A static page: real rain on a canvas with a live ASCII layer sampled from it.

## Installer

`curl -fsSL rcon.sh | sh` installs [Imperium](https://imperiumpanel.com), the open-source game server panel. The Worker serves `installer/install.sh` at `/` to curl and wget, and at `/install.sh` to everyone. The page stays the page in a browser.

- `installer/install.sh` is the script, a plain POSIX sh file.
- `tests/check.sh` lints it. `tests/lab` runs it on real virtual machines; see `tests/README.md`.
