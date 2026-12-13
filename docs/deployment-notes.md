# In-depth setup notes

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
| Root page: service list with URL + port, Element/Mumble Web links, contact page, blog, mobile install steps | `site/` (Eleventy) |
| fail2ban on login endpoints | `fail2ban/` (Matrix login via nginx log, Mumble bad password via Mumble log, sshd) + nginx rate limit on login |
| SSH keys only | `harden.sh` |
| Bots setup TBD | Not included. Add as extra compose services later |
| Minecraft later | Commented-out `minecraft` service in `docker-compose.yml` |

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
site/                         Eleventy home page, news, setup guides
packaging/                    Debian package sources (debconf questions, scripts) + build-deb.sh
```
