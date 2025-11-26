import 'package:flutter/services.dart';

/// Native audio channel for low-latency audio streaming
/// Handles communication between Flutter and native code (Kotlin/C++)
class AudioChannel {
  static const MethodChannel _channel = MethodChannel('com.phone_audio_speaker/audio');
  static const EventChannel _eventChannel = EventChannel('com.phone_audio_speaker/audio_events');

  /// Initialize native audio subsystem
  Future<bool> initialize() async {
    try {
      final result = await _channel.invokeMethod('initialize');
      return result ?? false;
    } catch (e) {
      print('Error initializing audio channel: $e');
      return false;
    }
  }

  /// Start audio capture (PC side - Windows)
  Future<bool> startAudioCapture({required int sampleRate, required int bufferSize}) async {
    try {
      final result = await _channel.invokeMethod('startCapture', {
        'sampleRate': sampleRate,
        'bufferSize': bufferSize,
      });
      return result ?? false;
    } catch (e) {
      print('Error starting audio capture: $e');
      return false;
    }
  }

  /// Stop audio capture
  Future<bool> stopAudioCapture() async {
    try {
      final result = await _channel.invokeMethod('stopCapture');
      return result ?? false;
    } catch (e) {
      print('Error stopping audio capture: $e');
      return false;
    }
  }

  /// Start audio playback (Android side)
  Future<bool> startAudioPlayback({required int sampleRate, required int bufferSize}) async {
    try {
      final result = await _channel.invokeMethod('startPlayback', {
        'sampleRate': sampleRate,
        'bufferSize': bufferSize,
      });
      return result ?? false;
    } catch (e) {
      print('Error starting audio playback: $e');
      return false;
    }
  }

  /// Stop audio playback
  Future<bool> stopAudioPlayback() async {
    try {
      final result = await _channel.invokeMethod('stopPlayback');
      return result ?? false;
    } catch (e) {
      print('Error stopping audio playback: $e');
      return false;
    }
  }

  /// Send audio data to native layer for transmission
  Future<void> sendAudioData(Uint8List data) async {
    try {
      await _channel.invokeMethod('sendAudioData', {'data': data});
    } catch (e) {
      print('Error sending audio data: $e');
    }
  }

  /// Receive audio data from native layer
  Stream<Uint8List>? receiveAudioData() {
    try {
      return _eventChannel.receiveBroadcastStream().map((data) => data as Uint8List);
    } catch (e) {
      print('Error receiving audio data: $e');
      return null;
    }
  }

  /// Get current latency in milliseconds
  Future<int> getLatency() async {
    try {
      final result = await _channel.invokeMethod('getLatency');
      return result ?? 0;
    } catch (e) {
      print('Error getting latency: $e');
      return 0;
    }
  }

  /// Cleanup and release resources
  Future<void> dispose() async {
    try {
      await _channel.invokeMethod('dispose');
    } catch (e) {
      print('Error disposing audio channel: $e');
    }
  }
}
