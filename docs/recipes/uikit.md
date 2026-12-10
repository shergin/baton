# UIKit and AppKit: a handle held by a controller

Baton's reads are synchronous on the main actor, and its handles are
`@Observable` classes. A `UIViewController` or an `NSViewController` uses
them without SwiftUI. You ask the environment for the handle, hold the
retention that keeps the handle's data alive, render what you read, and
render again when that changes. Nothing here is a second API: it is the
same handle the `@Query` wrapper resolves.

The code below is compiled in this repository, as the `Controllers` target
under [`examples/Controllers`](../../examples/Controllers). What both
platforms share is in `Content.swift`. A list, a detail, a cell, and the
app's lifecycle for each live under `UIKit/` and `AppKit/`. CI builds the
UIKit half for the iOS Simulator and the AppKit half for macOS.
`ControllersTests` proves on macOS what this page says of them.

## Where the GraphQL lives

`@Query` on a property is a view's storage that resolves the handle from
SwiftUI's environment, which a controller does not have. Put a
controller's operations in a `.graphql` file in the target. The build
plugin compiles them with the target's Swift sources:

```graphql
query CharactersQuery($page: Int) {
  characters(page: $page) {
    results {
      id
      ...CharacterCell_character
    }
  }
}

fragment CharacterCell_character on Character {
  name
  status
  species
}

query CharacterQuery($id: ID!) {
  character(id: $id) {
    name
    status
    species
    origin { name }
  }
}
```

The fragment is here because two cells read it, the UIKit one and the
AppKit one. An app with one cell can keep the fragment beside the cell
instead. `@Fragment` is only a marker the compiler reads the text from, so
it works on a property of any type, not only a view's.

## The handle and its retention

```swift
@MainActor
public final class CharacterViewController: UIViewController {
    private let handle: OperationHandle<CharacterQuery>
    private var retention: Retention?

    public init(environment: Environment, id: String) {
        handle = environment.handle(for: CharacterQuery(id: id))
        super.init(nibName: nil, bundle: nil)
    }
}
```

`handle(for:)` returns the one handle every holder of an equal operation
value shares. It attaches with the fetch policy you give, `storeOrNetwork`
by default. Call `retain()` when the view loads; it returns a
`Retention`. While the controller holds that retention, the operation's
root is the store's and its records stay. When the controller goes, so
does the retention, and the collector may reclaim what nothing else
keeps. Hold the retention in a property, never in a local. The AppKit
controller is the same, over `NSViewController`.

## Rendering on change

The handle's `phase` is `.loading`, `.ready(data)`, or `.failed(error)`,
and a lens's fields are observable. `withObservationTracking` runs a
closure, registers what it read, and calls a handler at the first change
to any of it. What it watches is what the closure reads, and nothing
else. The phase reads whether the data is there, not the fields in it.
So the closure computes what the controller shows, reading every field
it displays, and the controller only applies that value. The computation
is plain Swift over the lens, the same on both platforms:

```swift
public enum CharacterContent: Sendable, Equatable {
    case loading
    case failed(String)
    case ready(name: String, details: String, origin: String)

    @MainActor
    public init(_ phase: Phase<CharacterQuery.Data>) {
        switch phase {
        case .loading:
            self = .loading
        case .failed(let error):
            self = .failed(String(describing: error))
        case .ready(let data):
            guard let character = data.character else {
                self = .failed("No such character")
                return
            }
            self = .ready(
                name: character.name ?? "Unknown",
                details: [character.status, character.species].compactMap { $0 }.joined(separator: " · "),
                origin: character.origin?.name ?? "Unknown"
            )
        }
    }
}
```

The controller observes that value:

```swift
public override func viewDidLoad() {
    super.viewDidLoad()
    retention = handle.retain()
    observe()
}

private func observe() {
    let content = withObservationTracking {
        CharacterContent(handle.phase)
    } onChange: { [weak self] in
        Task { @MainActor in self?.observe() }
    }
    render(content)
}
```

The handler is called once, at the first change, inside the commit and
before the change is applied, so it does not read there. It schedules
`observe()` on the main actor, which runs after the commit has ended,
reads the committed values, renders, and registers again. A commit that
renames the character renders once, even when it changes other fields
the content read, and a commit that changes a field the controller does
not show renders nothing. A controller that observed `handle.phase`
alone, and read the fields in `render`, would render the first response
and never the rename.

The first frame is read in `viewDidLoad`, synchronously, so a controller
whose data the store already holds draws it in its first frame.

On the 26 releases, `Observations` is the same loop as a sequence, and a
controller that supports nothing older may use it instead. It is not
compiled here, since the package's floor is iOS 18 and macOS 15:

```swift
render(CharacterContent(handle.phase))
observation = Task { [weak self, handle] in
    for await content in Observations({ CharacterContent(handle.phase) }) {
        self?.render(content)
    }
}
```

Cancel the task in the controller's `isolated deinit`. The first
`render` is not redundant there: the sequence delivers its first value
after a suspension, and a controller that waited for it would show one
blank frame.

`retry()` on the handle after a failed phase, `refetch()` behind a refresh
control, and `isStale` for whether to show one, are the handle's, as they
are a view's.

## A cell

A cell takes a lens, not a model. The lens is the fragment's generated
struct, handed down by the controller the way a parent view hands one to
a child. The list's content reads the rows' ids and lenses, not their
fields. A commit that renames one character renders that character's cell,
and does not reload the table.

```swift
@MainActor
public final class CharacterCell: UITableViewCell {
    private var binding = 0

    public func bind(_ character: CharacterCell_character) {
        binding += 1
        observe(character, binding: binding)
    }

    public override func prepareForReuse() {
        super.prepareForReuse()
        binding += 1
    }

    private func observe(_ character: CharacterCell_character, binding: Int) {
        guard binding == self.binding else { return }
        let content = withObservationTracking {
            CharacterCellContent(character)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe(character, binding: binding) }
        }
        render(content)
    }

    private func render(_ content: CharacterCellContent) {
        var configuration = defaultContentConfiguration()
        configuration.text = content.name
        configuration.secondaryText = content.details
        contentConfiguration = configuration
    }
}
```

The lens is a value over the store that reads synchronously and costs
nothing to hold, so a bound cell renders in the call. A registration
cannot be withdrawn, so the cell counts its bindings: a registration left
on a row the cell no longer shows finds a newer binding when it fires,
and stops. A recycled cell does not render the row it left. The AppKit cell is an `NSTableCellView` with the same `bind` and
`prepareForReuse`, rendering into two labels.

## The app's lifecycle

`environment.isActive` parks the retained subscriptions while it is false,
and resumes them when it is true again. `environment.revalidate()`
refetches the retained operations that went stale or failed. Each
platform says when, from its own notifications. The app holds one
`Activation` for as long as the environment lives.

On iOS, use the application's notifications, not a scene's. The
environment is the app's, so one scene leaving the screen while another
stays does not make the app inactive.

```swift
observers = [
    center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
        MainActor.assumeIsolated { environment.isActive = false }
    },
    center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
        MainActor.assumeIsolated {
            environment.isActive = true
            environment.revalidate()
        }
    },
]
```

On macOS a window stays on screen while another app is frontmost, so
resigning active parks nothing. Hiding parks the subscriptions, and
returning revalidates.

```swift
observers = [
    center.addObserver(forName: NSApplication.didHideNotification, object: nil, queue: .main) { _ in
        MainActor.assumeIsolated { environment.isActive = false }
    },
    center.addObserver(forName: NSApplication.didUnhideNotification, object: nil, queue: .main) { _ in
        MainActor.assumeIsolated { environment.isActive = true }
    },
    center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
        MainActor.assumeIsolated { environment.revalidate() }
    },
]
```

Writes are the environment's, whatever hosts them. Call
`try await environment.mutate(SetFavorite(id: id, favorite: true), optimistic: ...)`
from an action, and the optimistic layer shows in the turn of the call.

Nothing in the runtime imports UIKit or AppKit: `withObservationTracking`
and the handles are Observation and Foundation.

The Kotlin wiring, an Android app's process lifecycle told to the
environment, is in [`views.md`](views.md#the-apps-lifecycle).
