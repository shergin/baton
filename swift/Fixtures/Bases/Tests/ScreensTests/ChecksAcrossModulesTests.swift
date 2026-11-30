import Baton
import BatonTesting
import Foundation
import Screens
import Shared
import Testing

/// A response the test schema's tests recorded, under `spec/tests/`.
func testFixture(_ name: String) throws -> Data {
    let fixture = URL(filePath: #filePath)
        .deletingLastPathComponent()
        .appending(path: "../../../../../spec/tests/\(name).json")
        .standardized
    return try Data(contentsOf: fixture)
}

/// The checks a dependent's spreads ask of a base's fragment, which the
/// dependent generates in its own module: whether a deferred part arrived,
/// and the field errors inside a caught spread or a throwing value. Nothing
/// here imports the generated SPI.
@MainActor
@Suite("Checks of a base's fragment across modules")
struct ChecksAcrossModulesTests {
    @Test func a_deferred_spread_of_the_bases_fragment_reads_nil_before_its_part_and_the_bases_lens_after_it() async throws {
        let transport = ScriptedTransport()
        transport.drive(TestProfileQuery.name)
        let environment = Environment(transport: transport)
        environment.log = nil
        let handle = environment.handle(for: TestProfileQuery(id: "1"))
        let retention = handle.retain()
        #expect(await wait(until: { transport.driven.count == 1 }))
        let stream = try #require(transport.driven.first)
        #expect(stream.request.incremental, "the operation asks for its deferred part")

        stream.send(try testFixture("character-deferred-1"))
        #expect(await wait(until: { if case .ready = handle.phase { true } else { false } }))
        guard case .ready(let first) = handle.phase else {
            Issue.record("expected the first part, got \(handle.phase)")
            return
        }
        let before = try #require(first.character)
        #expect(before.name == "Rick Sanchez")
        #expect(before.testAppearances == nil, "the deferred part has not arrived")

        stream.send(try testFixture("character-deferred-2"))
        stream.complete()
        #expect(await wait(until: { handle.fetchTime != nil }))
        guard case .ready(let whole) = handle.phase else {
            Issue.record("expected the whole response, got \(handle.phase)")
            return
        }
        let appearances: TestAppearances_character = try #require(whole.character?.testAppearances)
        #expect(appearances.episode.map(\.name) == ["Pilot", "Lawnmower Dog"])
        #expect(appearances.episode.map(\.air_date) == ["December 2, 2013", "December 9, 2013"])
        _ = consume retention
    }

    /// The character of `CharacterCaughtQuery` over `response`.
    func caught(_ response: String) async throws -> CharacterCaughtQuery.Data.Character {
        let environment = Environment(transport: RecordedTransport([CharacterCaughtQuery.name: try testFixture(response)]))
        environment.log = nil
        try await environment.fetch(CharacterCaughtQuery(id: "1"))
        let handle = environment.handle(for: CharacterCaughtQuery(id: "1"), fetchPolicy: .storeOnly)
        guard case .ready(let data) = handle.phase else {
            Issue.record("expected the fetched data from the store, got \(handle.phase)")
            throw CancellationError()
        }
        return try #require(data.character)
    }

    @Test func a_caught_spread_of_the_bases_fragment_reads_the_bases_lens_when_nothing_errored() async throws {
        let character = try await caught("caught-spreads-1")
        guard case .success(let status) = character.status else {
            Issue.record("expected the base's lens, got \(character.status)")
            return
        }
        let lens: CharacterOrigin_character = status
        #expect(lens.name == "Rick Sanchez")
        #expect(lens.species == "Human")
        #expect(lens.origin?.name == "Earth (C-137)")
    }

    @Test func a_caught_spread_of_the_bases_fragment_reads_the_errors_at_its_field_and_inside_its_linked_field_as_the_failure() async throws {
        let character = try await caught("caught-spreads-1-errors")
        guard case .failure(let errors) = character.status else {
            Issue.record("expected the errors in the base's fragment, got \(character.status)")
            return
        }
        #expect(errors.errors.map(\.path).sorted() == ["character.origin.name", "character.species"])
        #expect(errors.errors.contains(FieldError(message: "origin name redacted", path: "character.origin.name")), "the origin's check is the nested one")
    }

    /// The character of `CharacterValueQuery` over `response`.
    func valued(_ response: String) async throws -> CharacterValueQuery.Data.Character {
        let environment = Environment(transport: RecordedTransport([CharacterValueQuery.name: try testFixture(response)]))
        environment.log = nil
        try await environment.fetch(CharacterValueQuery(id: "1"))
        let handle = environment.handle(for: CharacterValueQuery(id: "1"), fetchPolicy: .storeOnly)
        guard case .ready(let data) = handle.phase else {
            Issue.record("expected the fetched data from the store, got \(handle.phase)")
            throw CancellationError()
        }
        return try #require(data.character)
    }

    @Test func a_throwing_value_that_spreads_the_bases_value_reads_its_values_when_nothing_errored() async throws {
        let character = try await valued("caught-spreads-1")
        let value = try character.screensCharacterValue
        #expect(value.id == "1")
        let shared: SharedCharacterValue_character = value.sharedCharacterValue
        #expect(shared.name == "Rick Sanchez")
        #expect(shared.origin?.sharedOriginValue.name == "Earth (C-137)", "the base's value reads its own spread of the base's inner value")
    }

    @Test func a_throwing_value_that_spreads_the_bases_value_throws_the_error_inside_the_bases_inner_value() async throws {
        let character = try await valued("caught-spreads-1-errors")
        #expect(throws: FieldErrors([FieldError(message: "origin name redacted", path: "character.origin.name")])) {
            try character.screensCharacterValue
        }
    }
}
