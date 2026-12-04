import 'dart:io';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:video_player/video_player.dart';
import 'chat_room_screen.dart';
import 'profile_screen.dart';

Route _instantRoute(Widget page) {
  return PageRouteBuilder(
    pageBuilder: (_, __, ___) => page,
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
  );
}

class MainHomeScreen extends StatefulWidget {
  const MainHomeScreen({super.key});

  @override
  State<MainHomeScreen> createState() => _MainHomeScreenState();
}

class _MainHomeScreenState extends State<MainHomeScreen> {
  int _selectedIndex = 0;

  final List<Widget> _pages = const [
    ChatInboxScreen(),
    ProfileScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: _pages,
      ),
      bottomNavigationBar: BottomNavigationBar(
        backgroundColor: isDark ? const Color(0xFF121212) : Colors.white,
        currentIndex: _selectedIndex,
        selectedItemColor: const Color(0xFFFE2C55),
        unselectedItemColor: Colors.grey,
        type: BottomNavigationBarType.fixed,
        onTap: (index) {
          if (_selectedIndex != index) {
            setState(() => _selectedIndex = index);
          }
        },
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.chat_bubble), label: 'Chat'),
          BottomNavigationBarItem(icon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
    );
  }
}

class ChatInboxScreen extends StatefulWidget {
  const ChatInboxScreen({super.key});

  @override
  State<ChatInboxScreen> createState() => _ChatInboxScreenState();
}

class _ChatInboxScreenState extends State<ChatInboxScreen> {
  String selectedTab = 'Main';
  final String currentUid = FirebaseAuth.instance.currentUser!.uid;
  final ImagePicker _picker = ImagePicker();
  bool isUploadingStory = false;

  void _openActiveStatusSheet(String currentOption, String myPhoto) {
    String tempChoice = currentOption;
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: Alignment.topRight,
                child: IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
              ),
              Stack(
                children: [
                  CircleAvatar(
                    radius: 36,
                    backgroundColor: const Color(0xFFFFF0F3),
                    backgroundImage: myPhoto.isNotEmpty ? CachedNetworkImageProvider(myPhoto) : null,
                    child: myPhoto.isEmpty ? const Icon(Icons.person, size: 38, color: Color(0xFFFE2C55)) : null,
                  ),
                  if (tempChoice != 'No one')
                    Positioned(
                      bottom: 2,
                      right: 2,
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: Colors.green,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2.5),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              const Text(
                'Choose who can see when\nyou\'re active',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 18),
              _statusOptionTile(
                title: 'Public',
                subtitle: 'Anyone on TokChat can see your activity status.',
                value: 'Public',
                groupValue: tempChoice,
                onChanged: (val) async {
                  setModalState(() => tempChoice = val);
                  await FirebaseFirestore.instance.collection('users').doc(currentUid).update({
                    'activeVisibility': val,
                    'isActive': true,
                  });
                },
              ),
              _statusOptionTile(
                title: 'Friends',
                subtitle: 'Followers you follow back can see your activity status.',
                value: 'Friends',
                groupValue: tempChoice,
                onChanged: (val) async {
                  setModalState(() => tempChoice = val);
                  await FirebaseFirestore.instance.collection('users').doc(currentUid).update({
                    'activeVisibility': val,
                    'isActive': true,
                  });
                },
              ),
              _statusOptionTile(
                title: 'No one',
                subtitle: 'No one can see your activity status.',
                value: 'No one',
                groupValue: tempChoice,
                onChanged: (val) async {
                  setModalState(() => tempChoice = val);
                  await FirebaseFirestore.instance.collection('users').doc(currentUid).update({
                    'activeVisibility': val,
                    'isActive': false,
                  });
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusOptionTile({
    required String title,
    required String subtitle,
    required String value,
    required String groupValue,
    required Function(String) onChanged,
  }) {
    bool isSelected = value == groupValue;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
      subtitle: Text(subtitle, style: const TextStyle(color: Colors.grey, fontSize: 12)),
      trailing: Icon(
        isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
        color: isSelected ? const Color(0xFFFE2C55) : Colors.grey,
        size: 26,
      ),
      onTap: () => onChanged(value),
    );
  }

  void _editWhisperDialog(String currentNote) {
    final noteCtrl = TextEditingController(text: currentNote == "Whisper, whisper" ? "" : currentNote);
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Whisper Note (24h)'),
        content: TextField(
          controller: noteCtrl,
          maxLength: 35,
          autofocus: true,
          decoration: const InputDecoration(hintText: "Share a quick thought..."),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFE2C55), foregroundColor: Colors.white),
            onPressed: () async {
              String val = noteCtrl.text.trim().isEmpty ? "Whisper, whisper" : noteCtrl.text.trim();
              Navigator.pop(context);
              await FirebaseFirestore.instance.collection('users').doc(currentUid).update({'note': val});
            },
            child: const Text('Post'),
          ),
        ],
      ),
    );
  }

  void _openCreateStoryOptions(String myName, String myPhoto) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Create Story (24 Hours)', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const Divider(),
            ListTile(
              leading: const CircleAvatar(backgroundColor: Color(0xFFFFF0F3), child: Icon(Icons.photo_library, color: Color(0xFFFE2C55))),
              title: const Text('Photo from Gallery (গ্যালারি থেকে ছবি)', style: TextStyle(fontWeight: FontWeight.w600)),
              onTap: () {
                Navigator.pop(context);
                _uploadMediaStory(myName, myPhoto, isVideo: false);
              },
            ),
            ListTile(
              leading: const CircleAvatar(backgroundColor: Color(0xFFE0F7FA), child: Icon(Icons.videocam, color: Color(0xFF00B4D8))),
              title: const Text('Video from Gallery (গ্যালারি থেকে ভিডিও)', style: TextStyle(fontWeight: FontWeight.w600)),
              onTap: () {
                Navigator.pop(context);
                _uploadMediaStory(myName, myPhoto, isVideo: true);
              },
            ),
            ListTile(
              leading: const CircleAvatar(backgroundColor: Color(0xFFE8F5E9), child: Icon(Icons.text_fields, color: Colors.green)),
              title: const Text('Text Story (লেখা স্টোরি)', style: TextStyle(fontWeight: FontWeight.w600)),
              onTap: () {
                Navigator.pop(context);
                _openTextStoryDialog(myName, myPhoto);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _uploadMediaStory(String myName, String myPhoto, {required bool isVideo}) async {
    final XFile? picked = isVideo
        ? await _picker.pickVideo(source: ImageSource.gallery, maxDuration: const Duration(minutes: 1))
