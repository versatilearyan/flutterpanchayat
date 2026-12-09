package world.panchayat.panchayat

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Handler
import android.os.Looper
import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import com.cloudwebrtc.webrtc.audio.AudioProcessingAdapter
import com.cloudwebrtc.webrtc.audio.AudioProcessingController
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.max
import kotlin.math.min

/**
 * Room songs for the owner and admins (the web's RoomMusic, lib/app/music-store.tsx). The song is decoded here and
 * mixed into the call's audio through WebRTC's audio processing hooks:
 * - after the mic is captured (capturePostProcessing), so everyone in the room hears it;
 * - into what this phone plays (renderPreProcessing), so you hear it too and the echo canceller keeps it out of the mic.
 * With your voice off ("voice" false) only the song goes out: the mic itself is replaced with it.
 * With the speaker off ("speaker" false) this phone plays nothing of the call at all (the song still goes out).
 * Driven from Dart (room_music_player.dart) over "panchayat/music". "load" answers with the song's number; "pos"
 * (seconds) comes back twice a second, and "ended" / "error" with the number of the song they are about.
 */
object MusicMixer {
  const val CHANNEL = "panchayat/music"
  private var channel: MethodChannel? = null
  private val main = Handler(Looper.getMainLooper())

  /** One loaded song: mono 16-bit samples, filled in by its own decoder thread. A new song is a new one of these, so
   *  a decoder still finishing the old song can never write into the new one. */
  private class Song(val id: Int) {
    @Volatile var pcm = ShortArray(0)
    @Volatile var decoded = 0
    @Volatile var done = false
    @Volatile var rate = 44100
    @Volatile var capturePos = 0.0
    @Volatile var renderPos = 0.0
    @Volatile var ended = false
  }

  /** The most samples kept for one song (about 48 MB); longer songs are kept at a lower sample rate. */
  private const val MAX_SAMPLES = 24_000_000L

  @Volatile private var song: Song? = null
  private var nextId = 1
  @Volatile private var playing = false
  @Volatile private var volume = 0.8f
  @Volatile private var voiceOn = true
  @Volatile private var speakerOn = true
  private var hookedTo: AudioProcessingController? = null

  /** When WebRTC last asked for what this phone plays / sends (System.nanoTime). Alone in a room WebRTC plays nothing,
   *  so the song is played here by [localLoop] instead (and moved along by it when the mic isn't running either). */
  @Volatile private var lastRender = 0L
  @Volatile private var lastCapture = 0L
  private var localThread: Thread? = null
  private var cacheDir: File? = null

  fun attach(context: Context, c: MethodChannel) {
    channel = c
    cacheDir = context.applicationContext.cacheDir
    c.setMethodCallHandler { call, result ->
      try {
        when (call.method) {
          "load" -> {
            val url = call.argument<String>("url") ?: return@setMethodCallHandler result.error("url", "no url", null)
            (call.argument<Double>("volume"))?.let { volume = it.toFloat().coerceIn(0f, 1f) }
            if (!hook()) return@setMethodCallHandler result.error("voice", "voice isn't ready", null)
            load(url, result)
          }
          "play" -> {
            hook()
            song?.ended = false
            playing = song != null
            startLocal()
            result.success(playing)
          }
          "pause" -> { playing = false; result.success(true) }
          "seek" -> {
            song?.let { s ->
              val sec = (call.argument<Double>("sec") ?: 0.0).coerceAtLeast(0.0)
              val at = min(sec * s.rate, max(0, s.decoded - 1).toDouble())
              s.capturePos = at
              s.renderPos = at
              s.ended = false
            }
            result.success(true)
          }
          "stop" -> { stop(); result.success(true) }
          "volume" -> { volume = ((call.argument<Double>("v") ?: 0.8).toFloat()).coerceIn(0f, 1f); result.success(true) }
          "voice" -> { voiceOn = call.argument<Boolean>("on") ?: true; result.success(true) }
          "speaker" -> { speakerOn = call.argument<Boolean>("on") ?: true; result.success(hook()) }
          else -> result.notImplemented()
        }
      } catch (e: Exception) {
        result.error("music", e.message, null)
      }
    }
    main.removeCallbacks(tick)
    main.post(tick)
  }

  fun detach() {
    stop()
    voiceOn = true
    speakerOn = true
    main.removeCallbacks(tick)
    channel?.setMethodCallHandler(null)
    channel = null
  }

  private fun emit(event: String, arg: Any? = null) = main.post { channel?.invokeMethod(event, arg) }

  private val tick = object : Runnable {
    override fun run() {
      val s = song
      if (playing && s != null) channel?.invokeMethod("pos", s.capturePos / s.rate)
      main.postDelayed(this, 500)
    }
  }

  /** Adds the mixer to WebRTC's audio once it is set up (again when WebRTC made a new one). False: no call audio yet. */
  private fun hook(): Boolean {
    val ctl = FlutterWebRTCPlugin.sharedSingleton?.audioProcessingController ?: return false
    if (hookedTo === ctl) return true
    ctl.capturePostProcessing.addProcessor(captureMix)
    ctl.renderPreProcessing.addProcessor(renderMix)
    hookedTo = ctl
    return true
  }

  private fun stop() {
    playing = false
    song = null
  }

  private fun recent(t: Long) = System.nanoTime() - t < 400_000_000L

  /** Starts the stand-in player once (it idles while WebRTC plays the song itself). */
  @Synchronized private fun startLocal() {
    if (localThread?.isAlive == true) return
    localThread = Thread { localLoop() }.apply { name = "music-local"; isDaemon = true; start() }
  }

  /** Plays the song on this phone when WebRTC isn't playing anything (you're alone in the room). */
  private fun localLoop() {
    var track: AudioTrack? = null
    var trackRate = 0
    var idleSince = System.nanoTime()
    try {
      while (true) {
        val s = song
        val want = playing && s != null && speakerOn && !recent(lastRender)
        if (!want || s == null) {
          track?.let { try { it.pause(); it.flush() } catch (_: Exception) {} }
          // Nothing to do for a while (no song, or WebRTC plays it): the thread ends, and starts again with the next song
          if (System.nanoTime() - idleSince > 30_000_000_000L && (song == null || !playing)) break
          Thread.sleep(60)
          continue
        }
        idleSince = System.nanoTime()
        if (track == null || trackRate != s.rate) {
          track?.release()
          trackRate = s.rate
          val min = AudioTrack.getMinBufferSize(trackRate, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT)
          track = AudioTrack.Builder()
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
            .setAudioFormat(AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT).setSampleRate(trackRate).setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
            .setBufferSizeInBytes(max(min, trackRate / 5 * 2))
            .setTransferMode(AudioTrack.MODE_STREAM)
            .build()
        }
        val t = track ?: continue
        if (t.playState != AudioTrack.PLAYSTATE_PLAYING) t.play()
        val n = max(1, s.rate / 20) // 50 ms
        val drive = !recent(lastCapture) // the mic isn't running: this player moves the song along
        // Its own place in the song, kept within 0.3 s of what goes out to the room
        if (!drive && kotlin.math.abs(s.renderPos - s.capturePos) > s.rate * 0.3) s.renderPos = s.capturePos
        val from = if (drive) s.capturePos else s.renderPos
        val arr = s.pcm
        val have = s.decoded
        val out = ShortArray(n)
        val g = volume
        var p = from.toInt()
        var k = 0
        while (k < n && p + 1 < have && p < arr.size) {
          out[k++] = (arr[p++] * g).toInt().coerceIn(-32768, 32767).toShort()
        }
        if (k > 0) t.write(out, 0, k) else Thread.sleep(20)
        if (song === s) s.renderPos = p.toDouble()
        if (drive && song === s) {
          s.capturePos = p.toDouble()
          if (s.done && p + 1 >= s.decoded && !s.ended) {
            s.ended = true
            playing = false
            emit("ended", s.id)
          }
        }
      }
    } catch (_: Throwable) {
      // The stand-in player failed: the song still goes out to the room
    } finally {
      try { track?.release() } catch (_: Exception) {}
      synchronized(this) { if (localThread === Thread.currentThread()) localThread = null }
    }
  }

  /** The song's file: read straight from its link, or downloaded first when this phone can't stream that link. */
  private fun open(url: String): Pair<MediaExtractor, File?> {
    val ex = MediaExtractor()
    try {
      ex.setDataSource(url, HashMap())
      if (ex.trackCount > 0) return Pair(ex, null)
    } catch (_: Exception) {
    }
    ex.release()
    val f = File.createTempFile("song", ".bin", cacheDir)
    try {
      var at = URL(url)
      var con = at.openConnection() as HttpURLConnection
      for (hop in 0..6) {
        con.connectTimeout = 15_000
        con.readTimeout = 30_000
        con.instanceFollowRedirects = false
        if (con.responseCode !in 300..399) break
        at = URL(at, con.getHeaderField("Location") ?: break)
        con.disconnect()
        con = at.openConnection() as HttpURLConnection
      }
      if (con.responseCode != 200) throw IllegalStateException("http ${con.responseCode}")
      con.inputStream.use { i -> f.outputStream().use { o -> i.copyTo(o) } }
      val e2 = MediaExtractor()
      e2.setDataSource(f.path)
      return Pair(e2, f)
    } catch (e: Exception) {
      f.delete()
      throw e
    }
  }

  private fun load(url: String, result: MethodChannel.Result) {
    val s = Song(nextId++)
    playing = false
    song = s
    var answered = false
    // Every load is answered exactly once, also when another song took its place meanwhile ("replaced")
    fun answer(ok: Boolean, code: String = "load", msg: String? = null) {
      if (answered) return
      answered = true
      main.post { if (ok) result.success(s.id) else result.error(code, msg, null) }
    }
    Thread {
      var ex: MediaExtractor? = null
      var file: File? = null
      var codec: MediaCodec? = null
      try {
        val opened = open(url)
        val x = opened.first
        ex = x
        file = opened.second
        val track = (0 until x.trackCount).firstOrNull { x.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true }
          ?: throw IllegalStateException("no audio")
        x.selectTrack(track)
        val fmt = x.getTrackFormat(track)
        var rate = fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        var channels = max(1, fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT))
        val durUs = if (fmt.containsKey(MediaFormat.KEY_DURATION)) fmt.getLong(MediaFormat.KEY_DURATION) else 0L
        // A very long song: every k samples become one, so it fits the phone's memory
        val total = durUs * rate / 1_000_000L
        val k = max(1L, (total + MAX_SAMPLES - 1) / MAX_SAMPLES).toInt()
        s.rate = rate / k
        s.pcm = ShortArray(if (total > 0) (total / k + rate).toInt() else rate * 60)
        val cd = MediaCodec.createDecoderByType(fmt.getString(MediaFormat.KEY_MIME)!!)
        codec = cd
        cd.configure(fmt, null, null, 0)
        cd.start()
        if (song === s) {
          playing = true
          answer(true)
          startLocal()
        }
        val info = MediaCodec.BufferInfo()
        var inputDone = false
        var sum = 0L
        var held = 0
        while (song === s) {
          if (!inputDone) {
            val i = cd.dequeueInputBuffer(10_000)
            if (i >= 0) {
              val n = x.readSampleData(cd.getInputBuffer(i)!!, 0)
              if (n < 0) {
                cd.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                inputDone = true
              } else {
                cd.queueInputBuffer(i, 0, n, x.sampleTime, 0)
                x.advance()
              }
            }
          }
          val o = cd.dequeueOutputBuffer(info, 10_000)
          if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
            val f = cd.outputFormat
            rate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            channels = max(1, f.getInteger(MediaFormat.KEY_CHANNEL_COUNT))
            s.rate = rate / k
          } else if (o >= 0) {
            val out = cd.getOutputBuffer(o)!!
            out.position(info.offset)
            out.limit(info.offset + info.size)
            val sb = out.order(ByteOrder.nativeOrder()).asShortBuffer()
            val frames = sb.remaining() / channels
            var arr = s.pcm
            var at = s.decoded
            val need = at + frames / k + 2
            if (need > arr.size) {
              arr = arr.copyOf(max(arr.size * 3 / 2, need + s.rate * 10))
              s.pcm = arr
            }
            for (i in 0 until frames) {
              for (c in 0 until channels) sum += sb.get(i * channels + c).toLong()
              if (++held == k) {
                arr[at++] = (sum / (channels * k)).toShort()
                sum = 0
                held = 0
              }
            }
            s.decoded = at
            cd.releaseOutputBuffer(o, false)
            if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
          }
        }
        s.done = true
        if (s.decoded == 0 && song === s) throw IllegalStateException("empty song")
      } catch (e: Throwable) {
        // Also "out of memory" for a huge file: the song fails, the app carries on
        if (song === s) {
          if (s.decoded > s.rate * 5) {
            s.done = true // most of it is here: play what there is
          } else {
            playing = false
            if (answered) emit("error", s.id) else answer(false, "load", e.message)
          }
        }
      } finally {
        answer(false, "replaced")
        try { codec?.stop() } catch (_: Exception) {}
        try { codec?.release() } catch (_: Exception) {}
        try { ex?.release() } catch (_: Exception) {}
        file?.delete()
      }
    }.apply { name = "music-decoder"; start() }
  }

  /** The next [n] song samples at [rate] Hz into [fb] (FloatS16, WebRTC's scale), from [pos]. Returns the new position. */
  private fun mix(s: Song?, fb: java.nio.FloatBuffer, n: Int, rate: Int, pos: Double, replace: Boolean): Double {
    val on = playing && s != null
    val have = s?.decoded ?: 0
    val arr = s?.pcm
    val step = (s?.rate ?: rate).toDouble() / rate
    var p = pos
    val g = volume
    for (i in 0 until n) {
      val idx = p.toInt()
      val m = if (on && arr != null && idx + 1 < have && idx + 1 < arr.size) {
        val f = (p - idx).toFloat()
        p += step
        (arr[idx] * (1 - f) + arr[idx + 1] * f) * g
      } else 0f
      val v = if (replace) m else fb.get(i) + m
      fb.put(i, v.coerceIn(-32768f, 32767f))
    }
    return p
  }

  private fun floats(buffer: ByteBuffer, numFrames: Int): Pair<java.nio.FloatBuffer, Int> {
    val fb = buffer.duplicate().order(ByteOrder.nativeOrder()).asFloatBuffer()
    return fb to min(numFrames, fb.capacity())
  }

  /** What goes out to the room: your mic plus the song (or only the song while your voice is off). */
  private val captureMix = object : AudioProcessingAdapter.ExternalAudioFrameProcessing {
    override fun initialize(sampleRateHz: Int, numChannels: Int) {}
    override fun reset(newRate: Int) {}
    override fun process(numBands: Int, numFrames: Int, buffer: ByteBuffer) {
      lastCapture = System.nanoTime()
      val s = song
      val on = playing && s != null
      if (!on && voiceOn) return
      val (fb, n) = floats(buffer, numFrames)
      val from = s?.capturePos ?: 0.0
      val to = mix(s, fb, n, numFrames * 100, from, replace = !voiceOn)
      if (!on || s == null) return
      // A seek that came while this block was mixed wins
      if (s.capturePos == from) s.capturePos = to
      if (s.done && s.capturePos.toInt() + 1 >= s.decoded && !s.ended) {
        s.ended = true
        playing = false
        emit("ended", s.id)
      }
    }
  }

  /** What this phone plays: the room plus the song, kept in step with what goes out. */
  private val renderMix = object : AudioProcessingAdapter.ExternalAudioFrameProcessing {
    override fun initialize(sampleRateHz: Int, numChannels: Int) {}
    override fun reset(newRate: Int) {}
    override fun process(numBands: Int, numFrames: Int, buffer: ByteBuffer) {
      lastRender = System.nanoTime()
      if (!speakerOn) {
        val all = buffer.duplicate().order(ByteOrder.nativeOrder()).asFloatBuffer()
        for (i in 0 until all.capacity()) all.put(i, 0f)
        return
      }
      val s = song ?: return
      if (!playing) return
      val c = s.capturePos
      if (kotlin.math.abs(s.renderPos - c) > s.rate * 0.3) s.renderPos = c
      val (fb, n) = floats(buffer, numFrames)
      s.renderPos = mix(s, fb, n, numFrames * 100, s.renderPos, replace = false)
    }
  }
}
