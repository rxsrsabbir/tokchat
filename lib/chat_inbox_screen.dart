import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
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
    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: _pages,
      ),
      bottomNavigationBar: BottomNavigationBar(
        backgroundColor: Colors.white,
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
  bool isSearching = false;
  bool myActiveStatus = true;
  String myNoteText = "What's good?";
  final TextEditingController _searchController = TextEditingController();
  final String currentUid = FirebaseAuth.instance.currentUser!.uid;
  final ImagePicker _picker = ImagePicker();

  void _editNoteDialog() {
    final noteCtrl = TextEditingController(text: myNoteText == "What's good?" ? "" : myNoteText);
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Update Note (24h)'),
        content: TextField(
          controller: noteCtrl,
          maxLength: 35,
          autofocus: true,
          decoration: const InputDecoration(hintText: "Write what's on your mind..."),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFE2C55), foregroundColor: Colors.white),
            onPressed: () async {
              String val = noteCtrl.text.trim().isEmpty ? "What's good?" : noteCtrl.text.trim();
              setState(() => myNoteText = val);
              Navigator.pop(context);
              await FirebaseFirestore.instance.collection('users').doc(currentUid).update({'note': val});
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _openCreateStoryOptions(String myName) {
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
              leading: const CircleAvatar(backgroundColor: Color(0xFFFFF0F3), child: Icon(Icons.photo, color: Color(0xFFFE2C55))),
              title: const Text('Photo from Gallery', style: TextStyle(fontWeight: FontWeight.w600)),
              onTap: () async {
                Navigator.pop(context);
                final XFile? image = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 75);
                if (image != null) {
                  await FirebaseFirestore.instance.collection('stories').doc(currentUid).set({
                    'uid': currentUid,
                    'userName': myName,
                    'type': 'image',
                    'text': '📷 Photo Story',
                    'createdAt': FieldValue.serverTimestamp(),
                  });
                }
              },
            ),
            ListTile(
              leading: const CircleAvatar(backgroundColor: Color(0xFFE0F7FA), child: Icon(Icons.videocam, color: Color(0xFF00B4D8))),
              title: const Text('Video from Gallery (Max 1 Min)', style: TextStyle(fontWeight: FontWeight.w600)),
              onTap: () async {
                Navigator.pop(context);
                final XFile? video = await _picker.pickVideo(
                  source: ImageSource.gallery,
                  maxDuration: const Duration(minutes: 1),
                );
                if (video != null) {
                  await FirebaseFirestore.instance.collection('stories').doc(currentUid).set({
                    'uid': currentUid,
                    'userName': myName,
                    'type': 'video',
                    'text': '🎬 Video Story (Max 1m)',
                    'createdAt': FieldValue.serverTimestamp(),
                  });
                }
              },
            ),
            ListTile(
              leading: const CircleAvatar(backgroundColor: Color(0xFFE8F5E9), child: Icon(Icons.text_fields, color: Colors.green)),
              title: const Text('Text Story', style: TextStyle(fontWeight: FontWeight.w600)),
              onTap: () {
                Navigator.pop(context);
                _openTextStoryDialog(myName);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _openTextStoryDialog(String myName) {
    final TextEditingController storyCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Write Text Story'),
        content: TextField(
          controller: storyCtrl,
          maxLines: 3,
          autofocus: true,
          decoration: const InputDecoration(hintText: "What's good? Write your story...", border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFE2C55), foregroundColor: Colors.white),
            onPressed: () async {
              if (storyCtrl.text.trim().isEmpty) return;
              Navigator.pop(context);
              await FirebaseFirestore.instance.collection('stories').doc(currentUid).set({
                'uid': currentUid,
                'userName': myName,
                'type': 'text',
                'text': storyCtrl.text.trim(),
                'createdAt': FieldValue.serverTimestamp(),
              });
            },
            child: const Text('Post'),
          ),
        ],
      ),
    );
  }

  void _viewStory(String userName, String storyText) {
    Navigator.push(
      context,
      _instantRoute(
        Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Row(
              children: [
                const CircleAvatar(radius: 16, backgroundColor: Color(0xFFFE2C55), child: Icon(Icons.person, size: 18, color: Colors.white)),
                const SizedBox(width: 10),
                Text(userName, style: const TextStyle(fontSize: 16)),
              ],
            ),
          ),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Text(storyText, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
            ),
          ),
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
        title: isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                decoration: const InputDecoration(hintText: 'Search username (e.g. @shakib07)...', border: InputBorder.none),
                onChanged: (_) => setState(() {}),
              )
            : GestureDetector(
                onTap: () async {
                  setState(() => myActiveStatus = !myActiveStatus);
                  await FirebaseFirestore.instance.collection('users').doc(currentUid).update({'isActive': myActiveStatus});
                },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Inbox', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 21)),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(12)),
                      child: Row(
                        children: [
                          Icon(Icons.circle, size: 10, color: myActiveStatus ? Colors.green : Colors.grey),
                          const Icon(Icons.arrow_drop_down, size: 16, color: Colors.black54),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
        actions: [
