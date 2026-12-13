#!/usr/bin/env python3
"""Create the extra Mumble channels (Music, Teleconference) if they are missing.

Mumble has no config-file option for channels, so this logs in as SuperUser and
adds them. Run by bootstrap.sh inside a throwaway python container.
Re-running is safe: existing channels are left alone.

Environment: MUMBLE_HOST, MUMBLE_PORT, MUMBLE_SUPERUSER_PASSWORD
"""
import os
import sys
import time

import pymumble_py3 as pymumble

WANTED = ["Music", "Teleconference"]

host = os.environ.get("MUMBLE_HOST", "mumble")
port = int(os.environ.get("MUMBLE_PORT", "64738"))
password = os.environ["MUMBLE_SUPERUSER_PASSWORD"]

client = pymumble.Mumble(host, "SuperUser", port=port, password=password,
                         reconnect=False, debug=False)
client.set_receive_sound(False)
client.start()
client.is_ready()  # blocks until connected and channel list received

existing = {c["name"] for c in client.channels.values()}
for name in WANTED:
    if name in existing:
        print(f"channel '{name}' already exists")
        continue
    client.channels.new_channel(0, name, temporary=False)
    time.sleep(1)
    print(f"created channel '{name}'")

time.sleep(1)
final = {c["name"] for c in client.channels.values()}
missing = [n for n in WANTED if n not in final]
client.stop()
if missing:
    print(f"FAILED to confirm channels: {missing}", file=sys.stderr)
    sys.exit(1)
print("channels OK:", sorted(final))
