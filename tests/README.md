# Installer tests

`check.sh` lints the installer with shellcheck, checks it parses under dash and busybox sh, and checks an unsupported system is refused. It needs podman.

`units.sh` checks version ordering, the generated compose file and the updater's units. It also checks that the installer only goes on with a release list signed by its key. It needs sh and OpenSSL 3.

`lab/` runs the installer on real cloud images in KVM virtual machines, inside a podman container, so nothing is installed on the host. Each machine gets 2 or 3 GB of memory; run at most two at a time.

```sh
export LAB=/path/to/an/empty/lab/directory
podman build -t localhost/imperium-qemu-lab tests/lab
tests/lab/fetch-images.sh
podman build --format docker -t localhost/imperium-api:0.5.0-beta.1 ../imperium-api
podman build --format docker -t localhost/imperium-panel:0.5.0-beta.1 ../panel
mkdir -p "$LAB/www/daemon/v0.5.0-beta.1"
cp imperiumd-v0.5.0-beta.1-linux-* SHA256SUMS "$LAB/www/daemon/v0.5.0-beta.1/"
cp installer/install.sh "$LAB/www/"
tests/lab/run-matrix.sh hub d12 r9
```

`serve.sh` starts a registry on 127.0.0.1:5000 and a file server on 127.0.0.1:8000 for the images, the daemon binaries and the script. It signs a release list with a key of its own (`sign-list.sh`) and puts that key into the served copy of the installer, so the machines check signatures like real ones do. Guests reach them at 10.0.2.2 through `IMPERIUM_IMAGE_REGISTRY`, `IMPERIUM_RELEASE_BASE` and `IMPERIUM_INSTALLER_URL`. The guests share a private network, 192.168.77.0/24; the `hub` machine at .10 runs the panel and API that nodes pair with.

`run-matrix.sh` writes one line per check to `$LAB/results.txt`. Cases: `hub`, `d12`, `r9`, `u22`, `a64`, `hub-upgrade`, `d13`, `f45`, `a10`, `down-hub`.

`run-features.sh` checks what an installed panel does over HTTPS with a certificate from the lab's own CA: a real plugin and a hostile one run sandboxed, a console and files go through the panel, and mail goes out over SMTP. `up` installs the published beta.1 from rcon.sh first and then re-runs the new installer.

```sh
podman build --format docker -t localhost/imperium-api:0.5.0-beta.2 ../imperium-api
podman build --format docker -t localhost/imperium-panel:0.5.0-beta.2 ../panel
VERSION=0.5.0-beta.2 tests/lab/serve.sh start
sed -i 's/^BETA_VERSION=.*/BETA_VERSION=0.5.0-beta.2/' "$LAB/www/install.sh"
PLUGINS=/path/to/packages tests/lab/run-features.sh u24 d12 r9 up
```

`PLUGINS` holds `player-notes.imp` and `sandbox-probe.imp`, packed with the plugin CLI from `imperium-plugins/examples/player-notes` and `imperium-api/tests/sandbox/probe`. Results go to `$LAB/features.txt`. Take machines down with `run-features.sh down-u24 down-d12 down-r9 down-up`.

`run-updater.sh` updates a real panel and node from the API, breaks an update, kills one halfway, restores the database and uninstalls. The release list and the daemon's downloads have to come from GitHub over HTTPS, so it needs a throwaway repository with a test index signed by a test key: three versions (`OLD`, `GOOD`, and `BAD`, whose API image never gets healthy), with images in the lab registry under the digests in the index, and a debug `imperiumd` built with the `test-keys` feature. See the daemon's `docs/updates.md`. Use the same key as `$LAB/release.pem`, so the installer trusts it too.

```sh
INDEX_URL=https://github.com/you/test/releases/download/release-index/index.json PUBKEY=... tests/lab/run-updater.sh
```
