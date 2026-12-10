# Floors at the 18 releases

Status: accepted, 2026-12-09. Supersedes
[Floors at the 26 releases](platform-floors.md) on the deployment floor;
its tools floor stands. Supersedes in part
[Derived state is observed, not signaled](derived-state-is-observed-not-signaled.md)
on the sequence it names. Serves
[The store is the UI's state](../principles/store-is-the-ui-state.md).
Reopen when an adopter needs iOS 17, when the runtime has a measured
reason to use an API of a later release that a check cannot carry, or at
the 1.0 review.

## Context

The 26 floor was chosen for what the runtime would use of each release:
`Mutex` from 18, `Observations` and `InlineArray` from 26. At `9e78fd9`
the runtime used `Mutex` and `Atomic` from 18 and nothing from 26. The
only code in the repository that needed 26 was what read through
`Observations`: the UIKit and AppKit controllers of the recipe, two test
files and one bench section. An app that still supports iOS 18 to 25
could not add the package at all.

## Decision

- iOS 18 and macOS 15, the two platforms the package declares. The tools
  floor is unchanged: Swift 6.2 tools (Xcode 26 or later), Swift 6
  language mode.
- The runtime carries no availability branches below the floor. It uses
  what 18 has, Synchronization's `Mutex` and `Atomic` among it; an API of
  a later release is used behind a check where a bench shows it pays.
- `Observations` is the 26 releases'. Code compiled at the floor follows
  what a closure reads through `withObservationTracking`, re-armed on the
  main actor after each change: the read registers, the first change
  calls the handler, and the re-read in the next main-actor turn renders
  and registers again. A commit runs in one turn, so it renders once,
  after it ends, as `Observations` yields once. The recipe's controllers
  have this shape. A model on the 26 releases may read through
  `Observations`, the derived-state recipe's measured shape; the decision
  it serves, no commit signal, is unchanged.
- CI runs the suite on macOS 15, the floor's own release, beside the
  jobs on the current macOS.

## Evidence

- With the floor at iOS 18 and macOS 15 on Xcode 27.2 (Swift 6.4.2),
  2026-12-09, everything but the code that reads through `Observations`
  builds unchanged: the runtime for the iOS Simulator and macOS,
  `BatonTesting`, `BatonInspector`, the macros, both samples, and both
  golden suites, which are the generated code as an app compiles it.
- At iOS 17 and macOS 14 the runtime also fails, on `Mutex` (15
  declarations) and `Atomic` (4) in seven files. With a stand-in lock it
  builds with nothing else missing. Below 17, Observation itself is
  missing.
- A main-actor `isolated deinit` builds at both floors: the compiler
  emits a back-deployed hop and links the newer runtime's entry point
  weakly.
- iOS 26 and 27 were about 91% of iPhones in late September 2026, and
  iOS 17 and older under 2% (TelemetryDeck, as the superseded record
  cites), which leaves iOS 18 at about 7%.
- `ControllersTests` proves the re-armed controllers: a rename renders
  the detail and the renamed cell, a commit that changes no field the
  content read does not re-read the rows, and a cell bound again follows
  nothing of the row it left. `DerivedStateTests` proves that a model
  re-armed this way recomputes once per commit that touched what it read,
  and not for a commit that touched nothing it read.

## Not chosen

- iOS 17 and macOS 14: Synchronization's types replaced by a lock in
  seven files, among them the two atomics every resolution reads without
  the lock, a cost the bench would have to clear, for under 2% of
  iPhones.
- Staying at 26: nothing in the runtime needs it.
- A runtime helper that wraps the re-armed tracking: a second way to
  observe beside Observation's own, which the closed inventory refuses.
  The shape is a few lines an app writes.
- `Observations` behind a check in the controllers, with the re-armed
  tracking below it: two shapes in every controller, one of them
  untested on the current macOS.
