import Baton

/// The base's fragments that a dependent spreads under `@defer` and under
/// `@catch`. The deferred one keeps the name the test schema's recorded
/// deferred parts are labelled with, so the dependent reads those parts
/// unchanged.
public struct CharacterDetails {
    @Fragment("""
        fragment TestAppearances_character on Character {
          episode { name air_date }
        }
        """)
    public var appearances: TestAppearances_character

    /// A fragment whose fields can error at its top level and inside a
    /// linked field.
    @Fragment("""
        fragment CharacterOrigin_character on Character {
          name
          species
          origin { name }
        }
        """)
    public var origin: CharacterOrigin_character

    public init(appearances: TestAppearances_character, origin: CharacterOrigin_character) {
        self.appearances = appearances
        self.origin = origin
    }
}

/// The base's values: a character's value that spreads its origin's value,
/// so an error in the origin is an error of the character's value.
public struct CharacterValues {
    @Fragment("""
        fragment SharedOriginValue_location on Location @inline {
          id
          name
        }
        """)
    public var originValue: SharedOriginValue_location

    @Fragment("""
        fragment SharedCharacterValue_character on Character @inline {
          id
          name
          origin { ...SharedOriginValue_location }
        }
        """)
    public var characterValue: SharedCharacterValue_character

    public init(originValue: SharedOriginValue_location, characterValue: SharedCharacterValue_character) {
        self.originValue = originValue
        self.characterValue = characterValue
    }
}
