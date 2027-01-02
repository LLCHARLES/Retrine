# Native Queue History Harness

Mac Catalyst host harness verifying the production Native Queue History Logos hooks, sources, and real image/metadata dependencies:

- `tweak/Sources/Native/Player/QueueHistory.x` (preprocessed via `logos.pl -c generator=internal`)
- `tweak/Sources/Native/Player/SGNativeQueueHistory.m`
- `tweak/Sources/Native/Player/SGNativeQueueHistoryViews.m`
- `tweak/Sources/Native/Player/SGNativeQueueHistoryMedia.m`
- `tweak/Sources/Shared/Player/SGQueueHistory.m`
- `tweak/Sources/Shared/ImageFraming/SGImageFraming.m`
- `tweak/Sources/Shared/SpotifyMetadata/SGShowCover.m`
- `tweak/Sources/Shared/AdBlock/Protobuf.m`
- `tweak/Sources/Core/SGLog.m`

It defines a minimal `_TtC14Queue_ViewImpl19QueueViewController` (inheriting from a base controller that implements optional scroll/reorder delegate selectors) matching Spotify 9.2.10's layout (`contentContainerView` -> `queueHeaderStackView` (`[queueHeaderView, currentTrackContainerView]`) + `tableView` pinned `top == queueHeaderStackView.bottom` + `sessionModifiersView`) so `QueueHistory.x`'s `%ctor` installs real Logos hooks and optional delegate callbacks at launch.

Coverage includes:

- All-or-nothing ABI checks on `_TtC14Queue_ViewImpl19QueueViewController` and its optional delegates, real Logos hooks, and superclass forwarding
- Lazy Logos hooks on `UITableView` (`setContentOffset:`, `setContentOffset:animated:`, `setHidden:`, `layoutSubviews`) and `UIStackView` (`hitTest:withEvent:`). Implementations stay stock until history is enabled and an eligible queue pair exists. OFF clears weak view-to-session mappings; ON reattaches without reinstalling hooks. Checks cover unrelated views, multiple controllers, deallocation and KVO delivery before and after activation.
- Activation/deactivation gates, zero nested `UITableView`, `tableTopConstraint` fail-closed & non-clobbering inactive restoration, and `_baseBottomInset` preservation when Spotify resets `contentInset.bottom`
- Compact and expanded queue geometry at the stock top and scrolled into Upcoming: the first history row, Clear and subsequent advances, active-to-empty, growth/shrink, resize, edit and live preference transitions. Real animated deletions and reloads run in different orders relative to player reports. The fixture supplies queue-occurrence IDs in place of the app’s Swift row bridge.
- `CGPointZero` offset remapping vs animated status-bar `scrollsToTop`, sheet expansion (`460pt` -> `844pt`), 1-/2-track slow drag snap, Upcoming downward flick clamp, and 10-track gentle upward flick
- Reorder drag autoscroll clamping (`>= restOffset`) and Edit mode detection via `tableDidLayoutSubviews`
- Zero permanent GPU mask on Now Playing at rest, fully cut-masked row cleanup (`layer.mask == nil`, `alpha == 0`, `accessibilityElementsHidden == YES`), and deactivate cleanup (`_pinnedHeaderView` removed, `decelerationRate == Normal`, original interaction restored)
- RTL Clear button alignment, VoiceOver visibility/labels/actions (Explicit, 19+, empty title formatting), and Increase Contrast colors
- Fetch loop prevention (feature OFF = 0 fetches, empty History or a mismatched snapshot = one fetch per report), revision-matched delimiter filtering, context-switch clearing, live middle-order changes without a revision, and out-of-bounds selection handling
- Playback-confirmed native picks and replays, asynchronous command rejection followed by an unrelated play, and controller-scoped DJ acceptance (the `DJ queue` harness checks failed commands, expired preparations and confirmed arrivals)
- Non-string titles and artists through real row binding, including the episode show-name fallback
- Multi-session `holdEmpty`, `clearHistory` from pulled-down offset (including mid-glide refresh survival), per-session media cancel isolation, reappear placeholder cover reload, `SGAccountDidChange` reset, `playerStateDidReport:` observer dispatch
- Strict URI allowlists rejecting malformed/traversal/query URIs and untrusted cover hosts (e.g. `https://127.0.0.1`), plus real `SGImageFraming` rendering and `SGShowCover` protobuf parsing

Run from the repository root:

```sh
THEOS=/path/to/theos sh harness/native-queue-history/check.sh
```
