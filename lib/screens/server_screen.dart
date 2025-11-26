import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/connection_config.dart';
import '../services/audio_service.dart';
import '../services/network_service.dart';

/// Server screen for PC/Desktop - Simplified UX
class ServerScreen extends StatefulWidget {
  const ServerScreen({super.key});

  @override
  State<ServerScreen> createState() => _ServerScreenState();
}

class _ServerScreenState extends State<ServerScreen> {
  final NetworkService _networkService = NetworkService();
  late AudioService _audioService;

  ConnectionStatus _status = ConnectionStatus.disconnected;
  String? _localIp;
  bool _isStreaming = false;
  bool _isServerRunning = false;
  int _latency = 0;
  AudioConfig _audioConfig = AudioConfig.balanced();

  @override
  void initState() {
    super.initState();
    _audioService = AudioService(_networkService, config: _audioConfig);
    _initialize();
  }

  Future<void> _initialize() async {
    await _audioService.initialize();
    _localIp = await _networkService.getLocalIpAddress();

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

    setState(() {});
  }

  Future<void> _startServer() async {
    final success = await _networkService.startServer();
    if (success) {
      setState(() {
        _isServerRunning = true;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✓ Server started - Waiting for phone connection'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 2),
          ),
        );
      }
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to start server'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _startStreaming() async {
    final success = await _audioService.startCapture();
    if (success) {
      setState(() {
        _isStreaming = true;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✓ Now streaming audio to phone'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 2),
          ),
        );
      }

      // Update latency periodically
      Future.doWhile(() async {
        await Future.delayed(Duration(seconds: 1));
        if (mounted && _isStreaming) {
          setState(() {
            _latency = _audioService.currentLatency;
          });
          return true;
        }
        return false;
      });
    }
  }

  Future<void> _stopStreaming() async {
    await _audioService.stopCapture();
    setState(() {
      _isStreaming = false;
    });
  }

  void _copyIpToClipboard() {
    if (_localIp != null) {
      Clipboard.setData(ClipboardData(text: _localIp!));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('IP address copied to clipboard'),
          duration: Duration(seconds: 1),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Phone Audio Speaker Server'),
        backgroundColor: Colors.indigo,
        foregroundColor: Colors.white,
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.indigo.shade50, Colors.white],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Status Card
              Card(
                elevation: 8,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: Column(
                    children: [
                      // Status Icon
                      Container(
                        padding: EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: _getStatusColor().withOpacity(0.1),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          _getStatusIcon(),
                          size: 64,
                          color: _getStatusColor(),
                        ),
                      ),
                      SizedBox(height: 16),

                      // Status Text
                      Text(
                        _getStatusMessage(),
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: _getStatusColor(),
                        ),
                        textAlign: TextAlign.center,
                      ),
                      SizedBox(height: 8),
                      Text(
                        _getStatusSubtitle(),
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.grey.shade600,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),

              SizedBox(height: 24),

              // Server Info Card
              if (_isServerRunning)
                Card(
                  elevation: 4,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.info_outline, color: Colors.indigo),
                            SizedBox(width: 12),
                            Text(
                              'Server Information',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        Divider(height: 24),
                        _buildInfoRow(
                          Icons.computer,
                          'IP Address',
                          _localIp ?? 'Loading...',
                          showCopy: true,
                        ),
                        SizedBox(height: 12),
                        _buildInfoRow(
                          Icons.router,
                          'Port',
                          '${NetworkService.defaultPort} (TCP), ${NetworkService.defaultPort + 1} (UDP)',
                        ),
                        if (_status == ConnectionStatus.connected) ...[
                          SizedBox(height: 12),
                          _buildInfoRow(
                            Icons.phone_android,
                            'Phone Status',
                            'Connected',
                            valueColor: Colors.green,
                          ),
                        ],
                        if (_isStreaming) ...[
                          SizedBox(height: 12),
                          _buildInfoRow(
                            Icons.timer,
                            'Latency',
                            '${_latency}ms',
                            valueColor: _latency < 50 ? Colors.green : Colors.orange,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

              Spacer(),

              // Instructions Card
              if (!_isServerRunning)
                Card(
                  color: Colors.blue.shade50,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.lightbulb_outline, color: Colors.blue),
                            SizedBox(width: 12),
                            Text(
                              'How to use:',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: Colors.blue.shade900,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 12),
                        Text(
                          '1. Click "Start Server" below\n'
                          '2. Open the app on your Android phone\n'
                          '3. Choose WiFi or USB connection\n'
                          '4. Tap to connect\n'
                          '5. Audio will stream automatically!',
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.6,
                            color: Colors.blue.shade900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              SizedBox(height: 24),

              // Control Button
              if (!_isServerRunning)
                SizedBox(
                  height: 60,
                  child: ElevatedButton.icon(
                    onPressed: _startServer,
                    icon: Icon(Icons.play_arrow, size: 32),
                    label: Text(
                      'Start Server',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green,
                      foregroundColor: Colors.white,
                      elevation: 4,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),

              if (_isServerRunning && _isStreaming)
                SizedBox(
                  height: 60,
                  child: ElevatedButton.icon(
                    onPressed: _stopStreaming,
                    icon: Icon(Icons.stop, size: 32),
                    label: Text(
                      'Stop Streaming',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red,
                      foregroundColor: Colors.white,
                      elevation: 4,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),

              // Audio Quality Selector
              if (_isServerRunning && !_isStreaming)
                Padding(
                  padding: const EdgeInsets.only(top: 16.0),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Waiting for phone to connect...',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          SizedBox(height: 8),
                          LinearProgressIndicator(),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value, {bool showCopy = false, Color? valueColor}) {
    return Row(
      children: [
        Icon(icon, size: 20, color: Colors.grey.shade700),
        SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 15,
              color: Colors.grey.shade700,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.bold,
            color: valueColor ?? Colors.black87,
          ),
        ),
        if (showCopy) ...[
          SizedBox(width: 8),
          IconButton(
            icon: Icon(Icons.copy, size: 18),
            onPressed: _copyIpToClipboard,
            tooltip: 'Copy IP',
            padding: EdgeInsets.zero,
            constraints: BoxConstraints(),
          ),
        ],
      ],
    );
  }

  IconData _getStatusIcon() {
    if (_isStreaming) return Icons.graphic_eq;
    if (_status == ConnectionStatus.connected) return Icons.link;
    if (_isServerRunning) return Icons.wifi_tethering;
    return Icons.power_settings_new;
  }

  Color _getStatusColor() {
    if (_isStreaming) return Colors.green;
    if (_status == ConnectionStatus.connected) return Colors.blue;
    if (_isServerRunning) return Colors.orange;
    return Colors.grey;
  }

  String _getStatusMessage() {
    if (_isStreaming) return 'Streaming Audio';
    if (_status == ConnectionStatus.connected) return 'Phone Connected';
    if (_isServerRunning) return 'Server Running';
    return 'Server Stopped';
  }

  String _getStatusSubtitle() {
    if (_isStreaming) return 'Audio is playing on your phone';
    if (_status == ConnectionStatus.connected) return 'Ready to stream';
    if (_isServerRunning) return 'Waiting for phone to connect';
    return 'Click Start Server to begin';
  }

  @override
  void dispose() {
    _audioService.dispose();
    _networkService.dispose();
    super.dispose();
  }
}
