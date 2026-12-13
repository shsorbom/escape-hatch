#!/usr/bin/env bash
# Build escape-hatch_<version>_all.deb from this project folder.
#   packaging/build-deb.sh [output-dir]        (VERSION=1.0.1 packaging/build-deb.sh to change version)
# Needs: dpkg-deb, tar, gzip, md5sum.  Does not need root.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$HERE")"
VERSION="${VERSION:-1.2.0}"
OUT="${1:-$ROOT}"
mkdir -p "$OUT"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
PKG="$STAGE/escape-hatch_${VERSION}_all"

mkdir -p "$PKG/DEBIAN" "$PKG/opt/escape-hatch" "$PKG/usr/sbin" "$PKG/usr/share/doc/escape-hatch"

# --- application files (everything except packaging, secrets, data, build output)
tar -C "$ROOT" \
    --exclude='./packaging' --exclude='./.env' --exclude='./data' \
    --exclude='./admin-keys.txt' --exclude='./site/public' --exclude='./site/resources' \
    --exclude='*.deb' --exclude='*.zip' \
    -cf - . | tar -C "$PKG/opt/escape-hatch" -xf -

find "$PKG/opt" -type d -exec chmod 755 {} +
find "$PKG/opt" -type f -exec chmod 644 {} +
chmod 755 "$PKG/opt/escape-hatch/setup.sh" "$PKG/opt/escape-hatch/build-site.sh" "$PKG/opt/escape-hatch/bootstrap.sh" \
          "$PKG/opt/escape-hatch/harden.sh" "$PKG/opt/escape-hatch/scripts/create-mumble-channels.py"

# --- command, docs
install -m 755 "$HERE/files/escape-hatch" "$PKG/usr/sbin/escape-hatch"
install -m 644 "$HERE/debian/copyright" "$PKG/usr/share/doc/escape-hatch/copyright"
install -m 644 "$HERE/debian/README.Debian" "$PKG/usr/share/doc/escape-hatch/README.Debian"
cp "$ROOT/README.md" "$PKG/usr/share/doc/escape-hatch/README.md"
chmod 644 "$PKG/usr/share/doc/escape-hatch/README.md"

{
  echo "escape-hatch ($VERSION) unstable; urgency=medium"
  echo
  echo "  * Debian package with debconf-driven setup."
  echo
  echo " -- Escape Hatch Admins <root@localhost>  $(date -R)"
} | gzip -9n > "$PKG/usr/share/doc/escape-hatch/changelog.Debian.gz"
chmod 644 "$PKG/usr/share/doc/escape-hatch/changelog.Debian.gz"

# --- control files
SIZE="$(du -sk --exclude=DEBIAN "$PKG" | cut -f1)"
sed -e "s/@VERSION@/$VERSION/" -e "s/@SIZE@/$SIZE/" "$HERE/debian/control" > "$PKG/DEBIAN/control"
install -m 644 "$HERE/debian/templates" "$PKG/DEBIAN/templates"
for f in config postinst prerm postrm; do install -m 755 "$HERE/debian/$f" "$PKG/DEBIAN/$f"; done
( cd "$PKG" && find opt usr -type f -print0 | sort -z | xargs -0 md5sum > DEBIAN/md5sums )
chmod 644 "$PKG/DEBIAN/md5sums"

# --- sanity: shell syntax of the maintainer scripts
for f in config postinst prerm postrm; do sh -n "$PKG/DEBIAN/$f"; done
sh -n "$PKG/usr/sbin/escape-hatch"

dpkg-deb --root-owner-group -Zxz --build "$PKG" "$OUT" >/dev/null
echo "Built: $OUT/escape-hatch_${VERSION}_all.deb"
dpkg-deb --info "$OUT/escape-hatch_${VERSION}_all.deb" | sed -n '1,14p'
