#!/bin/bash
# Has Apple check an app that is signed with a Developer ID, and attaches the ticket, so that it opens without a warning.
#
# Usage: Scripts/notarize.sh "path/to/Hex Fiend.app"
# Reads a key for the App Store Connect API: NOTARY_KEY, the text of the .p8 file, NOTARY_KEY_ID and NOTARY_ISSUER.
set -euo pipefail
app=$1
for name in NOTARY_KEY NOTARY_KEY_ID NOTARY_ISSUER; do
    [ -n "${!name:-}" ] || { echo "error: $name is missing."; exit 1; }
done
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
(umask 077 && printf '%s\n' "$NOTARY_KEY" > "$work/key.p8")
key=(--key "$work/key.p8" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER")

ditto -c -k --keepParent "$app" "$work/app.zip"
# The tool also succeeds if Apple says no, so look at the answer.
xcrun notarytool submit "$work/app.zip" "${key[@]}" --wait --timeout 30m --output-format json > "$work/answer.json" \
    || { cat "$work/answer.json"; exit 1; }
status=$(plutil -extract status raw "$work/answer.json")
echo "Apple says: $status"
if [ "$status" != Accepted ]; then
    xcrun notarytool log "$(plutil -extract id raw "$work/answer.json")" "${key[@]}"
    exit 1
fi
xcrun stapler staple "$app"
spctl --assess --type execute --verbose "$app"
