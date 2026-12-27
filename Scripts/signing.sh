# Puts the certificate for releases into a keychain of its own and sets `signing` to the build settings that use it.
# For `source` in the release workflow. It changes which keychains are searched, so do not run it on your own Mac.
#
# Reads DEVELOPER_ID_CERTIFICATE, a .p12 file in Base64, and DEVELOPER_ID_PASSWORD, the password of that file.

[ -n "${CI:-}" ] || { echo "error: This is only for CI."; exit 1; }
keychain="$RUNNER_TEMP/signing.keychain-db"
secret=$(openssl rand -hex 24)
security create-keychain -p "$secret" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
security unlock-keychain -p "$secret" "$keychain"
(umask 077 && printf '%s' "$DEVELOPER_ID_CERTIFICATE" | base64 --decode > "$RUNNER_TEMP/certificate.p12")
security import "$RUNNER_TEMP/certificate.p12" -k "$keychain" -P "$DEVELOPER_ID_PASSWORD" -f pkcs12 -T /usr/bin/codesign
rm "$RUNNER_TEMP/certificate.p12"
# Without this, codesign asks for permission in a dialog that nobody sees, and waits forever.
security set-key-partition-list -S apple-tool:,apple: -s -k "$secret" "$keychain" > /dev/null
security list-keychains -d user -s "$keychain" login.keychain-db

# The certificate names the team as its organizational unit.
team=$(security find-certificate -c "Developer ID Application" -p "$keychain" \
    | openssl x509 -noout -subject | sed -nE 's/.*OU ?= ?([A-Z0-9]{10}).*/\1/p')
[ -n "$team" ] || { echo "error: The file has no “Developer ID Application” certificate."; exit 1; }

signing=(
    CODE_SIGN_STYLE=Manual
    CODE_SIGN_IDENTITY="Developer ID Application"
    DEVELOPMENT_TEAM="$team"
    # Notarization wants a time from Apple's server, and refuses an app that a debugger may attach to, which is what Xcode
    # allows in everything that is built but not archived.
    OTHER_CODE_SIGN_FLAGS=--timestamp
    CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO
)
