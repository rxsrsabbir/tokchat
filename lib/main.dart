import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'login_screen.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'chat_inbox_screen.dart';
import 'call_service.dart';

final ValueNotifier<ThemeMode> appThemeNotifier = ValueNotifier(ThemeMode.light);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
  await FlutterLocalNotificationsPlugin().initialize(
    const InitializationSettings(android: androidInit),
  );
  await FlutterLocalNotificationsPlugin()
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
      ?.requestNotificationsPermission();
  final prefs = await SharedPreferences.getInstance();
  final savedTheme = prefs.getString('app_theme_mode') ?? 'light';
  if (savedTheme == 'dark') {
    appThemeNotifier.value = ThemeMode.dark;
  } else if (savedTheme == 'system') {
    appThemeNotifier.value = ThemeMode.system;
  } else {
    appThemeNotifier.value = ThemeMode.light;
  }
  runApp(const TokChatApp());
}

class TokChatApp extends StatelessWidget {
  const TokChatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: appThemeNotifier,
      builder: (context, currentMode, _) {
        return MaterialApp(
          title: 'TokChat',
          builder: (context, child) => CallOverlayWrapper(child: child!),
          debugShowCheckedModeBanner: false,
          themeMode: currentMode,
          theme: ThemeData(
            brightness: Brightness.light,
            primaryColor: const Color(0xFFFE2C55),
            scaffoldBackgroundColor: Colors.white,
            appBarTheme: const AppBarTheme(
              backgroundColor: Colors.white,
              foregroundColor: Colors.black,
              elevation: 0,
            ),
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFFFE2C55),
              brightness: Brightness.light,
            ),
            useMaterial3: true,
          ),
          darkTheme: ThemeData(
            brightness: Brightness.dark,
            primaryColor: const Color(0xFFFE2C55),
            scaffoldBackgroundColor: const Color(0xFF121212),
            appBarTheme: const AppBarTheme(
              backgroundColor: Color(0xFF121212),
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFFFE2C55),
              brightness: Brightness.dark,
            ),
            useMaterial3: true,
          ),
          home: StreamBuilder<User?>(
            stream: FirebaseAuth.instance.authStateChanges(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Scaffold(
                  body: Center(child: CircularProgressIndicator(color: Color(0xFFFE2C55))),
                );
              }
              if (snapshot.hasData) {
                return const AppLockGate();
              }
              return const LoginScreen();
            },
          ),
        );
      },
    );
  }
}

class AppLockGate extends StatefulWidget {
  const AppLockGate({super.key});

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  bool isLoading = true;
  bool isLocked = false;
  String savedPin = '';
  final TextEditingController _pinCtrl = TextEditingController();
  String errorText = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkLock();
    _updatePresence(true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _updatePresence(true);
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      _updatePresence(false);
    }
  }

  Future<void> _updatePresence(bool online) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      await FirebaseFirestore.instance.collection('users').doc(user.uid).update({
        'isOnline': online,
        'lastSeen': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  Future<void> _checkLock() async {
    final prefs = await SharedPreferences.getInstance();
    bool enabled = prefs.getBool('app_lock_enabled') ?? false;
    String pin = prefs.getString('app_lock_pin') ?? '';
    setState(() {
      isLocked = enabled && pin.length == 4;
      savedPin = pin;
      isLoading = false;
    });
  }

  void _verifyPin(String val) {
    if (val.length == 4) {
      if (val == savedPin) {
        setState(() => isLocked = false);
      } else {
        setState(() {
          errorText = 'ভুল PIN! আবার চেষ্টা করুন';
          _pinCtrl.clear();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator(color: Color(0xFFFE2C55))));
    }
    if (!isLocked) {
      return const MainHomeScreen();
    }
    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : Colors.white,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircleAvatar(
                radius: 36,
                backgroundColor: Color(0xFFFFF0F3),
                child: Icon(Icons.lock, size: 38, color: Color(0xFFFE2C55)),
              ),
              const SizedBox(height: 16),
              const Text('TokChat Locked', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              const Text('অ্যাপে ঢুকতে ৪ সংখ্যার PIN দিন', style: TextStyle(color: Colors.grey)),
              const SizedBox(height: 24),
              SizedBox(
                width: 180,
                child: TextField(
                  controller: _pinCtrl,
                  keyboardType: TextInputType.number,
                  maxLength: 4,
                  obscureText: true,
                  autofocus: true,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 26, letterSpacing: 12, fontWeight: FontWeight.bold),
                  decoration: InputDecoration(
                    counterText: '',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onChanged: _verifyPin,
                ),
              ),
              if (errorText.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(errorText, style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
