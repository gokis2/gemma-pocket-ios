# Gemma Pocket

Independent native iOS chat client for LM Studio. SwiftUI, iOS 17+, streaming text, local chat history, model picker and Keychain token storage. No analytics, no remote MCP control. Not affiliated with Google, OpenAI or LM Studio.

## Install

Once the first GitHub Actions build succeeds, download the unsigned IPA from [Releases](https://github.com/gokis2/gemma-pocket-ios/releases). Re-sign with a compatible sideloading tool such as AltStore Classic or Sideloadly. An unsigned IPA cannot be installed directly. Apple signing restrictions, device compatibility and refresh requirements still apply.

Optional source URL for compatible AltStore clients (available only after first release):
```
https://github.com/gokis2/gemma-pocket-ios/releases/latest/download/source.json
```
AltStore PAL is not a general unsigned IPA installer. Source compatibility and physical device installation have not been verified.

## Existing FastAPI host (v0.1.2)

Use the existing Cloudflare HTTPS hostname with /tunel, without changing the tunnel. The host integrates gateway/host_router.py before its static catch-all. If the host has cookie/CSRF middleware, exempt only the two exact method/path pairs from browser-specific checks; the router independently requires a 64-character random gateway key and LM Studio bearer token. Store only the SHA-256 of the gateway key in LOCALAPPDATA/PersonalMCP/gemma-pocket-gateway.sha256; keep the original key private and enter it in the app Settings. Never put credentials in the repository. The host must keep LM Studio on loopback with authentication enabled. The router rejects tools and limits requests to the configured Gemma model. No public MCP endpoint is added.

The separate Access-based setup below is an alternative, not required for the existing host route.

## Cloudflare Tunnel (v0.1.1)

The app accepts an HTTPS base URL ending in `/tunel` and sends Cloudflare Access service-token headers. Both service-token fields and the LM Studio bearer token are required for this route and stored in Keychain.

1. Start `python gateway/proxy.py` on the LM Studio PC. It listens on loopback port 8787 only. Keep LM Studio on loopback port 1234 with API authentication enabled.
2. In Cloudflare Zero Trust, create a self-hosted Access application covering the exact /tunel path and its descendants on your existing hostname. Use a Service Auth policy for a dedicated service token; no Bypass policy. Configure tunnel origin Access JWT validation (correct team and application audience). Do not publish the route before Access is enforced.
3. Add a higher-priority public hostname/path route matching `^/tunel(/.*)?# Gemma Pocket

Independent native iOS chat client for LM Studio. SwiftUI, iOS 17+, streaming text, local chat history, model picker and Keychain token storage. No analytics, no remote MCP control. Not affiliated with Google, OpenAI or LM Studio.

## Install

Once the first GitHub Actions build succeeds, download the unsigned IPA from [Releases](https://github.com/gokis2/gemma-pocket-ios/releases). Re-sign with a compatible sideloading tool such as AltStore Classic or Sideloadly. An unsigned IPA cannot be installed directly. Apple signing restrictions, device compatibility and refresh requirements still apply.

Optional source URL for compatible AltStore clients (available only after first release):
```
https://github.com/gokis2/gemma-pocket-ios/releases/latest/download/source.json
```
AltStore PAL is not a general unsigned IPA installer. Source compatibility and physical device installation have not been verified.

 to `http://127.0.0.1:8787` on the existing tunnel, preserving the existing hostname catch-all route. The gateway strips the prefix itself. Disable caching for this path. Do not expose port 1234 or MCP directly.
4. Verify unauthenticated external requests are denied by Access, and authorized model list and streaming work. Enter the base URL ending in /tunel, dedicated LM Studio token, Access client ID and secret in app Settings. Never put secrets in GitHub.
5. The gateway only accepts GET models and POST text chat, limits body size and generation length, rejects tools and integrations, and allows one active generation. It relies on Cloudflare Access enforcement at the edge and LM Studio bearer validation; do not route it publicly without both. Run gateway tests with `cd gateway && python -m unittest -v`.

## Private connection (alternative)

1. On the PC, run LM Studio with Gemma loaded and the local server bound to 127.0.0.1:1234. Enable API authentication and create a dedicated API token. Do not enable remote MCP tools for this app.
2. Sign in to Tailscale on the PC and iPhone with the same authorized tailnet. Enable HTTPS for the tailnet if needed. On the PC, run `tailscale serve --bg http://127.0.0.1:1234` and use the private HTTPS URL it reports. Do **not** use Funnel or public port forwarding. Restrict tailnet access to your own devices.
3. In Gemma Pocket Settings, enter that HTTPS URL and token, tap Test connection & load models, choose Gemma, then Done.
4. The PC must be awake, LM Studio running, and the iPhone connected to the tailnet. The app sends messages to the configured server, never to a public cloud by default.

Only HTTPS is accepted; redirects are rejected. The token is kept in the device Keychain, not in GitHub. Chats are stored locally with file protection; do not treat the phone or server as an encrypted backup.

## Build and updates

On macOS with Xcode and XcodeGen: `xcodegen generate`, open GemmaPocket.xcodeproj, choose a signing team for device deployment. GitHub Actions builds and tests on macOS, packages an unsigned IPA and publishes release assets after success. Bump MARKETING_VERSION and CURRENT_PROJECT_VERSION in project.yml for each new release. The stable source URL points to the latest published release. No Apple signing credentials are required in this repository.

Current scope: text chat only; no voice, image uploads, background inference or MCP tool execution. The UI is inspired by modern chat apps, not a clone of ChatGPT.
