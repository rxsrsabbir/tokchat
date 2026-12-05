import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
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
    _initWebView();
  }

  void _initWebView() {
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setUserAgent(
        'Mozilla/5.0 (Linux; Android 13; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
      )
      ..addJavaScriptChannel(
        'TokChatShare',
        onMessageReceived: (JavaScriptMessage message) {
          final String videoUrl = message.message.trim();
          if (videoUrl.isNotEmpty) {
            _openShareToTokChatSheet(videoUrl);
          }
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (NavigationRequest request) {
            final url = request.url;
            if (url.startsWith('snssdk') ||
                url.startsWith('intent://') ||
                url.startsWith('market://') ||
                url.contains('https://google.com')) {
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageFinished: (String url) {
            _injectCustomUI();
            if (mounted) {
              setState(() => _isLoading = false);
            }
          },
        ),
      )
      ..loadRequest(Uri.parse('https://tiktok.com'));
  }

  Future<void> _injectCustomUI() async {
    const String jsCode = r'''
      (function() {
        if (window.__tokchatInjected) return;
        window.__tokchatInjected = true;

        const style = document.createElement('style');
        style.innerHTML = `
          [data-e2e="bottom-nav"],
          nav[role="navigation"],
          [class*="DivBottomNav"],
          [class*="BottomBar"],
          [class*="OpenApp"],
          [class*="BannerContainer"],
          [id*="bottom-banner"],
          [data-e2e="launch-app-btn"] {
            display: none !important;
            visibility: hidden !important;
            height: 0 !important;
            pointer-events: none !important;
          }

          [data-e2e="top-tabs"] a:not([href*="foryou"]),
          [data-e2e="nav-following"],
          [data-e2e="nav-explore"],
          [data-e2e="nav-live"],
          [class*="DivHeaderTabItem"]:not(:last-child) {
            display: none !important;
          }
        `;
        document.head.appendChild(style);

        function cleanPopups() {
          const allElements = document.querySelectorAll('div, button, a, p, span');
          allElements.forEach(el => {
            const txt = (el.innerText || '').trim();
            if (
              txt === 'Open TikTok' ||
              txt === 'Open app' ||
              txt === 'Get the full experience on the app' ||
              txt === 'Continue in browser'
            ) {
              if (txt === 'Continue in browser' || txt === 'Not now') {
                el.click();
              } else {
                const modal = el.closest('[role="dialog"], [class*="Modal"], [class*="Popup"], [class*="Banner"]');
                if (modal) modal.style.display = 'none';
              }
            }
          });
        }

        document.addEventListener('click', function(e) {
          const shareBtn = e.target.closest('[data-e2e="share-btn"], [data-e2e="share-icon"], [aria-label*="Share"], [class*="Share"]');
          if (shareBtn) {
            e.preventDefault();
            e.stopPropagation();

            let videoLink = window.location.href;
            const article = shareBtn.closest('article, [data-e2e="recommend-list-item-container"], [class*="DivItemContainer"]');
            if (article) {
              const linkEl = article.querySelector('a[href*="/video/"]');
              if (linkEl && linkEl.href) {
                videoLink = linkEl.href;
              }
            }
            TokChatShare.postMessage(videoLink);
          }
        }, true);

        setInterval(cleanPopups, 800);
      })();
    ''';
    try {
      await _controller.runJavaScript(jsCode);
    } catch (_) {}
  }

  void _openShareToTokChatSheet(String videoUrl) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.55,
          maxChildSize: 0.85,
          minChildSize: 0.4,
          builder: (_, scrollController) {
            return Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade400,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                    'Send to TokChat Friends',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: StreamBuilder<DocumentSnapshot>(
                    stream: FirebaseFirestore.instance
                        .collection('users')
                        .doc(currentUid)
                        .snapshots(),
                    builder: (context, mySnap) {
                      final myData = mySnap.data?.data() as Map<String, dynamic>? ?? {};
                      final List myFollowing = myData['following'] ?? [];

                      if (myFollowing.isEmpty) {
                        return const Center(
                          child: Text(
                            'কাউকে ফলো করা নেই!\nChat ট্যাবে গিয়ে বন্ধুদের Follow করুন।',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey),
                          ),
                        );
                      }

                      return StreamBuilder<QuerySnapshot>(
                        stream: FirebaseFirestore.instance.collection('users').snapshots(),
                        builder: (context, usersSnap) {
                          if (!usersSnap.hasData) {
                            return const Center(
                              child: CircularProgressIndicator(color: Color(0xFFFE2C55)),
                            );
                          }

                          final friends = usersSnap.data!.docs
                              .where((doc) => myFollowing.contains(doc.id))
                              .toList();

                          return ListView.builder(
                            controller: scrollController,
                            itemCount: friends.length,
                            itemBuilder: (context, index) {
                              final fDoc = friends[index];
                              final fData = fDoc.data() as Map<String, dynamic>;
                              final peerId = fDoc.id;
                              final peerName = (fData['name'] ?? 'TokChat User').toString();
                              final peerUsername = (fData['username'] ?? '@user').toString();
                              final peerPhoto = (fData['photoUrl'] ?? '').toString();

                              return ListTile(
                                leading: CircleAvatar(
                                  radius: 23,
                                  backgroundColor: const Color(0xFFFFF0F3),
                                  backgroundImage: peerPhoto.isNotEmpty
                                      ? CachedNetworkImageProvider(peerPhoto)
                                      : null,
                                  child: peerPhoto.isEmpty
                                      ? const Icon(Icons.person, color: Color(0xFFFE2C55))
                                      : null,
                                ),
                                title: Text(peerName, style: const TextStyle(fontWeight: FontWeight.bold)),
                                subtitle: Text(peerUsername, style: const TextStyle(color: Colors.grey, fontSize: 12)),
                                trailing: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFFFE2C55),
                                    foregroundColor: Colors.white,
                                    elevation: 0,
                                    padding: const EdgeInsets.symmetric(horizontal: 16),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                  ),
                                  onPressed: () async {
