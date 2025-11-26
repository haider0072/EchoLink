/// Connection configuration for audio streaming
class ConnectionConfig {
  final String ipAddress;
  final int port;
  final ConnectionType type;
  final AudioConfig audioConfig;

  ConnectionConfig({
    required this.ipAddress,
    required this.port,
    required this.type,
    required this.audioConfig,
  });

  Map<String, dynamic> toJson() => {
        'ipAddress': ipAddress,
        'port': port,
        'type': type.name,
        'audioConfig': audioConfig.toJson(),
      };

  factory ConnectionConfig.fromJson(Map<String, dynamic> json) {
    return ConnectionConfig(
      ipAddress: json['ipAddress'],
      port: json['port'],
      type: ConnectionType.values.firstWhere((e) => e.name == json['type']),
      audioConfig: AudioConfig.fromJson(json['audioConfig']),
    );
  }
}

/// Audio configuration settings
class AudioConfig {
  final int sampleRate; // 44100, 48000 Hz
  final int bufferSize; // 512, 1024, 2048 samples
  final int channels; // 1 (mono) or 2 (stereo)
  final AudioCodec codec;

  AudioConfig({
    this.sampleRate = 48000,
    this.bufferSize = 1024,
    this.channels = 2,
    this.codec = AudioCodec.pcm,
  });

  Map<String, dynamic> toJson() => {
        'sampleRate': sampleRate,
        'bufferSize': bufferSize,
        'channels': channels,
        'codec': codec.name,
      };

  factory AudioConfig.fromJson(Map<String, dynamic> json) {
    return AudioConfig(
      sampleRate: json['sampleRate'] ?? 48000,
      bufferSize: json['bufferSize'] ?? 1024,
      channels: json['channels'] ?? 2,
      codec: AudioCodec.values.firstWhere(
        (e) => e.name == json['codec'],
        orElse: () => AudioCodec.pcm,
      ),
    );
  }

  /// Ultra-low latency preset (sub-10ms)
  factory AudioConfig.ultraLowLatency() => AudioConfig(
        sampleRate: 48000,
        bufferSize: 128, // ~2.7ms buffer latency
        channels: 2,
        codec: AudioCodec.pcm, // Raw PCM for zero codec latency
      );

  /// Low latency preset
  factory AudioConfig.lowLatency() => AudioConfig(
        sampleRate: 48000,
        bufferSize: 256, // ~5.3ms buffer latency
        channels: 2,
        codec: AudioCodec.pcm,
      );

  /// Balanced preset
  factory AudioConfig.balanced() => AudioConfig(
        sampleRate: 48000,
        bufferSize: 512, // ~10.6ms buffer latency
        channels: 2,
        codec: AudioCodec.pcm,
      );

  /// High quality preset
  factory AudioConfig.highQuality() => AudioConfig(
        sampleRate: 48000,
        bufferSize: 1024, // ~21.3ms buffer latency
        channels: 2,
        codec: AudioCodec.opus,
      );
}

enum ConnectionType {
  wifi,
  usbTethering,
}

enum AudioCodec {
  pcm, // Raw PCM (lowest latency but high bandwidth)
  opus, // Opus codec (compressed, low latency)
}

/// Connection status
enum ConnectionStatus {
  disconnected,
  connecting,
  connected,
  error,
}

/// Device information
class DeviceInfo {
  final String name;
  final String ipAddress;
  final int port;
  final DeviceType type;

  DeviceInfo({
    required this.name,
    required this.ipAddress,
    required this.port,
    required this.type,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'ipAddress': ipAddress,
        'port': port,
        'type': type.name,
      };

  factory DeviceInfo.fromJson(Map<String, dynamic> json) {
    return DeviceInfo(
      name: json['name'],
      ipAddress: json['ipAddress'],
      port: json['port'],
      type: DeviceType.values.firstWhere((e) => e.name == json['type']),
    );
  }
}

enum DeviceType {
  server, // PC/Desktop
  client, // Phone
}
