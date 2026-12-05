import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'chat_room_screen.dart';

class TikTokHomeScreen extends StatefulWidget {
  const TikTokHomeScreen({super.key});
  @override
  State<TikTokHomeScreen> createState() => _TikTokHomeScreenState();
}

class _TikTokHomeScreenState extends State<TikTokHomeScreen> {
  late final WebViewController _controller;
  bool _isLoading = true;
  final String currentUid = FirebaseAuth.instance.currentUser!.uid;

  @override
  void initState() {
    super.initState();
    final cookieManager = WebViewCookieManager();
    if (WebViewPlatform.instance is AndroidWebViewPlatform) {
      AndroidWebViewCookieManager.fromPlatform(cookieManager.platform).setAcceptThirdPartyCookies(true);
    }
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setUserAgent('Mozilla/5.0 (Linux; Android 14; Pixel 8 Pro) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36')
      ..addJavaScriptChannel('TokChatShare', onMessageReceived: (msg) {
        if (msg.message.trim().isNotEmpty) _openShareSheet(msg.message.trim());
      })
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (req) {
          if (req.url.startsWith('snssdk') || req.url.startsWith('intent://') || req.url.startsWith('market://')) {
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
        onPageFinished: (_) {
          _injectCustomUI();
          if (mounted) setState(() => _isLoading = false);
        },
      ));
    if (_controller.platform is AndroidWebViewController) {
      final ac = _controller.platform as AndroidWebViewController;
      ac.setMediaPlaybackRequiresUserGesture(false);
      ac.setGeolocationPermissionsPromptCallbacks(onShowPrompt: (r) async => const GeolocationPermissionsResponse(allow: true, retain: true));
      ac.setOnCreateWindow((r) async { _controller.loadRequest(r.request); return true; });
    }
    _controller.loadRequest(Uri.parse('https://tiktok.com'));
  }

  Future<void> _injectCustomUI() async {
    const js = r'''
      (function() {
        function nukeBottomNav() {
          ['[data-e2e="bottom-nav"]','nav[role="navigation"]','[class*="DivBottomNav"]','[class*="BottomNav"]','[class*="BottomBar"]','[class*="TabBar"]','[data-e2e="launch-app-btn"]','[class*="DivOpenAppBanner"]'].forEach(sel => {
            document.querySelectorAll(sel).forEach(el => { el.style.setProperty('display','none','important'); el.style.setProperty('height','0px','important'); });
          });
          document.querySelectorAll('div, nav, footer').forEach(el => {
            const r = el.getBoundingClientRect(), t = (el.innerText || '');
            if (r.height > 30 && r.height < 95 && r.bottom >= window.innerHeight - 15 && (t.includes('Discover') || t.includes('Inbox'))) {
              el.style.setProperty('display','none','important'); el.style.setProperty('height','0px','important');
            }
          });
          document.querySelectorAll('button, a').forEach(el => {
            const t = (el.innerText || '').trim();
            if (t === 'Continue in browser' || t === 'Not now') el.click();
          });
        }
        nukeBottomNav();
        if (!window.__tcTimer) window.__tcTimer = setInterval(nukeBottomNav, 500);
        if (window.__tcInit) return;
        window.__tcInit = true;
        document.addEventListener('click', function(e) {
          const btn = e.target.closest('[data-e2e="share-btn"], [data-e2e="share-icon"], [aria-label*="Share"], [class*="Share"]');
          if (btn) {
            e.preventDefault(); e.stopPropagation();
            let link = window.location.href;
            const art = btn.closest('article, [data-e2e="recommend-list-item-container"], [class*="DivItemContainer"]');
            const a = art ? art.querySelector('a[href*="/video/"]') : null;
            if (a && a.href) link = a.href;
            TokChatShare.postMessage(link);
          }
        }, true);
      })();
    ''';
    try { await _controller.runJavaScript(js); } catch (_) {}
  }
  
void _openShareSheet(String videoUrl) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SizedBox(
        height: 380,
        child: Column(children: [
          const Padding(padding: EdgeInsets.all(14), child: Text('Send to TokChat Friends', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
          const Divider(height: 1),
          Expanded(
            child: StreamBuilder<DocumentSnapshot>(
              stream: FirebaseFirestore.instance.collection('users').doc(currentUid).snapshots(),
              builder: (context, mySnap) {
                final List following = (mySnap.data?.data() as Map<String, dynamic>?)?['following'] ?? [];
                if (following.isEmpty) return const Center(child: Text('কাউকে ফলো করা নেই!'));
                return StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance.collection('users').snapshots(),
                  builder: (context, uSnap) {
                    if (!uSnap.hasData) return const Center(child: CircularProgressIndicator());
                    final friends = uSnap.data!.docs.where((d) => following.contains(d.id)).toList();
                    return ListView.builder(
                      itemCount: friends.length,
                      itemBuilder: (context, i) {
                        final d = friends[i].data() as Map<String, dynamic>;
                        final pid = friends[i].id, pname = (d['name'] ?? 'User').toString(), photo = (d['photoUrl'] ?? '').toString();
                        return ListTile(
                          leading: CircleAvatar(backgroundImage: photo.isNotEmpty ? CachedNetworkImageProvider(photo) : null, child: photo.isEmpty ? const Icon(Icons.person) : null),
                          title: Text(pname, style: const TextStyle(fontWeight: FontWeight.bold)),
                          trailing: ElevatedButton(
                            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFE2C55), foregroundColor: Colors.white),
                            onPressed: () async { Navigator.pop(ctx); await _sendVideo(pid, pname, videoUrl); },
                            child: const Text('Send'),
                          ),
                        );
                      },
                    );
                  },
                );
              },
            ),
          ),
        ]),
      ),
    );
  }

  Future<void> _sendVideo(String peerId, String peerName, String videoUrl) async {
    final ids = [currentUid, peerId]..sort();
    final chatId = ids.join('_');
    final text = '🎬 TikTok Video:\n$videoUrl';
    final ref = FirebaseFirestore.instance.collection('chats').doc(chatId);
    await ref.set({
      'participants': [currentUid, peerId],
      'lastMessage': '🎬 Shared a TikTok video',
      'lastSenderId': currentUid,
      'lastMessageTime': FieldValue.serverTimestamp(),
      'unreadBy_$peerId': true,
      'unreadBy_$currentUid': false,
    }, SetOptions(merge: true));
    await ref.collection('messages').add({
      'senderId': currentUid,
      'receiverId': peerId,
      'text': text,
      'message': text,
      'type': 'text',
      'timestamp': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
    });
    if (mounted) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => ChatRoomScreen(receiverUid: peerId, receiverName: peerName)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _controller.canGoBack()) await _controller.goBack();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(children: [
            WebViewWidget(controller: _controller),
            if (_isLoading) const Center(child: CircularProgressIndicator(color: Color(0xFFFE2C55))),
          ]),
        ),
      ),
    );
  }
}
