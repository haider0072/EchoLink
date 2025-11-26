import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:convert';
import '../models/connection_config.dart';

/// Network service for device discovery and audio streaming
class NetworkService {
  static const int defaultPort = 8888;
  static const int discoveryPort = 8887;

  ServerSocket? _serverSocket;
  Socket? _clientSocket;
  RawDatagramSocket? _udpSocket;
  RawDatagramSocket? _discoverySocket;
  InternetAddress? _udpClientAddress;
  int? _udpClientPort;
  Timer? _discoveryBroadcastTimer;

  // Packet sequencing for UDP
  int _packetSequence = 0;
  int _lastReceivedSequence = -1;
  int _lastPacketSize = 0; // Track for silence generation

  final _discoveredDevicesController = StreamController<DeviceInfo>.broadcast();
  final _audioDataController = StreamController<Uint8List>.broadcast();
  final _connectionStatusController = StreamController<ConnectionStatus>.broadcast();

  Stream<DeviceInfo> get discoveredDevices => _discoveredDevicesController.stream;
  Stream<Uint8List> get audioDataStream => _audioDataController.stream;
  Stream<ConnectionStatus> get connectionStatus => _connectionStatusController.stream;

  /// Start server (PC side)
  Future<bool> startServer({int port = defaultPort}) async {
    try {
      // Reset sequencing for new session
      _packetSequence = 0;
      _lastReceivedSequence = -1;

      _connectionStatusController.add(ConnectionStatus.connecting);

      // Start TCP server for initial handshake and control
      _serverSocket = await ServerSocket.bind(InternetAddress.anyIPv4, port);
      print('TCP Server started on port $port');

      // Start UDP socket for low-latency audio streaming
      _udpSocket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port + 1);
      _udpSocket!.broadcastEnabled = true; // Enable broadcast capability
      print('UDP Server started on port ${port + 1}');

      // Start broadcasting server presence
      await _startDiscoveryBroadcast(port);

      // Listen for client connections (TCP for handshake only)
      _serverSocket!.listen((Socket client) {
        print('Client connected: ${client.remoteAddress.address}');

        // Optimize socket for control messages
        client.setOption(SocketOption.tcpNoDelay, true);

        _clientSocket = client;
        _connectionStatusController.add(ConnectionStatus.connected);

        // Handle incoming data from client (control messages)
        client.listen(
          (Uint8List data) {
            _handleControlMessage(data);
          },
          onError: (error) {
            print('Client error: $error');
            _connectionStatusController.add(ConnectionStatus.error);
          },
          onDone: () {
            print('Client disconnected');
            _connectionStatusController.add(ConnectionStatus.disconnected);
            _clientSocket = null;
            _udpClientAddress = null;
            _udpClientPort = null;
          },
        );
      });

      // Listen for UDP packets
      _udpSocket!.listen((RawSocketEvent event) {
        if (event == RawSocketEvent.read) {
          final datagram = _udpSocket!.receive();
          if (datagram != null) {
            // Store client address for audio streaming
            if (_udpClientAddress == null) {
              _udpClientAddress = datagram.address;
              _udpClientPort = datagram.port;
              print('UDP client registered: ${datagram.address.address}:${datagram.port}');
            }
          }
        }
      });

      return true;
    } catch (e) {
      print('Error starting server: $e');
      _connectionStatusController.add(ConnectionStatus.error);
      return false;
    }
  }

  /// Connect to server (Android side)
  Future<bool> connectToServer(String ipAddress, {int port = defaultPort}) async {
    try {
      // Reset sequencing for new session
      _packetSequence = 0;
      _lastReceivedSequence = -1;
      _lastPacketSize = 0;

      _connectionStatusController.add(ConnectionStatus.connecting);

      // TCP connection for handshake and control
      _clientSocket = await Socket.connect(ipAddress, port);
      print('TCP Connected to server: $ipAddress:$port');

      _clientSocket!.setOption(SocketOption.tcpNoDelay, true);

      // UDP socket for receiving audio data
      _udpSocket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      print('UDP Socket bound on port ${_udpSocket!.port}');

      // Store server address for UDP
      _udpClientAddress = InternetAddress(ipAddress);
      _udpClientPort = port + 1; // Server UDP port

      // Send initial UDP packet to register with server
      _udpSocket!.send([0x01], _udpClientAddress!, _udpClientPort!);

      _connectionStatusController.add(ConnectionStatus.connected);

      // Listen for TCP control messages only
      _clientSocket!.listen(
        (Uint8List data) {
          _handleControlMessage(data);
        },
        onError: (error) {
          print('Server connection error: $error');
          _connectionStatusController.add(ConnectionStatus.error);
        },
        onDone: () {
          print('Disconnected from server');
          _connectionStatusController.add(ConnectionStatus.disconnected);
          _clientSocket = null;
        },
      );

      // Listen for UDP audio packets
      _udpSocket!.listen((RawSocketEvent event) {
        if (event == RawSocketEvent.read) {
          final datagram = _udpSocket!.receive();
          if (datagram != null && datagram.data.length > 4) {
            // Extract sequence number (first 4 bytes)
            final data = datagram.data;
            final sequence = (data[0] << 24) | (data[1] << 16) | (data[2] << 8) | data[3];

            // Detect packet loss and insert silence for gaps
            if (_lastReceivedSequence >= 0) {
              final expectedSequence = _lastReceivedSequence + 1;
              if (sequence != expectedSequence) {
                final lostPackets = sequence - expectedSequence;
                if (lostPackets > 0 && lostPackets < 10) {
                  print('⚠️ Lost $lostPackets packet(s) - inserting silence');

                  // Insert silence packets to maintain timing
                  // Use last known packet size or default
                  final silenceSize = _lastPacketSize > 0 ? _lastPacketSize : 2048;
                  final silencePacket = Uint8List(silenceSize);
                  // Fill with silence (zeros for PCM)

                  for (int i = 0; i < lostPackets && i < 5; i++) {
                    _audioDataController.add(silencePacket);
                  }
                }
              }
            }
            _lastReceivedSequence = sequence;

            // Forward audio data (skip 4-byte header) to audio service
            final audioData = Uint8List.sublistView(data, 4);
            _lastPacketSize = audioData.length;
            _audioDataController.add(audioData);
          }
        }
      });

      return true;
    } catch (e) {
      print('Error connecting to server: $e');
      _connectionStatusController.add(ConnectionStatus.error);
      return false;
    }
  }

  /// Discover devices on local network via UDP broadcast
  Future<void> discoverDevices() async {
    try {
      // Only create discovery socket if it doesn't exist
      if (_discoverySocket == null) {
        print('Creating new discovery socket on port $discoveryPort');

        // Bind to discovery port
        _discoverySocket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          discoveryPort,
        );
        _discoverySocket!.broadcastEnabled = true;

        print('Discovery listening on port $discoveryPort');

        // Listen for server broadcasts
        _discoverySocket!.listen(
          (RawSocketEvent event) {
            if (event == RawSocketEvent.read) {
              final datagram = _discoverySocket!.receive();
              if (datagram != null && datagram.data.isNotEmpty) {
                try {
                  final message = utf8.decode(datagram.data);
                  final parts = message.split('|');

                  if (parts.length == 3 && parts[0] == 'PHONE_AUDIO_SERVER') {
                    final serverName = parts[1];
                    final serverIp = datagram.address.address;

                    final deviceInfo = DeviceInfo(
                      name: serverName,
                      ipAddress: serverIp,
                      port: defaultPort,
                      type: DeviceType.server,
                    );

                    _discoveredDevicesController.add(deviceInfo);
                    print('✅ Discovered server: $serverName at $serverIp');
                  }
                } catch (e) {
                  print('❌ Error parsing discovery message: $e');
                }
              }
            }
          },
          onError: (error) {
            print('❌ Discovery socket error: $error');
          },
          onDone: () {
            print('⚠️ Discovery socket closed');
            _discoverySocket = null;
          },
        );
      } else {
        print('✓ Discovery socket already active on port $discoveryPort');
      }
    } catch (e) {
      print('❌ Error discovering devices: $e');
      _discoverySocket = null;
    }
  }

  /// Start broadcasting server presence (for server)
  Future<void> _startDiscoveryBroadcast(int port) async {
    try {
      // Get computer name
      final hostName = Platform.localHostname;
      print('🔊 Starting broadcast as "$hostName" on port $discoveryPort');

      // Broadcast every 2 seconds
      _discoveryBroadcastTimer = Timer.periodic(Duration(seconds: 2), (timer) async {
        try {
          if (_udpSocket != null) {
            final message = 'PHONE_AUDIO_SERVER|$hostName|$port';
            final data = utf8.encode(message);

            // Broadcast to all devices on local network
            final bytesSent = _udpSocket!.send(
              data,
              InternetAddress('255.255.255.255'),
              discoveryPort,
            );
            print('📡 Broadcasted: "$message" ($bytesSent bytes)');
          } else {
            print('⚠️ UDP socket not ready yet');
          }
        } catch (e) {
          print('❌ Error broadcasting: $e');
        }
      });

      print('✓ Broadcasting server presence on port $discoveryPort');
    } catch (e) {
      print('❌ Error starting discovery broadcast: $e');
    }
  }

  /// Send audio data to client via UDP (no flush for minimal latency)
  Future<void> sendAudioData(Uint8List data) async {
    if (_udpSocket != null && _udpClientAddress != null && _udpClientPort != null) {
      try {
        // Add 4-byte sequence number header to detect packet loss/reordering
        final buffer = BytesBuilder();
        buffer.addByte((_packetSequence >> 24) & 0xFF);
        buffer.addByte((_packetSequence >> 16) & 0xFF);
        buffer.addByte((_packetSequence >> 8) & 0xFF);
        buffer.addByte(_packetSequence & 0xFF);
        buffer.add(data);

        // Send via UDP - no acknowledgment, no retransmission, minimal latency
        _udpSocket!.send(buffer.toBytes(), _udpClientAddress!, _udpClientPort!);

        _packetSequence++;
      } catch (e) {
        print('Error sending audio data: $e');
      }
    }
  }

  /// Handle control messages
  void _handleControlMessage(Uint8List data) {
    // Parse and handle control messages (e.g., volume, pause, resume)
    // Implementation depends on your protocol
  }

  /// Get local IP address
  Future<String?> getLocalIpAddress() async {
    try {
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      for (var interface in interfaces) {
        for (var addr in interface.addresses) {
          if (!addr.isLoopback) {
            return addr.address;
          }
        }
      }
    } catch (e) {
      print('Error getting IP address: $e');
    }
    return null;
  }

  /// Disconnect from current connection (but keep discovery alive)
  Future<void> disconnect() async {
    print('Disconnecting from server...');
    await _clientSocket?.close();
    _clientSocket = null;
    _udpClientAddress = null;
    _udpClientPort = null;

    // Reset sequencing
    _packetSequence = 0;
    _lastReceivedSequence = -1;
    _lastPacketSize = 0;

    _connectionStatusController.add(ConnectionStatus.disconnected);
    print('Disconnected');
  }

  /// Cleanup and close connections
  Future<void> dispose() async {
    await _serverSocket?.close();
    await _clientSocket?.close();
    _udpSocket?.close();
    _discoverySocket?.close();
    _discoveryBroadcastTimer?.cancel();

    // Reset sequencing
    _packetSequence = 0;
    _lastReceivedSequence = -1;
    _lastPacketSize = 0;

    await _discoveredDevicesController.close();
    await _audioDataController.close();
    await _connectionStatusController.close();
  }
}
