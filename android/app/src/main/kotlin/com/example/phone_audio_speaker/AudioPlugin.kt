package com.example.phone_audio_speaker

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import kotlin.concurrent.thread

class AudioPlugin(private val context: Context) : EventChannel.StreamHandler {
    private var audioTrack: AudioTrack? = null
    private var isPlaying = false
    private var sampleRate = 48000
    private var bufferSize = 1024
    private var startTime: Long = 0
    private var audioManager: AudioManager? = null

    // Adaptive jitter buffer
    private val jitterBuffer = mutableListOf<ByteArray>()
    private val maxJitterBufferSize = 5 // Max 5 packets buffered for stability
    private var underrunCount = 0
    private var targetBufferLevel = 2 // Start with 2 packets for better stability
    private var lastPacketSize = 0

    private var eventSink: EventChannel.EventSink? = null

    fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "initialize" -> {
                initialize()
                result.success(true)
            }
            "startPlayback" -> {
                val rate = call.argument<Int>("sampleRate") ?: 48000
                val buffer = call.argument<Int>("bufferSize") ?: 1024
                val success = startPlayback(rate, buffer)
                result.success(success)
            }
            "stopPlayback" -> {
                val success = stopPlayback()
                result.success(success)
            }
            "sendAudioData" -> {
                val data = call.argument<ByteArray>("data")
                if (data != null) {
                    playAudioData(data)
                    result.success(null)
                } else {
                    result.error("NO_DATA", "Audio data is null", null)
                }
            }
            "getLatency" -> {
                val latency = getLatency()
                result.success(latency)
            }
            "dispose" -> {
                dispose()
                result.success(null)
            }
            else -> {
                result.notImplemented()
            }
        }
    }

    private fun initialize() {
        audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager

        // Set audio mode for media playback (better quality than communication)
        audioManager?.mode = AudioManager.MODE_NORMAL

        // Request low-latency audio path
        val property = audioManager?.getProperty(AudioManager.PROPERTY_OUTPUT_FRAMES_PER_BUFFER)
        println("Output frames per buffer: $property")
    }

    private fun startPlayback(rate: Int, buffer: Int): Boolean {
        try {
            sampleRate = rate
            bufferSize = buffer

            val channelConfig = AudioFormat.CHANNEL_OUT_STEREO
            val audioFormat = AudioFormat.ENCODING_PCM_16BIT

            val minBufferSize = AudioTrack.getMinBufferSize(
                sampleRate,
                channelConfig,
                audioFormat
            )

            // Use 4x buffer size for stability (balance between latency and reliability)
            // 2x was too aggressive and caused underruns/crackling
            val actualBufferSize = maxOf(minBufferSize, bufferSize * 4)

            audioTrack = AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .setFlags(AudioAttributes.FLAG_LOW_LATENCY) // Request low-latency path
                        .build()
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setSampleRate(sampleRate)
                        .setChannelMask(channelConfig)
                        .setEncoding(audioFormat)
                        .build()
                )
                .setBufferSizeInBytes(actualBufferSize)
                .setTransferMode(AudioTrack.MODE_STREAM)
                .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY) // Enable low-latency mode
                .build()

            audioTrack?.play()
            isPlaying = true
            startTime = System.currentTimeMillis()

            println("AudioTrack started: buffer=${actualBufferSize} bytes, sampleRate=${sampleRate}Hz")

            return true
        } catch (e: Exception) {
            e.printStackTrace()
            return false
        }
    }

    private fun stopPlayback(): Boolean {
        return try {
            isPlaying = false
            audioTrack?.stop()
            audioTrack?.release()
            audioTrack = null
            true
        } catch (e: Exception) {
            e.printStackTrace()
            false
        }
    }

    private fun playAudioData(data: ByteArray) {
        if (isPlaying && audioTrack != null) {
            try {
                synchronized(jitterBuffer) {
                    // Track packet size for potential silence generation
                    lastPacketSize = data.size

                    // Add to jitter buffer
                    jitterBuffer.add(data)

                    // Adaptive buffer management
                    if (jitterBuffer.size > maxJitterBufferSize) {
                        // Buffer overflow - drop oldest packet
                        jitterBuffer.removeAt(0)
                        println("⚠️ Buffer overflow - dropped packet")
                    }

                    // Play when we have enough buffered data
                    while (jitterBuffer.size >= targetBufferLevel) {
                        val packetToPlay = jitterBuffer.removeAt(0)

                        // Use WRITE_BLOCKING for smoother playback (prevents most crackling)
                        val written = audioTrack?.write(packetToPlay, 0, packetToPlay.size, AudioTrack.WRITE_BLOCKING)

                        if (written != null && written < 0) {
                            println("❌ AudioTrack write error: $written")
                        } else if (written != null && written < packetToPlay.size) {
                            // Underrun detected - increase buffer target
                            underrunCount++
                            if (underrunCount > 10 && targetBufferLevel < maxJitterBufferSize) {
                                targetBufferLevel++
                                underrunCount = 0
                                println("📈 Adaptive buffer increased to $targetBufferLevel packets")
                            }
                        } else {
                            // Good write - reset underrun counter
                            if (underrunCount > 0) {
                                underrunCount--
                            }
                        }
                    }
                }
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
    }

    private fun getLatency(): Int {
        return try {
            if (audioTrack != null && isPlaying) {
                // Calculate approximate latency based on buffer size
                val bufferLatency = (bufferSize * 1000) / sampleRate

                // Add system latency if available (API 17+)
                val systemLatency = try {
                    audioManager?.getProperty("android.media.property.OUTPUT_LATENCY")?.toIntOrNull() ?: 0
                } catch (e: Exception) {
                    0
                }

                bufferLatency + systemLatency
            } else {
                0
            }
        } catch (e: Exception) {
            0
        }
    }

    fun dispose() {
        stopPlayback()
        synchronized(jitterBuffer) {
            jitterBuffer.clear()
        }
        audioManager = null
    }

    // EventChannel.StreamHandler implementation
    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }
}
