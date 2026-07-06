# Custom External Headers

## What is this?

Custom External Headers let you attach arbitrary HTTP headers to every request the
app makes to a server's **External URL**. The headers are configured per-server and
are applied app-wide — REST calls, the realtime WebSocket, webhooks, sensor updates,
camera (MJPEG) streams, and the top-level dashboard navigation.

The primary use case is an **authenticating reverse proxy** sitting in front of Home
Assistant — for example Cloudflare Access, Authelia, an nginx `proxy_set_header`
gate, or a basic-auth / bearer-token layer. Such a proxy rejects *every*
unauthenticated request, so the app needs to present the credential header on all of
its traffic, not just the API.

```
┌──────────────┐   requests to    ┌──────────────┐   HTTP    ┌──────────────┐
│   iOS App    │  External URL     │   Reverse    │           │     Home     │
│              │─────────────────► │    Proxy     │──────────►│  Assistant   │
│ + custom     │  (+ custom        │ (validates   │           │              │
│   headers    │    headers)       │   headers)   │           │              │
└──────────────┘                   └──────────────┘           └──────────────┘
```

Headers are only sent when the request actually resolves to the External URL. When
the app is on the Internal URL or Home Assistant Cloud, no custom headers are added.

## Why it works this way

The app talks to a server over **three separate HTTP stacks**, and "app-wide" means
covering all of them:

| Stack | Used for | Where headers are applied |
| --- | --- | --- |
| Alamofire `Session` | REST API, webhooks, sensor updates, MJPEG camera streams | `ServerRequestAdapter` |
| HAKit WebSocket (+ HAKit REST) | Realtime state, most of the app's data | `HAConnectionInfo` (HAKit fork) |
| `WKWebView` | The dashboard UI | `WebViewController.load(request:)` |

A few deliberate decisions:

- **Scoped to the External URL only.** Headers are matched to the External URL via
  `URL.baseIsEqual(to:)` (host + scheme + port + userinfo). This keeps credentials
  destined for the proxy from leaking onto Internal / Cloud connections, which reach
  Home Assistant through different paths that don't need (and shouldn't see) them.

- **Never override an existing header.** When applying custom headers we skip any
  header already set on the request, so the app's own `Authorization` (the HA access
  token), `User-Agent`, and `Host` always win. Custom headers supplement, they don't
  replace.

- **HAKit needed a fork.** The pinned HAKit release only ever set `User-Agent` and
  `Host` on its WebSocket/REST requests, with no hook for arbitrary headers — so the
  WebSocket (the app's main channel) could not carry a proxy header at all. Header
  support was added to `HAConnectionInfo` in a HAKit fork, and the `Podfile` was
  repointed at it. This matches how the project already forks `Starscream`,
  `ObjectMapper`, and `swift-sodium` for upstream gaps.

- **Kept out of the recovery mirror.** Custom headers can be credentials, so they are
  stripped from the non-secret GRDB recovery mirror (`Server.mirroredForPersistence`),
  exactly like the auth token, webhook secret, and client certificate. A server
  restored from that mirror re-prompts rather than using stale headers.

## Coverage and limitations

**Covered**

- REST API, webhooks, sensor updates, MJPEG camera streams (Alamofire).
- The WebSocket connection and HAKit's own REST calls (via the HAKit fork).
- The top-level webview navigation to the dashboard.
- OAuth token refresh / revoke and the token exchange (`/auth/token`) — without
  these the app immediately falls into "Cannot connect" + re-auth behind a proxy.
- The re-authentication login page (`/auth/authorize`) opened when a server's
  token is rejected, including the keychain-recovery re-auth flow.
- Apple Watch — the watch encodes the full `ConnectionInfo` and shares the same
  Alamofire adapter, so its requests carry the headers too.

Initial onboarding of a brand-new server intentionally does **not** send custom
headers: the server doesn't exist in the app yet, so none are configured — onboard
via the internal URL first, then set the external URL and its headers.

**Not covered — `WKWebView` sub-resources.** `WKWebView` only applies headers set on a
`URLRequest` to that **top-level navigation**. It does *not* attach them to
sub-resources the page loads (images, scripts, stylesheets) or to `XHR`/`fetch`
requests the frontend issues itself. This is a platform limitation with no in-app
workaround. If your proxy gates those requests too, parts of the dashboard may fail to
load even though the app connects. **Test against your proxy on a real device.**

## Using the feature

1. Open **Settings → (your server) → Custom Headers** (the row appears under the
   External URL in the connection details).
2. Tap **Add Header** and enter a header name (e.g. `CF-Access-Client-Id`) and value.
   Add as many as you need; swipe to delete.
3. Headers save automatically when you leave the screen. The dashboard reloads with the
   new headers, and a failing WebSocket picks them up on its next reconnect attempt. An
   already-established (healthy) WebSocket keeps its connection until it next reconnects.

Example — Cloudflare Access service token:

```
CF-Access-Client-Id      = <your-client-id>.access
CF-Access-Client-Secret  = <your-client-secret>
```

Example — a shared bearer token enforced by the proxy (note: this is *in addition to*
Home Assistant's own auth, which the app already sends):

```
X-Proxy-Authorization    = Bearer <shared-proxy-token>
```

## Technical details

Header storage and scoping live on `ConnectionInfo`
(`Sources/Shared/API/ConnectionInfo.swift`):

- `externalHeaders: [String: String]` — the configured headers (Codable, defaults to
  empty; legacy configs without the key decode cleanly).
- `externalHeaders(for: URL)` — returns the headers only when the URL targets the
  External URL, otherwise an empty dictionary.
- `applyExternalHeaders(to: inout URLRequest)` — attaches those headers without
  overwriting values already present on the request.

Application points:

- **Alamofire** — `ServerRequestAdapter.adapt` calls `applyExternalHeaders(to:)` on the
  final (URL-rewritten) request, so API, webhook, sensor, and MJPEG traffic is covered
  by one hook.
- **HAKit** — `HomeAssistantAPI` passes `externalHeaders(for: activeURL)` into
  `HAConnectionInfo`. The HAKit fork applies them in `request(url:)` (without clobbering
  `Host`) and folds them into `HAConnectionInfo`'s equality so a header change forces a
  reconnect.
- **WebView** — `WebViewController.load(request:)` applies them to the navigation
  request, and `loadActiveURLIfNeeded` forces a reload when the configured headers
  change so edits take effect without an app restart.
- **Auth** — `AuthenticationAPI`'s sessions use the same `ServerRequestAdapter`
  (token refresh / revoke), `fetchToken` accepts explicit headers for the token
  exchange, and the re-auth login web view sends `OnboardingAuthDetails.headers`
  on its top-level navigation.

Dependency: the `Podfile` points `HAKit` at the fork branch
`ndevenish/HAKit@custom-connection-headers`, which adds a `headers:` parameter to
`HAConnectionInfo`. Run `bundle exec pod install` after checking out this branch.

## Testing

`Tests/Shared/ConnectionInfo.test.swift` covers the model:

- Headers returned only for the External URL (not Internal / unrelated hosts).
- `applyExternalHeaders` adds headers but never overrides an existing value, and is a
  no-op for non-external URLs.
- Codable round-trip, and legacy payloads (missing the key) decoding to empty.

---

*Custom External Headers are configured per-server and only apply to that server's
External URL.*
