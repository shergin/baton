package fixture.screens

import baton.Fragment
import baton.Query

/**
 * The dependent's operation that spreads the base's fragment under `@defer`.
 * It keeps the name the test schema's recorded deferred parts are labelled
 * with.
 */
@Query(
    $$"""
    query TestProfileQuery($id: ID!) {
      character(id: $id) {
        id
        name
        ...TestAppearances_character @defer
      }
    }
    """,
)
fun deferredScreen(query: TestProfileQuery): String = query.id

/** The dependent's operation that catches the base's fragment under an alias. */
@Query(
    $$"""
    query CharacterCaughtQuery($id: ID!) {
      character(id: $id) {
        id
        ... @alias(as: "status") @catch { ...CharacterOrigin_character }
      }
    }
    """,
)
fun caughtScreen(query: CharacterCaughtQuery): String = query.id

/** The dependent's value under `@throwOnFieldError`, which spreads the base's value. */
@Fragment(
    """
    fragment ScreensCharacterValue_character on Character @inline @throwOnFieldError {
      id
      ...SharedCharacterValue_character
    }
    """,
)
fun screensValue(character: ScreensCharacterValue_character): String? = character.id

/** The dependent's operation that reads its value. */
@Query(
    $$"""
    query CharacterValueQuery($id: ID!) {
      character(id: $id) { ...ScreensCharacterValue_character }
    }
    """,
)
fun valueScreen(query: CharacterValueQuery): String = query.id
