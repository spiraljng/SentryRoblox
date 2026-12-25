# Changelog

## 2.5.0 - 2026-12-24

### Fixed

- `ExtraRules` written as `{ Id, Match, Type }`, the documented form, were dropped without a word. Both spellings work now, and unusable rules are counted in the output
- Clients ignored the noise rules the server pushed to them, for the same reason, so known noise still spent the relay budget
- A malformed relay packet could raise an error inside the SDK on the server, which was then reported as a server error
- An `ExtraRules` entry with the same `Id` as a built-in rule replaces it now, as documented. The built-in one used to win
- The client half dropped any warning that mentioned `SentryRoblox`, not just the SDK's own output
- `TrackSessions` no longer sends sessions from Studio while `SendStudioEvents` is off. `TrackStudio = true` still opts in

### Added

- Client errors are dropped when a stack frame does not start at something under `game`, or when there is no usable traceback. This catches injected code that was loaded under a name. `SentryClientRelay({ RejectForeignFrames = false })` turns it off
- Events that fail to send because the request failed, or the server answered 408 or 5xx, are kept and sent again. The wait starts at 5 seconds and doubles up to 2 minutes. At most 50 events wait, for at most 10 minutes, and they are lost if the server closes first. `SentryRoblox:GetClient():Flush(Timeout)` sends them right away
- `ScriptContextError` and `LogServiceMessageOut` send the same error or warning at most 10 times per 60 seconds on each server, so event counts for a looping error are lower than the real number. `RepeatLimit` and `RepeatWindow` change it

### Changed

- The relay keeps only the message, the level and the first exception of a client event, which is all the client half ever sends. Forged tags, fingerprints and contexts no longer get through

## 2.4.0 - 2026-11-14

### Changed

- **Client warnings are deny-by-default.** The client half now forwards a warning only when it matches `ClientWarnings.Allow`, which is empty by default. A game that relied on client warnings arriving on their own has to list them. Client errors are unchanged, since they carry a traceback and an origin
- The relay payload that carries the noise blocklist also carries the warning allowlist, and its `kind` is now `config` instead of `blocklist`

### Added

- `ClientWarnings.Allow`, the list of client warnings the client half forwards. A client warning is captured only when it matches an entry, because the engine leaves no way to attribute one: `LogService.MessageOut` carries no origin, its `context` argument is nil for `print` and `warn`, and every script gets its own global table so `warn` cannot be replaced for other scripts
- Rejection of injected stack frames. An error raised by injected code arrives with a frame that has a line number and no script name, and a script in the game cannot produce one, so the event is dropped without a signature list to keep current. `StackProcessor({ RejectInjectedFrames = false })` keeps them instead
- Rules for the unpublished-place refusals from `MessagingService`, `DataStoreService` and `MemoryStoreService`, the Studio DataStore emulator teardown, the internal message router disconnecting on shutdown, and the `userOwnsGamePassAsync` marketplace HTTP failure. The shipped snapshot carries them, so they filter before the first fetch lands

## 2.3.0 - 2026-10-12

### Added

- Rules for engine noise with no game-side cause: `Infinite yield possible`, the marketplace `getProductInfo` HTTP failures, `InternalError: Internal Error.` and the 64-track animation cap. The shipped snapshot carries them, so they filter before the first fetch lands
- A `stylelink-multiple-any` rule for the engine's StyleLink warning under parents other than `RobloxGui`. The existing `stylelink-multiple` rule keeps its narrower match so released snapshots stay valid against the live list
- Rules for engine noise the first pass did not cover: a `Failed to load locale` miss, the bare `reconnecting` that `MessagingService` throws, a group-backend 5xx on `IsInGroup` or `GetRankInGroup`, the `GetTranslatorForPlayerAsync` warning an unpublished place raises, and the `Something unexpectedly tried to set the parent of` lifecycle race

## 2.2.0 - 2026-10-08

### Added

- `Blocklist`, a new default integration. It fetches the curated list at [`noise/blocklist.json`](noise/blocklist.json) at startup and refreshes it hourly, so rules can be added or retired without an SDK release. A snapshot of the list ships inside the SDK and filters when HTTP requests are disabled or before the first fetch lands
- Rules are applied to uncaught errors, `LogService` warnings and relayed client events. The server also pushes the list to clients over the relay, so known noise never spends the relay rate limit
- `SentryRoblox.Integrations.Blocklist({ URL = ..., RefreshInterval = ..., ExtraRules = ... })` for a different list, a different refresh cadence, or local additions. Disable it with `DisabledIntegrations = { "Blocklist" }`; the shipped snapshot still filters
- `pesde run changelog` prints the `CHANGELOG.md` section for the current version, or for one passed as an argument

### Changed

- GitHub releases use the matching `CHANGELOG.md` section as the release body instead of generated notes, and a re-run now updates the body of an existing release
- `LICENSE` carries the fork's copyright next to the upstream notice

## 2.1.4 - 2026-10-07

### Fixed

- A capture from a realm with no transport prints `capture ignored: this realm has no transport, the server does the sending` once instead of `capture failed: 0 NotInitialised`, which read like a transport failure

### Changed

- Documented that client capture is automatic only, that scope-local processors carry into relayed client events, and that the relay clears breadcrumbs on them

## 2.1.3 - 2026-10-07

### Fixed

- A throwing `BeforeSend` or `BeforeBreadcrumb` is reported once instead of dropping the event or breadcrumb without a trace
- `LogServiceMessageOut` only drops messages prefixed `[SentryRoblox]`. Any game message that mentioned the SDK name anywhere was filtered before

### Changed

- `Client.Flush` and `Client.Close` hand off to the transport when it implements them, so a queued transport no longer reports as drained. They follow the transport that last sent an event instead of the one the hub was built with

## 2.1.2 - 2026-10-07

### Fixed

- Relayed client exceptions carry `level = "error"` now, matching the server path
- Relayed client events no longer inherit the server's breadcrumb trail through the cloned hub
- `event.user` is no longer scrubbed into `<PLAYER>`, and an inferred player no longer overrides an attached user

## 2.1.1 - 2026-10-07

### Fixed

- `PlayerContext` attaches the same user as `SetUser` now: `id`, `username`, `data` and `geo` with PII on, `id` alone with it off. It used to stop at `id` and `username`, and attach nothing when PII was off
- Events no longer carry `"tags": []`, `"extra": []` or `"contexts": []`. Empty tables are skipped when the scope merges into an event, and the relay sanitizer drops them too

## 2.1.0 - 2026-10-07

### Fixed

- Client exceptions from the relay carry `mechanism = { type = "generic", handled = false }`, so client crashes land under `handled:false` the same way server crashes do
- Events are sent to `envelope/`. They were going to the deprecated `store/` endpoint while sessions already used `envelope/`
- A traceback made up entirely of SDK frames no longer comes back with those frames marked in-app. The fallback that restores them now marks them as library frames
- SDK frame matching is a boundary check instead of a raw prefix, so a module named `SentryRobloxTools` stops counting as part of the SDK
- `Init` warns and returns in Studio edit mode instead of registering silently, and the server-only message on the client is no longer hidden behind `Debug`

### Added

- `DisabledIntegrations` drops one built-in by name, so turning off `TrackSessions` no longer means `DefaultIntegrations = false` and relisting everything
- Integrations are deduped by `Name`. Passing a configured `TrackSessions` replaces the default instead of running a second copy, which was two sessions per player

### Changed

- `Transport.CaptureEvent` takes the event id as a second argument. Custom transports keep working, the argument is additive
