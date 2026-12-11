import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:video_player/video_player.dart';
import 'chat_room_screen.dart';
import 'profile_screen.dart';
import 'tiktok_home_screen.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'verified_badge.dart';
Route _instantRoute(Widget page) {
  return PageRouteBuilder(
    pageBuilder: (_, __, ___) => page,
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
  );
}

Future<String> uploadToCloudinary(File file, String fileName) async {
  final uri = Uri.parse('https://api.cloudinary.com/v1_1/kqhcb8rr/auto/upload');
  final boundary = '----TokChatBoundary${DateTime.now().millisecondsSinceEpoch}';
  final client = HttpClient();
  final request = await client.postUrl(uri);
  request.headers.set(HttpHeaders.contentTypeHeader, 'multipart/form-data; boundary=$boundary');

  final bytes = await file.readAsBytes();
  final header = '--$boundary\r\n'
      'Content-Disposition: form-data; name="upload_preset"\r\n\r\n'
      'tokchat\r\n'
      '--$boundary\r\n'
      'Content-Disposition: form-data; name="file"; filename="$fileName"\r\n'
      'Content-Type: application/octet-stream\r\n\r\n';
  final footer = '\r\n--$boundary--\r\n';

  request.add(utf8.encode(header));
  request.add(bytes);
  request.add(utf8.encode(footer));

  final response = await request.close();
  final respBody = await response.transform(utf8.decoder).join();
  final jsonMap = jsonDecode(respBody) as Map<String, dynamic>;

  if (response.statusCode == 200 && jsonMap['secure_url'] != null) {
    return jsonMap['secure_url'].toString();
  } else {
    throw Exception(jsonMap['error']?['message'] ?? 'Upload failed (${response.statusCode})');
  }
}

class MainHomeScreen extends StatefulWidget {
  const MainHomeScreen({super.key});

  @override
  State<MainHomeScreen> createState() => _MainHomeScreenState();
}

class _MainHomeScreenState extends State<MainHomeScreen> {
  int _selectedIndex = 0;

  final List<Widget> _pages = const [
    TikTokHomeScreen(),
    ChatInboxScreen(),
    ProfileScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bool isHomeTab = _selectedIndex == 0;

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
            isTikTokTabActive.value = (index == 0);
          }
        },
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home_filled), label: 'Home'),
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
  final Set<String> _notifiedMsgIds = {};
  bool _initialChatLoaded = false;

  Future<void> _showMessageNotification(String senderName, String msgText) async {
    const androidDetails = AndroidNotificationDetails(
      'tokchat_messages',
      'TokChat Messages',
      channelDescription: 'Incoming chat messages',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
    );
    await FlutterLocalNotificationsPlugin().show(
      DateTime.now().millisecondsSinceEpoch ~/ 1000,
      senderName,
      msgText,
      const NotificationDetails(android: androidDetails),
    );
  }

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
        : await _picker.pickImage(source: ImageSource.gallery, imageQuality: 75);
    if (picked == null) return;

    setState(() => isUploadingStory = true);
    try {
      final ext = isVideo ? 'mp4' : 'jpg';
      final url = await uploadToCloudinary(File(picked.path), 'story_${DateTime.now().millisecondsSinceEpoch}.$ext');

      await FirebaseFirestore.instance.collection('stories').doc(currentUid).set({
        'uid': currentUid,
        'userName': myName,
        'userPhoto': myPhoto,
        'type': isVideo ? 'video' : 'image',
        'mediaUrl': url,
        'text': '',
        'viewers': [],
        'createdAt': FieldValue.serverTimestamp(),
        'expiresAt': Timestamp.fromDate(DateTime.now().add(const Duration(hours: 24))),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Story posted! ✅')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Story upload failed: $e')));
      }
    } finally {
      if (mounted) setState(() => isUploadingStory = false);
    }
  }

  void _openTextStoryDialog(String myName, String myPhoto) {
    final TextEditingController storyCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Write Text Story'),
        content: TextField(
          controller: storyCtrl,
          maxLines: 3,
          autofocus: true,
          decoration: const InputDecoration(hintText: "Write something for 24h...", border: OutlineInputBorder()),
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
                'userPhoto': myPhoto,
                'type': 'text',
                'mediaUrl': '',
                'text': storyCtrl.text.trim(),
                'viewers': [],
                'createdAt': FieldValue.serverTimestamp(),
                'expiresAt': Timestamp.fromDate(DateTime.now().add(const Duration(hours: 24))),
              });
            },
            child: const Text('Post'),
          ),
        ],
      ),
    );
  }



  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('users').doc(currentUid).snapshots(),
      builder: (context, userSnap) {
        final userData = userSnap.data?.data() as Map<String, dynamic>? ?? {};
        final String myName = (userData['name'] ?? 'User').toString();
        final String myPhoto = (userData['photoUrl'] ?? '').toString();
        final List myFollowing = userData['following'] ?? [];
        final List myFollowers = userData['followers'] ?? [];
        final List starredChats = userData['starredChats'] ?? [];

        return Scaffold(
          appBar: AppBar(
            centerTitle: true,
        title: StreamBuilder<DocumentSnapshot>(
          stream: FirebaseFirestore.instance.collection('users').doc(currentUid).snapshots(),
          builder: (context, snap) {
            final uData = snap.data?.data() as Map<String, dynamic>? ?? {};
            final status = (uData['activeVisibility'] ?? 'Public').toString();
            final photo = (uData['photoUrl'] ?? '').toString();
            final isActive = status != 'No one';
            return GestureDetector(
              onTap: () => _openActiveStatusSheet(status, photo),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: isDark ? Colors.grey.shade900 : Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: isActive ? const Color(0xFF00C853) : Colors.grey,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isActive ? 'Active ($status)' : 'Offline',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(Icons.keyboard_arrow_down, size: 16, color: isDark ? Colors.white70 : Colors.black54),
                  ],
                ),
              ),
            );
          },
        ),
            actions: [
              IconButton(
                icon: const Icon(Icons.search),
                onPressed: () {
                  Navigator.push(context, _instantRoute(const TikTokUserSearchPage()));
                },
              ),
            ],
          ),
          body: Column(
            children: [
              SizedBox(
                height: 115,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  children: [
                    GestureDetector(
                      onTap: () => _editWhisperDialog(
                        (userData['note'] ?? 'Whisper, whisper').toString(),
                      ),
                      onLongPress: () => _openCreateStoryOptions(myName, myPhoto),
                      child: Padding(
                        padding: const EdgeInsets.only(right: 16),
                        child: Column(
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                CircleAvatar(
                                  radius: 30,
                                  backgroundColor: const Color(0xFFFFF0F3),
                                  backgroundImage: myPhoto.isNotEmpty
                                      ? CachedNetworkImageProvider(myPhoto)
                                      : null,
                                  child: myPhoto.isEmpty
                                      ? const Icon(Icons.person, size: 32, color: Color(0xFFFE2C55))
                                      : null,
                                ),
                                Positioned(
                                  bottom: 0,
                                  right: 0,
                                  child: GestureDetector(
                                    onTap: () => _openCreateStoryOptions(myName, myPhoto),
                                    child: const CircleAvatar(
                                      radius: 11,
                                      backgroundColor: Color(0xFFFE2C55),
                                      child: Icon(Icons.add, size: 15, color: Colors.white),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            const Text('Your Story', style: TextStyle(fontSize: 12)),
                          ],
                        ),
                      ),
                    ),



  StreamBuilder<QuerySnapshot>(
                      stream: FirebaseFirestore.instance.collection('stories').snapshots(),
                      builder: (context, storySnap) {
                        if (!storySnap.hasData) return const SizedBox.shrink();
                        final now = DateTime.now();
                        final validStories = storySnap.data!.docs.where((doc) {
                          final s = doc.data() as Map<String, dynamic>;
                          final uid = s['uid'] ?? '';
                          if (uid != currentUid && !myFollowing.contains(uid)) return false;
                          final exp = s['expiresAt'] as Timestamp?;
                          if (exp != null && exp.toDate().isBefore(now)) return false;
                          return true;
                        }).toList();

                        return Row(
                          children: validStories.map((doc) {
                            final s = doc.data() as Map<String, dynamic>;
                            final uName = s['userName'] ?? 'User';
                            final uPhoto = s['userPhoto'] ?? '';
                            return GestureDetector(
                              onTap: () {
                                Navigator.push(
                                  context,
                                  _instantRoute(TikTokStoryViewerPage(storyDocId: doc.id, storyData: s)),
                                );
                              },
                              child: Padding(
                                padding: const EdgeInsets.only(right: 16),
                                child: Column(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(2.5),
                                      decoration: const BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: LinearGradient(colors: [Color(0xFFFE2C55), Color(0xFF25F4EE)]),
                                      ),
                                      child: CircleAvatar(
                                        radius: 28,
                                        backgroundColor: isDark ? Colors.black : Colors.white,
                                        backgroundImage: uPhoto.isNotEmpty ? CachedNetworkImageProvider(uPhoto) : null,
                                        child: uPhoto.isEmpty ? const Icon(Icons.person) : null,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    SizedBox(
                                      width: 64,
                                      child: Text(
                                        s['uid'] == currentUid ? 'Your Story' : uName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }).toList(),
                        );
                      },
                    ),
                  ],
                ),
              ),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Row(
                  children: ['Main', 'Requests'].map((tab) {
                    bool isSelected = selectedTab == tab;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: GestureDetector(
                        onTap: () => setState(() => selectedTab = tab),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? (isDark ? Colors.white24 : Colors.grey.shade300)
                                : (isDark ? Colors.white10 : Colors.grey.shade100),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            tab,
                            style: TextStyle(
                              fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),

              if (myFollowers.isNotEmpty)
                ListTile(
                  leading: const CircleAvatar(
                    radius: 24,
                    backgroundColor: Color(0xFF00B4D8),
                    child: Icon(Icons.people, color: Colors.white),
                  ),
                  title: const Text('New followers', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  subtitle: Text('${myFollowers.length} people followed you', style: const TextStyle(color: Colors.grey, fontSize: 13)),
                  trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                  onTap: () {
                    Navigator.push(context, _instantRoute(const TikTokUserSearchPage(showFollowersOnly: true)));
                  },
                ),
  Expanded(
                child: StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('chats')
                      .where('participants', arrayContains: currentUid)
                      .snapshots(),
                  builder: (context, chatSnap) {
                    if (!chatSnap.hasData) {
                      return const Center(child: CircularProgressIndicator(color: Color(0xFFFE2C55)));
                    }

                    final List mutedChats = userData['mutedChats'] ?? [];
            final List archivedChats = userData['archivedChats'] ?? [];
            final List blockedUsers = userData['blockedUsers'] ?? [];
            final List pinnedChats = userData['pinnedChats'] ?? [];
            final String dmPrivacy = (userData['directMessages'] ?? 'Everyone').toString();          if (!_initialChatLoaded) {
              for (var doc in chatSnap.data!.docs) {
                final d = doc.data() as Map<String, dynamic>;
                _notifiedMsgIds.add('${doc.id}_${d['lastMessageTime']}');
              }
              _initialChatLoaded = true;
            } else {
              for (var doc in chatSnap.data!.docs) {
                final d = doc.data() as Map<String, dynamic>;
                final key = '${doc.id}_${d['lastMessageTime']}';
                final senderId = (d['lastSenderId'] ?? '').toString();
                if (!_notifiedMsgIds.contains(key) &&
                    senderId.isNotEmpty &&
                    senderId != currentUid &&
                    !mutedChats.contains(doc.id) &&
                    !blockedUsers.contains(senderId)) {
                  _notifiedMsgIds.add(key);
                  _showMessageNotification('New Message', (d['lastMessage'] ?? 'Sent a message').toString());
                }
              }
            }

            final allChats = chatSnap.data!.docs.where((doc) {
              final cData = doc.data() as Map<String, dynamic>;
              final List parts = cData['participants'] ?? [];
              final String peerId = parts.firstWhere((id) => id != currentUid, orElse: () => '');
              if (peerId.isEmpty || blockedUsers.contains(peerId)) return false;
              if (archivedChats.contains(doc.id)) return false;

              final bool isFollowingPeer = myFollowing.contains(peerId);
              final bool sentByMe = cData['lastSenderId'] == currentUid;
              final bool isRequest = dmPrivacy != 'Everyone' && !isFollowingPeer && !sentByMe;

              if (selectedTab == 'Requests') return isRequest;
              return !isRequest;
            }).toList();

            allChats.sort((a, b) {
              final aPinned = pinnedChats.contains(a.id) ? 0 : 1;
              final bPinned = pinnedChats.contains(b.id) ? 0 : 1;
              return aPinned.compareTo(bPinned);
            });

                    if (allChats.isEmpty) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.chat_bubble_outline, size: 52, color: Colors.grey),
                              const SizedBox(height: 12),
                              Text(
                                selectedTab == 'Main'
                                    ? 'ইনবক্স এখনো ফাঁকা!'
                                    : 'No chats in $selectedTab',
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.grey),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'উপরে ডানপাশের Search (🔍) আইকনে গিয়ে @username লিখে বন্ধুদের খুঁজে Follow ও Message দিন।',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 13, color: Colors.grey),
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    return RefreshIndicator(
              color: const Color(0xFFFE2C55),
              onRefresh: () async => setState(() {}),
              child: ListView.builder(
                      itemCount: allChats.length,
                      itemBuilder: (context, index) {
                        final chatDoc = allChats[index];
                        final cData = chatDoc.data() as Map<String, dynamic>;
                        final List parts = cData['participants'] ?? [];
                        final String peerId = parts.firstWhere((id) => id != currentUid);
                        final String lastMsg = cData['lastMessage'] ?? 'Say hi!';
                        final bool isUnread = cData['unreadBy_$currentUid'] == true;
                        final bool isStarred = starredChats.contains(chatDoc.id);

                        return FutureBuilder<DocumentSnapshot>(
                          future: FirebaseFirestore.instance.collection('users').doc(peerId).get(),
                          builder: (context, uSnap) {
                            final uData = uSnap.data?.data() as Map<String, dynamic>? ?? {};
                            final peerName = uData['name'] ?? 'TokChat User';
                            final peerPhoto = uData['photoUrl'] ?? '';
                            final bool peerActive = (uData['isActive'] ?? false) && (uData['activeVisibility'] != 'No one');

                            return ListTile(
                              leading: Stack(
                                children: [
                                  CircleAvatar(
                                    radius: 26,
                                    backgroundColor: const Color(0xFFFFF0F3),
                                    backgroundImage: peerPhoto.isNotEmpty ? CachedNetworkImageProvider(peerPhoto) : null,
                                    child: peerPhoto.isEmpty ? const Icon(Icons.person, color: Color(0xFFFE2C55)) : null,
                                  ),
                                  if (peerActive)
                                    Positioned(
                                      bottom: 1,
                                      right: 1,
                                      child: Container(
                                        width: 13,
                                        height: 13,
                                        decoration: BoxDecoration(
                                          color: Colors.green,
                                          shape: BoxShape.circle,
                                          border: Border.all(color: Colors.white, width: 2),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              title: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      peerName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                    ),
                                  ),
                                  VerifiedBadge(badgeType: uData['badgeType'], size: 16),
                                  if (isStarred)
                                    const Padding(
                                      padding: EdgeInsets.only(left: 4),
                                      child: Icon(Icons.star, size: 15, color: Colors.amber),
                                    ),
                                ],
                              ),
                              subtitle: Text(
                                lastMsg,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isUnread ? (isDark ? Colors.white : Colors.black) : Colors.grey,
                                  fontWeight: isUnread ? FontWeight.bold : FontWeight.normal,
                                  fontSize: 13,
                                ),
                              ),
                              trailing: isUnread
                                  ? const CircleAvatar(radius: 5, backgroundColor: Color(0xFFFE2C55))
                                  : null,
                              onLongPress: () {
                final List mutedChats = userData['mutedChats'] ?? [];
                final List archivedChats = userData['archivedChats'] ?? [];
                final List pinnedChats = userData['pinnedChats'] ?? [];
                final isMuted = mutedChats.contains(chatDoc.id);
                final isPinned = pinnedChats.contains(chatDoc.id);
                final userRef = FirebaseFirestore.instance.collection('users').doc(currentUid);

                showModalBottomSheet(
                  context: context,
                  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
                  builder: (ctx) => SafeArea(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ListTile(
                          leading: const Icon(Icons.archive_outlined),
                          title: const Text('Archive'),
                          onTap: () async {
                            Navigator.pop(ctx);
                            await userRef.update({'archivedChats': FieldValue.arrayUnion([chatDoc.id])});
                          },
                        ),
                        ListTile(
                          leading: Icon(isPinned ? Icons.push_pin : Icons.push_pin_outlined),
                          title: Text(isPinned ? 'Unpin' : 'Pin'),
                          onTap: () async {
                            Navigator.pop(ctx);
                            await userRef.update({
                              'pinnedChats': isPinned ? FieldValue.arrayRemove([chatDoc.id]) : FieldValue.arrayUnion([chatDoc.id])
                            });
                          },
                        ),
                        ListTile(
                          leading: Icon(isMuted ? Icons.notifications_active_outlined : Icons.notifications_off_outlined),
                          title: Text(isMuted ? 'Unmute' : 'Mute'),
                          onTap: () async {
                            Navigator.pop(ctx);
                            await userRef.update({
                              'mutedChats': isMuted ? FieldValue.arrayRemove([chatDoc.id]) : FieldValue.arrayUnion([chatDoc.id])
                            });
                          },
                        ),
                        ListTile(
                          leading: Icon(isStarred ? Icons.star : Icons.star_border, color: Colors.amber),
                          title: Text(isStarred ? 'Unstar' : 'Star'),
                          onTap: () async {
                            Navigator.pop(ctx);
                            await userRef.update({
                              'starredChats': isStarred ? FieldValue.arrayRemove([chatDoc.id]) : FieldValue.arrayUnion([chatDoc.id])
                            });
                          },
                        ),
                        ListTile(
                          leading: const Icon(Icons.delete_outline, color: Colors.red),
                          title: const Text('Delete', style: TextStyle(color: Colors.red)),
                          onTap: () async {
                            Navigator.pop(ctx);
                            await FirebaseFirestore.instance.collection('chats').doc(chatDoc.id).delete();
                          },
                        ),
                        ListTile(
                          leading: const Icon(Icons.block, color: Colors.red),
                          title: const Text('Block', style: TextStyle(color: Colors.red)),
                          onTap: () async {
                            Navigator.pop(ctx);
                            await userRef.update({'blockedUsers': FieldValue.arrayUnion([peerId])});
                          },
                        ),
                      ],
                    ),
                  ),
                );
              },
                              onTap: () async {
                                await FirebaseFirestore.instance
                                    .collection('chats')
                                    .doc(chatDoc.id)
                                    .update({'unreadBy_$currentUid': false});
                                if (context.mounted) {
                                  Navigator.push(
                                    context,
                                    _instantRoute(ChatRoomScreen(receiverUid: peerId, receiverName: peerName)),
                                  );
                                }
                              },
                            );
                          },
                        );
                      },
                    ),
                   );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
    }
    
class TikTokUserSearchPage extends StatefulWidget {
  final bool showFollowersOnly;
  const TikTokUserSearchPage({super.key, this.showFollowersOnly = false});

  @override
  State<TikTokUserSearchPage> createState() => _TikTokUserSearchPageState();
}

class _TikTokUserSearchPageState extends State<TikTokUserSearchPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  final String currentUid = FirebaseAuth.instance.currentUser!.uid;

  Future<void> _toggleFollow(String targetUid, bool isFollowing) async {
    final myRef = FirebaseFirestore.instance.collection('users').doc(currentUid);
    final targetRef = FirebaseFirestore.instance.collection('users').doc(targetUid);
    if (isFollowing) {
      await myRef.update({'following': FieldValue.arrayRemove([targetUid])});
      await targetRef.update({'followers': FieldValue.arrayRemove([currentUid])});
    } else {
      await myRef.update({'following': FieldValue.arrayUnion([targetUid])});
      await targetRef.update({'followers': FieldValue.arrayUnion([currentUid])});
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: widget.showFollowersOnly
            ? const Text('New followers', style: TextStyle(fontWeight: FontWeight.bold))
            : TextField(
                controller: _searchCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Search username (যেমন: @sabbir07)...',
                  border: InputBorder.none,
                ),
                onChanged: (_) => setState(() {}),
              ),
      ),
      body: StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance.collection('users').doc(currentUid).snapshots(),
        builder: (context, mySnap) {
          final myData = mySnap.data?.data() as Map<String, dynamic>? ?? {};
          final List myFollowing = myData['following'] ?? [];
          final List myFollowers = myData['followers'] ?? [];

          final query = _searchCtrl.text.trim().toLowerCase();
          if (!widget.showFollowersOnly && query.isEmpty) {
            return const Center(
              child: Text(
                'কারো আইডি খুঁজতে উপরে তার @username লিখুন',
                style: TextStyle(color: Colors.grey, fontSize: 14),
              ),
            );
          }

          return StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance.collection('users').snapshots(),
            builder: (context, snap) {
              if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: Color(0xFFFE2C55)));

              final results = snap.data!.docs.where((doc) {
                if (doc.id == currentUid) return false;
                if (widget.showFollowersOnly) {
                  return myFollowers.contains(doc.id);
                }
                final d = doc.data() as Map<String, dynamic>;
                final uName = (d['username'] ?? '').toString().toLowerCase();
                final name = (d['name'] ?? '').toString().toLowerCase();
                return uName.contains(query) || name.contains(query);
              }).toList();

              if (results.isEmpty) {
                return const Center(child: Text('কোনো আইডি পাওয়া যায়নি', style: TextStyle(color: Colors.grey)));
              }

              return ListView.builder(
                itemCount: results.length,
                itemBuilder: (context, index) {
                  final uDoc = results[index];
                  final uData = uDoc.data() as Map<String, dynamic>;
                  final targetUid = uDoc.id;
                  final name = uData['name'] ?? 'User';
                  final username = uData['username'] ?? '@user';
                  final photo = uData['photoUrl'] ?? '';
                  final bool isFollowing = myFollowing.contains(targetUid);

                  return ListTile(
                    leading: CircleAvatar(
                      radius: 25,
                      backgroundColor: const Color(0xFFFFF0F3),
                      backgroundImage: photo.isNotEmpty ? CachedNetworkImageProvider(photo) : null,
                      child: photo.isEmpty ? const Icon(Icons.person, color: Color(0xFFFE2C55)) : null,
                    ),
                    title: Row(children: [Flexible(child: Text(name, style: const TextStyle(fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis)), VerifiedBadge(badgeType: uData['badgeType'], size: 16)]),
                    subtitle: Text(username, style: const TextStyle(color: Colors.grey, fontSize: 13)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isFollowing ? Colors.grey.shade200 : const Color(0xFFFE2C55),
                            foregroundColor: isFollowing ? Colors.black : Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                          ),
                          onPressed: () => _toggleFollow(targetUid, isFollowing),
                          child: Text(
                          isFollowing ? 'Following' : (myFollowers.contains(targetUid) ? 'Follow back' : 'Follow'),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                        ),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)),
                          onPressed: () {
                            Navigator.push(
                              context,
                              _instantRoute(ChatRoomScreen(receiverUid: targetUid, receiverName: name)),
                            );
                          },
                          child: const Text('Message', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

class TikTokStoryViewerPage extends StatefulWidget {
  final String storyDocId;
  final Map<String, dynamic> storyData;
  const TikTokStoryViewerPage({super.key, required this.storyDocId, required this.storyData});

  @override
  State<TikTokStoryViewerPage> createState() => _TikTokStoryViewerPageState();
}

class _TikTokStoryViewerPageState extends State<TikTokStoryViewerPage> {
  final String currentUid = FirebaseAuth.instance.currentUser!.uid;
  VideoPlayerController? _videoCtrl;

  @override
  void initState() {
    super.initState();
    _recordView();
    if (widget.storyData['type'] == 'video' && (widget.storyData['mediaUrl'] ?? '').isNotEmpty) {
      _videoCtrl = VideoPlayerController.networkUrl(Uri.parse(widget.storyData['mediaUrl']))
        ..initialize().then((_) {
          if (mounted) {
            setState(() {});
            _videoCtrl!.play();
            _videoCtrl!.setLooping(true);
          }
        });
    }
  }

  Future<void> _recordView() async {
    if (widget.storyData['uid'] == currentUid) return;
    final myDoc = await FirebaseFirestore.instance.collection('users').doc(currentUid).get();
    final showViews = myDoc.data()?['profileViewers'] ?? true;
    if (showViews) {
      await FirebaseFirestore.instance.collection('stories').doc(widget.storyDocId).update({
        'viewers': FieldValue.arrayUnion([currentUid]),
      });
    }
  }

  @override
  void dispose() {
    _videoCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final type = widget.storyData['type'] ?? 'text';
    final mediaUrl = widget.storyData['mediaUrl'] ?? '';
    final text = widget.storyData['text'] ?? '';
    final userName = widget.storyData['userName'] ?? 'User';
    final bool isMyStory = widget.storyData['uid'] == currentUid;
    final List viewers = widget.storyData['viewers'] ?? [];

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(userName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        actions: [
          if (isMyStory)
            IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
              onPressed: () async {
                await FirebaseFirestore.instance.collection('stories').doc(widget.storyDocId).delete();
                if (context.mounted) Navigator.pop(context);
              },
            ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: type == 'image' && mediaUrl.isNotEmpty
                ? CachedNetworkImage(imageUrl: mediaUrl, fit: BoxFit.contain)
                : type == 'video' && mediaUrl.isNotEmpty
                    ? (_videoCtrl != null && _videoCtrl!.value.isInitialized
                        ? AspectRatio(aspectRatio: _videoCtrl!.value.aspectRatio, child: VideoPlayer(_videoCtrl!))
                        : const CircularProgressIndicator(color: Colors.white))
                    : Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          text,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold),
                        ),
                      ),
          ),
          if (isMyStory)
            Positioned(
              bottom: 24,
              left: 20,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(20)),
                child: Row(
                  children: [
                    const Icon(Icons.visibility, color: Colors.white, size: 18),
                    const SizedBox(width: 6),
                    Text('${viewers.length} Views', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
class UserPublicProfilePage extends StatefulWidget {
  final String targetUid;
  const UserPublicProfilePage({Key? key, required this.targetUid}) : super(key: key);

  @override
  State<UserPublicProfilePage> createState() => _UserPublicProfilePageState();
}

class _UserPublicProfilePageState extends State<UserPublicProfilePage> {
  final String currentUid = FirebaseAuth.instance.currentUser!.uid;

  @override
  void initState() {
    super.initState();
    _recordProfileView();
  }

  Future<void> _recordProfileView() async {
    if (widget.targetUid == currentUid) return;
    try {
      await FirebaseFirestore.instance.collection('users').doc(widget.targetUid).update({
        'profileViewers': FieldValue.arrayUnion([currentUid]),
      });
    } catch (_) {}
  }

  Future<void> _toggleFollow(bool isFollowing) async {
    final myRef = FirebaseFirestore.instance.collection('users').doc(currentUid);
    final targetRef = FirebaseFirestore.instance.collection('users').doc(widget.targetUid);
    if (isFollowing) {
      await myRef.update({'following': FieldValue.arrayRemove([widget.targetUid])});
      await targetRef.update({'followers': FieldValue.arrayRemove([currentUid])});
    } else {
      await myRef.update({'following': FieldValue.arrayUnion([widget.targetUid])});
      await targetRef.update({'followers': FieldValue.arrayUnion([currentUid])});
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('users').doc(widget.targetUid).snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Scaffold(body: Center(child: CircularProgressIndicator(color: Color(0xFFFE2C55))));
        }
        final data = snap.data!.data() as Map<String, dynamic>? ?? {};
        final name = (data['name'] ?? 'TokChat User').toString();
        final username = (data['username'] ?? '@user').toString();
        final bio = (data['bio'] ?? '').toString();
        final photoUrl = (data['photoUrl'] ?? '').toString();
        final coverUrl = (data['coverUrl'] ?? '').toString();
        final List followers = data['followers'] ?? [];
        final List following = data['following'] ?? [];
        final bool isFollowing = followers.contains(currentUid);

        return Scaffold(
          backgroundColor: isDark ? const Color(0xFF121212) : Colors.white,
          appBar: AppBar(title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold))),
          body: SingleChildScrollView(
            child: Column(
              children: [
                Container(
                  height: 150,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: isDark ? Colors.grey.shade900 : Colors.grey.shade300,
                    image: coverUrl.isNotEmpty
                        ? DecorationImage(image: CachedNetworkImageProvider(coverUrl), fit: BoxFit.cover)
                        : null,
                  ),
                ),
                Transform.translate(
                  offset: const Offset(0, -42),
                  child: Column(
                    children: [
                      CircleAvatar(
                        radius: 46,
                        backgroundColor: const Color(0xFFFE2C55),
                        backgroundImage: photoUrl.isNotEmpty ? CachedNetworkImageProvider(photoUrl) : null,
                        child: photoUrl.isEmpty ? const Icon(Icons.person, size: 48, color: Colors.white) : null,
                      ),
                      const SizedBox(height: 10),
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [Text(name, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold)), VerifiedBadge(badgeType: data['badgeType'], size: 20)]),
                      const SizedBox(height: 4),
                      Text(username, style: const TextStyle(color: Colors.grey, fontSize: 14)),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Column(
                            children: [
                              Text('${following.length}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
                              const Text('Following', style: TextStyle(color: Colors.grey, fontSize: 12)),
                            ],
                          ),
                          Container(height: 24, width: 1, color: Colors.grey.shade400, margin: const EdgeInsets.symmetric(horizontal: 24)),
                          Column(
                            children: [
                              Text('${followers.length}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
                              const Text('Followers', style: TextStyle(color: Colors.grey, fontSize: 12)),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      if (widget.targetUid != currentUid)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: isFollowing ? Colors.grey.shade300 : const Color(0xFFFE2C55),
                                foregroundColor: isFollowing ? Colors.black : Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 11),
                              ),
                              onPressed: () => _toggleFollow(isFollowing),
                              child: Text(isFollowing ? 'Following' : 'Follow', style: const TextStyle(fontWeight: FontWeight.bold)),
                            ),
                            const SizedBox(width: 10),
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 11)),
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Message', style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                          ],
                        ),
                      if (bio.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Text(bio, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14)),
                        ),
                      ],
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
