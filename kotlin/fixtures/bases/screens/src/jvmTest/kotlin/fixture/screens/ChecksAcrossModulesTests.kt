package fixture.screens

import baton.Environment
import baton.FetchPolicy
import baton.FieldError
import baton.FieldErrors
import baton.Phase
import baton.Store
import baton.testing.RecordedTransport
import baton.testing.ScriptedTransport
import fixture.shared.CharacterOrigin_character
import fixture.shared.SharedCharacterValue_character
import fixture.shared.TestAppearances_character
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest

/**
 * The checks a dependent's spreads ask of a base's fragment, which the
 * dependent generates in its own module: whether a deferred part arrived,
 * and the field errors inside a caught spread or a throwing value. Nothing
 * here opts in to the generated contract.
 */
class ChecksAcrossModulesTests {
    /** A response the test schema's tests recorded, under `spec/tests/`. */
    private fun fixture(name: String): ByteArray = File(System.getProperty("baton.spec"), "tests/$name.json").readBytes()

    @OptIn(ExperimentalCoroutinesApi::class)
    @Test
    fun `a deferred spread of the base's fragment reads null before its part and the base's lens after it`() = runTest {
        val transport = ScriptedTransport()
        transport.drive(TestProfileQuery.name)
        val dispatcher = StandardTestDispatcher(testScheduler)
        val environment = Environment(transport, null, Store(), dispatcher, dispatcher)
        val handle = environment.handle(TestProfileQuery(id = "1"))
        val hold = handle.retain()
        runCurrent()
        val stream = transport.driven.single()
        assertTrue(stream.request.incremental, "the operation asks for its deferred part")

        stream.send(fixture("character-deferred-1"))
        runCurrent()
        val before = assertNotNull(assertIs<Phase.Ready<TestProfileQuery.Data>>(handle.phase).data.character)
        assertEquals("Rick Sanchez", before.name)
        assertNull(before.testAppearances, "the deferred part has not arrived")

        stream.send(fixture("character-deferred-2"))
        stream.complete()
        runCurrent()
        assertNotNull(handle.fetchTime, "the completed stream dated the operation")
        val whole = assertNotNull(assertIs<Phase.Ready<TestProfileQuery.Data>>(handle.phase).data.character)
        val appearances: TestAppearances_character = assertNotNull(whole.testAppearances)
        assertEquals(listOf<String?>("Pilot", "Lawnmower Dog"), appearances.episode.map { it.name })
        assertEquals(listOf<String?>("December 2, 2013", "December 9, 2013"), appearances.episode.map { it.air_date })
        hold.release()
        environment.end()
    }

    /** The character of `CharacterCaughtQuery` over `response`. */
    private suspend fun TestScope.caught(response: String, read: (CharacterCaughtQuery.Data.Character) -> Unit) {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val environment = Environment(RecordedTransport(mapOf(CharacterCaughtQuery.name to fixture(response))), null, Store(), dispatcher, dispatcher)
        environment.log = null
        environment.fetch(CharacterCaughtQuery(id = "1"))
        val handle = environment.handle(CharacterCaughtQuery(id = "1"), FetchPolicy.STORE_ONLY)
        read(assertNotNull(assertIs<Phase.Ready<CharacterCaughtQuery.Data>>(handle.phase).data.character))
        environment.end()
    }

    @Test
    fun `a caught spread of the base's fragment reads the base's lens when nothing errored`() = runTest {
        caught("caught-spreads-1") { character ->
            val status: CharacterOrigin_character = character.status.getOrThrow()
            assertEquals("Rick Sanchez", status.name)
            assertEquals("Human", status.species)
            assertEquals("Earth (C-137)", status.origin?.name)
        }
    }

    @Test
    fun `a caught spread of the base's fragment reads the errors at its field and inside its linked field as the failure`() = runTest {
        caught("caught-spreads-1-errors") { character ->
            val errors = assertIs<FieldErrors>(character.status.exceptionOrNull(), "expected the errors in the base's fragment")
            assertEquals(listOf("character.origin.name", "character.species"), errors.errors.map { it.path }.sorted())
            assertTrue(FieldError("origin name redacted", "character.origin.name") in errors.errors, "the origin's check is the nested one")
        }
    }

    /** The character of `CharacterValueQuery` over `response`. */
    private suspend fun TestScope.valued(response: String, read: (CharacterValueQuery.Data.Character) -> Unit) {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val environment = Environment(RecordedTransport(mapOf(CharacterValueQuery.name to fixture(response))), null, Store(), dispatcher, dispatcher)
        environment.log = null
        environment.fetch(CharacterValueQuery(id = "1"))
        val handle = environment.handle(CharacterValueQuery(id = "1"), FetchPolicy.STORE_ONLY)
        read(assertNotNull(assertIs<Phase.Ready<CharacterValueQuery.Data>>(handle.phase).data.character))
        environment.end()
    }

    @Test
    fun `a throwing value that spreads the base's value reads its values when nothing errored`() = runTest {
        valued("caught-spreads-1") { character ->
            val value = character.screensCharacterValue
            assertEquals("1", value.id)
            val shared: SharedCharacterValue_character = value.sharedCharacterValue
            assertEquals("Rick Sanchez", shared.name)
            assertEquals("Earth (C-137)", shared.origin?.sharedOriginValue?.name, "the base's value reads its own spread of the base's inner value")
        }
    }

    @Test
    fun `a throwing value that spreads the base's value throws the error inside the base's inner value`() = runTest {
        valued("caught-spreads-1-errors") { character ->
            val thrown = assertFailsWith<FieldErrors> { character.screensCharacterValue }
            assertEquals(listOf(FieldError("origin name redacted", "character.origin.name")), thrown.errors)
        }
    }
}
