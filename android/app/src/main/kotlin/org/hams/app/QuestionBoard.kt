// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import java.nio.charset.StandardCharsets
import java.util.UUID

object ChatLimits {
    const val QUESTION = 300
    const val REPLY = 500
    const val CHOICE = 80
    const val MIN_CHOICES = 2
    const val MAX_CHOICES = 6
    const val MAX_OPEN = 5
    const val INTERVAL_MS = 15_000L
    /** Network delay can bring two questions closer together than they were sent. */
    const val GRACE_MS = 1_000L
    /** Keeps the largest possible update below the control channel's frame limit. */
    const val MAX_VISIBLE = 150

    /** Lengths are counted in code points, as the input fields do. */
    fun problem(text: String, max: Int): String? = when {
        text.isEmpty() -> "empty"
        text.codePointCount(0, text.length) > max -> "too_long"
        else -> null
    }

    fun clean(raw: String): String = buildString(raw.length) {
        raw.forEach { append(if (it != '\n' && it.isISOControl()) ' ' else it) }
    }.trim()
}

/** Message names used inside the encrypted `CHAT` envelope. */
object ChatOp {
    const val HELLO = "HELLO"
    const val ASK = "ASK"
    const val WITHDRAW = "WITHDRAW"
    const val ANSWER = "ANSWER"
    const val SYNC = "SYNC"
    const val REJECT = "REJECT"
}

/**
 * Encrypts chat for one connection. The key comes from that connection's own
 * key agreement, so no other listener can read it. A counter per direction makes
 * replayed, reordered or reflected messages fail. Calls to [seal] must happen in
 * sending order.
 */
class ChatCipher(sharedSecret: ByteArray, private val speaker: Boolean) {
    private val key = HamsCrypto.hkdfSha256(
        sharedSecret, info = "hams-chat".toByteArray(StandardCharsets.UTF_8), length = 16,
    )
    private var sent = 0L
    private var received = 0L

    @Synchronized fun seal(message: Map<String, Any?>): String =
        HamsBase64.encode(HamsCrypto.wrap(key, Json.encode(message), aad(speaker, sent++)))

    @Synchronized fun open(data: String): Map<String, Any?> =
        Json.decode(HamsCrypto.unwrap(key, HamsBase64.decode(data), aad(!speaker, received++)))

    private fun aad(fromSpeaker: Boolean, counter: Long): ByteArray =
        "hams-chat:${if (fromSpeaker) "speaker" else "listener"}:$counter"
            .toByteArray(StandardCharsets.UTF_8)
}

data class UnreadQuestion(val id: String, val name: String, val text: String)

/** [added] is false when a question was refused or had already arrived. */
data class AskOutcome(val problem: String?, val added: Boolean)

/**
 * The speaker's questions, messages and answers. Held in memory for one session.
 *
 * A listener's private items belong to a random token that only the speaker and
 * that listener know. The device id is not enough to read them, because it is
 * sent unencrypted while joining. Limits do follow the device id, so reopening
 * the app does not reset them.
 */
class QuestionBoard(
    enabled: Boolean = true,
    private val now: () -> Long = { System.nanoTime() / 1_000_000 },
    private val newId: () -> String = { UUID.randomUUID().toString() },
) {
    private class Participant(val deviceId: String, val name: String)

    private sealed class Entry(val id: String, val order: Long, val text: String)

    private class Question(
        id: String, order: Long, text: String,
        val token: String, val deviceId: String, val name: String, val clientId: String,
    ) : Entry(id, order, text) {
        var answered = false
        var reply: String? = null
        var shared = false
    }

    private class Message(id: String, order: Long, text: String) : Entry(id, order, text)

    private class Answer(
        val id: String, val token: String, val deviceId: String, val name: String,
        val text: String?, val choice: Int?,
    )

    private class Poll(id: String, order: Long, text: String, val choices: List<String>) :
        Entry(id, order, text) {
        var open = true
        var totalsShared = false
        var sharedAnswer: String? = null
        val answers = LinkedHashMap<String, Answer>()

        fun totals(): List<Int> =
            choices.indices.map { index -> answers.values.count { it.choice == index } }
    }

    private val participants = HashMap<String, Participant>()
    private val entries = LinkedHashMap<String, Entry>()
    private val lastAsked = HashMap<String, Long>()
    private val stopped = HashSet<String>()
    private val unread = LinkedHashSet<String>()
    private var unreadAnswers = 0
    private var order = 0L

    @get:Synchronized var enabled = enabled
        private set

    /** While the speaker is looking at the list, nothing counts as unread. */
    @get:Synchronized @set:Synchronized var watching = false
        set(value) {
            field = value
            if (value) {
                unread.clear()
                unreadAnswers = 0
            }
        }

    @Synchronized fun setEnabled(value: Boolean) { enabled = value }

    // -------------------------------------------------------------- listeners

    /** Returns the token to keep using: [token] itself when it is still valid. */
    @Synchronized fun join(deviceId: String, name: String, token: String?): String {
        val known = token?.let { participants[it] }
        val current = if (known?.deviceId == deviceId) token else newId()
        participants[current] = Participant(deviceId, name)
        return current
    }

    @Synchronized fun ask(token: String, clientId: String, raw: String): AskOutcome {
        val asker = participants[token] ?: return AskOutcome("unavailable", false)
        if (clientId.isEmpty() || clientId.length > 64) return AskOutcome("unavailable", false)
        // Sent again after a reconnect, because the confirmation was lost.
        if (question(token, clientId) != null) return AskOutcome(null, false)
        val text = ChatLimits.clean(raw)
        val last = lastAsked[asker.deviceId]
        val problem = ChatLimits.problem(text, ChatLimits.QUESTION) ?: when {
            !enabled -> "off"
            asker.deviceId in stopped -> "stopped"
            openCount(asker.deviceId) >= ChatLimits.MAX_OPEN -> "too_many"
            last != null && now() - last < ChatLimits.INTERVAL_MS - ChatLimits.GRACE_MS -> "too_fast"
            else -> null
        }
        if (problem != null) return AskOutcome(problem, false)
        lastAsked[asker.deviceId] = now()
        val question = Question(
            newId(), order++, text, token, asker.deviceId, asker.name, clientId,
        )
        entries[question.id] = question
        if (!watching) unread.add(question.id)
        return AskOutcome(null, true)
    }

    @Synchronized fun withdraw(token: String, clientId: String): Boolean {
        val question = question(token, clientId) ?: return false
        if (question.answered) return false
        remove(question.id)
        return true
    }

    @Synchronized fun answer(token: String, pollId: String, raw: String?, choice: Int?): Boolean {
        val from = participants[token] ?: return false
        val poll = entries[pollId] as? Poll ?: return false
        if (!poll.open || from.deviceId in poll.answers) return false
        val text = raw?.let(ChatLimits::clean)
        if (poll.choices.isEmpty()) {
            if (text == null || ChatLimits.problem(text, ChatLimits.QUESTION) != null) return false
        } else if (choice == null || choice !in poll.choices.indices) {
            return false
        }
        poll.answers[from.deviceId] = Answer(
            newId(), token, from.deviceId, from.name,
            text.takeIf { poll.choices.isEmpty() }, choice.takeIf { poll.choices.isNotEmpty() },
        )
        if (!watching) unreadAnswers++
        return true
    }

    /** Everything one listener may see. Never contains another listener's identity. */
    @Synchronized fun view(token: String): Map<String, Map<String, Any?>> {
        val viewer = participants[token] ?: return emptyMap()
        return entries.values.mapNotNull { entry ->
            when (entry) {
                is Question -> questionView(entry, token)
                is Message -> mapOf("kind" to "message", "text" to entry.text)
                is Poll -> pollView(entry, token, viewer.deviceId)
            }?.let { entry.id to it + mapOf("id" to entry.id, "order" to entry.order) }
        }.takeLast(ChatLimits.MAX_VISIBLE).toMap()
    }

    private fun questionView(question: Question, token: String): Map<String, Any?>? {
        val mine = question.token == token
        if (!mine && !question.shared) return null
        val view = mapOf(
            "kind" to "question",
            "text" to question.text,
            "reply" to question.reply,
            "answered" to question.answered,
            "shared" to question.shared,
            "mine" to mine,
        )
        return if (mine) view + ("clientId" to question.clientId) else view
    }

    private fun pollView(poll: Poll, token: String, deviceId: String): Map<String, Any?> {
        val answer = poll.answers[deviceId]
        val own = answer?.takeIf { it.token == token }
        return mapOf(
            "kind" to "poll",
            "text" to poll.text,
            "choices" to poll.choices,
            "open" to poll.open,
            "done" to (answer != null),
            "myText" to own?.text,
            "myChoice" to own?.choice,
            "totals" to if (poll.totalsShared) poll.totals() else null,
            "sharedAnswer" to poll.answers.values.firstOrNull { it.id == poll.sharedAnswer }?.text,
        )
    }

    @Synchronized fun canAsk(token: String): Boolean =
        participants[token]?.let { it.deviceId !in stopped } == true

    // ---------------------------------------------------------------- speaker

    @Synchronized fun reply(id: String, raw: String): String? {
        val question = entries[id] as? Question ?: return "gone"
        if (question.answered) return "gone"
        val text = ChatLimits.clean(raw)
        ChatLimits.problem(text, ChatLimits.REPLY)?.let { return it }
        question.reply = text
        question.answered = true
        unread.remove(id)
        return null
    }

    @Synchronized fun markAnswered(id: String): Boolean {
        val question = entries[id] as? Question ?: return false
        question.answered = true
        unread.remove(id)
        return true
    }

    /** Shares a reply, the totals, or with [answerId] one typed answer. */
    @Synchronized fun share(id: String, answerId: String?, shared: Boolean): Boolean =
        when (val entry = entries[id]) {
            is Question -> (entry.reply != null).also { if (it) entry.shared = shared }
            is Poll -> when {
                entry.choices.isNotEmpty() -> true.also { entry.totalsShared = shared }
                entry.answers.values.none { it.id == answerId } -> false
                else -> true.also { entry.sharedAnswer = if (shared) answerId else null }
            }
            else -> false
        }

    @Synchronized fun messageEveryone(raw: String): String? {
        val text = ChatLimits.clean(raw)
        ChatLimits.problem(text, ChatLimits.REPLY)?.let { return it }
        Message(newId(), order++, text).let { entries[it.id] = it }
        return null
    }

    /** No [rawChoices] means typed answers. */
    @Synchronized fun askEveryone(raw: String, rawChoices: List<String>): String? {
        val text = ChatLimits.clean(raw)
        ChatLimits.problem(text, ChatLimits.QUESTION)?.let { return it }
        if (entries.values.any { it is Poll && it.open }) return "already_open"
        val choices = rawChoices.map(ChatLimits::clean)
        if (choices.isNotEmpty()) {
            if (choices.size !in ChatLimits.MIN_CHOICES..ChatLimits.MAX_CHOICES) return "choices"
            if (choices.distinct().size != choices.size) return "choices"
            choices.forEach { choice ->
                ChatLimits.problem(choice, ChatLimits.CHOICE)?.let { return "choices" }
            }
        }
        Poll(newId(), order++, text, choices).let { entries[it.id] = it }
        return null
    }

    @Synchronized fun closePoll(id: String) { (entries[id] as? Poll)?.open = false }

    @Synchronized fun setStopped(deviceId: String, value: Boolean) {
        if (value) stopped.add(deviceId) else stopped.remove(deviceId)
    }

    @Synchronized fun isStopped(deviceId: String): Boolean = deviceId in stopped

    /** A blocked listener's waiting questions no longer need the speaker. */
    @Synchronized fun dropWaiting(deviceId: String) {
        entries.values.filter { it is Question && it.deviceId == deviceId && !it.answered }
            .map { it.id }.forEach(::remove)
    }

    @Synchronized fun unreadQuestions(): List<UnreadQuestion> = unread.mapNotNull { id ->
        (entries[id] as? Question)?.let { UnreadQuestion(id, it.name, it.text) }
    }

    @Synchronized fun unreadCount(): Int = unread.size + unreadAnswers

    @Synchronized fun items(): List<ChatItem> = entries.values.map { entry ->
        when (entry) {
            is Question -> ChatItem(
                id = entry.id, kind = "question", text = entry.text, name = entry.name,
                deviceId = entry.deviceId, state = if (entry.answered) "answered" else "open",
                reply = entry.reply, shared = entry.shared, stopped = entry.deviceId in stopped,
            )
            is Message -> ChatItem(id = entry.id, kind = "message", text = entry.text)
            is Poll -> ChatItem(
                id = entry.id, kind = "poll", text = entry.text,
                state = if (entry.open) "open" else "closed", shared = entry.totalsShared,
                choices = entry.choices, totals = entry.totals().map { it.toLong() },
                answers = entry.answers.values.map {
                    ChatAnswer(
                        id = it.id, name = it.name, deviceId = it.deviceId, text = it.text,
                        choice = it.choice?.toLong(), shared = it.id == entry.sharedAnswer,
                    )
                },
            )
        }
    }

    private fun remove(id: String) {
        entries.remove(id)
        unread.remove(id)
    }

    private fun question(token: String, clientId: String): Question? =
        entries.values.firstOrNull {
            it is Question && it.token == token && it.clientId == clientId
        } as? Question

    private fun openCount(deviceId: String): Int =
        entries.values.count { it is Question && it.deviceId == deviceId && !it.answered }
}

/** Remembers what one connection was sent, so later updates carry only changes. */
class ChatLink(val token: String) {
    private var sentItems: Map<String, Map<String, Any?>>? = null
    private var sentStatus: Pair<Boolean, Boolean>? = null

    /** The next update for this listener, or null when nothing changed. */
    fun next(board: QuestionBoard): Map<String, Any?>? {
        val items = board.view(token)
        val status = board.enabled to board.canAsk(token)
        val before = sentItems
        val put = items.filter { (id, item) -> before?.get(id) != item }.values.toList()
        val drop = before.orEmpty().keys.filter { it !in items }
        if (before != null && put.isEmpty() && drop.isEmpty() && status == sentStatus) return null
        sentItems = items
        sentStatus = status
        return mapOf(
            "op" to ChatOp.SYNC, "reset" to (before == null), "token" to token,
            "enabled" to status.first, "canAsk" to status.second, "put" to put, "drop" to drop,
        )
    }
}

/** Lets an alert make noise at most once per interval. */
class AlertLimiter(
    private val intervalMs: Long = 10_000,
    private val now: () -> Long = { System.nanoTime() / 1_000_000 },
) {
    private var last: Long? = null

    @Synchronized fun allow(): Boolean {
        val time = now()
        if (last?.let { time - it < intervalMs } == true) return false
        last = time
        return true
    }
}
