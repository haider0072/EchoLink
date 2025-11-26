import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'dart:async';
import '../models/connection_config.dart';
import '../services/audio_service.dart';
import '../services/network_service.dart';

/// Simplified server screen with automatic server start and QR code
class ServerScreen extends StatefulWidget {
  const ServerScreen({super.key});

  @override
  State<ServerScreen> createState() => _ServerScreenState();
}

class _ServerScreenState extends State<ServerScreen> {
  final NetworkService _networkService = NetworkService();
  late AudioService _audioService;

  ConnectionStatus _status = ConnectionStatus.disconnected;
  bool _isStreaming = false;
  String? _localIp;
  int _latency = 0;
  AudioConfig _audioConfig = AudioConfig.balanced();

  @override
  void initState() {
    super.initState();
    _audioService = AudioService(_networkService, config: _audioConfig);
    _autoStartServer();
  }

  Future<void> _autoStartServer() async {
    print('🚀 Auto-starting server...');
    await _audioService.initialize();

    // Get local IP
    _localIp = await _networkService.getLocalIpAddress();

    // Start server automatically
    await _startServer();

    // Listen to connection status
    _networkService.connectionStatus.listen((status) {
      if (mounted) {
        setState(() {
          _status = status;
        });

        // Auto-start streaming when client connects
        if (status == ConnectionStatus.connected && !_isStreaming) {
          _startStreaming();
        }
      }
    });

    // Listen to latency updates
    Stream.periodic(Duration(seconds: 1)).listen((_) {
      if (mounted && _isStreaming) {
        setState(() {
          _latency = _audioService.currentLatency;
        });
      }
    });
  }

  Future<void> _startServer() async {
    final success = await _networkService.startServer();
    if (success && mounted) {
      print('✓ Server started successfully');
      setState(() {});
    }
  }

  Future<void> _startStreaming() async {
    print('🎵 Auto-starting audio streaming...');
    final success = await _audioService.startCapture();
    if (success && mounted) {
      setState(() {
        _isStreaming = true;
      });
      print('✓ Audio streaming started');
    }
  }

  Future<void> _stopStreaming() async {
    await _audioService.stopCapture();
    if (mounted) {
      setState(() {
        _isStreaming = false;
      });
    }
    // No need to restart - will show QR code automatically
  }

  @override
  void dispose() {
    _audioService.dispose();
    _networkService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Phone Audio Speaker - Server'),
        centerTitle: true,
        elevation: 0,
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Colors.blue, Colors.purple],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
      ),
      body: _localIp == null
          ? Center(child: CircularProgressIndicator())
          : _buildServerView(),
    );
  }

  Widget _buildServerView() {
    if (_status == ConnectionStatus.connected && _isStreaming) {
      return _buildStreamingView();
    } else {
      return _buildQRCodeView();
    }
  }

  Widget _buildQRCodeView() {
    final qrData = 'PHONE_AUDIO_SERVER|$_localIp';

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Status indicator
            Container(
              padding: EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.green.withOpacity(0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: Colors.green,
                      shape: BoxShape.circle,
                    ),
                  ),
                  SizedBox(width: 12),
                  Text(
                    'Server Running',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.green.shade700,
                    ),
                  ),
                ],
              ),
            ),

            SizedBox(height: 32),

            // QR Code
            Container(
              padding: EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 20,
                    offset: Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                children: [
                  QrImageView(
                    data: qrData,
                    version: QrVersions.auto,
                    size: 300.0,
                    backgroundColor: Colors.white,
                  ),
                  SizedBox(height: 16),
                  Text(
                    'Scan this QR code',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'with your phone',
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey[600],
                    ),
                  ),
                ],
              ),
            ),

            SizedBox(height: 32),

            // IP Address
            Container(
              padding: EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.computer, color: Colors.blue),
                  SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Server IP Address',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey[600],
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        _localIp ?? 'Loading...',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: Colors.blue.shade900,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(width: 12),
                  IconButton(
                    icon: Icon(Icons.copy, color: Colors.blue),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: _localIp ?? ''));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('IP address copied!'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    },
                    tooltip: 'Copy IP',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStreamingView() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.blue.shade400, Colors.purple.shade600],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Streaming Animation
            Container(
              padding: EdgeInsets.all(40),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withOpacity(0.2),
              ),
              child: Icon(
                Icons.mic,
                size: 100,
                color: Colors.white,
              ),
            ),

            SizedBox(height: 40),

            // Status
            Text(
              'Streaming Audio',
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            SizedBox(height: 16),
            Text(
              'Client Connected',
              style: TextStyle(
                fontSize: 18,
                color: Colors.white70,
              ),
            ),

            SizedBox(height: 32),

            // Latency indicator
            Container(
              padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.2),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.speed, color: Colors.white, size: 20),
                  SizedBox(width: 8),
                  Text(
                    'Latency: ${_latency}ms',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),

            SizedBox(height: 48),

            // Stop button
            ElevatedButton.icon(
              onPressed: _stopStreaming,
              icon: Icon(Icons.stop, size: 24),
              label: Text(
                'Stop Streaming',
                style: TextStyle(fontSize: 18),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Colors.purple,
                padding: EdgeInsets.symmetric(horizontal: 48, vertical: 20),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(30),
                ),
                elevation: 8,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
