import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'chat_room_screen.dart';
final ValueNotifier<bool> isTikTokTabActive = ValueNotifier<bool>(true);
class TikTokHomeScreen extends StatefulWidget {
  const TikTokHomeScreen({Key? key}) : super(key: key);
  @override
  State<TikTokHomeScreen> createState() => _TikTokHomeScreenState();
}

class _TikTokHomeScreenState extends State<TikTokHomeScreen> {
  late final WebViewController _controller;
  bool _isLoading = true;
  final String currentUid = FirebaseAuth.instance.currentUser!.uid;
  String _appLogoBase64 = '';

  @override
  void initState() {
    super.initState();
    isTikTokTabActive.addListener(() {
      if (isTikTokTabActive.value) {
        _controller.runJavaScript("window.__tcPaused = false; document.querySelectorAll('video').forEach(v => { v.muted = false; v.play(); });");
      } else {
        _controller.runJavaScript("window.__tcPaused = true; document.querySelectorAll('video, audio').forEach(v => { v.pause(); v.muted = true; });");
      }
    });
    DefaultAssetBundle.of(context).load('ic_launcher.png').then((data) {
      if (mounted) {
        setState(() {
          _appLogoBase64 = 'data:image/png;base64,${base64Encode(data.buffer.asUint8List())}';
        });
        _injectCustomUI();
      }
    });
    
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
..setUserAgent('Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36')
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
      ac.enableZoom(true);
      ac.setGeolocationPermissionsPromptCallbacks(onShowPrompt: (r) async => const GeolocationPermissionsResponse(allow: true, retain: true));
    }
    _controller.loadRequest(Uri.parse('https://tiktok.com/foryou'));
  }

  Future<void> _injectCustomUI() async {
    final logoUrl = _appLogoBase64;
    final js = '''
      (function() {
        if (!document.getElementById('tc-layout-style')) {
          var st = document.createElement('style');
          st.id = 'tc-layout-style';
          st.innerHTML = `
            html, body {
              background: #000 !important;
              margin: 0 !important;
              padding: 0 !important;
              overflow-x: auto !important;
            }
          `;
          document.head.appendChild(st);
        }

        function fitFullScreen() {
          let meta = document.querySelector('meta[name="viewport"]');
          if (!meta) { meta = document.createElement('meta'); meta.name = 'viewport'; document.head.appendChild(meta); }
          meta.content = 'width=device-width, initial-scale=1.0, maximum-scale=3.0, user-scalable=yes';
          if (!window.__tcScrolledInitial) {
            window.__tcScrolledInitial = true;
            setTimeout(() => window.scrollTo({ left: 72, behavior: 'instant' }), 600);
          }
        }
        fitFullScreen();

        function cleanUI() {
          if (window.__tcPaused) return;
          ['[data-e2e="bottom-nav"]','nav[role="navigation"]','[class*="BottomNav"]','[class*="BottomBar"]','[class*="TabBar"]','[data-e2e="launch-app-btn"]','[class*="DivOpenAppBanner"]','[data-e2e="arrow-up"]','[data-e2e="arrow-down"]','[class*="DivFeedNavigation"]','[class*="FeedNavigation"]','button[aria-label="Go to previous video"]','button[aria-label="Go to next video"]','[class*="DivArrow"]','[class*="ArrowButton"]','[class*="NavArrow"]','[data-e2e*="arrow"]','aria-label*="previous"','aria-label*="next"'].forEach(sel => {
            try {
              document.querySelectorAll(sel).forEach(el => { el.style.setProperty('display', 'none', 'important'); });
            } catch (_) {}
          });
const vw = window.innerWidth, vh = window.innerHeight;
          document.querySelectorAll('button, div[role="button"]').forEach(btn => {
            const r = btn.getBoundingClientRect(), st = window.getComputedStyle(btn);
            if (r.width >= 28 && r.width <= 60 && Math.abs(r.width - r.height) <= 6 &&
                r.right >= vw - 80 && r.top >= vh * 0.25 && r.bottom <= vh * 0.65 &&
                (st.borderRadius.includes('50%') || parseFloat(st.borderRadius) >= 14)) {
              btn.style.setProperty('display', 'none', 'important');
              if (btn.parentElement && btn.parentElement.children.length <= 2) {
                btn.parentElement.style.setProperty('display', 'none', 'important');
              }
            }
          });
          // টিকটকের মিউজিক-নোট লোগো (♪) খুঁজে বের করে ঠিক ওখানেই আপনার TokChat লোগো বসানো
          const logoData = "$logoUrl";
          if (logoData && logoData.length > 20) {
            document.querySelectorAll('svg').forEach(svg => {
              const r = svg.getBoundingClientRect();
              const absLeft = r.left + window.scrollX;
              if (r.top >= 5 && r.top < 85 && absLeft >= 5 && absLeft < 85 && r.width >= 20 && r.width <= 55 && !svg.dataset.tcLogoSet) {
                svg.dataset.tcLogoSet = 'true';
                const img = document.createElement('img');
                img.src = logoData;
                img.style.cssText = 'width:36px;height:36px;border-radius:50%;object-fit:cover;border:1.5px solid #fe2c55;display:block;margin:auto;';
                svg.parentNode.replaceChild(img, svg);
              }
            });
          }
        
   // বামপাশের মেনু কলামটি ধরা এবং বাম-ডান সোয়াইপে ভেতরে-বাইরে নেওয়া
          const logoImg = document.querySelector('img[src^="data:image"]');
          if (logoImg) {
            let bar = logoImg.parentElement;
            for (let i = 0; i < 8 && bar; i++) {
              const r = bar.getBoundingClientRect();
              if (r.left <= 15 && r.width >= 45 && r.width <= 110 && r.height > 200) {
                window.__tcLeftBar = bar;
                bar.style.transition = 'transform 0.25s ease';
                break;
              }
              bar = bar.parentElement;
            }
          }
          if (!window.__tcSwipeReady) {
            window.__tcSwipeReady = true;
            let sx = 0, sy = 0;
            document.addEventListener('touchstart', e => {
              if (e.touches.length === 1) { sx = e.touches[0].clientX; sy = e.touches[0].clientY; }
            }, {passive: true, capture: true});
            document.addEventListener('touchend', e => {
              if (e.changedTouches.length === 1 && window.__tcLeftBar) {
                let dx = e.changedTouches[0].clientX - sx;
                let dy = e.changedTouches[0].clientY - sy;
                if (Math.abs(dx) > 35 && Math.abs(dx) > Math.abs(dy) * 1.1) {
                  if (dx < 0) {
                    window.__tcLeftBar.style.transform = 'translateX(-110%)';
                    window.__tcLeftBar.style.width = '0px';
                    window.__tcLeftBar.style.overflow = 'hidden';
                  } else {
                    window.__tcLeftBar.style.width = '';
                    window.__tcLeftBar.style.overflow = '';
                    window.__tcLeftBar.style.transform = 'translateX(0%)';
                  }
                }
              }
            }, {passive: true, capture: true});

            // TikTok সার্চ বারে চাপ দিলে পেছনের ভিডিও পজ করে কিবোর্ড ফাস্ট করা
            document.addEventListener('focusin', e => {
              if (e.target && (e.target.tagName === 'INPUT' || e.target.tagName === 'TEXTAREA')) {
                document.querySelectorAll('video').forEach(v => v.pause());
              }
            }, true);
          }
        }

        cleanUI();

        if (!window.__tcTimer) window.__tcTimer = setInterval(cleanUI, 1000);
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
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          child: Stack(children: [
            ValueListenableBuilder<bool>(
            valueListenable: isTikTokTabActive,
            builder: (context, isActive, _) {
              if (!isActive) return const SizedBox.shrink();
              return WebViewWidget(controller: _controller);
            },
          ), 
            if (_isLoading) const Center(child: CircularProgressIndicator(color: Color(0xFFFE2C55))),
            Positioned(
              top: 8,
              right: 8,
              child: GestureDetector(
                onTap: () async {
                  setState(() => _isLoading = true);
                  await _controller.reload();
                },
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(20)),
                  child: const Icon(Icons.refresh, color: Colors.white70, size: 18),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
