package world.panchayat.panchayat

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat

/**
 * Runs while the person is in a voice room (same as the Play app's VoiceService). Android only lets an app keep using the
 * microphone and playing sound after it goes to the background, or the screen turns off, while such a service runs.
 * The notification opens the app when tapped and has two buttons: Mute / Unmute and Leave room.
 */
class VoiceService : Service() {
  private var wakeLock: PowerManager.WakeLock? = null
  private var wifiLock: android.net.wifi.WifiManager.WifiLock? = null
  private var oldMode: Int? = null

  override fun onBind(intent: Intent?): IBinder? = null

  override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
    // A notification button: pass it to Flutter, which then updates the notification
    when (intent?.action) {
      ACTION_TOGGLE_MIC -> {
        VoiceBridge.emit("toggleMic")
        return START_NOT_STICKY
      }
      ACTION_LEAVE -> {
        VoiceBridge.emit("leave")
        return START_NOT_STICKY
      }
    }
    val room = intent?.getStringExtra(EXTRA_ROOM)?.takeIf { it.isNotBlank() } ?: "Voice room"
    val muted = intent?.getBooleanExtra(EXTRA_MUTED, true) ?: true
    ensureChannel()
    val notification = build(room, muted)
    val media = if (Build.VERSION.SDK_INT >= 29) ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK else 0
    val mic = if (Build.VERSION.SDK_INT >= 30) ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE else 0
    val micAllowed = checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) == android.content.pm.PackageManager.PERMISSION_GRANTED
    try {
      foreground(notification, if (micAllowed) media or mic else media)
    } catch (e: Exception) {
      // Android won't give the microphone right now: keep the room (its sound) running without it
      try {
        foreground(notification, media)
      } catch (e2: Exception) {
        stopSelf()
        return START_NOT_STICKY
      }
    }
    running = this
    callAudio(true)
    if (wakeLock == null) {
      val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
      wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "panchayat:voice").apply {
        setReferenceCounted(false)
        acquire(6 * 60 * 60 * 1000L)
      }
    }
    // The Wi-Fi must not go to sleep with the screen: the call would drop and the seat with it
    if (wifiLock == null) {
      try {
        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as android.net.wifi.WifiManager
        @Suppress("DEPRECATION")
        wifiLock = wm.createWifiLock(android.net.wifi.WifiManager.WIFI_MODE_FULL_HIGH_PERF, "panchayat:voice").apply {
          setReferenceCounted(false)
          acquire()
        }
      } catch (_: Exception) {
      }
    }
    return START_NOT_STICKY
  }

  private fun foreground(n: Notification, type: Int) {
    if (Build.VERSION.SDK_INT >= 29) startForeground(NOTIFICATION_ID, n, type) else startForeground(NOTIFICATION_ID, n)
    withMic = Build.VERSION.SDK_INT < 30 || type and ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE != 0
  }

  private var withMic = false

  override fun onTaskRemoved(rootIntent: Intent?) {
    // Swiped away from recent apps: leave the room rather than keep the mic running with no app
    VoiceBridge.emit("leave")
    stopSelf()
    super.onTaskRemoved(rootIntent)
  }

  override fun onDestroy() {
    if (running === this) running = null
    try {
      wifiLock?.let { if (it.isHeld) it.release() }
    } catch (_: Exception) {
    }
    wifiLock = null
    callAudio(false)
    try {
      wakeLock?.let { if (it.isHeld) it.release() }
    } catch (_: Exception) {
    }
    wakeLock = null
    super.onDestroy()
  }

  /**
   * A voice room is a call: Android's echo canceller and noise suppressor only work in communication mode, so other
   * people's voices from the loudspeaker don't go back into the room. Sound stays on the loudspeaker, or the headset /
   * Bluetooth when one is connected. The old mode comes back when the room ends.
   */
  private fun callAudio(on: Boolean) {
    try {
      val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
      if (on) {
        if (oldMode == null) oldMode = am.mode
        am.mode = AudioManager.MODE_IN_COMMUNICATION
        val outs = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        val headset = outs.any {
          it.type == AudioDeviceInfo.TYPE_WIRED_HEADSET || it.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
            it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO || it.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP || it.type == AudioDeviceInfo.TYPE_USB_HEADSET
        }
        if (!headset) {
          if (Build.VERSION.SDK_INT >= 31) {
            am.availableCommunicationDevices.firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER }?.let { am.setCommunicationDevice(it) }
          } else {
            @Suppress("DEPRECATION")
            am.isSpeakerphoneOn = true
          }
        }
      } else {
        if (Build.VERSION.SDK_INT >= 31) am.clearCommunicationDevice() else {
          @Suppress("DEPRECATION")
          am.isSpeakerphoneOn = false
        }
        am.mode = oldMode ?: AudioManager.MODE_NORMAL
        oldMode = null
      }
    } catch (_: Exception) {
    }
  }

  private fun ensureChannel() {
    if (Build.VERSION.SDK_INT < 26) return
    val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    if (nm.getNotificationChannel(CHANNEL_ID) != null) return
    val ch = NotificationChannel(CHANNEL_ID, "Voice room", NotificationManager.IMPORTANCE_LOW)
    ch.description = "Shown while you are in a voice room so it keeps running in the background"
    ch.setShowBadge(false)
    nm.createNotificationChannel(ch)
  }

  private fun action(code: Int, name: String): PendingIntent {
    val i = Intent(this, VoiceService::class.java).setAction(name)
    return PendingIntent.getService(this, code, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
  }

  private fun build(room: String, muted: Boolean): Notification {
    val open = packageManager.getLaunchIntentForPackage(packageName)?.apply {
      addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
    }
    val tap = open?.let { PendingIntent.getActivity(this, 0, it, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE) }
    var icon = resources.getIdentifier("notification_icon", "drawable", packageName)
    if (icon == 0) icon = applicationInfo.icon
    return NotificationCompat.Builder(this, CHANNEL_ID)
      .setSmallIcon(icon)
      .setContentTitle("Panchayat voice room")
      .setContentText("$room · " + (if (muted) "mic off" else "mic on") + " · tap to go back")
      .setOngoing(true)
      .setOnlyAlertOnce(true)
      .setCategory(NotificationCompat.CATEGORY_CALL)
      .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
      .setContentIntent(tap)
      .addAction(0, if (muted) "Unmute" else "Mute", action(1, ACTION_TOGGLE_MIC))
      .addAction(0, "Leave room", action(2, ACTION_LEAVE))
      .build()
  }

  companion object {
    @Volatile private var running: VoiceService? = null

    /**
     * Shows a new room name / mic state on the notification of a service that already runs. False: it isn't running
     * (or runs without the microphone and may now get it), so start it.
     */
    fun update(room: String, muted: Boolean): Boolean {
      val s = running ?: return false
      if (!muted && !s.withMic) return false
      (s.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(NOTIFICATION_ID, s.build(room, muted))
      return true
    }

    const val EXTRA_ROOM = "room"
    const val EXTRA_MUTED = "muted"
    const val ACTION_TOGGLE_MIC = "world.panchayat.voice.TOGGLE_MIC"
    const val ACTION_LEAVE = "world.panchayat.voice.LEAVE"
    private const val CHANNEL_ID = "panchayat-voice"
    private const val NOTIFICATION_ID = 7421
  }
}
