#!/bin/bash
# Re-sign MyInk with the stable self-signed identity so TCC permissions persist.
# Run after each `make local` reinstall. Identity lives in the login keychain.
set -e
APP="${1:-/Applications/MyInk.app}"
ENT="$HOME/VoiceInk-Dependencies/signing/myink-ent.plist"
codesign --force --deep -s "MyInk Local Signing" --entitlements "$ENT" "$APP"
codesign --verify --verbose=2 "$APP" && echo "Re-signed & verified: $APP"
