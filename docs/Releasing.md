# Releasing

For maintainers. The [release workflow](../.github/workflows/release.yml) builds the app, signs it, has Apple check it, and
makes a draft that you publish by hand.

## Once: the secrets

Without these, the workflow still makes a draft, but of an app that people have to allow in System Settings and whose
actions do not run in Shortcuts. You need a membership in the Apple Developer Program.

1. **The certificate.** In Xcode, *Settings → Accounts → Manage Certificates → + → Developer ID Application*. Only the account
   holder can do this. In Keychain Access, export the certificate *with its private key* as a `.p12` file, with a password.
2. **The key for notarization.** On [App Store Connect](https://appstoreconnect.apple.com/access/integrations/api), make a
   team key with the role *Developer*. The `.p8` file can be downloaded once.
3. On GitHub, under *Settings → Secrets and variables → Actions*, add:

| Secret | Value |
|---|---|
| `DEVELOPER_ID_CERTIFICATE` | The `.p12` file in Base64: `base64 -i certificate.p12 \| pbcopy` |
| `DEVELOPER_ID_PASSWORD` | The password of that file |
| `NOTARY_KEY` | The text of the `.p8` file, with its first and last line |
| `NOTARY_KEY_ID` | The ID of the key |
| `NOTARY_ISSUER` | The issuer ID, above the list of keys |

Then delete the two files, or keep them somewhere safe. Anyone who has them can sign software in your name.

## Try it

Start *Release* by hand on the [Actions page](https://github.com/hooman/HexFiend/actions/workflows/release.yml). It does
everything except publish; the app is among the artifacts of the run. Copy it to *Applications* and run one of its actions
in Shortcuts.

## Release

1. In `CHANGELOG.md`, give the version its date.
2. `git tag v3.0 && git push origin v3.0`. The version of the app comes from the tag.
3. Read the draft on the releases page, try the app that is attached to it, and publish.
