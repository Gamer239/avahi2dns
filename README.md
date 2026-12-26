# avahi2dns-image

Container image packaging [`avahi2dns`](https://github.com/LouisBrunner/avahi2dns) from Alpine's
`community` repository, for use as a **DNS-to-mDNS bridge**.

Point a resolver such as Pi-hole (dnsmasq) at this container and `.local` names start resolving
over ordinary unicast DNS. That is what makes mDNS hostnames usable from **any musl/Alpine-based
container**, since musl has no NSS plugin mechanism and therefore no way to load `nss-mdns`.

The container is a thin wrapper: it installs Alpine's `avahi2dns` package and runs it. It carries
no records of its own — it asks the **host's** `avahi-daemon` over D-Bus, so it must run with host
networking and the host D-Bus socket mounted.

| | |
|---|---|
| Base | `alpine:3.25` |
| Package | `community/avahi2dns` (0.2.1-r1 at time of writing) |
| Architectures | `linux/amd64`, `linux/arm64`, `linux/arm/v7` |
| Default listen | `0.0.0.0:5354` (udp/tcp) |
| Registry | `ghcr.io/<owner>/avahi2dns-image` |

---

## Contents

```
.
├── Dockerfile
├── .github/workflows/docker-publish.yml
└── README.md
```

---

## Requirements

**To build in CI:** a public (or private) GitHub repo, no secrets needed — the workflow uses the
built-in `GITHUB_TOKEN`.

**To run:**

- A host with `avahi-daemon` running and the D-Bus system socket at
  `/var/run/dbus/system_bus_socket`.
- Docker with **host networking** available.
- Port **5354** free on that host. Do *not* use port 53 — it is normally taken by the host's own
  resolver or dnsmasq instance.
- Network reachability from your DNS server to `<host>:5354` (UDP).

---

## Automated builds (GitHub Actions)

The workflow at `.github/workflows/docker-publish.yml` builds and publishes the image to GitHub
Container Registry (GHCR).

### Triggers

| Trigger | When | Result |
|---|---|---|
| `push` to `main` | Every commit to the default branch | Rebuilds and moves `:latest` |
| `push` a `v*` tag | `git push --tags` | Adds semver tags (`:0.2.1`, `:0.2`) |
| `schedule` | Weekly, Monday 04:17 UTC | Rebuilds so new **Alpine package revisions** reach `:latest` |
| `workflow_dispatch` | Manual, from the Actions UI or `gh` | Build on demand; optionally pin a package version |

The weekly schedule is what makes this hands-off: because the Dockerfile's `AVAHI2DNS_VERSION`
build arg defaults to empty, every rebuild installs whatever `avahi2dns` version Alpine currently
ships.

### How the version tag is derived

Before the build, a `Resolve avahi2dns package version` step determines which `avahi2dns` release
this image will contain:

1. It reads the Alpine base tag straight out of the `Dockerfile` (`FROM alpine:3.25` → `3.25`), so
   bumping the base image can't leave the lookup pointing at the wrong branch.
2. If you supplied `avahi2dns_version` in a manual run, that value is used.
3. Otherwise it runs `apk policy avahi2dns` inside that same base image and takes the version
   Alpine's repository currently offers.

That resolved version is then:

- **published as an image tag** (`0.2.1-r1`, plus `0.2.1` with the `-rN` revision stripped), and
- **passed to the build** as `--build-arg AVAHI2DNS_VERSION=<version>`.

Pinning the build to the resolved version closes a race: without it, a package revision landing on
the mirror between the lookup and the build could produce an image tagged `0.2.1-r1` that actually
contains `0.2.1-r2`. With it, `apk add avahi2dns=0.2.1-r1` either installs exactly that version or
fails the build loudly.

### Tagging

| Tag | Source |
|---|---|
| `:latest` | Default branch push, schedule, or an **unpinned** manual run |
| `:0.2.1-r1` | Resolved `avahi2dns` package version (Alpine repo at build time), or the manually pinned input |
| `:0.2.1` | Same, with the `-rN` revision stripped |
| `:0.2.1`, `:0.2` | Git tags matching `v*` (semver) — may coincide with the line above |
| `:sha-abc1234` | Every build, short commit SHA |

Version tags and `:latest` are only published from trusted refs — the default branch, a `v*` tag,
or an unpinned manual run. A push to a feature branch produces **only** a `:sha-…` tag, so
unmerged work can't claim a release version.

A **pinned** manual build never moves `:latest`, so you can't push `latest` backwards by building an
older package version by hand.

### One-time setup

```bash
# On your workstation, with the three files in place
git init -b main
git add . && git commit -m "Build avahi2dns image from Alpine package"
gh repo create avahi2dns-image --public --source=. --push
```

The first workflow run starts automatically on that push.

### Triggering a manual build

**From the web UI**

1. Open the repo → **Actions** tab.
2. Select **Build and publish avahi2dns** in the left sidebar.
3. Click **Run workflow** (right side).
4. Fill in the inputs:

   | Input | Meaning |
   |---|---|
   | `avahi2dns_version` | Pin an Alpine package version, e.g. `0.2.1-r1`. Leave **empty** for the newest available. Also becomes the published image tag. |
   | `push` | Checked (default) = build **and** push to GHCR. Uncheck for a compile-only test that publishes nothing. |

5. Click **Run workflow**, then open the run to watch the build.

**From the command line**

```bash
# Build and push :latest from the current main
gh workflow run docker-publish.yml

# Compile-only test, publishes nothing
gh workflow run docker-publish.yml -f push=false

# Pin a specific Alpine package version (also tags the image with it; does not move :latest)
gh workflow run docker-publish.yml -f avahi2dns_version=0.2.1-r1

# Watch it
gh run watch
```

### Making the package pullable

GHCR packages created by a workflow are commonly **private by default**. To let hosts pull without
credentials:

1. Go to your profile or the repo → **Packages** → `avahi2dns-image`.
2. **Package settings** → **Change visibility** → **Public**.

If you prefer to keep it private, create a personal access token with `read:packages` and
`docker login ghcr.io -u <user>` on the pulling host.

### Verifying a published build

```bash
docker pull ghcr.io/<owner>/avahi2dns-image:latest

# Confirm the binary is present and check its flags
docker run --rm --entrypoint sh ghcr.io/<owner>/avahi2dns-image:latest \
  -c 'command -v avahi2dns && avahi2dns -h 2>&1 | head -20'

# Confirm the image is tagged with the package version it contains
docker run --rm --entrypoint sh ghcr.io/<owner>/avahi2dns-image:0.2.1-r1 \
  -c 'apk info -e avahi2dns; apk info -v avahi2dns'
```

If an older Docker engine refuses the pull with a manifest-class error, remove `provenance: true`
and `sbom: true` from the workflow — attestation manifests confuse some older engines.

---

## Manual build

Everything below works without GitHub Actions.

### Local, single architecture

```bash
git clone https://github.com/<owner>/avahi2dns-image.git
cd avahi2dns-image

docker build -t avahi2dns:local .
```

### Pin the Alpine package version

```bash
docker build --build-arg AVAHI2DNS_VERSION=0.2.1-r1 -t avahi2dns:0.2.1-r1 .
```

Leaving the arg empty installs the newest `avahi2dns` in Alpine's repo — fine for a rebuild-and-run
workflow, but pin it if you need reproducible images.

### Multi-architecture with Buildx, pushed to GHCR

```bash
echo "$GHCR_TOKEN" | docker login ghcr.io -u <github-user> --password-stdin

docker buildx create --use --name avahi2dns-builder
docker buildx build \
  --platform linux/amd64,linux/arm64,linux/arm/v7 \
  --build-arg AVAHI2DNS_VERSION=0.2.1-r1 \
  -t ghcr.io/<owner>/avahi2dns-image:latest \
  -t ghcr.io/<owner>/avahi2dns-image:0.2.1-r1 \
  -t ghcr.io/<owner>/avahi2dns-image:0.2.1 \
  --push \
  .
```

A multi-platform build **cannot** be loaded into the local Docker image store — `--push` (or
`--output type=oci,...`) is required. Use a single-platform build for local testing.

To find the version to tag with, without guessing:

```bash
docker run --rm alpine:3.25 sh -c 'apk update >/dev/null && apk policy avahi2dns'
```

### Build without a registry

```bash
docker buildx build \
  --platform linux/amd64 \
  -t avahi2dns:local \
  --load \
  .
# then, on the target host:
docker save avahi2dns:local | gzip > avahi2dns.tar.gz
scp avahi2dns.tar.gz root@<host>:/tmp/
ssh root@<host> 'gunzip -c /tmp/avahi2dns.tar.gz | docker load'
```

---

## Running it

### docker compose

```yaml
services:
  avahi2dns:
    image: ghcr.io/<owner>/avahi2dns-image:latest
    container_name: avahi2dns
    network_mode: host
    restart: unless-stopped
    volumes:
      - /var/run/dbus/system_bus_socket:/var/run/dbus/system_bus_socket
```

### docker run

```bash
docker run -d --name avahi2dns \
  --net=host \
  --restart=unless-stopped \
  -v /var/run/dbus/system_bus_socket:/var/run/dbus/system_bus_socket \
  ghcr.io/<owner>/avahi2dns-image:latest
```

### Image settings to get right

| Setting | Value | Why |
|---|---|---|
| Network | **host** | The bridge must reach the host's `avahi-daemon` and receive mDNS on the host's interfaces |
| Mount | `/var/run/dbus/system_bus_socket` → same path | D-Bus is how `avahi2dns` talks to the host Avahi; without it the container exits on startup |
| Port | `5354`, not `53` | 53 is normally taken by the host's own resolver |

### Overriding flags

The image's default command is:

```
avahi2dns -a 0.0.0.0 -p 5354 -d local -t 2s
```

- `-a 0.0.0.0` — bind all interfaces. Required so a DNS server on **another machine** can reach it;
  upstream's default is `localhost`.
- `-p 5354` — non-privileged port, avoiding a clash with the host's own resolver.
- `-d local` — the domain authoritative for mDNS.
- `-t 2s` — bounds the lookup. **Do not omit this** for failover setups: an untimed bridge with a
  wedged Avahi daemon holds the query open instead of letting dnsmasq move on to the next server.

To change them, pass your own command:

```bash
docker run -d --name avahi2dns --net=host \
  -v /var/run/dbus/system_bus_socket:/var/run/dbus/system_bus_socket \
  ghcr.io/<owner>/avahi2dns-image:latest \
  -a 0.0.0.0 -p 5354 -d local -t 2s
```

---

## Wiring it into Pi-hole

### Single instance

Pi-hole v6 no longer loads `/etc/dnsmasq.d` by default, so add the directive to
`misc.dnsmasq_lines`.

**UI:** *Settings → All settings (Expert mode) → Miscellaneous → `misc.dnsmasq_lines`*, one
dnsmasq directive per line:

```
server=/local/192.168.1.10#5354
```

**CLI** (this **replaces** the whole array — list every line you want):

```bash
sudo pihole-FTL --config misc.dnsmasq_lines '["server=/local/192.168.1.10#5354"]'
```

No restart is needed: Pi-hole reloads automatically when `pihole.toml` changes. (Note that
`pihole restartdns` was removed in v6.)

### Failover between two instances

Repeat the `server=` line for the same domain — dnsmasq treats multiple servers for one domain as
an ordered failover list:

```
server=/local/192.168.1.10#5354
server=/local/192.168.1.11#5354
```

```bash
sudo pihole-FTL --config misc.dnsmasq_lines \
  '["server=/local/192.168.1.10#5354","server=/local/192.168.1.11#5354"]'
```

Add the same lines to **every** Pi-hole instance — the setting is per-instance.

Optional, and global: adding `all-servers` makes dnsmasq query all matching servers in parallel
and take the first answer. It applies to your normal upstreams too and doubles mDNS traffic per
lookup, so prefer the plain ordered `server=` lines.

### Failover caveats

- **It is not a health check.** dnsmasq probes nothing; the first query after an instance dies pays
  a timeout before the next server is tried. Keep `-t 2s` on both.
- **It fails over on silence, not on disagreement.** An instance that is up and answering
  `NXDOMAIN` is treated as authoritative, and dnsmasq will not ask the other one. Both instances
  must actually see the devices' mDNS.
- **Two containers on the same host are not failover.** They share one `avahi-daemon` and fail
  together. Put the second instance on a different machine with its own Avahi, on the same L2
  segment or reachable through an mDNS repeater.
- **With an mDNS repeater between VLANs**, both Avahi daemons should hold the same view and
  answers should match. Two things to watch if a specific name misbehaves:
  - Reflected packets addressed to the mDNS multicast group skip Avahi's on-link source check,
    but **unicast** replies do not — a device that answers a reflected query unicast (Apple and
    Chromecast-class responders set the QU bit) can fail to resolve across VLANs.
  - Some reflectors re-emit packets with IP **TTL 1** instead of 255. Modern Avahi does not care,
    but strict queriers on some appliances do.

---

## Verification

### Order matters — test the bridge before Pi-hole

```bash
# 1. Is the host's Avahi healthy? (on the host running the container)
ls -l /var/run/dbus/system_bus_socket
ps aux | grep -i avahi

# 2. Does the bridge answer from the LAN?
#    Use the host's LAN IP, NOT localhost — proves the bind address is right.
dig @192.168.1.10 -p 5354 mydevice.local A

# 3. Does Avahi itself resolve it on that host?
avahi-resolve -n mydevice.local
avahi-browse -a -r

# 4. Does Pi-hole forward correctly?
dig @192.168.1.2 mydevice.local A

# 5. Does a musl-based container now resolve it?
docker exec <container> ping -c1 mydevice.local
```

Step 2 is the isolating test: if it fails while step 3 succeeds, the problem is the container's
flags or the host firewall, not mDNS. If step 3 fails, the problem is Avahi or the network — fix
that first.

### Testing failover

```bash
dig @192.168.1.2 mydevice.local A          # baseline
docker stop avahi2dns                      # kill instance A
dig @192.168.1.2 mydevice.local A          # should succeed after a short pause
docker start avahi2dns
# then reverse: stop instance B and repeat
```

---

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| `dig @<host> -p 5354` times out from the LAN but works with `@127.0.0.1` | Flags default to `localhost`. Pass `-a 0.0.0.0`. |
| `avahi2dns: cannot connect to D-Bus` | Socket not mounted, or path differs on the host. Check `ls -l /var/run/dbus/system_bus_socket`. |
| Container starts then immediately exits | Port 5354 already in use, or flags rejected. Run `docker logs avahi2dns` and check `avahi2dns -h` for the real option names. |
| Pi-hole returns `NXDOMAIN` for `.local` | A competing `local=/local/` or `domain=local` directive makes Pi-hole answer authoritatively instead of forwarding. Remove it. |
| `nslookup` returns an answer but `ping` still fails | Usually an AAAA/mDNS-over-IPv6 artifact. Try `ping -4 host.local`. |
| Works on one VLAN but not another | Repeater/IGMP issue or the unicast-reply case described above. Check both VLANs have IGMP snooping + querier configured. |
| Resolves on the host but not inside a container | Check `docker exec <container> cat /etc/resolv.conf` — if it lists a different server than Pi-hole, add `--dns=<pihole-ip>` to that container. Docker snapshots the host's `resolv.conf` at container start, so restart after changing it. |
| `docker pull` fails with a manifest error | Remove `provenance: true` and `sbom: true` from the workflow and rebuild. |
| Version step fails with "Could not determine avahi2dns version" | The `apk policy` output format didn't match. Run `docker run --rm alpine:3.25 sh -c 'apk update; apk policy avahi2dns'` and adjust the `awk`. |
| Scheduled run re-pushes an unchanged `:latest` | Expected; the layers are identical. Add an `imagetools inspect` comparison step if you want to suppress it. |
| Hostname resolution works but a device is missing | Devices that age out appear as NXDOMAIN, which dnsmasq treats as a valid answer — no failover will help. Verify the device is actually announcing. |

---

## License

`avahi2dns` itself is MIT-licensed. This repo is only packaging; add a `LICENSE` file of your
choice if you intend to distribute the image publicly.
