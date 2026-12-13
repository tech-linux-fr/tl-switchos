#!/bin/bash
# =============================================================================
#  TL-SwitchOS - paquet mstpd (RSTP) pour Debian 13, publie dans le depot TL-SwitchOS.
#  mstpd n'est pas dans Debian 13 "trixie" (seulement testing/unstable) : sans lui le
#  switch reste en STP classique du noyau (30 s de blocage par port, portfast sans effet).
#
#     bash outils/fabriquer-mstpd.sh <dossier-de-sortie>
#
#  Source epinglee : mstpd 0.2.0 (github.com/mstpd/mstpd, commit verifie ci-dessous).
#  Necessite : git, gcc, make, autoconf, automake, libtool, pkg-config, dpkg-dev.
#  Produit : <sortie>/mstpd_0.2.0-tls1_<arch>.deb (rien a faire s'il existe deja)
# =============================================================================
set -euo pipefail
OUT="${1:?dossier de sortie}"
V=0.2.0; REV=tls1; COMMIT=8995e5d11ee89f2251734e34cea711bb5a5bb911
ARCH=$(dpkg --print-architecture)
DEB="$OUT/mstpd_${V}-${REV}_${ARCH}.deb"
[ -s "$DEB" ] && { echo "mstpd : $DEB deja construit"; exit 0; }
for c in git gcc make autoreconf libtoolize pkg-config dpkg-deb; do
  command -v $c >/dev/null || { echo "mstpd : $c manquant (apt install git build-essential autoconf automake libtool pkg-config)"; exit 1; }
done
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
git clone -q https://github.com/mstpd/mstpd.git "$T/src"
cd "$T/src"
git -c advice.detachedHead=false checkout -q "$COMMIT"
[ "$(git rev-parse HEAD)" = "$COMMIT" ] || { echo "mstpd : commit inattendu"; exit 1; }
./autogen.sh >/dev/null 2>&1
./configure -q --prefix=/usr --sbindir=/usr/sbin --sysconfdir=/etc --localstatedir=/var \
  --runstatedir=/run --with-systemdunitdir=/usr/lib/systemd/system >/dev/null
make -s -j"$(nproc)" >/dev/null
R="$T/racine"; make -s install DESTDIR="$R" >/dev/null
# le noyau appelle /sbin/bridge-stp : sous Debian 13, /sbin pointe vers /usr/sbin
for f in usr/sbin/mstpd usr/sbin/mstpctl usr/sbin/bridge-stp usr/lib/systemd/system/mstpd.service; do
  [ -e "$R/$f" ] || { echo "mstpd : $f absent apres installation"; exit 1; }
done
rm -rf "$R/usr/share/doc" "$R/usr/share/man" "$R/usr/lib/NetworkManager"
install -d "$R/DEBIAN"
cat > "$R/DEBIAN/control" <<CTL
Package: mstpd
Version: ${V}-${REV}
Architecture: ${ARCH}
Maintainer: TECH-LINUX <noreply@tech-linux.fr>
Depends: libc6, procps | sysvinit-utils
Section: net
Priority: optional
Homepage: https://github.com/mstpd/mstpd
Description: Multiple Spanning Tree Protocol daemon (RSTP/MSTP)
 Demon RSTP/MSTP pour le pont Linux, construit pour TL-SwitchOS (Debian 13).
CTL
echo /etc/bridge-stp.conf > "$R/DEBIAN/conffiles"
cat > "$R/DEBIAN/postinst" <<'PI'
#!/bin/sh
set -e
if [ "$1" = configure ] && command -v systemctl >/dev/null; then
  systemctl daemon-reload >/dev/null 2>&1 || true
  systemctl enable mstpd >/dev/null 2>&1 || true
fi
exit 0
PI
chmod 755 "$R/DEBIAN/postinst"
mkdir -p "$OUT"
dpkg-deb --root-owner-group -Zxz -b "$R" "$DEB.tmp" >/dev/null
mv "$DEB.tmp" "$DEB"
echo "mstpd : $DEB"
