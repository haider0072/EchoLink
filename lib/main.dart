import 'package:flutter/material.dart';
import 'dart:io' show Platform;
import 'screens/server_screen_new.dart';
import 'screens/client_screen_new.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Phone Audio Speaker',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
      debugShowCheckedModeBanner: false,
    );
  }
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // Auto-detect platform and navigate to appropriate screen
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const ServerScreen()),
        );
      } else if (Platform.isAndroid || Platform.isIOS) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const ClientScreen()),
        );
      }
    });

    return Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 24),
            Text('Loading Phone Audio Speaker...'),
          ],
        ),
      ),
    );
  }
}
