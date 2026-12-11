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
import 'chat_inbox_screen.dart';
import 'verified_badge.dart';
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
  void _openPenActionSheet(Map<String, dynamic> data, String username) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit profile'),
              onTap: () {
                Navigator.pop(ctx);
                _openEditProfilePage(data);
              },
            ),
            ListTile(
              leading: const Icon(Icons.share_outlined),
              title: const Text('Share profile'),
              onTap: () {
                Navigator.pop(ctx);
                _shareProfileLink(username);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _uploadProfileStory(Map<String, dynamic> userData) async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery, imageQuality: 75);
    if (picked == null) return;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Uploading story...')));
    try {
      final url = await uploadToCloudinary(
        File(picked.path),
        'story_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await FirebaseFirestore.instance.collection('stories').doc(currentUid).set({
        'uid': currentUid,
        'userName': userData['name'] ?? 'User',
        'userPhoto': userData['photoUrl'] ?? '',
        'mediaUrl': url,
        'type': 'image',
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
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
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
            backgroundColor: isDark ? const Color(0xFF121212) : Colors.white,
            body: RefreshIndicator(
              color: const Color(0xFFFE2C55),
              onRefresh: () async => setState(() {}),
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Stack(
                      children: [
                        Container(
                          height: 175,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: isDark ? Colors.grey.shade900 : Colors.grey.shade300,
                            image: coverUrl.isNotEmpty
                                ? DecorationImage(
                                    image: CachedNetworkImageProvider(coverUrl),
                                    fit: BoxFit.cover,
                                  )
                                : null,
                          ),
                        ),
                        SafeArea(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                GestureDetector(
                                  onTap: () => _openPenActionSheet(data, username),
                                  child: Container(
                                    width: 36,
                                    height: 36,
                                    decoration: const BoxDecoration(
                                      color: Colors.black45,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(Icons.edit, color: Colors.white, size: 18),
                                  ),
                                ),
                                Row(
                                  children: [
                                    GestureDetector(
                                      onTap: () {
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(builder: (_) => const ProfileViewsPage()),
                                        );
                                      },
                                      child: Container(
                                        width: 36,
                                        height: 36,
                                        decoration: const BoxDecoration(
                                          color: Colors.black45,
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(Icons.visibility_outlined, color: Colors.white, size: 19),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    GestureDetector(
                                      onTap: _openSettingsPage,
                                      child: Container(
                                        width: 36,
                                        height: 36,
                                        decoration: const BoxDecoration(
                                          color: Colors.black45,
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(Icons.menu, color: Colors.white, size: 22),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
Row(
                          children: [
                            Flexible(
                              child: Text(
                                name,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                              ),
                            ),
                            VerifiedBadge(badgeType: data['badgeType'], size: 20),
                          ],
                        ),
                                    const SizedBox(height: 4),
                                    GestureDetector(
                                      onTap: () {
                                        Clipboard.setData(ClipboardData(text: username));
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text('Username copied: $username'),
                                            duration: const Duration(seconds: 2),
                                          ),
                                        );
                                      },
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(username, style: const TextStyle(color: Colors.grey, fontSize: 13)),
                                          const SizedBox(width: 5),
                                          const Icon(Icons.copy_rounded, size: 14, color: Colors.grey),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    Row(
                                      children: [
                                        GestureDetector(
                                          onTap: () {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => FollowListPage(
                                                  userId: currentUid,
                                                  title: 'Following',
                                                  isFollowers: false,
                                                ),
                                              ),
                                            );
                                          },
                                          child: Row(
                                            children: [
                                              Text(
                                                '${following.length}',
                                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                              ),
                                              const SizedBox(width: 4),
                                              const Text('Following', style: TextStyle(color: Colors.grey, fontSize: 13)),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 18),
                                        GestureDetector(
                                          onTap: () {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => FollowListPage(
                                                  userId: currentUid,
                                                  title: 'Followers',
                                                  isFollowers: true,
                                                ),
                                              ),
                                            );
                                          },
                                          child: Row(
                                            children: [
                                              Text(
                                                '${followers.length}',
                                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                              ),
                                              const SizedBox(width: 4),
                                              const Text('Followers', style: TextStyle(color: Colors.grey, fontSize: 13)),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  CircleAvatar(
                                    radius: 44,
                                    backgroundColor: const Color(0xFFFE2C55),
                                    backgroundImage: photoUrl.isNotEmpty ? CachedNetworkImageProvider(photoUrl) : null,
                                    child: photoUrl.isEmpty
                                        ? const Icon(Icons.person, size: 46, color: Colors.white)
                                        : null,
                                  ),
                                  if (note.isNotEmpty)
                                    Positioned(
                                      top: -14,
                                      left: -10,
                                      right: -10,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                        decoration: BoxDecoration(
                                          color: isDark ? const Color(0xFF2A2A2A) : Colors.white,
                                          borderRadius: BorderRadius.circular(14),
                                          boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 6)],
                                        ),
                                        child: Text(
                                          note,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
                                        ),
                                      ),
                                    ),
                                  Positioned(
                                    bottom: 0,
                                    right: 0,
                                    child: GestureDetector(
                                      onTap: () => _uploadProfileStory(data),
                                      child: Container(
                                        width: 26,
                                        height: 26,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF20D5EC),
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: isDark ? const Color(0xFF121212) : Colors.white,
                                            width: 2.5,
                                          ),
                                        ),
                                        child: const Icon(Icons.add, color: Colors.white, size: 17),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          if (bio.isNotEmpty && bio != 'Owner') ...[
                            const SizedBox(height: 14),
                            Text(bio, style: const TextStyle(fontSize: 14)),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
  }
}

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
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('অবশ্যই ৪ সংখ্যার নম্বর দিন!')));
                return;
              }
              if (p1 != p2) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('দুটি PIN মিলছে না!')));
                return;
              }
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString('app_lock_pin', p1);
              await prefs.setBool('app_lock_enabled', true);
              if (mounted) {
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('App Lock চালু হয়েছে (ON)! ✅')));
              }
            },
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
  }
  void _changePasswordDialog() {
    final passCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Change Password'),
        content: TextField(
          controller: passCtrl,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'নতুন Password দিন (কমপক্ষে ৬ সংখ্যা)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFE2C55), foregroundColor: Colors.white),
            onPressed: () async {
              String newPass = passCtrl.text.trim();
              if (newPass.length < 6) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('কমপক্ষে ৬ সংখ্যার পাসওয়ার্ড দিন!')));
                return;
              }
              try {
                await FirebaseAuth.instance.currentUser?.updatePassword(newPass);
                if (mounted) {
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Password সফলভাবে পরিবর্তন হয়েছে! ✅')));
                }
              } catch (e) {
                if (mounted) {
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('আবার Log In করে চেষ্টা করুন: $e')));
                }
              }
            },
            child: const Text('Update'),
          ),
        ],
      ),
    );
  }

  void _openSecurityAndPermissions() async {
    final prefs = await SharedPreferences.getInstance();
    bool isEnabled = prefs.getBool('app_lock_enabled') ?? false;
    String savedPin = prefs.getString('app_lock_pin') ?? '';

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
              const Text('Security & permissions', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const Divider(),
              SwitchListTile(
                activeColor: const Color(0xFFFE2C55),
                secondary: const Icon(Icons.lock_outline, color: Color(0xFFFE2C55)),
                title: const Text('App Lock (4-Digit PIN)', style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(isEnabled ? 'অ্যাপ লক চালু আছে' : 'অ্যাপ লক বন্ধ আছে'),
                value: isEnabled,
                onChanged: (val) async {
                  if (val && savedPin.isEmpty) {
                    Navigator.pop(ctx);
                    _setOrChangePinDialog(isChanging: false);
                    return;
                  }
                  await prefs.setBool('app_lock_enabled', val);
                  setModalState(() => isEnabled = val);
                },
              ),
              ListTile(
                leading: const Icon(Icons.pin, color: Colors.blue),
                title: const Text('Change App Lock PIN', style: TextStyle(fontWeight: FontWeight.bold)),
                onTap: () {
                  Navigator.pop(ctx);
                  _setOrChangePinDialog(isChanging: savedPin.isNotEmpty);
                },
              ),
              ListTile(
                leading: const Icon(Icons.password, color: Colors.green),
                title: const Text('Change Account Password', style: TextStyle(fontWeight: FontWeight.bold)),
                onTap: () {
                  Navigator.pop(ctx);
                  _changePasswordDialog();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _selectOptionSheet({
    required String title,
    required List<String> options,
    required String currentVal,
    required String firestoreField,
  }) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const Divider(),
            ...options.map((opt) => ListTile(
                  title: Text(opt, style: const TextStyle(fontWeight: FontWeight.w600)),
                  trailing: Icon(
                    currentVal == opt ? Icons.radio_button_checked : Icons.radio_button_off,
                    color: currentVal == opt ? const Color(0xFFFE2C55) : Colors.grey,
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await FirebaseFirestore.instance.collection('users').doc(currentUid).update({firestoreField: opt});
                  },
                )),
          ],
        ),
      ),
    );
  }
  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('users').doc(currentUid).snapshots(),
      builder: (context, snap) {
        final data = snap.data?.data() as Map<String, dynamic>? ?? {};
        final String username = data['username'] ?? '@user';
        final bool isPrivate = data['isPrivate'] ?? false;
        final String directMessages = data['directMessages'] ?? 'Everyone';
        final bool displayProfileOnShare = data['displayProfileOnShare'] ?? true;
        final bool allowDownloads = data['allowDownloads'] ?? true;
        final String followingListVis = data['followingListVisibility'] ?? 'Everyone';
        final bool profileViewers = data['profileViewers'] ?? true;
        final String activeVis = data['activeVisibility'] ?? 'Public';
        final String language = data['language'] ?? 'English';

        return Scaffold(
          appBar: AppBar(
            centerTitle: true,
            title: const Text('Settings and privacy', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
          ),
          body: ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              _sectionHeader('Account'),
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: const Text('Account'),
                subtitle: Text(username, style: const TextStyle(color: Colors.grey, fontSize: 12)),
                trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                onTap: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Logged in as $username')),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.security_outlined),
                title: const Text('Security & permissions'),
                subtitle: const Text('App Lock PIN & Password', style: TextStyle(color: Colors.grey, fontSize: 12)),
                trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                onTap: _openSecurityAndPermissions,
              ),
              ListTile(
                leading: const Icon(Icons.share_outlined),
                title: const Text('Share profile'),
                trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: 'https://tokchat.app'));
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Profile link copied! ✅')));
                },
              ),

              const Divider(),
              _sectionHeader('Visibility'),
              SwitchListTile(
                activeColor: const Color(0xFF25F4EE),
                secondary: const Icon(Icons.lock_outline),
                title: const Text('Private account'),
                subtitle: const Text('With a private account, only users you approve can follow you.', style: TextStyle(fontSize: 12, color: Colors.grey)),
                value: isPrivate,
                onChanged: (val) async {
                  await FirebaseFirestore.instance.collection('users').doc(currentUid).update({'isPrivate': val});
                },
              ),
              ListTile(
                leading: const Icon(Icons.block_outlined),
                title: const Text('Blocked accounts'),
                trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                onTap: () {
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const TikTokBlockedAccountsPage()));
                },
              ),

              const Divider(),
              _sectionHeader('Interactions'),
              ListTile(
                leading: const Icon(Icons.send_outlined),
                title: const Text('Direct messages'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(directMessages, style: const TextStyle(color: Colors.grey)),
                    const Icon(Icons.chevron_right, color: Colors.grey),
                  ],
                ),
                onTap: () => _selectOptionSheet(
                  title: 'Direct messages',
                  options: ['Everyone', 'Friends', 'No one'],
                  currentVal: directMessages,
                  firestoreField: 'directMessages',
                ),
              ),
              SwitchListTile(
                activeColor: const Color(0xFF25F4EE),
                secondary: const Icon(Icons.link),
                title: const Text('Display profile when sharing links'),
                subtitle: const Text('Your profile may be shown when links you share are opened.', style: TextStyle(fontSize: 12, color: Colors.grey)),
                value: displayProfileOnShare,
                onChanged: (val) async {
                  await FirebaseFirestore.instance.collection('users').doc(currentUid).update({'displayProfileOnShare': val});
                },
              ),
              SwitchListTile(
                activeColor: const Color(0xFF25F4EE),
                secondary: const Icon(Icons.download_outlined),
                title: const Text('Downloads'),
                subtitle: const Text('Allow people to download shared photos and videos.', style: TextStyle(fontSize: 12, color: Colors.grey)),
                value: allowDownloads,
                onChanged: (val) async {
                  await FirebaseFirestore.instance.collection('users').doc(currentUid).update({'allowDownloads': val});
                },
              ),
              ListTile(
                leading: const Icon(Icons.people_outline),
                title: const Text('Following list'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(followingListVis, style: const TextStyle(color: Colors.grey)),
                    const Icon(Icons.chevron_right, color: Colors.grey),
                  ],
                ),
                onTap: () => _selectOptionSheet(
                  title: 'Who can see your following list',
                  options: ['Everyone', 'Only me'],
                  currentVal: followingListVis,
                  firestoreField: 'followingListVisibility',
                ),
              ),

              const Divider(),
              _sectionHeader('Content & Display'),
              SwitchListTile(
                activeColor: const Color(0xFF25F4EE),
                secondary: const Icon(Icons.visibility_outlined),
                title: const Text('Viewers'),
                subtitle: const Text('Show when you view stories and profiles.', style: TextStyle(fontSize: 12, color: Colors.grey)),
                value: profileViewers,
                onChanged: (val) async {
                  await FirebaseFirestore.instance.collection('users').doc(currentUid).update({'profileViewers': val});
                },
              ),
              ListTile(
                leading: const Icon(Icons.chat_bubble_outline),
                title: const Text('Inbox & Messaging'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(activeVis, style: const TextStyle(color: Colors.grey)),
                    const Icon(Icons.chevron_right, color: Colors.grey),
                  ],
                ),
                onTap: () => _selectOptionSheet(
                  title: 'Activity status',
                  options: ['Public', 'Friends', 'No one'],
                  currentVal: activeVis,
                  firestoreField: 'activeVisibility',
                ),
              ),
              ListTile(
                leading: const Icon(Icons.dark_mode_outlined),
                title: const Text('Display'),
                trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                onTap: () {
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const TikTokDisplaySettingsPage()));
                },
              ),
              ListTile(
                leading: const Icon(Icons.language),
                title: const Text('Language'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(language, style: const TextStyle(color: Colors.grey)),
                    const Icon(Icons.chevron_right, color: Colors.grey),
                  ],
                ),
                onTap: () => _selectOptionSheet(
                  title: 'App Language',
                  options: ['English', 'বাংলা'],
                  currentVal: language,
                  firestoreField: 'language',
                ),
              ),

              const Divider(),
              ListTile(
                leading: const Icon(Icons.logout, color: Colors.red),
                title: const Text('Log Out', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                onTap: () async {
                  await FirebaseFirestore.instance.collection('users').doc(currentUid).update({
                    'isOnline': false,
                    'lastSeen': FieldValue.serverTimestamp(),
                  });
                  await FirebaseAuth.instance.signOut();
                  if (context.mounted) Navigator.of(context).popUntil((route) => route.isFirst);
                },
              ),
              const SizedBox(height: 24),
            ],
          ),
        );
      },
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Text(title, style: const TextStyle(color: Colors.grey, fontSize: 13, fontWeight: FontWeight.bold)),
    );
  }
}
class TikTokEditProfilePage extends StatefulWidget {
  final Map<String, dynamic> userData;
  const TikTokEditProfilePage({Key? key, required this.userData}) : super(key: key);

  @override
  State<TikTokEditProfilePage> createState() => _TikTokEditProfilePageState();
}

class _TikTokEditProfilePageState extends State<TikTokEditProfilePage> {
  final String currentUid = FirebaseAuth.instance.currentUser!.uid;
  final ImagePicker _picker = ImagePicker();
  bool isUploading = false;

  late String name;
  late String username;
  late String bio;
  late String photoUrl;
  late String coverUrl;

  @override
  void initState() {
    super.initState();
    name = widget.userData['name'] ?? '';
    username = widget.userData['username'] ?? '';
    bio = widget.userData['bio'] ?? '';
    photoUrl = widget.userData['photoUrl'] ?? '';
    coverUrl = widget.userData['coverUrl'] ?? '';
  }

  Future<void> _pickAndUploadImage(bool isCover) async {
    final XFile? file = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 75);
    if (file == null) return;
    setState(() => isUploading = true);
    try {
      final downloadUrl = await uploadToCloudinary(
        File(file.path),
        '${isCover ? "cover" : "avatar"}_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await FirebaseFirestore.instance.collection('users').doc(currentUid).update({isCover ? 'coverUrl' : 'photoUrl': downloadUrl});
      setState(() {
        if (isCover) {
          coverUrl = downloadUrl;
        } else {
          photoUrl = downloadUrl;
        }
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Upload failed: $e')));
    } finally {
      if (mounted) setState(() => isUploading = false);
    }
  }

  void _editFieldDialog(String title, String initialVal, Function(String) onSave) {
    final ctrl = TextEditingController(text: initialVal);
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Edit $title'),
        content: TextField(
          controller: ctrl,
          maxLines: title == 'Bio' ? 3 : 1,
          autofocus: true,
          decoration: InputDecoration(hintText: 'Enter $title'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFE2C55), foregroundColor: Colors.white),
            onPressed: () {
              Navigator.pop(context);
              onSave(ctrl.text.trim());
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(centerTitle: true, title: const Text('Edit profile', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17))),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.symmetric(vertical: 16),
            children: [
              GestureDetector(
                onTap: () => _pickAndUploadImage(true),
                child: Column(
                  children: [
                    Container(
                      height: 110,
                      width: double.infinity,
                      margin: const EdgeInsets.symmetric(horizontal: 20),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade800,
                        borderRadius: BorderRadius.circular(12),
                        image: coverUrl.isNotEmpty ? DecorationImage(image: CachedNetworkImageProvider(coverUrl), fit: BoxFit.cover) : null,
                      ),
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: const BoxDecoration(color: Colors.black45, shape: BoxShape.circle),
                          child: const Icon(Icons.camera_alt_outlined, color: Colors.white, size: 24),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text('Change background', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                  ],
                ),
              ),const SizedBox(height: 22),
              GestureDetector(
                onTap: () => _pickAndUploadImage(false),
                child: Column(
                  children: [
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        CircleAvatar(
                          radius: 46,
                          backgroundColor: const Color(0xFFFE2C55),
                          backgroundImage: photoUrl.isNotEmpty ? CachedNetworkImageProvider(photoUrl) : null,
                          child: photoUrl.isEmpty ? const Icon(Icons.person, size: 48, color: Colors.white) : null,
                        ),
                        Container(
                          width: 92,
                          height: 92,
                          decoration: const BoxDecoration(color: Colors.black38, shape: BoxShape.circle),
                          child: const Icon(Icons.camera_alt_outlined, color: Colors.white, size: 28),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text('Change photo', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                child: Text('About you', style: TextStyle(color: Colors.grey, fontSize: 13, fontWeight: FontWeight.bold)),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                title: const Text('Name', style: TextStyle(fontWeight: FontWeight.w500)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(name, style: const TextStyle(color: Colors.grey, fontSize: 14)),
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right, color: Colors.grey),
                  ],
                ),
                onTap: () => _editFieldDialog('Name', name, (val) async {
                  if (val.isEmpty) return;
                  setState(() => name = val);
                  await FirebaseFirestore.instance.collection('users').doc(currentUid).update({'name': val});
                }),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                title: const Text('Username', style: TextStyle(fontWeight: FontWeight.w500)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(username, style: const TextStyle(color: Colors.grey, fontSize: 14)),
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right, color: Colors.grey),
                  ],
                ),
                onTap: () => _editFieldDialog('Username', username.replaceFirst('@', ''), (val) async {
                  if (val.isEmpty) return;
                  String clean = val.startsWith('@') ? val.toLowerCase() : '@${val.toLowerCase()}';
                  setState(() => username = clean);
                  await FirebaseFirestore.instance.collection('users').doc(currentUid).update({'username': clean});
                }),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 20, bottom: 8),
                child: GestureDetector(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: 'https://tokchat.app'));
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Copied: tokchat.app/$username'), duration: const Duration(seconds: 1)));
                  },
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text('tokchat.app/$username', style: const TextStyle(color: Colors.grey, fontSize: 12)),
                      const SizedBox(width: 6),
                      const Icon(Icons.copy_rounded, size: 15, color: Colors.grey),
                    ],
                  ),
                ),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                title: const Text('Bio', style: TextStyle(fontWeight: FontWeight.w500)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 150,
                      child: Text(bio, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: const TextStyle(color: Colors.grey, fontSize: 14)),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right, color: Colors.grey),
                  ],
                ),
                onTap: () => _editFieldDialog('Bio', bio, (val) async {
                  setState(() => bio = val);
                  await FirebaseFirestore.instance.collection('users').doc(currentUid).update({'bio': val});
                }),
              ),
            ],
          ),
          if (isUploading) Container(color: Colors.black45, child: const Center(child: CircularProgressIndicator(color: Color(0xFFFE2C55)))),
        ],
      ),
    );
  }
}
class TikTokDisplaySettingsPage extends StatefulWidget {
  const TikTokDisplaySettingsPage({Key? key}) : super(key: key);

  @override
  State<TikTokDisplaySettingsPage> createState() => _TikTokDisplaySettingsPageState();
}

class _TikTokDisplaySettingsPageState extends State<TikTokDisplaySettingsPage> {
  Future<void> _setTheme(ThemeMode mode, String key) async {
    appThemeNotifier.value = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('app_theme_mode', key);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final current = appThemeNotifier.value;
    bool useDevice = current == ThemeMode.system;

    return Scaffold(
      appBar: AppBar(centerTitle: true, title: const Text('Display', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18))),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Appearance', style: TextStyle(color: Colors.grey, fontSize: 13, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _themeOptionCard(label: 'Light', isDarkPreview: false, isSelected: current == ThemeMode.light, onTap: () => _setTheme(ThemeMode.light, 'light')),
                _themeOptionCard(label: 'Dark', isDarkPreview: true, isSelected: current == ThemeMode.dark, onTap: () => _setTheme(ThemeMode.dark, 'dark')),
              ],
            ),
            const SizedBox(height: 24),
            const Divider(),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              activeColor: const Color(0xFF25F4EE),
              title: const Text('Use device settings', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              subtitle: const Text('Match appearance to your device\'s Display & Brightness settings.', style: TextStyle(color: Colors.grey, fontSize: 13)),
              value: useDevice,
              onChanged: (val) => val ? _setTheme(ThemeMode.system, 'system') : _setTheme(ThemeMode.light, 'light'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _themeOptionCard({required String label, required bool isDarkPreview, required bool isSelected, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 110,
            height: 170,
            decoration: BoxDecoration(
              color: isDarkPreview ? const Color(0xFF1E1E1E) : Colors.grey.shade100,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: isSelected ? const Color(0xFFFE2C55) : Colors.grey.shade300, width: isSelected ? 2.5 : 1),
            ),
            child: Center(child: Icon(isDarkPreview ? Icons.nightlight_round : Icons.wb_sunny_rounded, size: 36, color: isDarkPreview ? Colors.white70 : Colors.orange)),
          ),
          const SizedBox(height: 10),
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
          const SizedBox(height: 6),
          Icon(isSelected ? Icons.check_circle : Icons.radio_button_unchecked, color: isSelected ? const Color(0xFFFE2C55) : Colors.grey, size: 24),
        ],
      ),
    );
  }
}

class TikTokBlockedAccountsPage extends StatelessWidget {
  const TikTokBlockedAccountsPage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final String currentUid = FirebaseAuth.instance.currentUser!.uid;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: const Text('Blocked accounts', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
      ),
      body: StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance.collection('users').doc(currentUid).snapshots(),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator(color: Color(0xFFFE2C55)));
          }
          final data = snap.data!.data() as Map<String, dynamic>? ?? {};
          final List blockedIds = data['blockedUsers'] ?? [];

          if (blockedIds.isEmpty) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.block_flipped, size: 54, color: Colors.grey),
                  SizedBox(height: 12),
                  Text('No blocked accounts', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.grey)),
                  SizedBox(height: 4),
                  Text('আপনি এখনো কাউকে ব্লক করেননি', style: TextStyle(fontSize: 13, color: Colors.grey)),
                ],
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: blockedIds.length,
            separatorBuilder: (_, __) => const Divider(height: 1, indent: 76),
            itemBuilder: (context, index) {
              final blockedUid = blockedIds[index].toString();
              return FutureBuilder<DocumentSnapshot>(
                future: FirebaseFirestore.instance.collection('users').doc(blockedUid).get(),
                builder: (context, uSnap) {
                  final uData = uSnap.data?.data() as Map<String, dynamic>? ?? {};
                  final bName = uData['name'] ?? 'TokChat User';
                  final bUsername = uData['username'] ?? '@user';
                  final bPhoto = uData['photoUrl'] ?? '';

                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                    leading: CircleAvatar(
                      radius: 24,
                      backgroundColor: const Color(0xFFFFF0F3),
                      backgroundImage: bPhoto.isNotEmpty ? CachedNetworkImageProvider(bPhoto) : null,
                      child: bPhoto.isEmpty ? const Icon(Icons.person, color: Color(0xFFFE2C55)) : null,
                    ),
                    title: Text(bName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    subtitle: Text(bUsername, style: const TextStyle(color: Colors.grey, fontSize: 13)),
                    trailing: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: isDark ? Colors.white24 : Colors.black26),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: () async {
                        await FirebaseFirestore.instance.collection('users').doc(currentUid).update({
                          'blockedUsers': FieldValue.arrayRemove([blockedUid]),
                        });
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Unblocked $bName'), duration: const Duration(seconds: 1)),
                          );
                        }
                      },
                      child: Text(
                        'Unblock',
                        style: TextStyle(
                          color: isDark ? Colors.white : Colors.black,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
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

      class ProfileViewsPage extends StatelessWidget {
  const ProfileViewsPage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final currentUid = FirebaseAuth.instance.currentUser!.uid;
    return Scaffold(
      appBar: AppBar(title: const Text('Profile views', style: TextStyle(fontWeight: FontWeight.bold))),
      body: StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance.collection('users').doc(currentUid).snapshots(),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final data = snap.data!.data() as Map<String, dynamic>? ?? {};
          final List viewers = data['profileViewers'] ?? [];
          if (viewers.isEmpty) {
            return const Center(child: Text('এখনো কেউ আপনার প্রোফাইল ভিউ করেনি।', style: TextStyle(color: Colors.grey)));
          }
          return ListView.builder(
            itemCount: viewers.length,
            itemBuilder: (context, i) {
              final vid = viewers[i].toString();
              return FutureBuilder<DocumentSnapshot>(
                future: FirebaseFirestore.instance.collection('users').doc(vid).get(),
                builder: (context, uSnap) {
                  final u = uSnap.data?.data() as Map<String, dynamic>? ?? {};
                  final name = (u['name'] ?? 'User').toString();
                  final photo = (u['photoUrl'] ?? '').toString();
                  return ListTile(
                    leading: CircleAvatar(
                      backgroundImage: photo.isNotEmpty ? CachedNetworkImageProvider(photo) : null,
                      child: photo.isEmpty ? const Icon(Icons.person) : null,
                    ),
                    title: Row(children: [Flexible(child: Text(name, style: const TextStyle(fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis)), VerifiedBadge(badgeType: u['badgeType'], size: 16)]),
                    subtitle: Text((u['username'] ?? '@user').toString()),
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

class FollowListPage extends StatelessWidget {
  final String userId;
  final String title;
  final bool isFollowers;

  const FollowListPage({Key? key, required this.userId, required this.title, required this.isFollowers}) : super(key: key);
  @override
  Widget build(BuildContext context) {
    final currentUid = FirebaseAuth.instance.currentUser!.uid;
    return Scaffold(
      appBar: AppBar(title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold))),
      body: StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance.collection('users').doc(userId).snapshots(),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final targetData = snap.data!.data() as Map<String, dynamic>? ?? {};
          final String privacy = (targetData['followingListVisibility'] ?? 'Everyone').toString();
          final List targetFollowers = targetData['followers'] ?? [];
          final List targetFollowing = targetData['following'] ?? [];

          if (!isFollowers && userId != currentUid) {
            if (privacy == 'Only me') {
              return const Center(child: Text('এই ইউজারের ফলোয়িং লিস্ট প্রাইভেট করা আছে।', style: TextStyle(color: Colors.grey)));
            }
            if (privacy == 'Friends' && !(targetFollowers.contains(currentUid) && targetFollowing.contains(currentUid))) {
              return const Center(child: Text('শুধুমাত্র ফ্রেন্ডরা ফলোয়িং লিস্ট দেখতে পারবে।', style: TextStyle(color: Colors.grey)));
            }
          }

          final List listIds = isFollowers ? targetFollowers : targetFollowing;
          if (listIds.isEmpty) {
            return Center(child: Text('কোনো $title নেই।', style: const TextStyle(color: Colors.grey)));
          }

          return StreamBuilder<DocumentSnapshot>(
            stream: FirebaseFirestore.instance.collection('users').doc(currentUid).snapshots(),
            builder: (context, mySnap) {
              final myData = mySnap.data?.data() as Map<String, dynamic>? ?? {};
              final List myFollowing = myData['following'] ?? [];
              final List myFollowers = myData['followers'] ?? [];

              return RefreshIndicator(
                color: const Color(0xFFFE2C55),
                onRefresh: () async {},
                child: ListView.builder(
                  itemCount: listIds.length,
                  itemBuilder: (context, i) {
                    final uid = listIds[i].toString();
                    return FutureBuilder<DocumentSnapshot>(
                      future: FirebaseFirestore.instance.collection('users').doc(uid).get(),
                      builder: (context, uSnap) {
                        final u = uSnap.data?.data() as Map<String, dynamic>? ?? {};
                        final name = (u['name'] ?? 'User').toString();
                        final username = (u['username'] ?? '@user').toString();
                        final photo = (u['photoUrl'] ?? '').toString();
                        final bool isFollowing = myFollowing.contains(uid);
                        final bool isFollowBack = !isFollowing && myFollowers.contains(uid);

                        return ListTile(
                          leading: CircleAvatar(
                            backgroundImage: photo.isNotEmpty ? CachedNetworkImageProvider(photo) : null,
                            child: photo.isEmpty ? const Icon(Icons.person) : null,
                          ),
                          title: Row(children: [Flexible(child: Text(name, style: const TextStyle(fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis)), VerifiedBadge(badgeType: u['badgeType'], size: 16)]),
                          subtitle: Text(username),
                          trailing: uid == currentUid
                              ? null
                              : ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: isFollowing ? Colors.grey.shade300 : const Color(0xFFFE2C55),
                                    foregroundColor: isFollowing ? Colors.black : Colors.white,
                                  ),
                                  onPressed: () async {
                                    final myRef = FirebaseFirestore.instance.collection('users').doc(currentUid);
                                    final targetRef = FirebaseFirestore.instance.collection('users').doc(uid);
                                    if (isFollowing) {
                                      await myRef.update({'following': FieldValue.arrayRemove([uid])});
                                      await targetRef.update({'followers': FieldValue.arrayRemove([currentUid])});
                                    } else {
                                      await myRef.update({'following': FieldValue.arrayUnion([uid])});
                                      await targetRef.update({'followers': FieldValue.arrayUnion([currentUid])});
                                      if (isFollowBack && context.mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(content: Text('$name-কে Follow back করা হয়েছে!')),
                                        );
                                      }
                                    }
                                  },
                                  child: Text(isFollowing ? 'Following' : (isFollowBack ? 'Follow back' : 'Follow')),
                                ),
                        );
                      },
                    );
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}
