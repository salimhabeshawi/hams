// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class QuestionsTest {
    private var time = 0L
    private var ids = 0
    private val board = QuestionBoard(now = { time }, newId = { "id${ids++}" })

    /** A listener's phone, joined to [board] through real encoding and encryption. */
    private inner class Phone(val deviceId: String, val name: String) {
        val inbox = QuestionInbox(now = { time }, newId = { "client-$deviceId-${ids++}" })
        val notices = mutableListOf<ChatNotice>()
        val received = StringBuilder()
        var link: ChatLink? = null
        private lateinit var up: Pair<ChatCipher, ChatCipher>
        private lateinit var down: Pair<ChatCipher, ChatCipher>

        fun connect(): Phone {
            val secret = ByteArray(32) { (ids + it).toByte() }
            val speaker = ChatCipher(secret, true)
            val listener = ChatCipher(secret, false)
            up = listener to speaker
            down = speaker to listener
            val hello = up.second.open(up.first.seal(inbox.hello()))
            link = ChatLink(board.join(deviceId, name, hello["token"] as? String))
            return this
        }

        fun disconnect() { link = null; inbox.offline() }

        fun send(request: ChatRequest): String? {
            request.message?.let(::deliver)
            return request.problem
        }

        fun deliver(message: Map<String, Any?>) {
            val token = link?.token ?: return
            val body = up.second.open(up.first.seal(message))
            when (body["op"]) {
                ChatOp.ASK -> {
                    val clientId = body["clientId"] as String
                    board.ask(token, clientId, body["text"] as String).problem?.let {
                        apply(mapOf("op" to ChatOp.REJECT, "clientId" to clientId, "reason" to it))
                    }
                }
                ChatOp.WITHDRAW -> board.withdraw(token, body["clientId"] as String)
                ChatOp.ANSWER -> board.answer(
                    token, body["id"] as String, body["text"] as? String,
                    (body["choice"] as? Number)?.toInt(),
                )
            }
        }

        fun sync() {
            link?.next(board)?.let(::apply)
        }

        private fun apply(message: Map<String, Any?>) {
            val body = down.second.open(down.first.seal(message))
            received.append(body)
            val (new, again) = inbox.apply(body)
            notices += new
            again.forEach(::deliver)
        }

        fun items() = inbox.state(0).items!!
        fun ask(text: String) = send(inbox.ask(text))
    }

    private val phones = mutableListOf<Phone>()
    private fun phone(id: String, name: String = "Kind River") =
        Phone(id, name).connect().also { phones += it; it.sync() }
    private fun syncAll() = phones.forEach { it.sync() }
    private fun later() { time += ChatLimits.INTERVAL_MS }

    @Test fun replyIsPrivateUntilSharedAndNeverShowsWhoAsked() {
        val asker = phone("device-a", "Kind River")
        val other = phone("device-b", "Calm Fern")
        assertNull(asker.ask("Why \"so\" \\ quiet?\n👩‍👧 ok"))
        syncAll()
        val question = board.items().single()
        assertEquals("Kind River", question.name)
        assertEquals("Why \"so\" \\ quiet?\n👩‍👧 ok", question.text)
        assertEquals("open", asker.items().single().state)

        assertNull(board.reply(question.id!!, "Because"))
        syncAll()
        assertEquals("Because", asker.items().single().reply)
        assertEquals(listOf(ChatNotice.REPLY), asker.notices)
        assertTrue(other.items().isEmpty())

        assertTrue(board.share(question.id!!, null, true))
        syncAll()
        assertEquals("Because", other.items().single().reply)
        assertEquals(false, other.items().single().mine)
        assertEquals(1, other.inbox.unreadCount())
        listOf("Kind River", "device-a", "client-device-a", asker.link!!.token).forEach {
            assertFalse("leaked $it", other.received.contains(it))
        }

        board.share(question.id!!, null, false)
        syncAll()
        assertTrue(other.items().isEmpty())
        assertEquals(1, asker.items().size)
    }

    @Test fun aQuestionWithoutATypedReplyCannotBeShared() {
        val asker = phone("a")
        asker.ask("Hello?")
        val id = board.items().single().id!!
        assertFalse(board.share(id, null, true))
        assertTrue(board.markAnswered(id))
        assertFalse(board.share(id, null, true))
        assertEquals("gone", board.reply(id, "late"))
        syncAll()
        assertEquals("answered", asker.items().single().state)
    }

    @Test fun limitsApplyOnBothPhones() {
        val asker = phone("a")
        assertEquals("empty", asker.ask(" \n "))
        assertEquals("too_long", asker.ask("x".repeat(301)))
        assertNull(asker.ask("😀".repeat(300)))
        syncAll()
        assertEquals("too_fast", asker.ask("again"))
        assertEquals("too_fast", board.ask(asker.link!!.token, "raw", "again").problem)
        repeat(4) { later(); assertNull(asker.ask("q$it")); syncAll() }
        later()
        assertEquals("too_many", asker.ask("sixth"))
        assertEquals("too_many", board.ask(asker.link!!.token, "raw", "sixth").problem)
        board.markAnswered(board.items().first().id!!)
        syncAll()
        assertNull(asker.ask("now it fits"))
        assertEquals("too_long", board.reply(board.items().last().id!!, "x".repeat(501)))
    }

    @Test fun reopeningTheAppDoesNotResetLimitsOrRevealOldQuestions() {
        val asker = phone("a")
        asker.ask("private")
        board.setStopped("a", true)
        // Same device id without the token: a restarted app, or a copied id.
        val again = phone("a")
        assertNotEquals(asker.link!!.token, again.link!!.token)
        assertTrue(again.items().isEmpty())
        assertEquals("stopped", again.ask("hello"))
        // Another device cannot use a token that is not its own.
        assertNotEquals(asker.link!!.token, board.join("b", "x", asker.link!!.token))
    }

    @Test fun stoppingAndSwitchingOff() {
        val asker = phone("a")
        val other = phone("b")
        board.setStopped("a", true)
        syncAll()
        assertEquals("stopped", asker.ask("hi"))
        assertNull(other.ask("hi"))
        board.setStopped("a", false)
        board.setEnabled(false)
        syncAll()
        assertEquals("off", asker.ask("hi"))
        assertNull(board.messageEveryone("still works"))
        syncAll()
        assertEquals("still works", asker.items().single().text)
        assertEquals(listOf(ChatNotice.MESSAGE), asker.notices)
    }

    @Test fun withdrawOnlyBeforeAnAnswer() {
        val asker = phone("a")
        val other = phone("b")
        asker.ask("one")
        syncAll()
        assertFalse(board.withdraw(other.link!!.token, "client-a"))
        asker.send(asker.inbox.withdraw(asker.items().single().id!!))
        syncAll()
        assertTrue(board.items().isEmpty())
        assertTrue(asker.items().isEmpty())
        assertEquals(0, board.unreadCount())
        later()
        asker.ask("two")
        syncAll()
        board.reply(board.items().single().id!!, "done")
        asker.send(asker.inbox.withdraw(asker.items().single().id!!))
        assertEquals(1, board.items().size)
    }

    @Test fun everythingSurvivesAReconnectAndLostQuestionsAreSentOnce() {
        val asker = phone("a")
        asker.ask("arrived")
        asker.disconnect()
        assertEquals("offline", asker.ask("no"))
        assertEquals("sending", asker.items().single().state)
        board.reply(board.items().single().id!!, "while away")
        val token = board.items().size
        asker.connect().sync()
        asker.sync()
        assertEquals(token, board.items().size)
        assertEquals("while away", asker.items().single().reply)
        assertEquals(listOf(ChatNotice.REPLY), asker.notices)

        later()
        // Accepted by the listener's phone, but lost before reaching the speaker.
        assertNotNull(asker.inbox.ask("lost").message)
        asker.disconnect()
        asker.connect().sync()
        asker.sync()
        assertEquals(listOf("arrived", "lost"), board.items().map { it.text })
        assertEquals("open", asker.items().last().state)
    }

    @Test fun aRefusedQuestionIsShownAsFailedAndCanBeDismissed() {
        val asker = phone("a")
        board.setEnabled(false)
        asker.ask("too late")
        val failed = asker.items().single()
        assertEquals("failed", failed.state)
        assertEquals("off", failed.problem)
        val dismissed = asker.inbox.withdraw(failed.id!!)
        assertNull(dismissed.problem)
        assertNull(dismissed.message)
        assertTrue(asker.items().isEmpty())
    }

    @Test fun choicesAreCountedOncePerListener() {
        val a = phone("a", "Kind River")
        val b = phone("b", "Calm Fern")
        assertEquals("choices", board.askEveryone("Ready?", listOf("Yes")))
        assertEquals("choices", board.askEveryone("Ready?", listOf("Yes", "Yes ")))
        assertEquals("choices", board.askEveryone("Ready?", List(7) { "c$it" }))
        assertNull(board.askEveryone("Ready?", listOf("Yes", "No")))
        assertEquals("already_open", board.askEveryone("More?", emptyList()))
        syncAll()
        assertEquals(listOf(ChatNotice.QUESTION), a.notices)
        val id = a.items().single().id!!
        assertNull(a.send(a.inbox.answer(id, null, 1)))
        assertFalse(board.answer(a.link!!.token, id, null, 0))
        assertFalse(board.answer(b.link!!.token, id, null, 2))
        syncAll()
        assertEquals(1L, a.items().single().myChoice)
        assertNull(b.items().single().totals)
        val answer = board.items().single().answers!!.single()
        assertEquals("Kind River", answer.name)

        board.share(id, null, true)
        syncAll()
        assertEquals(listOf(0L, 1L), b.items().single().totals)
        assertFalse(b.received.contains("Kind River"))
        board.closePoll(id)
        syncAll()
        assertEquals("gone", b.send(b.inbox.answer(id, null, 0)))
        // Someone who joins late still sees what was shared.
        assertEquals(listOf(0L, 1L), phone("c").items().single().totals)
    }

    @Test fun oneTypedAnswerCanBeSharedWithoutAName() {
        val a = phone("a", "Kind River")
        val b = phone("b")
        board.askEveryone("What next?", emptyList())
        syncAll()
        val id = a.items().single().id!!
        assertEquals("empty", a.send(a.inbox.answer(id, " ", null)))
        assertNull(a.send(a.inbox.answer(id, "A break", null)))
        val answer = board.items().single().answers!!.single()
        assertFalse(board.share(id, "unknown", true))
        assertTrue(board.share(id, answer.id, true))
        syncAll()
        assertEquals("A break", b.items().single().sharedAnswer)
        assertFalse(b.received.contains("Kind River"))
        assertFalse(b.received.contains(answer.id!!))
    }

    @Test fun unreadCountsStopWhileWatching() {
        val a = phone("a")
        a.ask("one")
        assertEquals(listOf("one"), board.unreadQuestions().map { it.text })
        board.watching = true
        assertEquals(0, board.unreadCount())
        later()
        syncAll()
        a.ask("two")
        assertEquals(0, board.unreadCount())
        board.watching = false
        board.askEveryone("?", emptyList())
        syncAll()
        a.send(a.inbox.answer(a.items().last().id!!, "x", null))
        // Answers raise the count but never become notifications.
        assertEquals(1, board.unreadCount())
        assertTrue(board.unreadQuestions().isEmpty())
    }

    @Test fun blockingDropsOnlyWaitingQuestions() {
        val a = phone("a")
        a.ask("answered")
        board.reply(board.items().single().id!!, "yes")
        later()
        syncAll()
        a.ask("waiting")
        board.dropWaiting("a")
        assertEquals(listOf("answered"), board.items().map { it.text })
        assertEquals(0, board.unreadCount())
    }

    @Test fun clearingErasesEverything() {
        val a = phone("a")
        a.ask("secret")
        syncAll()
        a.inbox.clear()
        assertTrue(a.items().isEmpty())
        assertNull(a.inbox.hello()["token"])
    }

    @Test fun updatesCarryOnlyChanges() {
        val a = phone("a")
        board.messageEveryone("first")
        a.sync()
        assertNull(a.link!!.next(board))
        board.messageEveryone("second")
        val update = a.link!!.next(board)!!
        assertEquals(false, update["reset"])
        assertEquals(1, (update["put"] as List<*>).size)
    }

    @Test fun theLargestUpdateFitsInOneFrame() {
        repeat(200) { board.messageEveryone("😀".repeat(500)) }
        val link = ChatLink(board.join("a", "x", null))
        val data = ChatCipher(ByteArray(32), true).seal(link.next(board)!!)
        LengthPrefixedJsonCodec().frame(mapOf("type" to JoinProtocol.CHAT, "data" to data))
    }

    @Test fun cipherRejectsReplayReflectionAndOtherListeners() {
        val secret = ByteArray(32) { 1 }
        val speaker = ChatCipher(secret, true)
        val sealed = ChatCipher(secret, false).seal(mapOf("text" to "hello there"))
        assertFalse(sealed.contains("hello"))
        assertThrows(Exception::class.java) { ChatCipher(secret, false).open(sealed) }
        assertThrows(Exception::class.java) { ChatCipher(ByteArray(32) { 2 }, true).open(sealed) }
        assertEquals("hello there", speaker.open(sealed)["text"])
        assertThrows(Exception::class.java) { speaker.open(sealed) }
    }

    @Test fun jsonReadsListsAndRefusesDeepNesting() {
        val value = mapOf("a" to listOf("x", 1L, null, true, mapOf("b" to emptyList<Any>())))
        assertEquals(value, Json.decode(Json.encode(value)))
        assertThrows(IllegalArgumentException::class.java) {
            Json.decode(("{\"a\":" + "[".repeat(100_000)).toByteArray())
        }
    }

    @Test fun alertsAreLimited() {
        val limiter = AlertLimiter(now = { time })
        assertTrue(limiter.allow())
        time += 9_999
        assertFalse(limiter.allow())
        time += 1
        assertTrue(limiter.allow())
    }
}
