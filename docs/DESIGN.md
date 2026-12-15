# ccc — design narrative

Seeded 2026-09-02 from a three-way conversation (lore session, a dotfiles
session, the user in both windows). The conversation converged in this order;
each step's rejected alternative is recorded because it will be re-proposed.

## 1. Lore or a new app? — New app.

lore is read-only by charter: a deterministic index over transcripts, a server
that exposes no writers, a DB that is a rebuildable artifact. A driver (attach,
spawn, archive) needs a PTY and user-owned state that survives a rebuild.
Putting it in lore would make lore the thing it explicitly is not. lore's part
in ccc is this seed, a wiki page, and — optionally, never a dependency — its
JSON for history and fees per session.

**Rejected: lore as the notification receiver.** Proposed and withdrawn the
same day. The always-on app IS the receiver; a hook can POST to it on
localhost; cross-device is the app's concern. ntfy (dotfiles #49) is banked,
not live.

## 2. What it is — a client, not a harness replacement.

The daemon owns durable sessions with exclusive attach. `claude logs` is a
snapshot, not a stream, so a read-only mirror of a session on another machine
is impossible without forking the harness — which we will not do. That
ceiling closes the axis Superlogical is shipping on (durable sessions,
multi-client screens). Given it, ccc is the agents view with our UX on top,
and the ambition budget goes where the harness leaves room: ssh hosts, the
roster, notifications, spawning.

**Rejected: tmux anywhere.** The daemon is the multiplexer; attach is its
client.

## 3. The embed is the whole decision.

Everything else in the app is a list and a JSON poll. The embed sets the
language and fixes how the app hosts a PTY. Researched 2026-09-02 (five Sonnet
spawns, verified, ledgered in the lore wiki):

- **Rust + GPUI — rejected.** A stack preference, not a merit: GPUI's strength
  is an editor-grade GPU UI and ours is a list; it is pre-1.0 and just split
  (`gpui` vs `gpui-ce`); Zed's `terminal_view` has 28 workspace deps and is
  not liftable; the prior art (`gpui-terminal`, `gpui-ghostty`, paneflow) each
  spent the long tail on glyph atlases or carry GPL/Zig costs. The ssh feel we
  admire in Zed lives in Zed's remote server, not in GPUI.
- **Forking Ghostty (the cmux path) — rejected.** Not months, as first
  estimated (cmux's weight is its remote daemon, not the embed), but the
  surface API is explicitly internal (`include/ghostty.h`: "not designed for
  external use… use libghostty-vt"). A permanent tracking tax for a library
  its author says not to use.
- **SwiftTerm as the final pane — rejected; kept as the v0 stand-in.** MIT,
  one import, a documented `HeadlessTerminal` seam — but **no Metal renderer**
  (a 2022 proposal never built; an earlier report claiming one was wrong),
  CoreText per-cell compositing with a documented perf problem under
  alternating styles, and open mouse-reporting bugs. Right floor, not the
  ceiling.
  **Finding (2026-09-02, from the vendored source, not the web):** the
  "no Metal renderer" claim is wrong for v1.20.0. `Sources/SwiftTerm/Apple/
  Metal/` ships `MetalTerminalRenderer`, a CoreText glyph atlas, and a
  recovery policy that falls back to CoreGraphics on stalls; on macOS the
  toggle is **public API**: `MacTerminalView.setUseMetal(_:) throws`,
  `isUsingMetalRenderer`, `metalRendererStatus`, `drawMetalFrameNow()`
  (lore verified against the pinned checkout, 5d14406). The research spawns
  were Sonnets reading the web (GitHub issue #202, 2022), not the code. This
  does not reopen the decision — the reasons libghostty-vt wins are the core
  (parser, render-state deltas, key encoding), not the paint — but the v0
  stand-in is materially stronger than the canon claimed, and the six checks
  should run against it with Metal on (`CCC_METAL=1`).
  **Measured the same day:** SwiftTerm's Metal path costs ~250 MB of
  phys_footprint in ccc (287 MB attached vs 40 MB with CoreGraphics; 26 MB
  idle), and its `MTKView` is invisible to the cacheDisplay capture behind
  `ccc peek`. So v0 ships Metal **opt-in**, and this number is the first
  entry on the v1 scoreboard: our renderer has to beat 40 MB attached, not
  287.
- **native-sdk.dev — not for us, but a validation.** Vercel Labs' TS+Zig
  desktop toolkit (custom Metal renderer, pre-1.0, four months old) ships a
  `<terminal>` element whose core is libghostty-vt with their own PTY and
  paint: the exact pairing we chose, seen working. (`fx.sh` is unrelated — a
  Zig coding-agent TUI.)
- **libghostty-vt + our own Swift Metal renderer + our own PTY — chosen.** The
  "WebKit of terminals": the core Ghostty extracted for embedders, MIT, zero-
  dep C ABI, SIMD parser, full state, a render-state module for custom
  renderers, key encoding, search/selection/reflow. Neovim has an open issue to
  move onto it from libvterm (archived June 2026); Hashimoto has announced a
  pure-Swift Metal renderer + bindings (unshipped); Swift+Metal precedents
  exist (spectty, Termini). The scry-shaped answer: the good internals,
  our shell.

**On Ghostty's memory reputation:** deserved, and it belongs to the app, not
the core — a real unbounded scrollback-prune leak through 1.2.3 (tens of GB,
Claude Code's output a cited trigger; fixed in 1.3, not backported) plus a
10 MB-per-surface scrollback default with cells preallocated at full width.
A single embedded pane using only the core inherits neither, because the
scrollback policy and the renderer are ours.

## 4. Sequencing — replicate, then add.

v0 is the agents view: roster, one pane, attach, detach, local host. The SOTA
pane is a contained module developed behind the seam and swapped in when it
wins on six checks. Then ssh hosts, notifications, archive/grouping, spawn
and drafts. Each milestone is comparable against the agents view on its own.

## 4a. A session's address is `host:id` (v2, 2026-09-02)

v0 and v1 addressed a session by the harness's short id alone. That only
holds while one daemon is in view: each Mac runs its own, each mints its own
ids, and nothing stops two from minting the same one. From v2 the address is
`SessionRef` — `studio:a1b2`, and bare `a1b2` when the host is `local`, so
everything a v1 hand or script already types keeps meaning what it meant and
a one-Mac roster prints exactly as it did (verified: `ccc list` on this Mac
is byte-identical in shape to v1 — no host column until a second host has
rows).

Three consequences worth naming, because each was a choice:

- **The host lives on `SessionRow`, not `Session`.** `Session` is the
  harness's shape, decoded leniently at the boundary; the daemon has no idea
  other Macs exist. Which daemon answered is ccc's knowledge, so it sits on
  ccc's side of the struct.
- **The wire label stayed `id`.** A case label *is* the JSON key, and a v1
  `ccc` on PATH sends `{"attach":{"id":"a1b2"}}`. `SessionRef` decodes from
  that bare string as the local ref it always meant, so the older side keeps
  working (`ControlWireTests`' rule) without a hand-written decoder for
  eleven cases. `SessionRef` encodes as one string everywhere for the same
  reason it reads well: an agent pastes what `--json` printed straight back
  into `ccc attach`.
- **One `ssh` prefix, one function.** `ClaudeCLI.argv(_:tty:)` is the only
  place a host becomes a command, so the poll, the PTY's argv and the line
  the roster offers to copy cannot drift. `-t` only for attach: a poll with
  a tty would make `claude agents --json` negotiate a terminal and stop
  being a clean pipe.

**The model column over ssh — settled 2026-09-02: ask the far side's own
`ccc`.** `ModelProbe` joins the model by reading
`~/.claude/projects/<mangled cwd>/<id>.jsonl`, which only works where the
daemon and the filesystem are the same machine. The candidates were a batched
remote reader, pushing the mangle to the far side, or giving the model column
a slower cadence than state — and the measurement threw out the last one and
suggested a fourth.

*What the measurement said* (`ccc stats`, 24 ticks over 19 sessions, the
instrumentation added for exactly this question):

```
roster poll  last 387 ms  mean 199 ms  n=24
model join   last  13 ms  mean   9 ms  reads 22  cached 338  gone 0  well lookups 63 (48 unresolved)
```

The join is **9 ms — 4.5% of the poll**, and the 199 ms is the `claude
agents` process spawn, which nothing in the model column can touch. The
`(size, mtime)` cache is why: 338 hits against 22 reads, because a transcript
is only re-read when it actually changed. Even the wasteful path stays
invisible — 48 of 63 well lookups resolve to nothing and re-scan every well
each tick. **So the local cadence is left exactly as it is**; decoupling it
would have bought 9 ms and cost real complexity.

The remote case is different in kind, not degree: the join is cheap locally
*because the filesystem is local and cached*, and over ssh it can never be.
So the answer must remove the round trips rather than make them cheaper —
`Host.ccc` names ccc on the far side, and the poll asks it for
`ccc list --json`. The far side does the join where the filesystem is and
hands back finished rows inside the one round trip we already pay: 17
sessions, 15 with a model, 213–284 ms — no worse than the harness reader
that returns no models at all. There is no remote helper to deploy and no
inline shell blob, because the thing we call is our own command twin. When
`Host.ccc` is unset the reader falls back to `claude agents --json --all`,
which is a correct roster with a blank model column.

Two rules that fell out of building it, both of which cost a live failure
first:

- **`ccc list` exits 3 for "rows are fine, shape changed".** The first
  version of the remote reader treated any non-zero exit as failure and
  dropped 17 good rows over a warning — the "never an empty list" rule,
  broken by us rather than by the daemon. Exit 3 is now a reading *with a
  warning*, and the far side's banner crosses the hop into ours.
- **`ccc list --json` writes its issues to stderr.** Exit 3 alone told a
  caller *that* something changed and never *what*; stdout stays pure JSON.

**Amended 2026-09-04 (queue item 4): the far side answers from its app.**
The 213–284 ms above was the join alone; the whole `ccc list` the hop
runs was a *cold process* — a fresh `claude agents` spawn plus every
probe's cache empty — and measured 450–670 ms on studio against the
app's own 190 ms tick, which is why air's poll cost a whole tick
(`docs/EVIDENCE.md` "item 4 — the far side answers from the app"). Now
`ccc list` asks the running app over the control socket for every host's
slot as it holds it (`ControlRequest.roster`) and prints that; the far
side's poll therefore reads the same roster studio's window shows, at
most one tick old, for the price of the hop. `--fresh` asks the app to
tick first; with no app on the socket the CLI polls itself, as before.
The one wire rule that made this safe is that a slot decodes with the
struct's defaults, so a CLI newer than the app still reads its answer.

## 4b. What actually sleeps is the client (v2, 2026-09-02)

The fan-out was first designed for "N hosts, several of them Macs that come
and go", which is the wrong shape for this fleet. **air is a client only —
it never runs sessions.** Every session runs on studio, so from air the host
list is `{local (empty), studio}` and studio is essentially always up
(barring a rare lock/sleep with caffeine off). What sleeps is *the machine
doing the polling*: the lid closes mid-sentence, nothing on studio stops, and
on wake our sockets are stale.

So the everyday failure is not "a host is unreachable" but "our own
connection is wedged", and the two need different answers. Backoff against a
dead host is near-worthless here; **reconnect hygiene is the feature.**

**Measured 2026-09-02** (release, host `loop` = localhost through the ssh
path; a suspended master, `kill -STOP`, is the lid-close shape — socket
present, peer not answering):

| case | how it was made | result |
|---|---|---|
| healthy warm poll | — | **215–364 ms** |
| master died (`kill -9`), stale socket left behind | process gone | **316 ms — recovers by itself.** ssh sees the dead socket and connects fresh; a non-issue |
| unreachable host | `--ssh 192.0.2.1` (RFC 5737 TEST-NET) | **5083 ms, clean failure**, `ssh to dead failed: … Operation timed out`. `ConnectTimeout=5` holds |
| **wedged master** | `kill -STOP` the mux process | **5281 ms and then SUCCEEDS** — and *every* subsequent poll pays it again (5258 ms), forever |
| same, after evicting the socket | `rm loop.sock` | **364 ms** — back to healthy immediately |

Two corrections to what we believed going in:

- **`ConnectTimeout` does bound the mux wait**, not just the initial TCP
  connect. The prediction that a wedged master would hang for minutes was
  wrong; it degrades to `ConnectTimeout` and then falls back to a direct
  connection. Good news, and it means `ServerAliveInterval` is not the
  missing piece it looked like.
- **But ssh never evicts the bad socket.** It re-tries the wedged mux on
  every single invocation, so a 215 ms poll becomes a *permanent* 5.3 s poll
  against a 2 s tick — the poller is then always behind and burns 5 s a
  turn. This is the real bug, and it is ours to fix, not ssh's.

The fix therefore is not timeout tuning: it is **evicting the master when a
poll comes back degraded** (unlink the socket, or `ssh -O exit`), which
restores full speed on the next tick. `NSWorkspace.didWakeNotification` is
the cheap proactive half — on wake, drop the master and re-poll at once
instead of waiting for one 5 s tick to discover it. Open, and worth a
measurement rather than a guess: whether a real lid-close/wake produces the
wedged shape at all, or whether macOS tears the socket down cleanly (in
which case the `kill -9` row above is the true everyday path and there is
almost nothing to do).

**Measured with a real lid 2026-09-02** (air → studio over the tailnet,
`~/lidtest.py` on air: the exact ssh prefix above around
`claude agents --json --all` every 2 s; an attach held through the same
master in a second terminal):

| case | result |
|---|---|
| cold start | 791 ms, then 210–300 ms warm |
| lid closed 1 min 54 s, reopened | **first poll 2136 ms, exit 0; next poll 352 ms; no error, no eviction needed.** The master survived the sleep |
| the attach through the same master | still live after wake; typing continued |

So a short sleep on the tailnet is the *clean* case — better than the
`kill -9` row, since nothing even reconnected. Open at the time: a long
sleep, which is the everyday case.

**Answered 2026-09-04, and the premise was wrong** (docs/EVIDENCE.md
"item 6 — the lid"). A closed lid is not a long sleep: air woke **18 times
in six and a half hours**, eleven of the gaps between 14m59s and 16m53s —
macOS dark wake. The master never has to survive more than ~15 minutes,
and at 15 minutes it comes back **wedged** on 17 of 18 wakes
(`muxclient: master hello exchange failed`, 5041–5613 ms). So the shape
this section called unseen is the everyday one, ~18 times a night, and
eviction-on-degraded-poll is the main path rather than insurance —
`evictions 23` over that night. `ControlPersist` reaps nothing across a
sleep: it is a client-side timer and the client is frozen.

What eviction cannot buy is the **first** 5 s: after the wedged master
fails, the direct fallback also times out because the tailnet has not
returned. A wake costs 14–22 s of failure and then it is fine. The
boundary between alive-but-slow and wedged sits between the 25 s gap that
survived (8569 ms, rc=0) and the 4m15s gap that did not — with this
section's own 1 min 54 s inside it.

**Shipped 2026-09-02** as v2 slice 2 (docs/EVIDENCE.md): per-host slots
merged at read time, one in-flight tick per host, eviction on a degraded or
failed hop, the wake re-poll and its `ccc hosts reconnect` twin. And one
finding that only the default path could produce: the master socket lived
under `~/Library/Application Support`, whose space `-o ControlPath=`
rejects outright — every ssh through the default location had been failing
since slice 1, invisibly, because every measurement above ran with
`CCC_SSH_CONTROL_DIR` pointed elsewhere. The sockets are under
`~/Library/Caches/ccc/ssh` now, and the argv test pins "no whitespace".
The lesson is the project's usual one: the override that makes an
experiment convenient is also what keeps the default path unmeasured.

## 4c. The daemon multiplexes viewers (v2, 2026-09-02)

The v2 design nearly grew a second layer. With "single attach" taken as
fact, a two-Mac roster forced a choice: either each ccc attaches on its own
and fights for the lock (model A — reattach on wake races sshd reaping the
dead client, and walking to the other Mac means detaching first), or the
always-on studio ccc holds the one attach and air mirrors *studio's ccc*
through a new stream verb on the control socket (model B — the DX of two
`claude agents` views, at the cost of one ccc depending on another). B was
chosen on paper. Then `scripts/attach-probe` measured what the daemon
actually does (docs/HARNESS.md experiment 2):

- A second `claude attach` is **accepted**. Output is broadcast to every
  viewer, input from any viewer goes in, and a viewer whose terminal dies
  is gone within a second with nothing to clean up.
- Every viewer talks to the daemon's `control.sock`; the daemon holds the
  one connection to each session's pty host and proxies the pane. The
  daemon *is* the multiplexer — the CLAUDE.md line meant more than we knew.

So the fork collapses to **A's mechanics with B's semantics, and nothing
of ours in between.** ccc on air runs `ssh -t studio claude attach <id>`;
ccc on studio runs the same words locally; both are viewers of one PTY.
No ccc depends on another ccc, independent focus per Mac is free, and
"server" versus "client" is nothing but the host list: every ccc serves the
sessions its own daemon runs and reads every host it lists. Should studio
die, sessions started on air are air's and a third device lists air.

The one cost the harness hands us is **size**. The shared PTY takes the
last resize from any viewer, so a laptop and a big monitor on the same
session redraw each other. Two agents views behave identically today; the
user lives with it.

**Measured 2026-09-03**, once the hop was real (docs/EVIDENCE.md "v9 slice
1 — the hop is real"): with ccc's pane on a session at 100x30 and a bare
`claude attach` alongside it at 60x20, ccc's *grid* stayed 100x30 and the
*content* redrew at 60x20 — letterboxed into the corner, and back to full
width the moment the small viewer left. So the cost is bounded (dead
space, never corruption) and self-healing, which is why nothing had to
change for a secondary viewer to be safe.

What remains is a taste call with a known shape rather than an unknown
one. Because ccc owns its renderer it could decline to resize the shared
PTY when it is not the only viewer — rendering the session's grid inside
whatever window it has — which would stop it *causing* this for others.
It cannot stop it *suffering* it: any bare `claude attach` still moves the
one PTY. A nice-to-have, and now one with a measurement under it.

## 6. Distribution: the fleet's release flow, Sparkle from day one (2026-09-02)

The question was "build from source on air, copy a bundle, or package like
mux and disk?" The answer was decided by two facts. Air refuses ssh, so
nothing can be *pushed* to it: every update is a pull. And an ad-hoc
signature is one Mac's alone — lore's canon from disk and mux is that an
ad-hoc app on another machine churns its identity on every rebuild
(Gatekeeper, TCC, and the login item, which is a locked decision here).

So ccc is the third consumer of the mux release flow (disk's
`scripts/package`, cloned minus the universal build: the fleet is Apple
silicon only, and a universal cut would mean building libghostty-vt for
x86_64 through Zig). Developer ID + hardened runtime, notarized and
stapled, a single-item Sparkle appcast on the CDN under `ccc/`, two stable
keys overwritten per release, the fleet's one EdDSA key. **Every Mac runs
the release build**, studio included (`scripts/install --dist`); the ad-hoc
`scripts/install` is only the dev loop on studio. RELEASES.md is the runbook.

**Sparkle is the second earned dependency** (after SwiftTerm, which is on
its way out). Earned by: air can only pull; the CDN half is already
generalized by the fleet; the app side is one file and three plist keys;
and the alternative is a hand-downloaded zip on every update. What it
costs: a framework re-signed inside-out at package time (its XPC services
must carry our team id under library validation), and one relaunch per
update — which is why the window now remembers its attached session in
UserDefaults and reattaches after a relaunch, the way the agents view keeps
its focus. Lore's note that a third consumer is the extraction threshold
for a shared release package is a fleet chore, recorded, not ccc's.

### 6a. The chore came due: `ota` owns the flow (amendment, 2026-09-02)

ccc *was* the third consumer, so the extraction happened the same day, and
what came back is `ota` — the same flow as a tool plus the app-side half,
seeded from a diff of mux's, disk's and ccc's copies. ccc's four cuts in a
day are what found two of the pitfalls it carries, so this is ccc's own
code returning with the parts that were always fleet-wide.

**What ota replaces.** `scripts/package` loses everything after the build:
the Developer ID lookup, the inside-out signing walk, `ditto
--sequesterRsrc`, notarize/staple/spctl, the Sparkle tools fetch,
`generate_appcast`, the single-item guard, the stable-key rewrite and the
two `share` lines — 128 lines down to a build and two calls.
`scripts/make-bundle` is gone entirely: `ota bundle` assembles the app and
`--feed`'s presence is the lane, exactly as `--release` was. `Updater.swift`
and the `BuildInfo`/`CLIInstall` halves of `Hosts/BuildInfo.swift` are gone;
what remains there is ccc's name, said once.

**What it must keep, and does.** Two invariants are load-bearing and are
pinned by ccc's own tests rather than trusted to the dependency: `ccc
version` reads version and build from the bundle the executable *actually
lives in*, symlinks resolved, so the command on PATH answers for the app;
and the dev lane's only tell is the absence of the Sparkle keys in the
bundle, read the same way everywhere (`ccc version` says `dev`, the status
item is `ccc·dev`, the updater item is disabled with the reason, and nothing
polls the CDN). The day an ota bump changes either answer, ccc is what
fails.

**Why two products, not one.** ota ships `OTA` (BuildInfo, CLIInstall, zero
dependencies) and `OTAUpdater` (the Sparkle-gated updater). CCCKit takes
only the first. CCCKit is what every test links and what the CLI face is,
and putting a signed binary framework behind it for two structs that never
touch it is the wrong trade — `swift test` still links no Sparkle, and the
test bundle carries zero references to it while the app binary carries
`@rpath/Sparkle.framework`.

**What it costs.** A third earned dependency, and one that is ours — a
version of ota that breaks ccc is a version we wrote. The mitigation is
the same as `vendor/ghostty`'s: pinned to an exact tag (v0.1.0 since
2026-09-02; a revision before ota had one), moved deliberately, never
floating.

**The proof.** Not "it compiles": a cut of ccc through `ota release` that
the Air's Sparkle actually installs, end to end from the published feed.
**Done 2026-09-02:** v0.1.8 through v0.1.10 went through ota and air took
each from the feed; the old lane is gone.

## 7. The human's screen is the oracle for presentation (2026-09-02)

The Metal pane was black on screen for the whole of v1 and v2, and every
check passed. `ccc peek` composites the pane from `snapshotImage()` — an
offscreen render of the same frame — so the agent saw a perfect TUI while
the human saw black, and the six checks (docs/CHECKS.md) had been judging
the *renderer*, never the *presentation*. The user noticed; the agent
could not have.

Two causes, one lesson.

- **The bug:** the view invalidated (`needsDisplay = true`) and waited for
  AppKit's `updateLayer`, the pattern every layer-backed view uses. A
  `CAMetalLayer` owns its contents: AppKit reports `needsDisplay` false
  right after it is set (measured with a trace), and `updateLayer` never
  comes. The pane now draws the moment a frame arrives, as every Metal view
  does; coalescing stays in `GhosttyPane.scheduleFrame`. (`makeBackingLayer`
  over assigning `layer` was also made right along the way, and was not
  the fix on its own.)
- **The gap:** nothing in the app could say "frames reached the layer".
  `TerminalHost.presentation` now counts drawables presented and when the
  last one was, `ccc stats` prints it, and bytes-in with zero frames is a
  warning line. That is the number both sides can read.

The lesson is the parity rule turned on ourselves: **the agent and the
human must see the same thing, and where they cannot, the agent needs a
number that says so.** `ccc peek` stays as the layout composite (it is
TCC-free and works while unfocused); a real `screencapture` is the oracle
for "is it on screen", and CHECKS.md's window row is re-judged with one.
The same day found `Updater` blocking the main thread in a modal Sparkle
alert when run unbundled — visible only as a control socket that never
answered, diagnosed with `sample`. Same shape: the face the agent uses
(the socket) went quiet, and nothing said why.

## 8. Marks live with the session's host (v4, 2026-09-02)

Archive and pin are the first state that is ours and not the daemon's,
and the first question was where it lives. Two shapes:

- **Per viewing Mac.** Each ccc keeps marks for every ref it sees, local
  or remote, in its own file. No ssh to make a mark, and it works for a
  host read through the harness fallback. But "archived" then means
  something different on each Mac: fold a session away on studio and air
  still lists it, and the thesis — notifications and the roster the same
  on every device — has its first exception.
- **With the session's host.** Each Mac's file marks only that Mac's own
  sessions. A remote row's marks arrive inside the far side's
  `ccc list --json`, the road the model column already takes (§4a), and
  a mark made from another Mac is the same verb run there behind the ssh
  prefix (`ccc archive studio:a1b2` from air is `ccc archive a1b2` on
  studio) — the road every other remote gesture takes. One answer, kept
  next to the session, and both Macs read it. The cost is that a host
  without ccc has nowhere to keep a mark, which is the same cost the
  model column pays, and the same fix (`ccc hosts add` finds it).

The second. It was chosen the day it was built; the rule it follows is
older: **PTY is always local; remote is the same command behind
`ssh -t`.** State follows the same rule — where the thing is, the
command runs, and the answer comes back on the poll. Two smaller calls
made with it:

- **A blocked row is never hidden.** Archive folds a row out of the
  default list, but a session asking for input shows again, marked
  archived, until it stops asking. The notifier never reads the overlay
  at all. "It's your turn" outranks tidiness, and a hidden question is
  the black pane in another form (§7).
- **Delete confirms; the harness guards.** The roster's `Delete…` is one
  alert, then `claude rm` behind the host prefix, and its sentence —
  removed, or `kept` with the reason — is the banner. ccc adds no
  `--force` because the harness has none (docs/HARNESS.md).

The file is keyed by the harness's short id with the session's uuid
beside it as a guard: nothing promises a daemon never mints an id twice,
and a mark whose uuid disagrees with the row's is a mark on some earlier
session and does not apply. Marks on sessions the roster lost are pruned
a week later, on a good poll of the owning host — a host that is merely
asleep never reaches that path.

## 9. Rules graduate to the surface they constrain (2026-09-07)

Three files, three questions, and a fourth thing that had no home.
`docs/QUEUE.md` is work not yet done — bounded and subtractive.
`docs/EVIDENCE.md` is what was proved — ordered by when, append-only,
unbounded by design. `CLAUDE.md` is what every session must know before
touching anything. A **rule** is none of those: it is a proof's
consequence that has to be read before acting on *one* surface, and it
was landing in EVIDENCE's tail because that is where its evidence is —
where it then competes with the queue for attention it was never going
to get at line 4,000.

So a rule graduates **on its second instance**, to the doc that owns the
surface it constrains: a short `Rules` section at the top of
`docs/HARNESS.md`, `docs/TERMINAL.md` or `docs/CHECKS.md`, one line each,
each ending in the EVIDENCE heading that proved it. **Placement is the
instrument** — "must read before acting on this surface" is what being at
the top of that surface's doc means — and EVIDENCE stays the provenance,
so nothing is copied, only pointed at. A rule that could be broken from
*any* surface goes to CLAUDE.md instead; that is the whole difference
between the two tiers.

Each `Rules` section carries the queue's own bound, small — a dozen lines
— so promotion is subtractive too and no section can become a second
EVIDENCE. **Not a new rules file**: a fourth file with no owner is the
tail problem under a new name.

Reasoned out with lore 2026-09-07 (whose own reason to exist is this gap:
raw → wiki → canon), after the queue guard fired twice in one evening and
subtraction was twice the right answer — which is the instrument working,
and also the signal that rules were competing for lines meant for work.

## 10. ccc and lore link to each other (2026-10-20)

Agreed with lore in a design sync Ramon was in. **lore renders anything
that needs its index** (history, cost, dialogue, threads, a job across
/clears and respawns). **ccc renders anything that needs a PTY or a live
control** (attach, spawn, stop, the live roster). Neither copies the
other's half. Each links to the other for the thing the other owns.

- **Out: Open in lore** (row menu, Session menu ⌘L, `l`, `ccc lore <ref>`)
  opens `<lore>/job/<daemon id>`. The daemon id is the one that survives
  /clear. The URL comes from **the lore on the row's host**, the one that
  indexes it: `~/.lore/server.json`, else `lore server status --json`. A
  remote row asks the far side's `ccc lore --print --json`, so air never
  learns studio's address and nothing hardcodes one. lore's bin is a shim
  that execs `bun`, which a LaunchServices PATH lacks, so the child's PATH
  carries the shim's directory.
- **In: `ccc://attach/<ref>`** (`CCCURL`, registered by
  `scripts/url-scheme` because `ota bundle --extra` writes strings only).
  `<ref>` is what `ccc attach` takes. Resolution is the same function for
  the link, the CLI and the click (`RosterPoller.State.resolve`): local
  first, then the one other host that has it, two answering is refused.
  That last step is what lets one link from studio's lore attach from
  either Mac. Bridge and session ids are not accepted: the roster carries
  no bridge id, a session id moves at /clear, and every job attach can
  reach is still on the daemon's roster, so lore has its daemon id.
- **Out: the spawn ledger** (2026-11-13). `ccc spawn` and the sheet append
  one line per spawn to `~/Library/Application Support/ccc/spawns.jsonl`:
  the child's daemon id and the calling session's ids, read from the
  caller's environment. ccc owns and writes the file; lore reads it where
  it is. It is the one fact about a spawn only ccc has — both ends at the
  moment it happens — and the daemon records no parent. `ccc spawns` is
  its read. Requested model, never served; no line for a /clear.

## 11. With nothing attached, the roster is the whole window (2026-11-13)

The pane is two thirds of the window and said one sentence whenever no
session was in it, beside a roster cutting every line to fit 400 points.
Now **there is no pane until a session or a shell mounts**: the roster
fills the window, each row keeps the left `sidebarWidth` it has as a
sidebar, and the sentence the sidebar cuts sits beside it — three lines
of it, with the daemon's suggested reply under a question.

It took two tries. v0.1.48 and v0.1.49 drew a **reading pane** there, a
page about the selected row. Ramon, on seeing it: *"im not sure what
reading pane shows or from where"* — it was a second surface repeating
the first, a wider roster row, and his own picture was the better one:
*"basically extended sidebar… we see the list, with the detailed view
for each, and focusing in seamlessly transitions"*. `SessionDetail`
stays as what `ccc show [<ref>]` prints.

- **Nothing on the left moves on attach.** A row's identity (dot, name,
  model, line two) is `sidebarWidth` wide in both layouts and rows are
  the same height: wide, the sentence leaves line three for the room
  beside the row and line three keeps its height. Measured by diffing
  two peeks — every differing band was a line three.
- **The pane is collapsed, never resized.** It takes its place at the
  remembered divider before anything mounts, and an attach sizes its PTY
  from the rectangle the pane *will* have, so a session starts at its
  final size. The arrival is a fade and a few points of travel on the
  layer; animating the divider would be a PTY resize per frame.
- **The row says each thing once** (`docs/EVIDENCE.md` "the roster row,
  counted before it was cut"): a state only where the dot does not, the
  branch and folder in a word each, a mark for the live session without
  Remote Control. Line two is the widest of three arrangements that fits.
- **A row is always selected while there is no pane**, and the roster has
  the keyboard; the selection follows an attach.
- **A notice floats over the roster's far side** while there is no pane
  to float over, and in the pane when there is. The socket-held
  condition moved to the roster's footer; the footer also carries the
  roster's keys, which were written nowhere on screen.
- **The pane's ground is the theme's**, not black: gutter and grid are
  one colour.

Rejected: **live thumbnails of every session** — each is a viewer on a
shared PTY where the last resize wins (§4c). **A usage or limits board**
— lore's (§10); whether the wide roster carries any of lore's numbers is
the open question, and `ccc stats`' `window` line (time with no pane
against time attached) is the rate it waits on. **Attach on select** — an
attach resizes a session someone else may be watching.

## 12. An account is a home, and another home is a host (2026-12-15)

Asked for by Ramon through lore: ccc owns the subscriptions. Two Claude
homes are logged in on studio at once — `~/.claude` and
`~/.claude-faro` (`CLAUDE_CONFIG_DIR`) — and the harness runs **one
daemon per home**, each with its own roster, jobs and transcripts
(`docs/EVIDENCE.md` "two homes"). Until this section ccc could reach
only the first, and stripped the variable from every child it started.

- **Where you stand is `local`.** A ccc process takes its home from its
  own environment, once. The roster it polls, the job files it joins and
  the sessions it spawns and attaches are that home's, so a `ccc` typed
  inside a second-home session is a client of the second home — as
  `claude` typed there already is. The scrub keeps one variable.
- **Another home is a host.** `Host.configDir`, and its prefix is the
  home exported in front of the same words (`ClaudeCLI.hop`): behind
  `ssh` on another Mac, behind `/bin/sh -c '…; eval "$*"'` on this one —
  what sshd does with a command line, minus the network. Its rows,
  marks, worktrees and merges come back from **a ccc standing in that
  home**, exactly as from a remote Mac. This process never opens a file
  under another home.
- **ccc's own files split on the same line.** The default home keeps
  `Application Support/ccc`; any other gets `ccc/homes/<home>/` — its
  own socket, marks, host list and spawn ledger.
- **A row says which home it came from** (`SessionRow.account`), and a
  host with a home is believed only when its rows agree. A ccc from
  before this section answers from the app's socket whatever home it is
  started in — the default home's roster under the other's name — and
  that is a failed poll with the reason, never a drawn row.
- **The ledger line names its account** (`account`, `null` for the
  default home), so a reader that keeps to one account skips the rest.
- **`ccc accounts`** is who each home is logged in as, read from the
  harness's own config file by the ccc standing there. No token, no
  endpoint.

Rejected: **swapping one login into `~/.claude`** and parking the rest —
the parked one's token expires and its numbers go stale; both homes are
live at once and cost nothing to keep so. **Threading a home through
this process** (a jobs directory, a transcript root and a mark file per
poller) — faster by one process a tick, and it has the default home's
ccc reading the other's files, which is the line the two accounts are
kept apart by. **A third component in the address** (`host:account:id`)
— a second home is already somewhere else, which is what a host is.

Not yet: **what an account has left** (reading a token is a decision of
its own); **a field in the Add Host sheet** (`hosts.json` is the twin
until then); **`ccc clear` on a second home's row** (the arm is kept by
the ccc standing there, and no app serves that home to fire it);
**pane verbs typed from a second-home shell** (the window listens on
the default home's socket). All three hops are proved, the ssh one by
air (`docs/EVIDENCE.md` "two homes, live", "the home that was air's").

### 12a. The send is next, and is not designed (2026-12-15)

The other half of the same ask: *"a message board / send message tool …
so we can communicate between agy claude codex"*, as lanes and handoff
targets. lore's proposal, unratified: one verb that resolves a name to
its vendor's delivery leg, usable from any harness because every
harness has a shell; an id per send in a ledger lore pairs the halves
with. What is known going in:

- **The verb is not `send`** — that types into the attached pane.
  `ccc tell <ref> <message>` is the working name.
- **The legs** (lore's scout, read off versions since updated — re-read
  before building): Codex busy `codex queue --thread <id> --message`,
  idle `turn/start` on its app-server socket, reply by `Stop` hook; agy
  `agy --conversation <id> -p='…'`, about 21.5k input tokens a call.
- **The Claude leg is the unknown.** A background session has no
  shell-callable inbox ccc has used. The queue's "Reply has a
  documented path" is the probe that settles it, and it is Ramon's to
  type. Start there: a send that reaches two vendors of three is a
  different design.
- **A send never crosses accounts**, and its ledger is a file of its
  own — a spawn line requires `child`, so the spawn ledger's reader
  would skip every send.
- **Rostering Codex and agy threads amends §2** (a client of the Claude
  harness). An explicit `codex:<thread>` address does not.

## 5. Negations held (claims the plan assumes; go in holding the opposite)

- "The daemon's surface is stable." It is `proto: 1`, undocumented past
  "unknown fields preserved". → lenient decoding, a banner on shape change.
- "Two attaches to one session are fine." Documented as refused. → single
  attach; one experiment records the exact behavior across two Macs.
  **Reversed by measurement 2026-09-02 (§4c):** the daemon accepts every
  attach and mirrors one PTY to all of them. The negation held the wrong
  way round — "refused" was the assumption, and it cost a whole model (B's
  stream verb) before the probe was run.
- "More notifications is better." Remote Control push + ntfy + an app notifier
  is three buzzes. → Mac first; RC push stays until the app earns the phone.
- "The agents view's hooks keep firing." `agent_needs_input` and
  `agent_completed` fire only while the agents view is open. → derive both
  from the roster poll.
