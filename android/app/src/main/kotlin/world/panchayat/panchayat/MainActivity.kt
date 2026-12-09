package world.panchayat.panchayat

import android.app.Activity
import android.content.Intent
import android.media.RingtoneManager
import android.provider.OpenableColumns
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    VoiceBridge.attach(this, MethodChannel(flutterEngine.dartExecutor.binaryMessenger, VoiceBridge.CHANNEL))
    MusicMixer.attach(this, MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MusicMixer.CHANNEL))
    // The phone's own notification sound (new chat message, friend request): follows the phone's volume and silent mode
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "panchayat/sound").setMethodCallHandler { call, result ->
      if (call.method == "notify") {
        try {
          RingtoneManager.getRingtone(applicationContext, RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION))?.play()
          result.success(true)
        } catch (e: Exception) {
          result.success(false)
        }
      } else {
        result.notImplemented()
      }
    }
    // Picking a song to upload (MP3 / M4A) with Android's own file chooser: returns {name, bytes} or null
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "panchayat/files").setMethodCallHandler { call, result ->
      if (call.method != "pickAudio") return@setMethodCallHandler result.notImplemented()
      pendingPick?.success(null)
      pendingPick = result
      val i = Intent(Intent.ACTION_GET_CONTENT).addCategory(Intent.CATEGORY_OPENABLE).setType("audio/*")
        .putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("audio/mpeg", "audio/mp4", "audio/x-m4a", "audio/aac"))
      try {
        startActivityForResult(Intent.createChooser(i, "Choose a song"), PICK_AUDIO)
      } catch (e: Exception) {
        pendingPick = null
        result.success(null)
      }
    }
  }

  private var pendingPick: MethodChannel.Result? = null

  @Deprecated("Activity result for the song picker")
  override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
    super.onActivityResult(requestCode, resultCode, data)
    if (requestCode != PICK_AUDIO) return
    val r = pendingPick ?: return
    pendingPick = null
    val uri = data?.data
    if (resultCode != Activity.RESULT_OK || uri == null) return r.success(null)
    Thread {
      try {
        var name = "song.mp3"
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
          if (c.moveToFirst()) c.getString(0)?.let { name = it }
        }
        val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
        runOnUiThread { r.success(if (bytes == null) null else mapOf("name" to name, "bytes" to bytes)) }
      } catch (e: Exception) {
        runOnUiThread { r.success(null) }
      }
    }.start()
  }

  companion object {
    private const val PICK_AUDIO = 7301
  }

  override fun onDestroy() {
    VoiceBridge.detach()
    MusicMixer.detach()
    super.onDestroy()
  }
}

/**
 * Flutter ⇄ VoiceService. Flutter calls start / update / stop; the notification's buttons come back to Flutter as
 * "toggleMic" and "leave".
 */
object VoiceBridge {
  const val CHANNEL = "panchayat/voice"
  private var channel: MethodChannel? = null
  private var activity: MainActivity? = null

  fun attach(a: MainActivity, c: MethodChannel) {
    activity = a
    channel = c
    c.setMethodCallHandler { call, result ->
      val ctx = activity ?: return@setMethodCallHandler result.success(false)
      try {
        when (call.method) {
          "start", "update" -> {
            if (VoiceService.update(call.argument<String>("room") ?: "Voice room", call.argument<Boolean>("muted") ?: true)) {
              return@setMethodCallHandler result.success(true)
            }
            val i = Intent(ctx, VoiceService::class.java)
              .putExtra(VoiceService.EXTRA_ROOM, call.argument<String>("room") ?: "Voice room")
              .putExtra(VoiceService.EXTRA_MUTED, call.argument<Boolean>("muted") ?: true)
            if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
            result.success(true)
          }
          "stop" -> {
            ctx.stopService(Intent(ctx, VoiceService::class.java))
            result.success(true)
          }
          "minimize" -> {
            ctx.moveTaskToBack(true)
            result.success(true)
          }
          else -> result.notImplemented()
        }
      } catch (e: Exception) {
        // Android refuses a foreground service in some states: the room still works while the app is open
        result.success(false)
      }
    }
  }

  fun detach() {
    channel?.setMethodCallHandler(null)
    channel = null
    activity = null
  }

  fun emit(event: String) {
    activity?.runOnUiThread { channel?.invokeMethod(event, null) }
  }
}
