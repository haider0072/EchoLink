import 'package:flutter/material.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'dart:async';
import 'dart:io';
import '../models/connection_config.dart';
import '../services/audio_service.dart';
import '../services/network_service.dart';

/// Client screen for Android phone - Modern UX with WiFi/USB tabs
class ClientScreen extends StatefulWidget {
  const ClientScreen({super.key});

  @override
  State<ClientScreen> createState() => _ClientScreenState();
}

class _ClientScreenState extends State<ClientScreen> with SingleTickerProviderStateMixin {
  final NetworkService _networkService = NetworkService();
  late AudioService _audioService;
  late TabController _tabController;

  ConnectionStatus _status = ConnectionStatus.disconnected;
  List<DeviceInfo> _discoveredDevices = [];
  bool _isPlaying = false;
  bool _isScanning = false;
  bool _isUsbTethered = false;
  int _latency = 0;
  AudioConfig _audioConfig = AudioConfig.balanced();
  String? _connectedDeviceName;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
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

    // Listen to discovered devices
    _networkService.discoveredDevices.listen((device) {
      if (mounted) {
        setState(() {
          // Remove existing device with same IP before adding
          _discoveredDevices.removeWhere((d) => d.ipAddress == device.ipAddress);
          _discoveredDevices.add(device);
          print('📱 Device list updated: ${_discoveredDevices.length} devices');
        });
      }
    });

    // Check USB tethering status
    await _checkUsbTethering();

    // Periodically check USB tethering status (every 3 seconds)
    Timer.periodic(Duration(seconds: 3), (timer) {
      if (mounted) {
        _checkUsbTethering();
      } else {
        timer.cancel();
      }
    });

    // Auto-start discovery for WiFi
    _autoDiscoverDevices();
  }

  Future<void> _checkUsbTethering() async {
    try {
      print('🔌 Checking USB tethering status...');
      // Check if USB tethering is active by looking for 192.168.42.x IP address
      final interfaces = await NetworkInterface.list();
      bool foundUsb = false;

      print('Network interfaces found: ${interfaces.length}');
      for (var interface in interfaces) {
        print('Interface: ${interface.name}');
        for (var addr in interface.addresses) {
          print('  - ${addr.address}');
          // USB tethering always uses 192.168.42.x range
          if (addr.address.startsWith('192.168.42.')) {
            foundUsb = true;
            print('✓ USB tethering detected: ${addr.address} on ${interface.name}');
            break;
          }
        }
        if (foundUsb) break;
      }

      if (!foundUsb) {
        print('❌ USB tethering not detected');
      }

      if (mounted) {
        setState(() {
          _isUsbTethered = foundUsb;
        });

        // Auto-switch to USB tab if tethering is detected
        if (foundUsb && _tabController.index == 0) {
          print('Auto-switching to USB tab');
          _tabController.animateTo(1);
        }
      }
    } catch (e) {
      print('❌ Error checking USB tethering: $e');
    }
  }

  Future<void> _autoDiscoverDevices() async {
    // Auto-discover every 5 seconds
    if (_status == ConnectionStatus.disconnected && !_isScanning) {
      await _discoverDevices();
    }

    Future.delayed(Duration(seconds: 5), () {
      if (mounted && _status == ConnectionStatus.disconnected) {
        _autoDiscoverDevices();
      }
    });
  }

  Future<void> _discoverDevices() async {
    if (_isScanning) {
      print('Already scanning, skipping...');
      return;
    }

    print('🔍 Starting device discovery...');
    setState(() {
      _isScanning = true;
      _discoveredDevices.clear();
    });

    try {
      await _networkService.discoverDevices();
      print('✓ Discovery started, listening for broadcasts...');
    } catch (e) {
      print('❌ Error starting discovery: $e');
    }

    await Future.delayed(Duration(seconds: 2));

    if (mounted) {
      setState(() {
        _isScanning = false;
      });
      print('Discovery scan cycle complete. Found ${_discoveredDevices.length} devices');
    }
  }

  Future<void> _connectToServer(String ipAddress, String deviceName) async {
    final success = await _networkService.connectToServer(ipAddress);
    if (success) {
      setState(() {
        _connectedDeviceName = deviceName;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✓ Connected to $deviceName'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 2),
          ),
        );
      }

      // Auto-start playback after connection
      await Future.delayed(Duration(milliseconds: 500));
      await _startPlayback();
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to connect to $deviceName'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _connectViaUsb() async {
    // USB tethering server IP is always 192.168.42.X
    // Try common PC IPs
    final possibleIps = [
      '192.168.42.71',
      '192.168.42.58',
      '192.168.42.100',
      '192.168.42.1',
    ];

    bool connected = false;
    for (var ip in possibleIps) {
      final success = await _networkService.connectToServer(ip);
      if (success) {
        connected = true;
        setState(() {
          _connectedDeviceName = 'USB PC';
        });

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('✓ Connected via USB'),
              backgroundColor: Colors.green,
            ),
          );
        }

        // Auto-start playback
        await Future.delayed(Duration(milliseconds: 500));
        await _startPlayback();
        break;
      }
    }

    if (!connected && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No server found on USB connection'),
          backgroundColor: Colors.orange,
        ),
      );
    }
  }

  Future<void> _promptEnableUsbTethering() async {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.usb, color: Colors.blue),
            SizedBox(width: 12),
            Text('Enable USB Tethering'),
          ],
        ),
        content: Text(
          'To use USB connection:\n\n'
          '1. Connect your phone to PC via USB cable\n'
          '2. Go to Settings → Network & Internet\n'
          '3. Tap "Hotspot & Tethering"\n'
          '4. Enable "USB Tethering"\n'
          '5. Come back and tap "Connect"',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              // Check USB status again
              _checkUsbTethering();
            },
            icon: Icon(Icons.refresh),
            label: Text('Check Again'),
          ),
        ],
      ),
    );
  }

  Future<void> _startPlayback() async {
    final success = await _audioService.startPlayback();
    if (success) {
      setState(() {
        _isPlaying = true;
      });

      // Update latency periodically
      Future.doWhile(() async {
        await Future.delayed(Duration(seconds: 1));
        if (mounted && _isPlaying) {
          setState(() {
            _latency = _audioService.currentLatency;
          });
          return true;
        }
        return false;
      });
    }
  }

  Future<void> _stopPlayback() async {
    await _audioService.stopPlayback();
    setState(() {
      _isPlaying = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Phone Audio Speaker'),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
        bottom: _status == ConnectionStatus.disconnected
            ? TabBar(
                controller: _tabController,
                indicatorColor: Colors.white,
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white70,
                tabs: [
                  Tab(
                    icon: Icon(Icons.wifi),
                    text: 'WiFi',
                  ),
                  Tab(
                    icon: Icon(Icons.usb),
                    text: 'USB',
                  ),
                ],
              )
            : null,
      ),
      body: _status == ConnectionStatus.connected || _isPlaying
          ? _buildPlayingView()
          : TabBarView(
              controller: _tabController,
              children: [
                _buildWifiTab(),
                _buildUsbTab(),
              ],
            ),
    );
  }

  Widget _buildWifiTab() {
    return RefreshIndicator(
      onRefresh: _discoverDevices,
      child: _discoveredDevices.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_isScanning) ...[
                    CircularProgressIndicator(),
                    SizedBox(height: 24),
                    Text(
                      'Scanning for servers...',
                      style: TextStyle(fontSize: 16),
                    ),
                  ] else ...[
                    Icon(Icons.wifi_off, size: 64, color: Colors.grey),
                    SizedBox(height: 16),
                    Text(
                      'No servers found',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Pull down to scan again',
                      style: TextStyle(color: Colors.grey),
                    ),
                    SizedBox(height: 24),
                    ElevatedButton.icon(
                      onPressed: _discoverDevices,
                      icon: Icon(Icons.refresh),
                      label: Text('Scan Now'),
                      style: ElevatedButton.styleFrom(
                        padding: EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                      ),
                    ),
                  ],
                ],
              ),
            )
          : ListView.builder(
              padding: EdgeInsets.all(16),
              itemCount: _discoveredDevices.length,
              itemBuilder: (context, index) {
                final device = _discoveredDevices[index];
                return Card(
                  elevation: 4,
                  margin: EdgeInsets.only(bottom: 12),
                  child: ListTile(
                    contentPadding: EdgeInsets.all(16),
                    leading: Container(
                      padding: EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.blue.withOpacity(0.1),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.computer, color: Colors.blue, size: 32),
                    ),
                    title: Text(
                      device.name,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(height: 4),
                        Text('${device.ipAddress}:${device.port}'),
                        SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(Icons.wifi, size: 16, color: Colors.green),
                            SizedBox(width: 4),
                            Text(
                              'WiFi Connection',
                              style: TextStyle(color: Colors.green),
                            ),
                          ],
                        ),
                      ],
                    ),
                    trailing: ElevatedButton.icon(
                      onPressed: () => _connectToServer(device.ipAddress, device.name),
                      icon: Icon(Icons.link),
                      label: Text('Connect'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        foregroundColor: Colors.white,
                        padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }

  Widget _buildUsbTab() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.usb,
              size: 100,
              color: _isUsbTethered ? Colors.green : Colors.grey,
            ),
            SizedBox(height: 24),
            Text(
              _isUsbTethered ? 'USB Tethering Active' : 'USB Tethering Not Detected',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: _isUsbTethered ? Colors.green : Colors.grey,
              ),
            ),
            SizedBox(height: 16),
            if (_isUsbTethered) ...[
              Card(
                color: Colors.green.withOpacity(0.1),
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Icon(Icons.check_circle, color: Colors.green),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'USB connection ready!\nTap connect to start',
                              style: TextStyle(fontSize: 16),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: _connectViaUsb,
                icon: Icon(Icons.link, size: 28),
                label: Text(
                  'Connect via USB',
                  style: TextStyle(fontSize: 18),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green,
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.symmetric(horizontal: 48, vertical: 20),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ] else ...[
              Card(
                color: Colors.orange.withOpacity(0.1),
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.info_outline, color: Colors.orange),
                          SizedBox(width: 12),
                          Text(
                            'How to enable USB Tethering:',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 12),
                      _buildStep('1', 'Connect phone to PC via USB cable'),
                      _buildStep('2', 'Open Settings on your phone'),
                      _buildStep('3', 'Go to Network & Internet'),
                      _buildStep('4', 'Tap Hotspot & Tethering'),
                      _buildStep('5', 'Enable USB Tethering'),
                    ],
                  ),
                ),
              ),
              SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: _checkUsbTethering,
                icon: Icon(Icons.refresh),
                label: Text('Check USB Status'),
                style: ElevatedButton.styleFrom(
                  padding: EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStep(String number, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: Colors.blue,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(
                number,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 4.0),
              child: Text(text, style: TextStyle(fontSize: 15)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlayingView() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.blue.shade700, Colors.blue.shade900],
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Status Icon
              Container(
                padding: EdgeInsets.all(32),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _isPlaying ? Icons.volume_up : Icons.link,
                  size: 100,
                  color: Colors.white,
                ),
              ),
              SizedBox(height: 32),

              // Status Text
              Text(
                _isPlaying ? 'Playing Audio' : 'Connected',
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              SizedBox(height: 8),
              Text(
                _connectedDeviceName ?? 'Server',
                style: TextStyle(
                  fontSize: 18,
                  color: Colors.white70,
                ),
              ),

              SizedBox(height: 48),

              // Stats Card
              Card(
                color: Colors.white.withOpacity(0.1),
                child: Padding(
                  padding: const EdgeInsets.all(20.0),
                  child: Column(
                    children: [
                      _buildStatRow(
                        Icons.signal_cellular_alt,
                        'Connection',
                        _status == ConnectionStatus.connected ? 'Active' : 'Inactive',
                      ),
                      Divider(color: Colors.white30, height: 24),
                      _buildStatRow(
                        Icons.timer,
                        'Latency',
                        _isPlaying ? '${_latency}ms' : '--',
                      ),
                      Divider(color: Colors.white30, height: 24),
                      _buildStatRow(
                        Icons.settings_input_antenna,
                        'Audio Quality',
                        '${_audioConfig.sampleRate}Hz / ${_audioConfig.bufferSize}',
                      ),
                    ],
                  ),
                ),
              ),

              Spacer(),

              // Control Buttons
              if (_status == ConnectionStatus.connected && !_isPlaying)
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _startPlayback,
                    icon: Icon(Icons.play_arrow, size: 32),
                    label: Text(
                      'Start Playing',
                      style: TextStyle(fontSize: 20),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green,
                      foregroundColor: Colors.white,
                      padding: EdgeInsets.all(20),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),

              if (_isPlaying)
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _stopPlayback,
                    icon: Icon(Icons.stop, size: 32),
                    label: Text(
                      'Stop Playing',
                      style: TextStyle(fontSize: 20),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red,
                      foregroundColor: Colors.white,
                      padding: EdgeInsets.all(20),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),

              SizedBox(height: 12),

              // Disconnect Button
              OutlinedButton.icon(
                onPressed: () async {
                  print('User tapped disconnect');
                  await _stopPlayback();
                  await _networkService.disconnect();

                  setState(() {
                    _connectedDeviceName = null;
                  });

                  print('Disconnected successfully');
                },
                icon: Icon(Icons.close),
                label: Text('Disconnect'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white),
                  padding: EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, color: Colors.white70, size: 24),
        SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: TextStyle(color: Colors.white70, fontSize: 16),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    _audioService.dispose();
    // Don't dispose network service here - it closes the discovery streams
    // Only dispose on app exit
    super.dispose();
  }
}
