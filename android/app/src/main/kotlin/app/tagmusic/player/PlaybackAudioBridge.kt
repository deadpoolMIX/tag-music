package app.tagmusic.player

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioManager
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel

class PlaybackAudioBridge : FlutterPlugin {
    private var channel: MethodChannel? = null
    private val noisyReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY) {
                channel?.invokeMethod("becomingNoisy", null)
            }
        }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val context = binding.applicationContext
        val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        channel = MethodChannel(binding.binaryMessenger, "app.tagmusic.player/device_audio")
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "isMediaActive" -> result.success(
                    audio.isMusicActive || when (audio.mode) {
                        AudioManager.MODE_RINGTONE,
                        AudioManager.MODE_IN_CALL,
                        AudioManager.MODE_IN_COMMUNICATION -> true
                        else -> false
                    }
                )
                else -> result.notImplemented()
            }
        }
        ContextCompat.registerReceiver(
            context,
            noisyReceiver,
            IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY),
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        binding.applicationContext.unregisterReceiver(noisyReceiver)
        channel?.setMethodCallHandler(null)
        channel = null
    }
}
