// PlaybackSession.kt: what a song's audio owes the system while it plays: audio focus, a pause when the headphones
// go, a media session for the lock screen, and a foreground service so the process lives with the screen off.
// What a reader gets wrong: the transport is `SongAudio`'s; this only listens to it and answers the system.
package rocks.k7.rec.android.audio

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.IBinder
import android.os.PowerManager
import rocks.k7.rec.android.MainActivity

/** The one song audio the notification and the lock screen speak to. */
object PlaybackHub {
    @Volatile var audio: SongAudio? = null
    @Volatile var title: String = ""
}

class PlaybackSession(private val context: Context, private val audio: SongAudio, private val title: String) {
    private val audioManager = context.getSystemService(AudioManager::class.java)
    private var focus: AudioFocusRequest? = null
    private var started = false
    private val noisy = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) { audio.pause() }
    }

    init {
        PlaybackHub.audio = audio
        PlaybackHub.title = title
        audio.onState = { playing -> if (playing) onPlay() else update() }
    }

    private fun onPlay() {
        val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
            // A call, another player or an alarm takes the focus: the song pauses and does not resume by itself.
            .setOnAudioFocusChangeListener { change -> if (change < 0 || change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT) audio.pause() }
            .build()
        focus = request
        audioManager.requestAudioFocus(request)
        if (!started) context.registerReceiver(noisy, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY))
        started = true
        update()
    }

    private fun update() {
        if (started) context.startForegroundService(Intent(context, PlaybackService::class.java).setAction(PlaybackService.SHOW))
    }

    fun release() {
        audio.onState = null
        if (started) {
            runCatching { context.unregisterReceiver(noisy) }
            context.stopService(Intent(context, PlaybackService::class.java))
        }
        focus?.let { audioManager.abandonAudioFocusRequest(it) }
        if (PlaybackHub.audio === audio) PlaybackHub.audio = null
        started = false
    }
}

class PlaybackService : Service() {
    private var session: MediaSession? = null
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            TOGGLE -> PlaybackHub.audio?.toggle()
            STOP -> { stopSelf(); return START_NOT_STICKY }
        }
        show()
        return START_NOT_STICKY
    }

    private fun show() {
        val audio = PlaybackHub.audio
        val playing = audio?.playing == true
        getSystemService(NotificationManager::class.java).createNotificationChannel(NotificationChannel(CHANNEL, "Playing", NotificationManager.IMPORTANCE_LOW))
        val session = session ?: MediaSession(this, "k7rec").also { s ->
            s.setCallback(object : MediaSession.Callback() {
                override fun onPlay() { PlaybackHub.audio?.let { if (!it.playing) it.toggle() } }
                override fun onPause() { PlaybackHub.audio?.pause() }
                override fun onSeekTo(pos: Long) { PlaybackHub.audio?.seek(pos.toInt()) }
            })
            s.isActive = true
            session = s
        }
        session.setPlaybackState(
            PlaybackState.Builder()
                .setActions(PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_SEEK_TO)
                .setState(if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED, (audio?.positionMs ?: 0).toLong(), if (playing) 1f else 0f)
                .build(),
        )
        val toggle = PendingIntent.getService(this, 1, Intent(this, PlaybackService::class.java).setAction(TOGGLE), PendingIntent.FLAG_IMMUTABLE)
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val notification = Notification.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(PlaybackHub.title.ifEmpty { "K7 REC" })
            .setContentIntent(open)
            .setOngoing(playing)
            .addAction(Notification.Action.Builder(null, if (playing) "Pause" else "Play", toggle).build())
            .setStyle(Notification.MediaStyle().setMediaSession(session.sessionToken).setShowActionsInCompactView(0))
            .build()
        startForeground(NOTIFICATION, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        if (playing && wakeLock == null) {
            wakeLock = getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "k7rec:play").apply { setReferenceCounted(false); acquire(WAKE_LIMIT_MS) }
        } else if (!playing) {
            wakeLock?.takeIf { it.isHeld }?.release()
            wakeLock = null
        }
    }

    override fun onDestroy() {
        wakeLock?.takeIf { it.isHeld }?.release()
        session?.release()
        super.onDestroy()
    }

    companion object {
        const val SHOW = "show"
        const val TOGGLE = "toggle"
        const val STOP = "stop"
        private const val CHANNEL = "playing"
        private const val NOTIFICATION = 8
        /** Never held for ever: four hours is longer than a rehearsal. */
        private const val WAKE_LIMIT_MS = 4L * 60 * 60 * 1000
    }
}
