---
layout: base.njk
title: Element setup
permalink: /setup/element/
---
# Set up Element (text, voice and video chat)

You can use Element in a browser with nothing to install: <https://chat.{{ site.domain }}>.
For your phone, install an app.

## Create your account (do this once, in a browser)

1. Go to <https://chat.{{ site.domain }}> and choose **Create account**.
2. Pick a username and password.
3. When asked for a **registration token**, enter the friend code.
4. You are added to the General space and the #general room automatically.

## Phone apps

There are two Element apps. Either works with our server.

- **Element X** (newer, faster). Android: search "Element X" on Google Play. iPhone: search "Element X" in the App Store.
- **Element** (classic). Android: Google Play or F-Droid, search "Element". iPhone: search "Element" in the App Store.

When the app asks for a server, choose **Other / Edit server** and enter:

    {{ site.domain }}

Then sign in with the username and password you made in the browser.
Create the account in the browser first; the phone apps cannot use a friend code to sign up.

## Calls and presentations

Open any room, then choose the call or video button. Anyone in the room can join.
To present, use the screen-share button during a call.

## Good to know

- Rooms are **not** end-to-end encrypted by default, so admins can help with problems. You can turn encryption on for a room when you create it.
- Read receipts (the "seen" markers) are turned off by default for privacy.
- This server is private. It does not connect to other Matrix servers.
