# Project Escape Hatch

Self-hosted chat for the group: Matrix (Synapse + Element Web + Element Call), Mumble
(+ web client + music bot), and a small home page, all in one Docker Compose stack on a
single DigitalOcean droplet.

## DICLAIMER:
I vibe-coded this project with Claude, using Sonnet Medium. I have verified that the following peices of the project work: 
* LetsEncrypt, 
* Synapse, 
* Element Web, 
* Muble Server
* Mumble Web interface

I have not tested fail2ban jails, or the debian packaging yet.

(yes, I know having debian packaging and docker in the same project is redundant, but I like debconf setup workflows)

USE THIS PROJECT AT YOUR OWN RISK. It is a personal project, and not suitable for professional deployments.

I will most likely drop mumble support soon, because livekit seems to have all the features I am looking for in Element Call

## What you get

| URL / port | Service |
|---|---|
| `https://DOMAIN` | Home page (Eleventy static site): service list, news blog, setup guides, friend-code contact page |
| `https://chat.DOMAIN` | Element Web |
| `https://matrix.DOMAIN` | Synapse (client API only) |
| `https://rtc.DOMAIN` | Element Call backend (LiveKit + JWT service) |
| `https://voice.DOMAIN` | Mumble Web |
| `DOMAIN:64738` TCP+UDP | Mumble server |
| `https://stickers.DOMAIN` | Sticker picker files |
| `7881/tcp`, `50100-50200/udp` | Element Call media |

### Notes on registering domains

At present, each subdomain requires its own A-record. Domain wildcards do not work. LetsEncrypt will fail during setup unless all of the subdomains above are listed with your DNS provider



## Install as a Debian package (Ubuntu 24.04 / Debian 12)

The `.deb` asks the setup questions for you (debconf), writes the settings, and can run the whole
setup. Do the pre-flight decisions and DNS records first (steps 1-3 under "Option B" below), then:

```bash
sudo apt install ./escape-hatch_1.0.0_all.deb      # use apt, not "dpkg -i"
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

- **Publish news:** add a markdown file to `site/src/news/posts/`, then `docker compose up -d --build site`.
- **Rotate the friend code:** note the old code, edit `FRIEND_CODE` in `.env`, run `./setup.sh`, then `./bootstrap.sh --revoke OLD_CODE`. Existing members keep their accounts; Mumble users need the new password.
- **Make someone else an admin:** Synapse admin API, or ask me for a helper script.
- **Backups (do this before launch):** nightly `docker compose exec -T postgres pg_dump -U synapse synapse | gzip > backup.sql.gz`, plus copies of `data/synapse` (media and the signing key; **losing the key breaks the server identity**) and `.env`. Store them off the droplet. DigitalOcean droplet backups are a cheap extra layer.
- **Sticker pack:** nginx serves `data/stickerpicker/` at `https://stickers.DOMAIN`. Build packs with [maunium/stickerpicker](https://github.com/maunium/stickerpicker), copy its web output there, and follow that project's README to activate the widget. Activation is per person, so plan on a short how-to post for members.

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


