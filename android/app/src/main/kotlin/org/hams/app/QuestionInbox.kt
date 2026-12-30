// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import java.util.UUID

/** Something new from the speaker that deserves a notification. */
enum class ChatNotice { REPLY, MESSAGE, QUESTION }

/** [message] is what to send; it is null when there is a [problem]. */
data class ChatRequest(val problem: String?, val message: Map<String, Any?>? = null)

/**
 * What one listener sees. The speaker's phone decides; this mirrors it and keeps
 * unconfirmed questions so they can be sent again after a reconnect.
 */
class QuestionInbox(
    private val now: () -> Long = { System.nanoTime() / 1_000_000 },
    private val newId: () -> String = { UUID.randomUUID().toString() },
) {
    private class Outgoing(val text: String, var problem: String? = null)

    private var token: String? = null
    private var online = false
    private var enabled = false
    private var canAsk = false
    private val items = LinkedHashMap<String, Map<String, Any?>>()
    private val outbox = LinkedHashMap<String, Outgoing>()
    private var lastAsked: Long? = null
    private var unread = 0

    @get:Synchronized @set:Synchronized var watching = false
        set(value) {
            field = value
            if (value) unread = 0
        }

    @Synchronized fun hello(): Map<String, Any?> = mapOf("op" to ChatOp.HELLO, "token" to token)

    /** The connection dropped. Items stay readable until it returns. */
    @Synchronized fun offline() { online = false }

    @Synchronized fun clear() {
        token = null
        online = false
        enabled = false
        canAsk = false
        items.clear()
        outbox.clear()
        lastAsked = null
        unread = 0
    }

    /** Applies an update. Returns what is new, and what has to be sent again. */
    @Synchronized fun apply(message: Map<String, Any?>): Pair<Set<ChatNotice>, List<Map<String, Any?>>> {
        when (message["op"]) {
            ChatOp.REJECT -> outbox[message["clientId"] as? String]?.problem =
                message["reason"]?.toString() ?: "unavailable"
            ChatOp.SYNC -> return applySync(message)
        }
        return emptySet<ChatNotice>() to emptyList()
    }

    private fun applySync(
        message: Map<String, Any?>,
    ): Pair<Set<ChatNotice>, List<Map<String, Any?>>> {
        val reset = message["reset"] == true
        val before = HashMap(items)
        if (reset) items.clear()
        token = message["token"] as? String
        online = true
        enabled = message["enabled"] == true
        canAsk = message["canAsk"] == true
        val notices = LinkedHashSet<ChatNotice>()
        (message["put"] as? List<*>).orEmpty().forEach { value ->
            @Suppress("UNCHECKED_CAST")
            val item = value as? Map<String, Any?> ?: return@forEach
            val id = item["id"] as? String ?: return@forEach
            items[id] = item
            (item["clientId"] as? String)?.let(outbox::remove)
            val notice = noticeFor(before[id], item)
            if (notice != null) notices.add(notice)
            if (!watching && (notice != null || newlyShared(before[id], item))) unread++
        }
        (message["drop"] as? List<*>).orEmpty().forEach { items.remove(it as? String) }
        val again = if (reset) {
            outbox.filterValues { it.problem == null }.map { (id, out) -> askMessage(id, out.text) }
        } else {
            emptyList()
        }
        return notices to again
    }

    private fun noticeFor(old: Map<String, Any?>?, item: Map<String, Any?>): ChatNotice? = when {
        item["mine"] == true ->
            ChatNotice.REPLY.takeIf { item["answered"] == true && old?.get("answered") != true }
        old != null -> null
        item["kind"] == "message" -> ChatNotice.MESSAGE
        item["kind"] == "poll" && item["open"] == true && item["done"] != true -> ChatNotice.QUESTION
        else -> null
    }

    private fun newlyShared(old: Map<String, Any?>?, item: Map<String, Any?>): Boolean =
        (item["kind"] == "question" && item["mine"] != true && old == null) ||
            (item["totals"] != null && old?.get("totals") == null) ||
            (item["sharedAnswer"] != null && item["sharedAnswer"] != old?.get("sharedAnswer"))

    @Synchronized fun ask(raw: String): ChatRequest {
        val text = ChatLimits.clean(raw)
        val waiting = items.values.count { it["mine"] == true && it["answered"] != true } +
            outbox.values.count { it.problem == null }
        val problem = ChatLimits.problem(text, ChatLimits.QUESTION) ?: when {
            !online -> "offline"
            !enabled -> "off"
            !canAsk -> "stopped"
            waiting >= ChatLimits.MAX_OPEN -> "too_many"
            lastAsked?.let { now() - it < ChatLimits.INTERVAL_MS } == true -> "too_fast"
            else -> null
        }
        if (problem != null) return ChatRequest(problem)
        val clientId = newId()
        lastAsked = now()
        outbox[clientId] = Outgoing(text)
        return ChatRequest(null, askMessage(clientId, text))
    }

    /** [id] is an item, or a question that has not been confirmed yet. */
    @Synchronized fun withdraw(id: String): ChatRequest {
        val pending = outbox.remove(id)
        if (pending?.problem != null) return ChatRequest(null)
        val clientId = if (pending != null) id else items[id]?.get("clientId") as? String
        if (clientId == null) return ChatRequest("gone")
        if (!online) return ChatRequest("offline")
        return ChatRequest(null, mapOf("op" to ChatOp.WITHDRAW, "clientId" to clientId))
    }

    @Synchronized fun answer(id: String, raw: String?, choice: Int?): ChatRequest {
        val poll = items[id] ?: return ChatRequest("gone")
        if (poll["open"] != true || poll["done"] == true) return ChatRequest("gone")
        if (!online) return ChatRequest("offline")
        val text = raw?.let(ChatLimits::clean)
        if (choice == null) {
            ChatLimits.problem(text.orEmpty(), ChatLimits.QUESTION)?.let { return ChatRequest(it) }
        }
        return ChatRequest(
            null, mapOf("op" to ChatOp.ANSWER, "id" to id, "text" to text, "choice" to choice),
        )
    }

    @Synchronized fun unreadCount(): Int = unread

    @Synchronized fun state(revision: Long): ChatState = ChatState(
        revision = revision, online = online, enabled = enabled, canAsk = canAsk,
        items = items.values.sortedBy { (it["order"] as? Number)?.toLong() ?: 0 }.map(::item) +
            outbox.map { (id, out) ->
                ChatItem(
                    id = id, kind = "question", text = out.text, mine = true,
                    state = if (out.problem == null) "sending" else "failed", problem = out.problem,
                )
            },
    )

    private fun item(value: Map<String, Any?>) = ChatItem(
        id = value["id"] as? String,
        kind = value["kind"] as? String,
        text = value["text"] as? String,
        state = when {
            value["kind"] == "poll" -> if (value["open"] == true) "open" else "closed"
            value["answered"] == true -> "answered"
            else -> "open"
        },
        reply = value["reply"] as? String,
        shared = value["shared"] == true,
        mine = value["mine"] == true,
        choices = (value["choices"] as? List<*>)?.map { it.toString() },
        totals = (value["totals"] as? List<*>)?.map { (it as Number).toLong() },
        done = value["done"] == true,
        myText = value["myText"] as? String,
        myChoice = (value["myChoice"] as? Number)?.toLong(),
        sharedAnswer = value["sharedAnswer"] as? String,
    )

    private fun askMessage(clientId: String, text: String): Map<String, Any?> =
        mapOf("op" to ChatOp.ASK, "clientId" to clientId, "text" to text)
}
