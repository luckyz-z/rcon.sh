# rcon.sh

heh. luckyz owns this AURAFUL domain.

A static page: real rain on a canvas with a live ASCII layer sampled from it.

## Installer

`curl -fsSL https://rcon.sh | sh` installs [Imperium](https://imperiumpanel.com), the open-source game server panel. The Worker serves `installer/install.sh` at `/` to curl and wget, and at `/install.sh` to everyone. The page stays the page in a browser.

- `installer/install.sh` is the script, a plain POSIX sh file.
- It also sets up `imperium-updater` where the API runs: a systemd path unit that starts a small root helper when an admin asks for an update in the panel. The helper only installs signed, newer releases, and no container gets the Docker socket. The design and threat model are in [docs/updates.md](https://github.com/imperiumhq/daemon/blob/main/docs/updates.md) of the daemon. `--uninstall` removes it and keeps its database backups; `--purge` deletes those too.
- Before it downloads anything that runs, it checks Imperium's signed list of releases with OpenSSL and takes every checksum and image digest from it. OpenSSL comes from the system's own packages when it is missing. Without a valid signature it stops and changes nothing. 0.5.0-beta.1 is older than the list, so its digests are written into the script, with the daemon of v0.5.0-beta.1.1. A version the list calls withdrawn is refused, also when its digests are in the script. Postgres and Caddy come from Docker Hub by tag, and Docker from Docker's own packages.
- The public key is `RELEASE_KEYS` in the script. It has to match `crates/daemon-selfupdate/src/keys.rs` in the daemon and `src/lib/releases.ts` in the API.
- An upgrade backs up the database to `/opt/imperium/backups` first and keeps the last three.
- Running it again never goes back to an older version on its own. Pass `--version` to do that on purpose.
- `tests/units.sh` checks the parts that need no machine. Run it before every deploy. `tests/check.sh` lints it. `tests/lab` runs it on real virtual machines; see `tests/README.md`.
