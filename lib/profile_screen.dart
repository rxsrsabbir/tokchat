import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'main.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final String currentUid = FirebaseAuth.instance.currentUser!.uid;

  void _openEditProfilePage(Map<String, dynamic> data) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => TikTokEditProfilePage(userData: data)),
    );
  }

  void _openSettingsPage() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const TikTokSettingsPrivacyPage()),
    );
  }

  void _shareProfileLink(String username) {
    final link = 'https://tokchat.app';
    Clipboard.setData(ClipboardData(text: link));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Profile link copied: $link ✅'), duration: const Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('users').doc(currentUid).snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Scaffold(body: Center(child: CircularProgressIndicator(color: Color(0xFFFE2C55))));
        }
        final data = snapshot.data!.data() as Map<String, dynamic>? ?? {};
        String name = data['name'] ?? 'TokChat User';
        String username = data['username'] ?? '@user';
        String bio = data['bio'] ?? 'Hey there! I am using TokChat.';
        String photoUrl = data['photoUrl'] ?? '';
        String coverUrl = data['coverUrl'] ?? '';
        String note = data['note'] ?? 'Whisper, whisper';
        List followers = data['followers'] ?? [];
        List following = data['following'] ?? [];

        return Scaffold(
          appBar: AppBar(
            centerTitle: true,
            title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            actions: [
              IconButton(
                icon: const Icon(Icons.menu, size: 28),
                onPressed: _openSettingsPage,
              ),
            ],
          ),
          body: SingleChildScrollView(
            child: Column(
              children: [
                if (coverUrl.isNotEmpty)
                  SizedBox(
                    height: 130,
                    width: double.infinity,
                    child: CachedNetworkImage(imageUrl: coverUrl, fit: BoxFit.cover),
                  ),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          CircleAvatar(
                            radius: 48,
                            backgroundColor: const Color(0xFFFE2C55),
                            backgroundImage: photoUrl.isNotEmpty ? CachedNetworkImageProvider(photoUrl) : null,
                            child: photoUrl.isEmpty ? const Icon(Icons.person, size: 50, color: Colors.white) : null,
                          ),
                          Positioned(
                            top: -12,
                            right: -28,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF2A2A2A) : Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 5)],
                              ),
                              child: Text(
                                note,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      GestureDetector(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: username));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Username copied: $username'), duration: const Duration(seconds: 1)),
                          );
                        },
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(username, style: const TextStyle(color: Colors.grey, fontSize: 14)),
                            const SizedBox(width: 6),
                            const Icon(Icons.copy_rounded, size: 15, color: Colors.grey),
                          ],
                        ),
                      ),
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
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: isDark ? Colors.white24 : Colors.black26),
                              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            onPressed: () => _openEditProfilePage(data),
                            child: Text('Edit profile', style: TextStyle(color: isDark ? Colors.white : Colors.black, fontWeight: FontWeight.bold)),
                          ),
                          const SizedBox(width: 10),
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: isDark ? Colors.white24 : Colors.black26),
                              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            onPressed: () => _shareProfileLink(username),
                            child: Text('Share profile', style: TextStyle(color: isDark ? Colors.white : Colors.black, fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(bio, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// Settings & Privacy Page (Matching User's Screenshots without Red-Crossed Items)
class TikTokSettingsPrivacyPage extends StatefulWidget {
  const TikTokSettingsPrivacyPage({super.key});

  @override
  State<TikTokSettingsPrivacyPage> createState() => _TikTokSettingsPrivacyPageState();
}

class _TikTokSettingsPrivacyPageState extends State<TikTokSettingsPrivacyPage> {
  final String currentUid = FirebaseAuth.instance.currentUser!.uid;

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
