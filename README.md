# Gemma Pocket

Independent native iOS chat client for LM Studio. SwiftUI, iOS 17+, streaming text, local chat history, model picker and Keychain token storage. No analytics, no remote MCP control. Not affiliated with Google, OpenAI or LM Studio.

## Install

Once the first GitHub Actions build succeeds, download the unsigned IPA from [Releases](https://github.com/gokis2/gemma-pocket-ios/releases). Re-sign with a compatible sideloading tool such as AltStore Classic or Sideloadly. An unsigned IPA cannot be installed directly. Apple signing restrictions, device compatibility and refresh requirements still apply.

Optional source URL for compatible AltStore clients (available only after first release):
```
https://github.com/gokis2/gemma-pocket-ios/releases/latest/download/source.json
```
AltStore PAL is not a general unsigned IPA installer. Source compatibility and physical device installation have not been verified.

## Private connection

1. On the PC, run LM Studio with Gemma loaded and the local server bound to 127.0.0.1:1234. Enable API authentication and create a dedicated API token. Do not enable remote MCP tools for this app.
2. Sign in to Tailscale on the PC and iPhone with the same authorized tailnet. Enable HTTPS for the tailnet if needed. On the PC, run `tailscale serve --bg http://127.0.0.1:1234` and use the private HTTPS URL it reports. Do **not** use Funnel or public port forwarding. Restrict tailnet access to your own devices.
3. In Gemma Pocket Settings, enter that HTTPS URL and token, tap Test connection & load models, choose Gemma, then Done.
4. The PC must be awake, LM Studio running, and the iPhone connected to the tailnet. The app sends messages to the configured server, never to a public cloud by default.

Only HTTPS is accepted; redirects are rejected. The token is kept in the device Keychain, not in GitHub. Chats are stored locally with file protection; do not treat the phone or server as an encrypted backup.

## Build and updates

On macOS with Xcode and XcodeGen: `xcodegen generate`, open GemmaPocket.xcodeproj, choose a signing team for device deployment. GitHub Actions builds and tests on macOS, packages an unsigned IPA and publishes release assets after success. Bump MARKETING_VERSION and CURRENT_PROJECT_VERSION in project.yml for each new release. The stable source URL points to the latest published release. No Apple signing credentials are required in this repository.

Current scope: text chat only; no voice, image uploads, background inference or MCP tool execution. The UI is inspired by modern chat apps, not a clone of ChatGPT.
