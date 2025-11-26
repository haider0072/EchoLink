import 'dart:async';
import 'dart:typed_data';
import '../native/audio_channel.dart';
import '../models/connection_config.dart';
import 'network_service.dart';

/// Audio streaming service
/// Coordinates between native audio handling and network transmission
class AudioService {
  final AudioChannel _audioChannel = AudioChannel();
  final NetworkService _networkService;

  AudioConfig _config;
  bool _isStreaming = false;
  Timer? _latencyCheckTimer;
  StreamSubscription<Uint8List>? _audioDataSubscription;
  StreamSubscription<Uint8List>? _networkAudioSubscription;

  int _currentLatency = 0;

  AudioService(this._networkService, {AudioConfig? config})
      : _config = config ?? AudioConfig.balanced();

  int get currentLatency => _currentLatency;
  bool get isStreaming => _isStreaming;
  AudioConfig get config => _config;

  /// Initialize audio service
  Future<bool> initialize() async {
    return await _audioChannel.initialize();
  }

  /// Start audio capture and streaming (Server/PC side)
  Future<bool> startCapture() async {
    try {
      // Cancel any existing subscription first
      await _audioDataSubscription?.cancel();

      final success = await _audioChannel.startAudioCapture(
        sampleRate: _config.sampleRate,
        bufferSize: _config.bufferSize,
      );

      if (!success) {
        return false;
      }

      _isStreaming = true;

      // Start receiving audio data from native layer and send to network
      final audioStream = _audioChannel.receiveAudioData();
      if (audioStream != null) {
        _audioDataSubscription = audioStream.listen(
          (audioData) {
            if (_isStreaming) {
              _networkService.sendAudioData(audioData);
            }
          },
          onError: (error) {
            print('Error receiving audio data: $error');
          },
        );
      }

      // Start latency monitoring
      _startLatencyMonitoring();

      return true;
    } catch (e) {
      print('Error starting capture: $e');
      return false;
    }
  }

  /// Stop audio capture
  Future<bool> stopCapture() async {
    _isStreaming = false;
    _latencyCheckTimer?.cancel();
    await _audioDataSubscription?.cancel();
    _audioDataSubscription = null;
    return await _audioChannel.stopAudioCapture();
  }

  /// Start audio playback (Client/Android side)
  Future<bool> startPlayback() async {
    try {
      // Cancel any existing subscription first
      await _networkAudioSubscription?.cancel();

      final success = await _audioChannel.startAudioPlayback(
        sampleRate: _config.sampleRate,
        bufferSize: _config.bufferSize,
      );

      if (!success) {
        return false;
      }

      _isStreaming = true;

      // Listen to network audio stream and send to native playback
      _networkAudioSubscription = _networkService.audioDataStream.listen(
        (audioData) {
          if (_isStreaming) {
            _audioChannel.sendAudioData(audioData);
          }
        },
        onError: (error) {
          print('Error receiving network audio: $error');
        },
      );

      // Start latency monitoring
      _startLatencyMonitoring();

      return true;
    } catch (e) {
      print('Error starting playback: $e');
      return false;
    }
  }

  /// Stop audio playback
  Future<bool> stopPlayback() async {
    _isStreaming = false;
    _latencyCheckTimer?.cancel();
    await _networkAudioSubscription?.cancel();
    _networkAudioSubscription = null;
    return await _audioChannel.stopAudioPlayback();
  }

  /// Update audio configuration
  Future<void> updateConfig(AudioConfig newConfig) async {
    final wasStreaming = _isStreaming;

    if (wasStreaming) {
      await stopCapture();
      await stopPlayback();
    }

    _config = newConfig;

    if (wasStreaming) {
      // Restart with new config
      // Caller should handle restart based on device type
    }
  }

  /// Start monitoring latency
  void _startLatencyMonitoring() {
    _latencyCheckTimer = Timer.periodic(Duration(seconds: 1), (timer) async {
      if (_isStreaming) {
        _currentLatency = await _audioChannel.getLatency();
      }
    });
  }

  /// Cleanup
  Future<void> dispose() async {
    await stopCapture();
    await stopPlayback();
    _latencyCheckTimer?.cancel();
    await _audioDataSubscription?.cancel();
    await _networkAudioSubscription?.cancel();
    await _audioChannel.dispose();
    // Don't dispose network service - it's managed by the screen
  }
}
