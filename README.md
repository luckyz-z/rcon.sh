# rcon.sh

heh. luckyz owns this AURAFUL domain.

A static page: real rain on a canvas with a live ASCII layer sampled from it.

## Installer

`curl -fsSL rcon.sh | sh` installs [Imperium](https://imperiumpanel.com), the open-source game server panel. The Worker serves `installer/install.sh` at `/` to curl and wget, and at `/install.sh` to everyone. The page stays the page in a browser.

- `installer/install.sh` is the script, a plain POSIX sh file.
- It also sets up `imperium-updater` where the API runs: a systemd path unit that starts a small root helper when an admin asks for an update in the panel. The helper only installs signed, newer releases, and no container gets the Docker socket. The design and threat model are in [docs/updates.md](https://github.com/imperiumhq/daemon/blob/main/docs/updates.md) of the daemon. `--uninstall` removes it and keeps its database backups; `--purge` deletes those too.
- Running it again never goes back to an older version on its own. Pass `--version` to do that on purpose.
- `tests/units.sh` checks the parts that need no machine. `tests/check.sh` lints it. `tests/lab` runs it on real virtual machines; see `tests/README.md`.
