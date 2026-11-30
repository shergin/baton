package fixture.shared

import baton.Fragment

/**
 * The base's fragment a dependent spreads under `@defer`. It keeps the name
 * the test schema's recorded deferred parts are labelled with, so the
 * dependent reads those parts unchanged.
 */
@Fragment(
    """
    fragment TestAppearances_character on Character {
      episode { name air_date }
    }
    """,
)
fun appearances(character: TestAppearances_character): List<String?> = character.episode.map { it.name }

/** The base's fragment a dependent spreads under `@catch`: its fields can error at its top level and inside a linked field. */
@Fragment(
    """
    fragment CharacterOrigin_character on Character {
      name
      species
      origin { name }
    }
    """,
)
fun characterOrigin(character: CharacterOrigin_character): String? = character.origin?.name

/** The base's inner value, which its character's value spreads. */
@Fragment(
    """
    fragment SharedOriginValue_location on Location @inline {
      id
      name
    }
    """,
)
fun originValue(origin: SharedOriginValue_location): String? = origin.name

/** The base's value of a character, whose errors include those of its origin's value. */
@Fragment(
    """
    fragment SharedCharacterValue_character on Character @inline {
      id
      name
      origin { ...SharedOriginValue_location }
    }
    """,
)
fun characterValue(character: SharedCharacterValue_character): String? = character.name
