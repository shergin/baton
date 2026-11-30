import Baton
import Shared

/// The dependent's documents over the base's fragments: a spread under
/// `@defer`, a spread caught under an alias, and a value under
/// `@throwOnFieldError` that spreads the base's value. The deferred query
/// keeps the name the test schema's recorded deferred parts are labelled
/// with.
@MainActor
struct CharacterDetailsScreen {
    @Query("""
        query TestProfileQuery($id: ID!) {
          character(id: $id) {
            id
            name
            ...TestAppearances_character @defer
          }
        }
        """)
    var deferred: TestProfileQuery

    @Query("""
        query CharacterCaughtQuery($id: ID!) {
          character(id: $id) {
            id
            ... @alias(as: "status") @catch { ...CharacterOrigin_character }
          }
        }
        """)
    var caught: CharacterCaughtQuery

    @Fragment("""
        fragment ScreensCharacterValue_character on Character @inline @throwOnFieldError {
          id
          ...SharedCharacterValue_character
        }
        """)
    var value: ScreensCharacterValue_character

    @Query("""
        query CharacterValueQuery($id: ID!) {
          character(id: $id) {
            ...ScreensCharacterValue_character
          }
        }
        """)
    var valueQuery: CharacterValueQuery
}
