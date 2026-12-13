# Project Escape Hatch

Self-hosted chat for the group: Matrix (Synapse + Element Web + Element Call), Mumble
(+ web client + music bot), and a small home page, all in one Docker Compose stack on a
single DigitalOcean droplet.

> **Status:** written and statically checked, **not yet deployed**. The first real deploy is the
> real test. Read "Known risks" before you promise anything to the group.

## What you get

| URL / port | Service |
|---|---|
| `https://DOMAIN` | Home page (Hugo static site): service list, news blog, setup guides, friend-code contact page |
| `https://chat.DOMAIN` | Element Web |
| `https://matrix.DOMAIN` | Synapse (client API only) |
| `https://rtc.DOMAIN` | Element Call backend (LiveKit + JWT service) |
| `https://voice.DOMAIN` | Mumble Web |
| `DOMAIN:64738` TCP+UDP | Mumble server |
| `https://stickers.DOMAIN` | Sticker picker files |
| `7881/tcp`, `50100-50200/udp` | Element Call media |

## How your spec maps to the config

| Requirement | Where it lives |
|---|---|
| One master password = friend code for Element sign-up **and** Mumble | `FRIEND_CODE` in `.env`. Becomes a Synapse registration token (`bootstrap.sh`) and the Mumble server password (`docker-compose.yml`) |
| Federation fully disabled | `synapse/homeserver.yaml.template`: empty `federation_domain_whitelist`, no federation port published, `/_matrix/federation` returns 403 in nginx (one exception, see Known risks #1) |
| No public room index | `enable_room_list_search: false`, deny-all publication rules, no public rooms over federation or without auth |
| Sign-up by invite code | `registration_requires_token: true` |
| Auto-join General space + room | `auto_join_rooms`; `bootstrap.sh` creates `#general-space` and `#general` and links them |
| E2EE off by default, can be turned on | `encryption_enabled_by_default_for_room_type: "off"` (Synapse) + `io.element.e2ee.default: false` in `/.well-known/matrix/client` (nginx) |
| Image uploads <= 5 MB | `max_upload_size: 5M` (nginx allows 6m so Synapse gives the friendly error) |
| Read markers off by default | `setting_defaults.sendReadReceipts: false` in Element config |
| No server index for other servers | Element `room_directory.servers` lists only your domain; `disable_custom_urls` |
| Labs video rooms on by default | `features` block in `element/config.json.template` |
| Mumble: defaults + Music and Teleconference channels, password but no forced registration | `MUMBLE_CONFIG_*` env + `scripts/create-mumble-channels.py` |
| Music bot: web password, pinned version | `botamusique/configuration.ini.template`, `BOTAMUSIQUE_TAG` in `.env`, update check disabled |
| Root page: service list with URL + port, Element/Mumble Web links, contact page, blog, mobile install steps | `site/` (Hugo) |
| fail2ban on login endpoints | `fail2ban/` (Matrix login via nginx log, Mumble bad password via Mumble log, sshd) + nginx rate limit on login |
| SSH keys only | `harden.sh` |
| Bots setup TBD | Not included. Add as extra compose services later |
| Minecraft later | Commented-out `minecraft` service in `docker-compose.yml` |

## Install as a Debian package (Ubuntu 24.04 / Debian 12)

The `.deb` asks the setup questions for you (debconf), writes the settings, and can run the whole
setup. Do the pre-flight decisions and DNS records first (steps 1-3 under "Option B" below), then:

```bash
sudo apt install ./escape-hatch_1.2.0_all.deb      # use apt, not "dpkg -i"
```

You will be asked for: domain, community name, administrator email, public contact email, first
Matrix admin username, friend code (blank = generate one), whether to use Let's Encrypt **test**
certificates, and whether to run the full setup now. Then:

```bash
sudo escape-hatch credentials     # friend code + generated admin passwords (not printed during install,
                                  # because apt keeps a log of everything it prints)
sudo escape-hatch status          # running services
sudo escape-hatch help            # all commands
```

- **Unattended install:** preseed the answers with `debconf-set-selections` (example in
  `/usr/share/doc/escape-hatch/README.Debian`).
- **Change answers later:** `sudo dpkg-reconfigure escape-hatch`, or edit `/opt/escape-hatch/.env` and run
  `sudo escape-hatch setup`. Generated secrets are kept.
- **Dry run first:** answer yes to "test certificates". To go live later, run `sudo dpkg-reconfigure escape-hatch`
  and answer no; the test certificates are replaced with real ones.
- **Setup fails during install** (usually DNS not ready): the package stays installed and your answers are
  saved. Fix the cause and run `sudo escape-hatch setup`.
- **SSH keys-only + firewall:** `sudo escape-hatch harden /path/to/admin-keys.txt` (same script as `harden.sh`;
  it refuses to disable passwords unless a key is installed).
- **Upgrades** replace the program files in `/opt/escape-hatch` but never touch `.env` or `data/`. Keep your
  own changes in `.env`; edits to other files are overwritten.
- **Removing** the package stops the services but keeps `.env` and `data/` (your chat history and secrets).
  `apt purge` does not delete them either; the message it prints shows how to erase everything on purpose.
- **Build the package yourself:** `packaging/build-deb.sh` (needs `dpkg-deb`).

## Option B: deploy from the zip, step by step

1. **Pre-flight decisions** (your checklist, with my recommendations)
   - **Domain:** any registrar. Pick one that lets several admins share access (or use the group email as owner).
   - **VPS:** DigitalOcean, per your spec. **Size:** 2 GB / 2 vCPU is the floor with video calls off. I'd start at **4 GB / 2 vCPU** because Synapse + Postgres + LiveKit + Mumble + bot together are tight in 2 GB, and a Minecraft server will need more later. Check DigitalOcean's current prices.
   - **Admin SSH keys:** each admin runs `ssh-keygen -t ed25519` and sends the `.pub` file. Put them in `admin-keys.txt`.
   - **Money:** put the VPS and domain on one billing account owned by the group (shared card or fiscal host), with at least two admins able to access it.
   - **Group email:** needed before you start. It is the Let's Encrypt contact and the "request a friend code" address.
2. **Create the droplet** (Ubuntu 24.04 or Debian 12), add your own SSH key in the DigitalOcean panel, and note its IP.
3. **DNS:** create `A` records (and `AAAA` if you use IPv6) pointing at the droplet for:
   `DOMAIN`, `chat`, `matrix`, `rtc`, `voice`, `bot`, `stickers`. Wait until they resolve.
4. **Copy the project** to the droplet (for example `scp -r escape-hatch root@IP:/root/`).
5. **Harden:** `cd escape-hatch && cp admin-keys.txt.example admin-keys.txt` (add keys), then `./harden.sh admin-keys.txt`.
   It will not turn off password login unless a key is installed. **Test a second SSH session before closing the first.**
6. **Configure:** `cp .env.example .env` and set `DOMAIN`, `COMMUNITY_NAME`, `ADMIN_EMAIL`, `CONTACT_EMAIL`.
   Optionally set `FRIEND_CODE` to a passphrase people can say aloud (letters, digits, `. _ ~ -`, 8-64 characters). Leave it empty to get a random one.
7. **Dry run with test certificates:** `LE_STAGING=1 ./setup.sh`. Browsers will distrust staging certs, which is fine. If it works, delete `data/certbot` and run `./setup.sh` for real.
8. **Real run:** `./setup.sh`. It prints every password and the friend code at the end. Save them in the group password manager.
9. **Smoke test** (in this order): home page loads; sign up on `chat.DOMAIN` with the friend code; you land in General; start a call in a room with two browsers; connect to Mumble from a desktop client; open `voice.DOMAIN`; open `bot.DOMAIN`.

## Day-to-day

```bash
docker compose ps                  # what is running
docker compose logs -f synapse     # logs for one service
docker compose pull && docker compose up -d   # update (after bumping tags in .env)
```

- **Publish news / edit the website:** see "Editing the website" below.
- **Rotate the friend code:** note the old code, edit `FRIEND_CODE` in `.env`, run `./setup.sh`, then `./bootstrap.sh --revoke OLD_CODE`. Existing members keep their accounts; Mumble users need the new password.
- **Make someone else an admin:** Synapse admin API, or ask me for a helper script.
- **Backups (do this before launch):** nightly `docker compose exec -T postgres pg_dump -U synapse synapse | gzip > backup.sql.gz`, plus copies of `data/synapse` (media and the signing key; **losing the key breaks the server identity**) and `.env`. Store them off the droplet. DigitalOcean droplet backups are a cheap extra layer.
- **Sticker pack:** nginx serves `data/stickerpicker/` at `https://stickers.DOMAIN`. Build packs with [maunium/stickerpicker](https://github.com/maunium/stickerpicker), copy its web output there, and follow that project's README to activate the widget. Activation is per person, so plan on a short how-to post for members.

## Editing the website

The website is a [Hugo](https://gohugo.io) site in `site/`, shipped inside this bundle. `setup.sh` builds it into `data/site/` (using a throwaway Hugo container, nothing to install), and the `site` container serves that folder.

- **Pages** are markdown files in `site/content/`: `_index.md` (home page, services table), `contact.md`, `setup/element.md`, `setup/mumble.md`.
- **News** posts are markdown files in `site/content/news/`. Copy `2026-12-12-welcome.md`, change the title, `date` and `summary`, and write the post below the `---` lines.
- **Look and menu:** `site/static/css/style.css`, `site/layouts/`, and the `[[menus.main]]` entries in `site/hugo.toml`.
- **Write the domain as `example.org`**, the contact email as `friends@example.org` and the group name as `Our Support Group`: the build swaps in your real values from `.env`. That also makes the site look right in any Hugo desktop editor or `hugo server` preview.
- **Apply changes:** edit on your computer, copy the `site/` folder to `/opt/escape-hatch/site/` on the droplet (for example `rsync -av site/ root@YOUR_DOMAIN:/opt/escape-hatch/site/`), then run `sudo /opt/escape-hatch/build-site.sh` (or `sudo escape-hatch site` if you installed the .deb). No restart needed.
- The Hugo version is pinned by `HUGO_IMAGE` (default `hugomods/hugo:base-0.112.7`); set it in `.env` to use a different one.

## Known risks (please read)

1. **Element Call vs "federation disabled".** The call service verifies who is joining by asking the homeserver's *federation* OpenID endpoint. I allow exactly that one path (`/_matrix/federation/v1/openid/userinfo`) through nginx to a federation listener, and serve `/.well-known/matrix/server`. Other servers still cannot talk to yours (empty whitelist, other federation paths return 403, port 8448 is not open). **But I have not confirmed that Synapse answers that endpoint when the whitelist is empty.** If calls fail to join with a token or auth error, this is the first suspect. Fix options: allow-list your own domain in `federation_domain_whitelist`, or drop Element Call and use Mumble/Jitsi for meetings.
2. **Music bot is disabled.** It crash-looped on first start. When you want it back, uncomment the service in `docker-compose.yml`, restore the `bot.DOMAIN` block in the nginx template, and check `docker compose logs botamusique`. The Docker Hub image has only a `latest` tag (upstream archived in 2024).
3. **Mumble Web image.** `rankenstein/mumble-web` bundles websockify, but it is old. I assumed it listens on 8080; if the page does not load, check `docker compose logs mumble-web` and adjust the port in `nginx/templates/default.conf.template`. Settings are otherwise default, as you said.
4. **Channel creation script** uses the `pymumble` library's channel API from memory. If it fails, `bootstrap.sh` tells you the 30-second manual fallback (log in as `SuperUser`, add the two channels). Re-running is safe.
5. **Unpinned tags** (`ELEMENT_TAG`, `MUMBLE_TAG`, `MUMBLE_WEB_TAG` are `latest`). Pin them to real versions after the first good deploy.
6. **Element feature flag names** (`feature_video_rooms`, `feature_group_calls`, `feature_element_call_video_rooms`) change between Element releases. If video rooms are missing, check Settings > Labs and update the `features` block.
7. **Element X on phones** can log in but cannot *sign up* with a friend code. Members must create their account in a browser first (the site's setup page says so).
8. **Accessibility:** none of the web clients are guaranteed to work with every assistive setup. Have a few members with different setups test Element and Mumble before launch.
9. **Mumble uses a self-signed certificate**, so clients show a one-time warning. Fixable later by pointing Mumble at the Let's Encrypt certificate.
10. **Not load-tested.** Large video calls through a small droplet will strain CPU and bandwidth; Element Call is best for small meetings.

## Files

```
docker-compose.yml            the whole stack
.env.example                  all settings and version pins
setup.sh / bootstrap.sh       first-time setup / in-app setup (both re-runnable)
harden.sh                     SSH keys only, firewall, Docker, fail2ban install
nginx/templates/              reverse proxy, TLS, .well-known, rate limits
synapse/ element/ livekit/    service configs
botamusique/                  music bot config template
scripts/                      Mumble channel creator
fail2ban/                     filters and jails
site/                         Hugo website source (content/, layouts/, static/, hugo.toml)
build-site.sh                 builds site/ into data/site/ (served by the site container)
packaging/                    Debian package sources (debconf questions, scripts) + build-deb.sh
```


