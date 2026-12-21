# Desktop release candidates

The [Desktop builds workflow](../.github/workflows/desktop.yml) builds Windows
x64 and a universal macOS app from the same commit. It uses Flutter 3.50.3,
runs the source checks on both systems and uploads ZIP files to the workflow
run. The Windows ZIP contains the executable, its DLLs and the data folder.
Keep them together when extracting it.

Run **Actions → Desktop builds → Run workflow** for a candidate. The standard
run produces test artifacts. For a Mac download that passes Gatekeeper, run
from the default branch with **Sign and notarize the Mac build with Apple**
selected. Use the notarized artifact for distribution. A GitHub prerelease can
point to the tested commit and carry the tested ZIPs. The workflow itself
only uploads workflow artifacts.

## Apple signing and notarization

Use an Apple Developer Program team with a **Developer ID Application**
certificate and its private key. Export both from Keychain Access as a
password-protected `.p12`. In App Store Connect, create a **Team API key**
for `notarytool`, then record its Key ID and Issuer ID and download its
`.p8` file. An individual API key cannot be used with `notarytool`.

Configure the GitHub repository environment named `macos-signing`. Keep
signing credentials in that environment and restrict it to the default
branch. Where supported, require a reviewer for the environment.

| Environment secret | Value |
| --- | --- |
| `APPLE_SIGNING_CERTIFICATE` | Base64 of the exported `.p12` |
| `APPLE_SIGNING_CERTIFICATE_PASSWORD` | The `.p12` export password |
| `APPLE_NOTARY_KEY` | Base64 of the App Store Connect `.p8` |

| Environment variable | Value |
| --- | --- |
| `APPLE_DEVELOPER_ID` | Full certificate name, including `Developer ID Application:` and the team identifier in parentheses |
| `APPLE_NOTARY_KEY_ID` | App Store Connect Key ID |
| `APPLE_NOTARY_ISSUER_ID` | App Store Connect Issuer ID |

The signing job takes the Mac ZIP built in that same run. It imports the
certificate into a temporary keychain, signs the frameworks and app with the
hardened runtime, and submits a ZIP to Apple using Xcode's `notarytool`. After
Apple accepts the submission, the job attaches and validates the ticket
before packaging the final ZIP. The build and pull-request checks run without
Apple credentials.

- [Install a signing certificate on a GitHub runner](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications)
- [Create App Store Connect API keys](https://developer.apple.com/documentation/appstoreconnectapi/creating-api-keys-for-app-store-connect-api)
- [Apple's custom notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)

## Candidate checks

Exercise the downloaded app on each platform before promoting a candidate.
On macOS, check that Gatekeeper accepts the notarized copy. On Windows,
launch from the extracted folder. Check live audio, the Heritage meter and
Discover in the [manual playback checks](acceptance-test.md). Review the
[macOS audio library's distribution information](../third_party/media_kit_libs_macos_video/README.md)
when preparing public downloads.
