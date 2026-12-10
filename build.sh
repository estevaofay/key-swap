#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

IDENTITY="Key Swap Self-Signed"
BUNDLE_ID="dev.local.keyswap"
SIGNING_DIR="$PWD/.signing"
KEYCHAIN="$SIGNING_DIR/keyswap.keychain-db"
APP="build/Key Swap.app"
INSTALL_DIR="$HOME/Applications"

# A stable certificate gives every build the same code identity, so macOS keeps
# the Input Monitoring grant across rebuilds. It lives in its own keychain so the
# login keychain is never touched.
# macOS's own LibreSSL, because `security import` cannot read the PKCS12 that a
# Homebrew OpenSSL 3 writes by default.
OPENSSL=/usr/bin/openssl
if ! security find-certificate -c "$IDENTITY" "$KEYCHAIN" >/dev/null 2>&1; then
    security delete-keychain "$KEYCHAIN" 2>/dev/null || true
    rm -rf "$SIGNING_DIR"
    mkdir -m 700 "$SIGNING_DIR"
    $OPENSSL rand -hex 24 > "$SIGNING_DIR/keychain-password"
    chmod 600 "$SIGNING_DIR/keychain-password"
    PASS=$(cat "$SIGNING_DIR/keychain-password")
    TMP=$(mktemp -d)
    trap 'rm -rf "$TMP"' EXIT
    cat > "$TMP/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $IDENTITY
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
    $OPENSSL req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cert.cnf" \
        -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
    $OPENSSL pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$IDENTITY" \
        -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 \
        -out "$TMP/id.p12" -passout "pass:$PASS"
    security create-keychain -p "$PASS" "$KEYCHAIN"
    security set-keychain-settings "$KEYCHAIN"
    security import "$TMP/id.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign >/dev/null
    security set-key-partition-list -S apple-tool:,apple: -s -k "$PASS" "$KEYCHAIN" >/dev/null
fi
security unlock-keychain -p "$(cat "$SIGNING_DIR/keychain-password")" "$KEYCHAIN"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
swiftc -O -target arm64-apple-macos14 Sources/main.swift -o "$APP/Contents/MacOS/KeySwap"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleName</key><string>Key Swap</string>
    <key>CFBundleExecutable</key><string>KeySwap</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

codesign --force --keychain "$KEYCHAIN" --sign "$IDENTITY" --identifier "$BUNDLE_ID" "$APP"
codesign --verify --strict "$APP"

mkdir -p "$INSTALL_DIR"
pkill -x KeySwap 2>/dev/null || true
rm -rf "$INSTALL_DIR/Key Swap.app"
ditto "$APP" "$INSTALL_DIR/Key Swap.app"
echo "Installed $INSTALL_DIR/Key Swap.app"
