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
import 'verified_badge.dart';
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
late final Stream<QuerySnapshot> _messagesStream = FirebaseFirestore.instance.collection('chats').doc(chatRoomId).collection('messages').orderBy('timestamp', descending: true).snapshots();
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
title: GestureDetector(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => UserPublicProfilePage(targetUid: widget.receiverUid)),
                    );
                  },
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 17,
                        backgroundColor: const Color(0xFFFFF0F3),
                        backgroundImage: peerPhoto.isNotEmpty ? CachedNetworkImageProvider(peerPhoto) : null,
                        child: peerPhoto.isEmpty ? const Icon(Icons.person, color: Color(0xFFFE2C55), size: 20) : null,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              peerName,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                            ),
                          ),
                          VerifiedBadge(badgeType: peerData['badgeType'], size: 16),
                        ],
                      ),
                    ),
                    ],
                  ),
                ),
                actions: [
                  if (!anyBlock) ...[
                    IconButton(
                      icon: const Icon(Icons.call_rounded, color: Color(0xFF0084FF)),
                      onPressed: () => CallController.instance.startCall(
                        receiverUid: widget.receiverUid,
                        receiverName: peerName,
                        receiverPhoto: peerPhoto,
                        isVideo: false,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.videocam_rounded, color: Color(0xFF0084FF), size: 28),
                      onPressed: () => CallController.instance.startCall(
                        receiverUid: widget.receiverUid,
                        receiverName: peerName,
                        receiverPhoto: peerPhoto,
                        isVideo: true,
                      ),
                    ),
                  ],
                  PopupMenuButton<String>(
                    onSelected: (val) {
                      if (val == 'theme') _openThemePicker();
                      if (val == 'block') _toggleTwoWayBlock(iBlockedThem);
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'theme', child: Text('Change Chat Theme')),
                      PopupMenuItem(
                        value: 'block',
                        child: Text(
                          iBlockedThem ? 'Unblock User' : 'Block User',
                          style: const TextStyle(color: Colors.red),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              body: Column(
                children: [
                  if (isUploadingMedia) const LinearProgressIndicator(color: Color(0xFF0084FF)),
                  if (isRecording)
                    Container(
                      width: double.infinity,
                      color: Colors.red,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: const Text(
                        '🔴 Recording voice... Release mic to send',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                    ),
                  Expanded(
                    child: StreamBuilder<QuerySnapshot>(
                      stream: _messagesStream,
                      builder: (context, snapshot) {
                        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                        final msgs = snapshot.data!.docs;
                        return ListView.builder(
                          reverse: true,
                          padding: const EdgeInsets.all(14),
                          itemCount: msgs.length,
                          itemBuilder: (context, index) {
                            final mData = msgs[index].data() as Map<String, dynamic>;
                            bool isMe = mData['senderId'] == currentUid;
                            String type = mData['type'] ?? 'text';
                            String text = mData['text'] ?? '';
                            String mediaUrl = mData['mediaUrl'] ?? '';
                            String? replyTxt = mData['replyTo'];
                            if (type == 'call_log') {
                              bool isVideo = mData['isVideoCall'] ?? false;
                              bool isMissed = mData['isMissed'] ?? false;
                              return Align(
                                alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                                child: Container(
                                  width: 220,
                                  margin: const EdgeInsets.symmetric(vertical: 6),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: isDark ? const Color(0xFF242526) : Colors.grey.shade100,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: isDark ? Colors.white12 : Colors.black12),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          CircleAvatar(
                                            radius: 16,
                                            backgroundColor: isMissed ? Colors.red.withOpacity(0.15) : Colors.green.withOpacity(0.15),
                                            child: Icon(
                                              isVideo ? Icons.videocam : Icons.call,
                                              size: 18,
                                              color: isMissed ? Colors.red : Colors.green,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(child: Text(text, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      SizedBox(
                                        width: double.infinity,
                                        height: 34,
                                        child: ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: isDark ? Colors.white12 : Colors.grey.shade300,
                                            foregroundColor: isDark ? Colors.white : Colors.black,
                                            elevation: 0,
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                          ),
                                          onPressed: anyBlock
                                              ? null
                                              : () => CallController.instance.startCall(
                                                    receiverUid: widget.receiverUid,
                                                    receiverName: peerName,
                                                    receiverPhoto: peerPhoto,
                                                    isVideo: isVideo,
                                                  ),
                                          child: const Text('Call back', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }

                            return GestureDetector(
                              onLongPress: () => setState(() => replyToText = text),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Row(
                                  mainAxisAlignment: isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    if (!isMe) ...[
                                      CircleAvatar(
                                        radius: 14,
                                        backgroundColor: const Color(0xFFFFF0F3),
                                        backgroundImage: peerPhoto.isNotEmpty ? CachedNetworkImageProvider(peerPhoto) : null,
                                        child: peerPhoto.isEmpty ? const Icon(Icons.person, size: 16, color: Color(0xFFFE2C55)) : null,
                                      ),
                                      const SizedBox(width: 8),
                                    ],
                                    Column(
                                      crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                                      children: [
                                        if (type == 'image' && mediaUrl.isNotEmpty)
                                          GestureDetector(
                                            onTap: () => Navigator.push(
                                              context,
                                              MaterialPageRoute(builder: (_) => MediaPreviewDownloadPage(url: mediaUrl, isVideo: false)),
                                            ),
                                            child: ClipRRect(
                                              borderRadius: BorderRadius.circular(16),
                                              child: CachedNetworkImage(imageUrl: mediaUrl, width: 210, height: 240, fit: BoxFit.cover),
                                            ),
                                          )
                                        else if (type == 'video' && mediaUrl.isNotEmpty)
                                          GestureDetector(
                                            onTap: () => Navigator.push(
                                              context,
                                              MaterialPageRoute(builder: (_) => MediaPreviewDownloadPage(url: mediaUrl, isVideo: true)),
                                            ),
                                            child: Container(
                                              width: 210,
                                              height: 150,
                                              decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(16)),
                                              child: const Center(
                                                child: Column(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Icon(Icons.play_circle_fill, color: Colors.white, size: 48),
                                                    SizedBox(height: 6),
                                                    Text('Tap to Watch & Download', style: TextStyle(color: Colors.white70, fontSize: 12)),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          )
                                        else if (type == 'voice' && mediaUrl.isNotEmpty)
                                          GestureDetector(
                                            onTap: () => _togglePlayVoice(mediaUrl),
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                              decoration: BoxDecoration(
                                                color: isMe ? themeColor : (isDark ? const Color(0xFF2A2A2A) : Colors.grey.shade200),
                                                borderRadius: BorderRadius.circular(20),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    currentlyPlayingUrl == mediaUrl ? Icons.stop_circle : Icons.play_arrow_rounded,
                                                    color: isMe ? Colors.white : themeColor,
                                                    size: 26,
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Text(
                                                    currentlyPlayingUrl == mediaUrl ? 'Playing...' : 'Voice message',
                                                    style: TextStyle(
                                                      color: isMe ? Colors.white : (isDark ? Colors.white : Colors.black87),
                                                      fontWeight: FontWeight.w600,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          )
                                        else
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.70),
                                            decoration: BoxDecoration(
                                              color: isMe ? themeColor : (isDark ? const Color(0xFF2A2A2A) : Colors.grey.shade200),
                                              borderRadius: BorderRadius.circular(18),
                                            ),
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                if (replyTxt != null)
                                                  Container(
                                                    padding: const EdgeInsets.all(6),
                                                    margin: const EdgeInsets.only(bottom: 4),
                                                    decoration: BoxDecoration(color: Colors.black12, borderRadius: BorderRadius.circular(8)),
                                                    child: Text(
                                                      'Replying to: $replyTxt',
                                                      style: TextStyle(fontSize: 11, color: isMe ? Colors.white70 : Colors.grey),
                                                    ),
                                                  ),
                                                Text(
                                                  text,
                                                  style: TextStyle(color: isMe ? Colors.white : (isDark ? Colors.white : Colors.black87), fontSize: 15),
                                                ),
                                              ],
                                            ),
                                          ),
                                        if (isMe && index == 0)
                                          const Padding(
                                            padding: EdgeInsets.only(right: 4, top: 2),
                                            child: Text('Sent', style: TextStyle(fontSize: 10, color: Colors.grey)),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                  if (replyToText != null && !anyBlock)
                    Container(
                      color: isDark ? const Color(0xFF1E1E1E) : Colors.grey.shade100,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      child: Row(
                        children: [
                          Expanded(child: Text('Replying to: $replyToText', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                          IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => replyToText = null)),
                        ],
                      ),
                    ),
                  if (iBlockedThem)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      color: isDark ? const Color(0xFF1E1E1E) : Colors.grey.shade100,
                      child: Column(
                        children: [
                          Text('You blocked $peerName', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                          const SizedBox(height: 4),
                          const Text('You can\'t message or call them in this chat.', style: TextStyle(color: Colors.grey, fontSize: 12)),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: isDark ? Colors.white12 : Colors.grey.shade300,
                                foregroundColor: isDark ? Colors.white : Colors.black,
                                elevation: 0,
                              ),
                              onPressed: () => _toggleTwoWayBlock(true),
                              child: const Text('Unblock', style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (theyBlockedMe)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      color: isDark ? const Color(0xFF1E1E1E) : Colors.grey.shade100,
                      child: const Column(
                        children: [
                          Text('This person is unavailable on TokChat.', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.grey)),
                        ],
                      ),
                    )
                  else
                    SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        child: Row(
                          children: [
                            IconButton(
                              icon: Icon(Icons.photo_library_rounded, color: themeColor, size: 28),
                              onPressed: _pickAndSendGalleryMedia,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14),
                                decoration: BoxDecoration(
                                  color: isDark ? const Color(0xFF2A2A2A) : Colors.grey.shade100,
                                  borderRadius: BorderRadius.circular(24),
                                ),
                                child: TextField(
                                  controller: _msgController,
                                  textInputAction: TextInputAction.send,
                                  minLines: 1,
                                  maxLines: 4,
                                  decoration: const InputDecoration(hintText: 'Message', border: InputBorder.none, isDense: true),
                                  onSubmitted: (val) => _sendMessage(val),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            GestureDetector(
                              onLongPressStart: (_) => _startVoiceRecording(),
                              onLongPressEnd: (_) => _stopAndSendVoice(),
                              child: CircleAvatar(
                                backgroundColor: isRecording ? Colors.red : (isDark ? const Color(0xFF2A2A2A) : Colors.grey.shade200),
                                child: Icon(Icons.mic, color: isRecording ? Colors.white : themeColor, size: 22),
                              ),
                            ),
                            const SizedBox(width: 8),
                            CircleAvatar(
                              backgroundColor: themeColor,
                              child: IconButton(
                                icon: const Icon(Icons.send_rounded, color: Colors.white, size: 19),
                                onPressed: () => _sendMessage(_msgController.text),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class MediaPreviewDownloadPage extends StatefulWidget {
  final String url;
  final bool isVideo;
  const MediaPreviewDownloadPage({super.key, required this.url, required this.isVideo});

  @override
  State<MediaPreviewDownloadPage> createState() => _MediaPreviewDownloadPageState();
}

class _MediaPreviewDownloadPageState extends State<MediaPreviewDownloadPage> {
  VideoPlayerController? _videoCtrl;
  bool isDownloading = false;

  @override
  void initState() {
    super.initState();
    if (widget.isVideo) {
      _videoCtrl = VideoPlayerController.networkUrl(Uri.parse(widget.url))
        ..initialize().then((_) {
          setState(() {});
          _videoCtrl!.play();
          _videoCtrl!.setLooping(true);
        });
    }
  }

  @override
  void dispose() {
    _videoCtrl?.dispose();
    super.dispose();
  }

  Future<void> _downloadToGallery() async {
    setState(() => isDownloading = true);
    try {
      final dir = await getTemporaryDirectory();
      final ext = widget.isVideo ? 'mp4' : 'jpg';
      final savePath = '${dir.path}/TokChat_${DateTime.now().millisecondsSinceEpoch}.$ext';
      final httpClient = HttpClient();
      final request = await httpClient.getUrl(Uri.parse(widget.url));
      final response = await request.close();
      final file = File(savePath);
      final sink = file.openWrite();
      await response.pipe(sink);
      await sink.close();

      if (widget.isVideo) {
        await Gal.putVideo(savePath);
      } else {
        await Gal.putImage(savePath);
      }
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved to Gallery! ✅')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Download failed: $e')));
    } finally {
      if (mounted) setState(() => isDownloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        actions: [
          isDownloading
              ? const Padding(padding: EdgeInsets.all(14), child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
              : IconButton(icon: const Icon(Icons.download_rounded, size: 28), tooltip: 'Save to Gallery', onPressed: _downloadToGallery),
        ],
      ),
      body: Center(
        child: widget.isVideo
            ? (_videoCtrl != null && _videoCtrl!.value.isInitialized
                ? AspectRatio(aspectRatio: _videoCtrl!.value.aspectRatio, child: VideoPlayer(_videoCtrl!))
                : const CircularProgressIndicator(color: Colors.white))
            : InteractiveViewer(child: CachedNetworkImage(imageUrl: widget.url)),
      ),
    );
  }
}
