import 'dart:io';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:video_player/video_player.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:gal/gal.dart';
import 'call_service.dart';
import 'chat_inbox_screen.dart';

class ChatRoomScreen extends StatefulWidget {
  final String receiverUid;
  final String receiverName;
  const ChatRoomScreen({super.key, required this.receiverUid, required this.receiverName});

  @override
  State<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends State<ChatRoomScreen> {
  final TextEditingController _msgController = TextEditingController();
  final String currentUid = FirebaseAuth.instance.currentUser!.uid;
  final ImagePicker _picker = ImagePicker();
  final AudioRecorder _audioRecorder = AudioRecorder();
  final AudioPlayer _audioPlayer = AudioPlayer();

  Color themeColor = const Color(0xFF0084FF);
  String? replyToText;
  bool isRecording = false;
  bool isUploadingMedia = false;
  String? currentlyPlayingUrl;

  String get chatRoomId {
    List<String> ids = [currentUid, widget.receiverUid];
    ids.sort();
    return ids.join('_');
  }

  @override
  void dispose() {
    _audioRecorder.dispose();
    _audioPlayer.dispose();
    _msgController.dispose();
    super.dispose();
  }

  Future<void> _sendMessage(String text, {String type = 'text', String mediaUrl = ''}) async {
    if (text.trim().isEmpty && mediaUrl.isEmpty) return;
    String? currentReply = replyToText;
    String cleanText = text.trim();

    setState(() {
      replyToText = null;
      _msgController.clear();
    });

    final chatDocRef = FirebaseFirestore.instance.collection('chats').doc(chatRoomId);

    String previewText = type == 'image'
        ? '📷 Photo'
        : type == 'video'
            ? '🎬 Video'
            : type == 'voice'
                ? '🎤 Voice message'
                : cleanText;

    await chatDocRef.set({
      'participants': [currentUid, widget.receiverUid],
      'lastMessage': previewText,
      'lastSenderId': currentUid,
      'unreadBy_${widget.receiverUid}': true,
      'unreadBy_$currentUid': false,
      'lastMessageTime': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await chatDocRef.collection('messages').add({
      'senderId': currentUid,
      'text': cleanText,
      'type': type,
      'mediaUrl': mediaUrl,
      'replyTo': currentReply,
      'seen': false,
      'timestamp': FieldValue.serverTimestamp(),
    });
  }

  Future<void> _pickAndSendGalleryMedia() async {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Send from Gallery', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const Divider(),
            ListTile(
              leading: const CircleAvatar(backgroundColor: Color(0xFFE3F2FD), child: Icon(Icons.image, color: Color(0xFF0084FF))),
              title: const Text('Photo (ছবি পাঠান)', style: TextStyle(fontWeight: FontWeight.w600)),
              onTap: () {
                Navigator.pop(context);
                _uploadChatMedia(isVideo: false);
              },
            ),
            ListTile(
              leading: const CircleAvatar(backgroundColor: Color(0xFFFFEBEE), child: Icon(Icons.video_library, color: Color(0xFFFE2C55))),
              title: const Text('Video (ভিডিও পাঠান)', style: TextStyle(fontWeight: FontWeight.w600)),
              onTap: () {
                Navigator.pop(context);
                _uploadChatMedia(isVideo: true);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _uploadChatMedia({required bool isVideo}) async {
    final XFile? file = isVideo
        ? await _picker.pickVideo(source: ImageSource.gallery)
        : await _picker.pickImage(source: ImageSource.gallery, imageQuality: 75);
    if (file == null) return;

    setState(() => isUploadingMedia = true);
    try {
      final ext = isVideo ? 'mp4' : 'jpg';
      final url = await uploadToCloudinary(File(file.path), 'chat_${DateTime.now().millisecondsSinceEpoch}.$ext');
      await _sendMessage(isVideo ? 'Video' : 'Photo', type: isVideo ? 'video' : 'image', mediaUrl: url);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Upload failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => isUploadingMedia = false);
    }
  }

  Future<void> _startVoiceRecording() async {
    final micStatus = await Permission.microphone.request();
    if (!micStatus.isGranted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('ভয়েস মেসেজ পাঠাতে Microphone পারমিশন দিন!')),
        );
      }
      return;
    }

    if (await _audioRecorder.hasPermission()) {
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _audioRecorder.start(const RecordConfig(encoder: AudioEncoder.aacLc), path: path);
      setState(() => isRecording = true);
    }
  }

  Future<void> _stopAndSendVoice() async {
    if (!isRecording) return;
    final path = await _audioRecorder.stop();
    setState(() => isRecording = false);
    if (path == null) return;

    final file = File(path);
    if (!await file.exists() || await file.length() < 500) return;

    setState(() => isUploadingMedia = true);
    try {
      final url = await uploadToCloudinary(file, 'voice_${DateTime.now().millisecondsSinceEpoch}.m4a');
      await _sendMessage('Voice message', type: 'voice', mediaUrl: url);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Voice upload failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => isUploadingMedia = false);
    }
  }

  Future<void> _togglePlayVoice(String url) async {
    if (currentlyPlayingUrl == url) {
      await _audioPlayer.stop();
      setState(() => currentlyPlayingUrl = null);
    } else {
      await _audioPlayer.stop();
      setState(() => currentlyPlayingUrl = url);
      await _audioPlayer.play(UrlSource(url));
      _audioPlayer.onPlayerComplete.listen((_) {
        if (mounted) setState(() => currentlyPlayingUrl = null);
      });
    }
  }

  Future<void> _toggleTwoWayBlock(bool iBlockedThem) async {
    final myRef = FirebaseFirestore.instance.collection('users').doc(currentUid);
    if (iBlockedThem) {
      await myRef.update({'blockedUsers': FieldValue.arrayRemove([widget.receiverUid])});
    } else {
      await myRef.update({'blockedUsers': FieldValue.arrayUnion([widget.receiverUid])});
    }
  }

  void _openThemePicker() {
    final List<Color> themes = [
      const Color(0xFF0084FF),
      const Color(0xFFFE2C55),
      Colors.purple,
      Colors.green,
      Colors.orange,
    ];
    showModalBottomSheet(
      context: context,
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: themes
              .map((c) => GestureDetector(
                    onTap: () {
                      setState(() => themeColor = c);
                      Navigator.pop(context);
                    },
                    child: CircleAvatar(backgroundColor: c, radius: 22),
                  ))
              .toList(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('users').doc(widget.receiverUid).snapshots(),
      builder: (context, peerSnap) {
        final peerData = peerSnap.data?.data() as Map<String, dynamic>? ?? {};
        final peerName = peerData['name'] ?? widget.receiverName;
        final peerPhoto = peerData['photoUrl'] ?? '';
        final List peerBlockedList = peerData['blockedUsers'] ?? [];
        final bool theyBlockedMe = peerBlockedList.contains(currentUid);

        return StreamBuilder<DocumentSnapshot>(
          stream: FirebaseFirestore.instance.collection('users').doc(currentUid).snapshots(),
          builder: (context, mySnap) {
            final myData = mySnap.data?.data() as Map<String, dynamic>? ?? {};
            final List myBlockedList = myData['blockedUsers'] ?? [];
            final bool iBlockedThem = myBlockedList.contains(widget.receiverUid);
            final bool anyBlock = iBlockedThem || theyBlockedMe;

            return Scaffold(
              appBar: AppBar(
                elevation: 0.5,
                title: Row(
                  children: [
                    CircleAvatar(
                      radius: 17,
                      backgroundColor: const Color(0xFFFFF0F3),
                      backgroundImage: peerPhoto.isNotEmpty ? CachedNetworkImageProvider(peerPhoto) : null,
                      child: peerPhoto.isEmpty ? const Icon(Icons.person, color: Color(0xFFFE2C55), size: 20) : null,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        peerName,
                        overflow: TextOverflow.ellipsis,
