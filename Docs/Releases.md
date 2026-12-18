# Release Simwatch from the Studio

The Studio builds, signs and tests Simwatch locally. GitHub Releases hosts the public downloads. Run these commands at the checkout root with Xcode 27.3+, Bitrig or xcslot, and the signing keychain unlocked. Publishing also requires gh with write access to getsidetrack/simwatch. Keep credentials and private keys outside the repository.

## Rehearse a test release

```sh
security find-identity -v -p codesigning
export TEST_IDENTITY='paste the Apple Development SHA-1 fingerprint here'
bash Scripts/release.sh test
```

Each run creates a fresh build/run.* directory. Use only its **release** subdirectory, which contains the signed app ZIP, unsigned installer PKG and SHA256SUMS. The adjacent adhoc.zip is an intentionally untrusted test fixture. The script tests claim contention, builds Release, verifies the team, checks the package payload and hashes, and runs the macOS suite including updater staging for both signatures. Optional live simulator tests are described in [Contributing](../CONTRIBUTING.md).

Test builds may be blocked by Gatekeeper. Use the ZIP for internal testing where permitted. Enable **Include signed test releases** in the app on each Mac to receive prereleases. Never promote these builds to stable.

## Prepare stable signing once

1. Have the Account Holder check [Apple agreements](https://developer.apple.com/account/) and obtain [Developer ID certificates](https://developer.apple.com/help/account/certificates/create-developer-id-certificates) for team FJ8D4G44S8. Use Developer ID Application for the app and Developer ID Installer for the PKG. Mac App Store certificates serve a different distribution channel.
2. Reuse the issued certificates while valid. For new issuance share only Application.csr and Installer.csr with the Account Holder. Keep the keys backed up securely. On a new signing Mac without requests, generate them locally with the following commands.

```sh
umask 077
signing="$HOME/Library/Application Support/Simwatch/Signing"
mkdir -p "$signing"
for kind in Application Installer; do
  asc certificates csr generate --common-name "Simwatch $kind" \
    --key-out "$signing/$kind.key" --csr-out "$signing/$kind.csr"
done
```

3. Import the matching private keys and issued certificates into the login keychain on the signing Mac. Confirm both identities appear with `security find-identity -v`. Use asc 7.18.3 or compatible. On a new Mac, store the App Store Connect .p8 file outside the checkout with mode 0600 and register it with the following command. Keep the config file owner-only too.

```sh
ASC_CONFIG_PATH="$HOME/.asc/config.json" asc auth login --bypass-keychain --name Sidetrack \
  --key-id "$KEY_ID" --issuer-id "$ISSUER_ID" --private-key "$KEY_PATH"
```

   Run `bash Scripts/asc.sh notarization list` to check access. The wrapper selects Sidetrack in ~/.asc/config.json with strict authentication and bypasses Keychain for ASC. Local code and installer signing still use the macOS signing identities.
4. Supply the full identity names from Keychain and rehearse locally. This sends the signed app archive and installer to Apple for notarization. The script staples tickets and checks Gatekeeper on both before completing. It uses Xcode’s stapler for the flat PKG because replacing the package during stapling can trigger a file-change error in asc 7.18.3. A separate asc command validates the resulting ticket.

```sh
export APPLICATION_IDENTITY='Developer ID Application: Your Name (FJ8D4G44S8)'
export INSTALLER_IDENTITY='Developer ID Installer: Your Name (FJ8D4G44S8)'
bash Scripts/release.sh stable
```

## Publish one channel

All published assets, including prereleases, are public. Keep internal test packages local. For a fork, change the repository and team in the release scripts, project and updater before publishing.

Increment MARKETING_VERSION on both targets using the YYYY.N convention in [Contributing](../CONTRIBUTING.md). Use a new version even when moving from test to stable. Commit and push main. Check `gh auth status`. Choose **one** command.

```sh
bash Scripts/release.sh test --publish
# Or, with both Developer ID identities configured
bash Scripts/release.sh stable --publish
```

Publication rebuilds and rechecks the release, requires a clean checkout matching remote main, and targets that commit with a vYYYY.N tag. An existing tag stops publication. After an interrupted upload, inspect the release and any draft before retrying. Never overwrite a published version.

On a second Mac download the three assets together and run `shasum -a 256 -c SHA256SUMS`. For stable builds verify `spctl -a -t install -vv Simwatch-YYYY.N.pkg`. Confirm a clean install and test **Upgrade & Relaunch** from an older build. Verify **Later** leaves the current app running and that both Macs can reconnect after updating.
