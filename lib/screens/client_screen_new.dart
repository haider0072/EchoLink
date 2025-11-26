import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'dart:async';
import '../models/connection_config.dart';
import '../services/audio_service.dart';
import '../services/network_service.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Simplified client screen with QR code scanner
class ClientScreen extends StatefulWidget {
  const ClientScreen({super.key});

  @override
  State<ClientScreen> createState() => _ClientScreenState();
}

class _ClientScreenState extends State<ClientScreen> {
  final NetworkService _networkService = NetworkService();
  late AudioService _audioService;
  final MobileScannerController _scannerController = MobileScannerController();
  static const platform = MethodChannel('com.phone_audio_speaker/wifi_lock');

  ConnectionStatus _status = ConnectionStatus.disconnected;
  bool _isPlaying = false;
  int _latency = 0;
  AudioConfig _audioConfig = AudioConfig.balanced();
  String? _connectedDeviceName;
  String? _connectedIp;
  bool _cameraPermissionGranted = false;

  @override
  void initState() {
    super.initState();
    _audioService = AudioService(_networkService, config: _audioConfig);
    _initialize();
  }

  Future<void> _initialize() async {
    await _audioService.initialize();

    // Listen to connection status
    _networkService.connectionStatus.listen((status) {
      if (mounted) {
        setState(() {
          _status = status;
        });
      }
    });

    // Listen to latency updates
    Stream.periodic(Duration(seconds: 1)).listen((_) {
      if (mounted && _isPlaying) {
        setState(() {
          _latency = _audioService.currentLatency;
        });
      }
    });
  }

  Future<void> _connectToServer(String ipAddress) async {
    print('🔗 Connecting to server: $ipAddress');

    final success = await _networkService.connectToServer(ipAddress);
    if (success) {
      setState(() {
        _connectedIp = ipAddress;
        _connectedDeviceName = 'Server';
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✓ Connected to $ipAddress'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 2),
          ),
        );
      }

      // Check and request battery optimization exemption
      await _requestBatteryOptimizationExemption();

      // Auto-start playback
      await Future.delayed(Duration(milliseconds: 500));
      await _startPlayback();
    } else {
      // Reset connecting flag on failure
      _isConnecting = false;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to connect to $ipAddress'),
            backgroundColor: Colors.red,
          ),
        );
        // Restart scanner on failure
        try {
          await _scannerController.start();
        } catch (e) {
          print('Error restarting scanner after failed connection: $e');
        }
      }
    }
  }

  Future<void> _requestBatteryOptimizationExemption() async {
    try {
      // Check if already exempted
      final isExempted = await platform.invokeMethod('checkBatteryOptimization');

      if (!isExempted && mounted) {
        // Show dialog explaining why we need this
        final shouldRequest = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Battery Optimization'),
            content: Text(
              'To keep audio streaming active when the screen is locked, '
              'please disable battery optimization for this app.\n\n'
              'This prevents Android from stopping the connection.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text('Skip'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text('Allow'),
              ),
            ],
          ),
        );

        if (shouldRequest == true) {
          await platform.invokeMethod('requestBatteryOptimization');
          print('✓ Battery optimization exemption requested');
        }
      } else {
        print('✓ Battery optimization already exempted');
      }
    } catch (e) {
      print('⚠️ Failed to request battery optimization: $e');
    }
  }

  Future<void> _startPlayback() async {
    final success = await _audioService.startPlayback();
    if (success && mounted) {
      setState(() {
        _isPlaying = true;
      });

      // Acquire WiFi lock to prevent WiFi from sleeping
      try {
        await platform.invokeMethod('acquireWifiLock');
        print('✓ WiFi lock acquired - WiFi will stay active when screen is off');
      } catch (e) {
        print('⚠️ Failed to acquire WiFi lock: $e');
      }

      // Also enable wake lock for redundancy
      try {
        await WakelockPlus.enable();
        print('✓ Wake lock enabled - phone will stay connected when screen is off');
      } catch (e) {
        print('⚠️ Failed to enable wake lock: $e');
      }

      print('✓ Audio playback started');
    }
  }

  Future<void> _stopPlayback() async {
    await _audioService.stopPlayback();

    // Release WiFi lock when playback stops
    try {
      await platform.invokeMethod('releaseWifiLock');
      print('✓ WiFi lock released');
    } catch (e) {
      print('⚠️ Failed to release WiFi lock: $e');
    }

    // Disable wake lock when playback stops
    try {
      await WakelockPlus.disable();
      print('✓ Wake lock disabled');
    } catch (e) {
      print('⚠️ Failed to disable wake lock: $e');
    }

    if (mounted) {
      setState(() {
        _isPlaying = false;
      });
    }
  }

  bool _isConnecting = false;

  void _onQRCodeDetected(BarcodeCapture capture) {
    // Prevent multiple scans while connecting
    if (_isConnecting) return;

    final List<Barcode> barcodes = capture.barcodes;
    if (barcodes.isEmpty) return;

    final String? code = barcodes.first.rawValue;
    if (code == null || code.isEmpty) return;

    // Parse QR code format: "PHONE_AUDIO_SERVER|IP_ADDRESS"
    final parts = code.split('|');
    if (parts.length == 2 && parts[0] == 'PHONE_AUDIO_SERVER') {
      final ipAddress = parts[1];
      print('📱 QR Code detected: $ipAddress');

      _isConnecting = true;
      // Stop scanner and connect
      _scannerController.stop();
      _connectToServer(ipAddress);
    }
  }

  @override
  void dispose() {
    // Release all locks when screen is disposed
    platform.invokeMethod('releaseWifiLock').catchError((e) {
      print('Error releasing WiFi lock: $e');
    });
    WakelockPlus.disable();
    _scannerController.dispose();
    _audioService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Phone Audio Speaker'),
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
      body: _status == ConnectionStatus.disconnected
          ? _buildQRScannerView()
          : _buildPlayingView(),
    );
  }

  Widget _buildQRScannerView() {
    return Column(
      children: [
        // Instructions
        Container(
          padding: EdgeInsets.all(24),
          child: Column(
            children: [
              Icon(Icons.qr_code_scanner, size: 64, color: Colors.blue),
              SizedBox(height: 16),
              Text(
                'Scan QR Code',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 8),
              Text(
                'Point your camera at the QR code\nshown on the desktop app',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey[600]),
              ),
            ],
          ),
        ),

        // QR Scanner
        Expanded(
          child: Container(
            margin: EdgeInsets.all(24),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black26,
                  blurRadius: 10,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: MobileScanner(
                controller: _scannerController,
                onDetect: _onQRCodeDetected,
              ),
            ),
          ),
        ),

        SizedBox(height: 24),
      ],
    );
  }

  Widget _buildPlayingView() {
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
            // Status Icon
            Container(
              padding: EdgeInsets.all(32),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withOpacity(0.2),
              ),
              child: Icon(
                _isPlaying ? Icons.volume_up : Icons.volume_off,
                size: 80,
                color: Colors.white,
              ),
            ),

            SizedBox(height: 32),

            // Connection Info
            Text(
              _connectedDeviceName ?? 'Connected',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            SizedBox(height: 8),
            Text(
              _connectedIp ?? '',
              style: TextStyle(
                fontSize: 16,
                color: Colors.white70,
              ),
            ),

            SizedBox(height: 32),

            // Latency indicator
            if (_isPlaying) ...[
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
              SizedBox(height: 32),
            ],

            // Disconnect button
            ElevatedButton.icon(
              onPressed: () async {
                print('User tapped disconnect');
                await _stopPlayback();
                await _networkService.disconnect();

                // Reset connecting flag
                _isConnecting = false;

                if (mounted) {
                  setState(() {
                    _connectedDeviceName = null;
                    _connectedIp = null;
                  });

                  // Properly restart scanner by disposing and recreating
                  print('Restarting camera scanner...');
                  try {
                    await _scannerController.stop();
                    await Future.delayed(Duration(milliseconds: 300));
                    await _scannerController.start();
                    print('✓ Camera scanner restarted');
                  } catch (e) {
                    print('Error restarting scanner: $e');
                  }
                }
                print('Disconnected successfully');
              },
              icon: Icon(Icons.close, size: 24),
              label: Text(
                'Disconnect',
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
