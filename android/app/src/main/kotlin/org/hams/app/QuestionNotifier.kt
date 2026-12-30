// SPDX-License-Identifier: GPL-3.0-or-later
package org.hams.app

import android.app.KeyguardManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes
import android.media.Ringtone
import android.media.RingtoneManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.RemoteInput
import androidx.core.content.ContextCompat

/**
 * Notifications about questions, separate from the session notification.
 *
 * Android hides private text on the lock screen only if its own setting says so.
 * To always hide it, everything is posted without names, text or a reply field
 * while the phone is locked, and posted again when that changes.
 */
class QuestionNotifier(
    private val context: Context,
    private val unread: () -> List<UnreadQuestion>,
) {
    private val handler = Handler(Looper.getMainLooper())
    private val limiter = AlertLimiter()
    private val posted = LinkedHashMap<String, String>()
    private var ringtone: Ringtone? = null
    private var watchingScreen = false
    private var answersPending = 0

    @Volatile var sound = true
    @Volatile var vibration = true

    private val screenReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) = guarded { sync(false) }
    }

    /** Shows the current unread questions. [alert] is true when one just arrived. */
    fun refresh(alert: Boolean) { handler.post { guarded { sync(alert) } } }

    /** A reply typed in the notification could not be sent. */
    fun replyFailed(id: String, problem: String) {
        handler.post {
            guarded {
                posted.remove(id)
                // It may be left over from a session that no longer exists.
                if (unread().none { it.id == id }) manager().cancel(id, QUESTION_ID)
                sync(alert = false, failedId = id, problem = problem)
            }
        }
    }

    fun notifyListener(notices: Set<ChatNotice>) {
        if (notices.isEmpty()) return
        handler.post { guarded { postAnswer(notices) } }
    }

    /** Removes what a session left behind when the app was killed. */
    fun clearStale() { handler.post { guarded { manager().cancelAll() } } }

    fun clearListener() {
        handler.post {
            guarded {
                answersPending = 0
                manager().cancel(ANSWER_ID)
            }
        }
    }

    private fun manager() = NotificationManagerCompat.from(context)

    private fun sync(alert: Boolean, failedId: String? = null, problem: String? = null) {
        val questions = unread()
        val shown = questions.takeLast(MAX_SHOWN)
        val ids = shown.map { it.id }.toSet()
        posted.keys.filter { it !in ids }.forEach {
            manager().cancel(it, QUESTION_ID)
            posted.remove(it)
        }
        watchScreen(questions.isNotEmpty())
        if (questions.isEmpty()) {
            manager().cancel(SUMMARY_ID)
            return
        }
        if (!manager().areNotificationsEnabled()) return
        val channel = ensureQuestionChannel()
        val hidden = isLocked()
        val noisy = alert && limiter.allow()
        shown.forEachIndexed { index, question ->
            val newest = index == shown.lastIndex
            val look = "$hidden:$channel"
            if (posted[question.id] == look) return@forEachIndexed
            val error = problem?.takeIf { question.id == failedId }
            notify(question.id, QUESTION_ID, questionNotification(question, channel, hidden, noisy && newest, error))
            posted[question.id] = look
        }
        notify(null, SUMMARY_ID, summary(questions.size, channel))
        if (noisy) playSound(channel)
    }

    private fun questionNotification(
        question: UnreadQuestion, channel: String, hidden: Boolean, noisy: Boolean, problem: String?,
    ) = base(channel, QUESTIONS_GROUP)
        .setContentTitle(if (hidden) context.getString(R.string.question_new) else question.name)
        .setContentText(if (hidden) null else question.text)
        .setSilent(!noisy)
        .setPriority(NotificationCompat.PRIORITY_HIGH)
        // Before Android 8 only a notification that vibrates or rings pops up.
        .setVibrate(if (vibration) VIBRATION else longArrayOf(0))
        .apply {
            if (hidden) return@apply
            setStyle(NotificationCompat.BigTextStyle().bigText(question.text))
            if (problem != null) {
                setSubText(
                    context.getString(
                        if (problem == "too_long") R.string.reply_too_long else R.string.reply_failed,
                    ),
                )
            }
            addAction(replyAction(question.id))
        }
        .build()

    private fun summary(count: Int, channel: String) = base(channel, QUESTIONS_GROUP)
        .setContentTitle(context.resources.getQuantityString(R.plurals.questions_new, count, count))
        .setGroupSummary(true)
        .setSilent(true)
        .build()

    private fun postAnswer(notices: Set<ChatNotice>) {
        if (!manager().areNotificationsEnabled()) return
        answersPending += notices.size
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            createChannel(ANSWERS_CHANNEL, R.string.channel_answers, NotificationManager.IMPORTANCE_LOW)
        }
        val text = when {
            answersPending > 1 -> context.resources.getQuantityString(
                R.plurals.updates_new, answersPending, answersPending,
            )
            ChatNotice.REPLY in notices -> context.getString(R.string.answer_reply)
            ChatNotice.QUESTION in notices -> context.getString(R.string.answer_question)
            else -> context.getString(R.string.answer_message)
        }
        notify(null, ANSWER_ID, base(ANSWERS_CHANNEL, null).setContentTitle(text).setSilent(true).build())
    }

    private fun base(channel: String, group: String?) = NotificationCompat.Builder(context, channel)
        .setSmallIcon(android.R.drawable.ic_dialog_email)
        .setCategory(NotificationCompat.CATEGORY_MESSAGE)
        .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
        .setAutoCancel(true)
        .setGroup(group)
        .setContentIntent(
            PendingIntent.getActivity(
                context, 2,
                Intent(context, MainActivity::class.java)
                    .setAction(ACTION_OPEN_QUESTIONS)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            ),
        )

    private fun replyAction(id: String): NotificationCompat.Action {
        val label = context.getString(R.string.reply)
        val mutable = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
        val intent = PendingIntent.getBroadcast(
            context, 0,
            // The action makes each question's intent distinct.
            Intent(context, QuestionReplyReceiver::class.java)
                .setAction("$ACTION_REPLY:$id").putExtra(EXTRA_ID, id),
            PendingIntent.FLAG_UPDATE_CURRENT or mutable,
        )
        return NotificationCompat.Action.Builder(0, label, intent)
            .addRemoteInput(RemoteInput.Builder(EXTRA_REPLY).setLabel(label).build())
            .setSemanticAction(NotificationCompat.Action.SEMANTIC_ACTION_REPLY)
            .setAuthenticationRequired(true)
            .setAllowGeneratedReplies(false)
            .build()
    }

    private fun notify(tag: String?, id: Int, notification: android.app.Notification) {
        try {
            manager().notify(tag, id, notification)
        } catch (error: SecurityException) {
            HamsLog.warn("questions", "notification not allowed")
        }
    }

    /** A channel's vibration cannot change later, so each setting has its own. */
    private fun ensureQuestionChannel(): String {
        val id = if (vibration) "hams-questions-vibrate" else "hams-questions-still"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager().deleteNotificationChannel(
                if (vibration) "hams-questions-still" else "hams-questions-vibrate",
            )
            createChannel(id, R.string.channel_questions, NotificationManager.IMPORTANCE_HIGH) {
                setSound(null, null)
                enableVibration(vibration)
                if (vibration) vibrationPattern = VIBRATION
            }
        }
        return id
    }

    @androidx.annotation.RequiresApi(Build.VERSION_CODES.O)
    private fun createChannel(
        id: String, name: Int, importance: Int, configure: NotificationChannel.() -> Unit = {},
    ) = manager().createNotificationChannel(
        NotificationChannel(id, context.getString(name), importance).apply(configure),
    )

    /**
     * Played by Hams itself: the live session holds exclusive audio focus, and
     * Android plays no notification sounds while that lasts.
     */
    private fun playSound(channel: String) {
        if (!sound) return
        val system = context.getSystemService(NotificationManager::class.java) ?: return
        if (system.currentInterruptionFilter > NotificationManager.INTERRUPTION_FILTER_ALL) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val importance = system.getNotificationChannel(channel)?.importance ?: return
            if (importance < NotificationManager.IMPORTANCE_DEFAULT) return
        }
        val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION) ?: return
        ringtone?.stop()
        ringtone = RingtoneManager.getRingtone(context, uri)?.apply {
            audioAttributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            play()
        }
    }

    private fun isLocked(): Boolean {
        val locked = context.getSystemService(KeyguardManager::class.java)?.isKeyguardLocked != false
        val awake = context.getSystemService(PowerManager::class.java)?.isInteractive == true
        return locked || !awake
    }

    private fun watchScreen(enabled: Boolean) {
        if (enabled == watchingScreen) return
        watchingScreen = enabled
        if (enabled) {
            val filter = IntentFilter().apply {
                addAction(Intent.ACTION_SCREEN_OFF)
                addAction(Intent.ACTION_SCREEN_ON)
                addAction(Intent.ACTION_USER_PRESENT)
            }
            ContextCompat.registerReceiver(
                context, screenReceiver, filter, ContextCompat.RECEIVER_NOT_EXPORTED,
            )
        } else {
            context.unregisterReceiver(screenReceiver)
        }
    }

    private fun guarded(action: () -> Unit) = try {
        action()
    } catch (error: Exception) {
        HamsLog.warn("questions", "notification failed: ${error.javaClass.simpleName}")
    }

    companion object {
        const val ACTION_OPEN_QUESTIONS = "org.hams.app.action.OPEN_QUESTIONS"
        const val EXTRA_ID = "questionId"
        const val EXTRA_REPLY = "reply"
        private const val ACTION_REPLY = "org.hams.app.action.REPLY"
        private const val QUESTIONS_GROUP = "hams-questions"
        private const val ANSWERS_CHANNEL = "hams-answers"
        private const val QUESTION_ID = 41713
        private const val SUMMARY_ID = 41714
        private const val ANSWER_ID = 41715
        /** Android drops an app's notifications beyond 50; the summary has the total. */
        private const val MAX_SHOWN = 20
        private val VIBRATION = longArrayOf(0, 200)
    }
}

/** Receives a reply typed in a notification. */
class QuestionReplyReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getStringExtra(QuestionNotifier.EXTRA_ID) ?: return
        val text = RemoteInput.getResultsFromIntent(intent)
            ?.getCharSequence(QuestionNotifier.EXTRA_REPLY)?.toString() ?: return
        SessionEngine.replyFromNotification(context, id, text)
    }
}
