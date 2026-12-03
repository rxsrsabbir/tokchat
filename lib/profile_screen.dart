import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final String currentUid = FirebaseAuth.instance.currentUser!.uid;

  void _editProfileDialog(String currentName, String currentBio) {
    final nameCtrl = TextEditingController(text: currentName);
    final bioCtrl = TextEditingController(text: currentBio);

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Edit Profile'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Name')),
            const SizedBox(height: 10),
            TextField(controller: bioCtrl, decoration: const InputDecoration(labelText: 'Bio')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFE2C55), foregroundColor: Colors.white),
            onPressed: () async {
              Navigator.pop(context);
              await FirebaseFirestore.instance.collection('users').doc(currentUid).update({
                'name': nameCtrl.text.trim(),
                'bio': bioCtrl.text.trim(),
              });
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _setOrChangePinDialog({required bool isChanging}) {
    final pin1Ctrl = TextEditingController();
    final pin2Ctrl = TextEditingController();

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(isChanging ? 'Change 4-Digit PIN' : 'Set 4-Digit App Lock PIN'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: pin1Ctrl,
              keyboardType: TextInputType.number,
              maxLength: 4,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'নতুন ৪ সংখ্যার PIN দিন', counterText: ''),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: pin2Ctrl,
              keyboardType: TextInputType.number,
              maxLength: 4,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'আবার PIN লিখে Confirm করুন', counterText: ''),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFE2C55), foregroundColor: Colors.white),
            onPressed: () async {
              String p1 = pin1Ctrl.text.trim();
              String p2 = pin2Ctrl.text.trim();
              if (p1.length != 4 || int.tryParse(p1) == null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('অবশ্যই ৪ সংখ্যার নম্বর দিন!')),
                );
                return;
              }
              if (p1 != p2) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('দুটি PIN মিলছে না! আবার চেষ্টা করুন')),
                );
                return;
              }
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString('app_lock_pin', p1);
              await prefs.setBool('app_lock_enabled', true);
              if (mounted) {
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('App Lock চালু হয়েছে (ON)!')),
                );
              }
            },
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
  }

  void _openAppLockSettings() async {
    final prefs = await SharedPreferences.getInstance();
    bool isEnabled = prefs.getBool('app_lock_enabled') ?? false;
    String savedPin = prefs.getString('app_lock_pin') ?? '';

    if (savedPin.isEmpty) {
      _setOrChangePinDialog(isChanging: false);
      return;
    }

    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('App Lock Settings', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const Divider(),
              SwitchListTile(
                activeColor: const Color(0xFFFE2C55),
                secondary: const Icon(Icons.lock_outline, color: Color(0xFFFE2C55)),
                title: const Text('App Lock (ON / OFF)', style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(isEnabled ? 'অ্যাপ লক চালু আছে' : 'অ্যাপ লক বন্ধ আছে'),
                value: isEnabled,
                onChanged: (val) async {
                  await prefs.setBool('app_lock_enabled', val);
                  setModalState(() => isEnabled = val);
                },
              ),
              ListTile(
                leading: const Icon(Icons.pin, color: Colors.blue),
                title: const Text('Change Number PIN', style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: const Text('৪ সংখ্যার লক পিন পরিবর্তন করুন'),
                onTap: () {
                  Navigator.pop(ctx);
                  _setOrChangePinDialog(isChanging: true);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openSettingsMenu() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Settings & Privacy', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.lock, color: Color(0xFFFE2C55)),
              title: const Text('App Lock', style: TextStyle(fontWeight: FontWeight.bold)),
              subtitle: const Text('৪ সংখ্যার PIN লক সেট, পরিবর্তন বা বন্ধ করুন'),
              onTap: () {
                Navigator.pop(context);
                _openAppLockSettings();
              },
            ),
            ListTile(
              leading: const Icon(Icons.lock_reset),
              title: const Text('Change Password'),
              onTap: () {
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Password reset option ready!')),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.logout, color: Colors.red),
              title: const Text('Log Out', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
              onTap: () async {
                Navigator.pop(context);
                await FirebaseAuth.instance.signOut();
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        title: const Text('Profile', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: const Icon(Icons.menu, color: Colors.black, size: 28),
            onPressed: _openSettingsMenu,
          ),
        ],
      ),
      body: StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance.collection('users').doc(currentUid).snapshots(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final data = snapshot.data!.data() as Map<String, dynamic>? ?? {};
          String name = data['name'] ?? 'TokChat User';
          String username = data['username'] ?? '@user';
          String bio = data['bio'] ?? 'Hey there! I am using TokChat.';
          List followers = data['followers'] ?? [];
          List following = data['following'] ?? [];

          return Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  const CircleAvatar(
                    radius: 48,
                    backgroundColor: Color(0xFFFE2C55),
                    child: Icon(Icons.person, size: 50, color: Colors.white),
                  ),
                  const SizedBox(height: 12),
                  Text(name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  Text(username, style: const TextStyle(color: Colors.grey, fontSize: 14)),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Column(
                        children: [
                          Text('${following.length}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                          const Text('Following', style: TextStyle(color: Colors.grey, fontSize: 13)),
                        ],
                      ),
                      const SizedBox(width: 32),
                      Column(
                        children: [
                          Text('${followers.length}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                          const Text('Followers', style: TextStyle(color: Colors.grey, fontSize: 13)),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(bio, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14)),
                  const SizedBox(height: 20),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Colors.black26),
                      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 10),
                    ),
                    onPressed: () => _editProfileDialog(name, bio),
                    child: const Text('Edit profile', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
