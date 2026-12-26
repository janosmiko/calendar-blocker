#!/usr/bin/env bash
# Creates the self-signed "Calendar Blocker Dev" code-signing identity in the login keychain. Safe to re-run.
set -euo pipefail

IDENTITY="${CALENDARBLOCKER_SIGN_IDENTITY:-Calendar Blocker Dev}"
LOGIN_KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -p codesigning | grep -F "\"$IDENTITY\"" >/dev/null; then
  echo "make-cert: identity \"$IDENTITY\" already exists, nothing to do"
  security find-identity -p codesigning | grep -F "\"$IDENTITY\""
  exit 0
fi

# The private key lives only in this temp dir and is wiped on exit.
WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT

KEY_PEM="$WORKDIR/key.pem"
CERT_PEM="$WORKDIR/cert.pem"
CERT_P12="$WORKDIR/cert.p12"

echo "make-cert: creating self-signed code-signing identity \"$IDENTITY\""

# 10 years, so the designated requirement stays valid across rebuilds.
if ! openssl req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes \
  -keyout "$KEY_PEM" -out "$CERT_PEM" \
  -subj "/CN=$IDENTITY" \
  -addext "basicConstraints=critical,CA:FALSE" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=codeSigning" >/dev/null 2>"$WORKDIR/openssl.err"; then
  echo "make-cert: openssl req failed:" >&2
  cat "$WORKDIR/openssl.err" >&2
  exit 1
fi

# -legacy: security import rejects the OpenSSL 3 default PBE. An empty passphrase fails its MAC check.
P12_PASS="$(openssl rand -hex 16)"
if ! openssl pkcs12 -export -legacy \
  -inkey "$KEY_PEM" -in "$CERT_PEM" \
  -name "$IDENTITY" -passout "pass:$P12_PASS" \
  -out "$CERT_P12" >/dev/null 2>"$WORKDIR/openssl.err"; then
  echo "make-cert: openssl pkcs12 failed (-legacy needs OpenSSL 3, not LibreSSL):" >&2
  cat "$WORKDIR/openssl.err" >&2
  exit 1
fi

security import "$CERT_P12" -k "$LOGIN_KEYCHAIN" -P "$P12_PASS" \
  -T /usr/bin/codesign >/dev/null

# Without trust the identity reads as CSSMERR_TP_NOT_TRUSTED and drops out of find-identity -v.
if ! security add-trusted-cert -r trustRoot -p codeSign \
  -k "$LOGIN_KEYCHAIN" "$CERT_PEM" >/dev/null 2>&1; then
  echo "make-cert: note - could not trust the cert for code signing; it may not show as valid"
fi

# Needs the keychain password. Try empty, else the first build shows a one-time prompt.
if security set-key-partition-list \
  -S apple-tool:,apple:,codesign: -s -l "$IDENTITY" -k "" "$LOGIN_KEYCHAIN" >/dev/null 2>&1; then
  echo "make-cert: partition list set, codesign needs no prompt"
else
  echo "make-cert: note - partition list not set. Click \"Always Allow\" on the first codesign prompt."
fi

echo
echo "make-cert: done. Code-signing identity:"
security find-identity -v -p codesigning | grep -F "\"$IDENTITY\""
