import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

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
  Color themeColor = const Color(0xFF00B4D8);
  String? replyToText;
  bool isRecording = false;
  bool isBlocked = false;

  String get chatRoomId {
    List<String> ids = [currentUid, widget.receiverUid];
    ids.sort();
    return ids.join('_');
  }

  void _sendMessage(String text, {String type = 'text'}) async {
    if (text.trim().isEmpty || isBlocked) return;
    String? currentReply = replyToText;
    setState(() {
      replyToText = null;
      _msgController.clear();
    });

    await FirebaseFirestore.instance
        .collection('chats')
        .doc(chatRoomId)
        .collection('messages')
        .add({
      'senderId': currentUid,
      'text': text.trim(),
      'type': type,
      'replyTo': currentReply,
      'seen': true,
      'timestamp': FieldValue.serverTimestamp(),
    });
  }

  void _openThemePicker() {
    final List<Color> themes = [
      const Color(0xFF00B4D8),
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

  void _startCall(bool isVideo) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Colors.black87,
        title: Text(isVideo ? 'Video Calling...' : 'Voice Calling...', style: const TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircleAvatar(radius: 40, backgroundColor: Color(0xFFFE2C55), child: Icon(Icons.person, size: 45, color: Colors.white)),
            const SizedBox(height: 12),
            Text(widget.receiverName, style: const TextStyle(color: Colors.white, fontSize: 18)),
            const SizedBox(height: 8),
            const Text('Ringing...', style: TextStyle(color: Colors.greenAccent)),
          ],
        ),
        actions: [
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.call_end),
            label: const Text('End Call'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        iconTheme: const IconThemeData(color: Colors.black),
        title: Row(
          children: [
            const CircleAvatar(radius: 17, backgroundColor: Colors.black12, child: Icon(Icons.person, color: Color(0xFFFE2C55), size: 20)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(widget.receiverName, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        actions: [
          IconButton(icon: const Icon(Icons.call_outlined, color: Colors.black), onPressed: () => _startCall(false)),
          IconButton(icon: const Icon(Icons.videocam_outlined, color: Colors.black, size: 28), onPressed: () => _startCall(true)),
          PopupMenuButton<String>(
            onSelected: (val) {
              if (val == 'theme') _openThemePicker();
              if (val == 'block') setState(() => isBlocked = !isBlocked);
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'theme', child: Text('Change Chat Theme')),
              PopupMenuItem(value: 'block', child: Text(isBlocked ? 'Unblock User' : 'Block User', style: const TextStyle(color: Colors.red))),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('chats')
                  .doc(chatRoomId)
                  .collection('messages')
                  .orderBy('timestamp', descending: true)
                  .snapshots(),
              builder: (context, snapshot) {
                if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                final msgs = snapshot.data!.docs;
                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(14),
                  itemCount: msgs.length,
                  itemBuilder: (context, index) {
                    final m = msgs[index];
                    bool isMe = m['senderId'] == currentUid;
                    String? replyTxt = m['replyTo'];

                    return GestureDetector(
                      onLongPress: () => setState(() => replyToText = m['text']),
                      child: Align(
                        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                        child: Column(
                          crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                          children: [
                            Container(
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.72),
                              decoration: BoxDecoration(
                                color: isMe ? themeColor : Colors.grey.shade200,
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
                                      child: Text('Replying to: $replyTxt', style: TextStyle(fontSize: 11, color: isMe ? Colors.white70 : Colors.black54)),
                                    ),
                                  Text(
                                    m['text'],
                                    style: TextStyle(color: isMe ? Colors.white : Colors.black87, fontSize: 15),
                                  ),
                                ],
                              ),
                            ),
                            if (isMe && index == 0)
                              const Padding(
                                padding: EdgeInsets.only(right: 4, bottom: 4),
                                child: Text('Seen', style: TextStyle(fontSize: 10, color: Colors.grey)),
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
          if (replyToText != null)
            Container(
              color: Colors.grey.shade100,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(
                children: [
                  Expanded(child: Text('Replying to: $replyToText', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))),
                  IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => replyToText = null)),
                ],
              ),
            ),
          if (isBlocked)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              color: Colors.red.shade50,
              child: const Text('You blocked this user. Unblock to send messages.', textAlign: TextAlign.center, style: TextStyle(color: Colors.red)),
            )
          else
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: const Color(0xFF00B4D8),
                      child: IconButton(
                        icon: const Icon(Icons.camera_alt, color: Colors.white, size: 20),
                        onPressed: () => _sendMessage('📷 [Photo Sent]'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: TextField(
                          controller: _msgController,
                          decoration: const InputDecoration(
                            hintText: 'Message...',
                            border: InputBorder.none,
                          ),
                          onSubmitted: (val) => _sendMessage(val),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onLongPressStart: (_) => setState(() => isRecording = true),
                      onLongPressEnd: (_) {
                        setState(() => isRecording = false);
                        _sendMessage('🎤 [Voice Message]', type: 'voice');
                      },
                      child: CircleAvatar(
                        backgroundColor: isRecording ? Colors.red : Colors.grey.shade200,
                        child: Icon(Icons.mic, color: isRecording ? Colors.white : Colors.black87, size: 20),
                      ),
                    ),
                    const SizedBox(width: 8),
                    CircleAvatar(
                      backgroundColor: themeColor,
                      child: IconButton(
                        icon: const Icon(Icons.send, color: Colors.white, size: 18),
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
  }
}
