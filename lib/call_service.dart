import 'dart:typed_data';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:screen_brightness/screen_brightness.dart';
class CallStateData {
  final String callId, peerUid, peerName, peerPhoto, status;
  final bool isVideo, isIncoming;
  const CallStateData({
    required this.callId,
    required this.peerUid,
    required this.peerName,
    required this.peerPhoto,
    required this.isVideo,
    required this.isIncoming,
    required this.status,
  });
}

class CallController extends ChangeNotifier {
  CallController._();
  static final CallController instance = CallController._();
  RTCPeerConnection? _pc;
  MediaStream? _localStream, _remoteStream;
  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();
  bool _renderersReady = false, _hasRemoteDesc = false, _disposing = false;
  StreamSubscription? _callSub, _docSub, _iceSub;
  final AudioPlayer _ringtonePlayer = AudioPlayer();
  final List<RTCIceCandidate> _iceQueue = [];
  CallStateData? activeCall;
  bool isMuted = false, isSpeakerOn = true, isCameraOff = false;
  Duration callDuration = Duration.zero;
  Timer? _timer;
  bool isMinimized = false;
  bool isScreenLightOn = false;
  double beautyLevel = 0.0;
  Offset localVideoOffset = const Offset(16, 85);

  static const _rtcConfig = {
    'iceServers': [
      
      {'urls': 'stun:stun.relay.metered.ca:80'},
      {
        'urls': 'turn:global.relay.metered.ca:80',
        'username': 'bee8efe063cede6d54b6b93f',
        'credential': 'S/vRB7J/3lxZjIKp',
      },
      {
        'urls': 'turn:global.relay.metered.ca:80?transport=tcp',
        'username': 'bee8efe063cede6d54b6b93f',
        'credential': 'S/vRB7J/3lxZjIKp',
      },
      {
        'urls': 'turn:global.relay.metered.ca:443',
        'username': 'bee8efe063cede6d54b6b93f',
        'credential': 'S/vRB7J/3lxZjIKp',
      },
      {
        'urls': 'turns:global.relay.metered.ca:443?transport=tcp',
        'username': 'bee8efe063cede6d54b6b93f',
        'credential': 'S/vRB7J/3lxZjIKp',
      },
    ],
    'sdpSemantics': 'unified-plan',
  };

  Future<void> _initRenderers() async {
    if (!_renderersReady) {
      await localRenderer.initialize();
      await remoteRenderer.initialize();
      _renderersReady = true;
    }
  }

  Future<bool> _requestCallPermissions(bool isVideo) async {
    final permissions = isVideo
        ? [Permission.microphone, Permission.camera]
        : [Permission.microphone];
    final statuses = await permissions.request();
    return statuses.values.every((status) => status.isGranted);
  }

  Future<void> startCall({
    required String receiverUid,
    required String receiverName,
    required String receiverPhoto,
    required bool isVideo,
  }) async {
    final sender = FirebaseAuth.instance.currentUser;
    if (sender == null) return;

    final granted = await _requestCallPermissions(isVideo);
    if (!granted) return;

    try { await _cleanup().timeout(const Duration(seconds: 2)); } catch (_) {}
    try { await _initRenderers().timeout(const Duration(seconds: 2)); } catch (_) {}

    final senderDoc = await FirebaseFirestore.instance.collection('users').doc(sender.uid).get();
    final senderData = senderDoc.data() ?? {};
    final callerName = senderData['name'] ?? sender.displayName ?? 'TokChat User';
    final callerPhoto = senderData['photoUrl'] ?? '';

    final doc = FirebaseFirestore.instance.collection('calls').doc();
    isMuted = false;
    isCameraOff = false;
    isSpeakerOn = isVideo;
    callDuration = Duration.zero;

    activeCall = CallStateData(
      callId: doc.id,
      peerUid: receiverUid,
      peerName: receiverName,
      peerPhoto: receiverPhoto,
      isVideo: isVideo,
      isIncoming: false,
      status: 'ringing',
    );
    notifyListeners();

    try {
      await _setupMedia(isVideo);
      await Helper.setSpeakerphoneOn(isSpeakerOn);
      await _setupPC(doc, true);
      final offer = await _pc!.createOffer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': isVideo,
      });
      await _pc!.setLocalDescription(offer);
      await doc.set({
        'callerUid': sender.uid,
        'callerName': callerName,
        'callerPhoto': callerPhoto,
        'receiverUid': receiverUid,
        'receiverName': receiverName,
        'receiverPhoto': receiverPhoto,
        'isVideo': isVideo,
        'status': 'ringing',
        'offer': {'sdp': offer.sdp, 'type': offer.type},
        'createdAt': FieldValue.serverTimestamp(),
      });
      _listenIce(doc, 'calleeCandidates');
      _listenDoc(doc.id, true);
    } catch (e) {
      debugPrint('Start Call Error: $e');
      activeCall = CallStateData(
        callId: doc.id,
        peerUid: receiverUid,
        peerName: receiverName,
        peerPhoto: receiverPhoto,
        isVideo: isVideo,
        isIncoming: false,
        status: 'ringing',
      );
      notifyListeners();
    }
  }

  Future<void> listenForIncomingCalls() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    await _callSub?.cancel();
    _callSub = FirebaseFirestore.instance
        .collection('calls')
        .where('receiverUid', isEqualTo: uid)
        .where('status', isEqualTo: 'ringing')
        .snapshots()
        .listen((snap) {
      if (activeCall != null) return;
      for (final d in snap.docs) {
        final data = d.data();
        _ringtonePlayer.setReleaseMode(ReleaseMode.loop);
_ringtonePlayer.play(
  BytesSource(
    Uint8List.fromList([
      82,73,70,70,36,8,0,0,87,65,86,69,102,109,116,32,
      16,0,0,0,1,0,1,0,64,31,0,0,64,31,0,0,1,0,8,0,
      100,97,116,97,0,8,0,0,
      ...List.generate(2048, (i) => (i % 20 < 10) ? 200 : 50),
    ]),
  ),
);
        activeCall = CallStateData(
          callId: d.id,
          peerUid: '${data['callerUid'] ?? ''}',
          peerName: '${data['callerName'] ?? 'TokChat User'}',
          peerPhoto: '${data['callerPhoto'] ?? ''}',
          isVideo: data['isVideo'] == true,
          isIncoming: true,
          status: 'ringing',
        );
        notifyListeners();
        _listenDoc(d.id, false);
        break;
      }
    });
  }
  Future<void> acceptCall(String callId) async {
    try { await _ringtonePlayer.stop(); } catch (_) {}
    final doc = FirebaseFirestore.instance.collection('calls').doc(callId);
    final snap = await doc.get();
    if (!snap.exists) return;
    final data = snap.data()!;
    final isVideo = data['isVideo'] == true;
    final offer = data['offer'] as Map<String, dynamic>?;
    if (offer == null) return;

    final granted = await _requestCallPermissions(isVideo);
    if (!granted) {
      await declineCall(callId);
      return;
    }

    await _initRenderers();
    isMuted = false;
    isCameraOff = false;
    isSpeakerOn = isVideo;
    callDuration = Duration.zero;

    activeCall = CallStateData(
      callId: callId,
      peerUid: '${data['callerUid'] ?? ''}',
      peerName: '${data['callerName'] ?? 'TokChat User'}',
      peerPhoto: '${data['callerPhoto'] ?? ''}',
      isVideo: isVideo,
      isIncoming: true,
      status: 'connecting',
    );
    notifyListeners();

    try {
      await _setupMedia(isVideo);
      await Helper.setSpeakerphoneOn(isSpeakerOn);
      await _setupPC(doc, false);
       _listenIce(doc, 'callerCandidates');
      await _pc!.setRemoteDescription(RTCSessionDescription(offer['sdp'], offer['type']));
      _hasRemoteDesc = true;
      for (final c in _iceQueue) {
        await _pc!.addCandidate(c);
      }
      _iceQueue.clear();
      final ans = await _pc!.createAnswer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': isVideo,
      });
      await _pc!.setLocalDescription(ans);
      await doc.update({
        'status': 'accepted',
        'answer': {'sdp': ans.sdp, 'type': ans.type},
        'acceptedAt': FieldValue.serverTimestamp(),
      });
      
      _setConnected();
    } catch (e) {
      debugPrint('Accept Call Error: $e');
      await endCall(callId);
    }
  }

  Future<void> _saveCallLog(String peerUid, bool isVideo, bool isMissed) async {
    final myUid = FirebaseAuth.instance.currentUser?.uid;
    if (myUid == null || peerUid.isEmpty) return;
    List<String> ids = [myUid, peerUid];
    ids.sort();
    final roomId = ids.join('_');

    await FirebaseFirestore.instance.collection('chats').doc(roomId).set({
      'participants': ids,
      'lastMessage': isVideo ? 'Video call' : 'Audio call',
      'lastMessageTime': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await FirebaseFirestore.instance.collection('chats').doc(roomId).collection('messages').add({
      'senderId': myUid,
      'text': isMissed
          ? (isVideo ? 'Missed video call' : 'Missed audio call')
          : (isVideo ? 'Video call ended' : 'Audio call ended'),
      'type': 'call_log',
      'isVideoCall': isVideo,
      'isMissed': isMissed,
      'timestamp': FieldValue.serverTimestamp(),
    });
  }

  Future<void> declineCall(String callId) async {
    final current = activeCall;
    _cleanup();
    try {
      await FirebaseFirestore.instance.collection('calls').doc(callId).update({
        'status': 'declined',
        'endedAt': FieldValue.serverTimestamp(),
      });
      if (current != null) {
        await _saveCallLog(current.peerUid, current.isVideo, true);
      }
    } catch (_) {}
  }

  Future<void> endCall([String? callId]) async {
    final id = callId ?? activeCall?.callId;
    final current = activeCall;
    if (id != null) {
      try {
        await FirebaseFirestore.instance.collection('calls').doc(id).update({
          'status': 'ended',
          'endedAt': FieldValue.serverTimestamp(),
        });
        if (current != null && !current.isIncoming) {
          await _saveCallLog(current.peerUid, current.isVideo, current.status != 'connected');
        }
      } catch (_) {}
    }
    await _cleanup();
  }

  Future<void> _setupMedia(bool isVideo) async {
    _localStream = await navigator.mediaDevices.getUserMedia({
      'audio': {'echoCancellation': true, 'noiseSuppression': true, 'autoGainControl': true},
      'video': isVideo
          ? {
              'facingMode': 'user',
              'width': {'ideal': 1280},
              'height': {'ideal': 720},
              'frameRate': {'ideal': 30},
            }
          : false,
    });
    localRenderer.srcObject = _localStream;
  }

  Future<void> _setupPC(DocumentReference<Map<String, dynamic>> doc, bool isCaller) async {
    _hasRemoteDesc = false;
    _iceQueue.clear();
    _pc = await createPeerConnection(_rtcConfig);
    for (final t in _localStream?.getTracks() ?? []) {
      await _pc!.addTrack(t, _localStream!);
    }
    _pc!.onTrack = (e) {
      if (e.streams.isNotEmpty) {
        _remoteStream = e.streams.first;
        remoteRenderer.srcObject = _remoteStream;
        _setConnected();
      }
    };
    _pc!.onIceCandidate = (c) {
      if (c.candidate != null) {
        doc.collection(isCaller ? 'callerCandidates' : 'calleeCandidates').add({
          'candidate': c.candidate,
          'sdpMid': c.sdpMid,
          'sdpMLineIndex': c.sdpMLineIndex,
        });
      }
    };
    _pc!.onConnectionState = (s) {
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateConnected) _setConnected();
    };
  }
  
  void _listenDoc(String id, bool isCaller) {
    _docSub?.cancel();
    _docSub = FirebaseFirestore.instance.collection('calls').doc(id).snapshots().listen((snap) async {
      if (!snap.exists) {
        await _cleanup();
        return;
      }
      final data = snap.data()!;
      if (data['status'] == 'declined' || data['status'] == 'ended') {
        await _cleanup();
        return;
      }
      if (isCaller && data['status'] == 'accepted' && !_hasRemoteDesc && data['answer'] != null && _pc != null) {
        final ans = data['answer'];
        await _pc!.setRemoteDescription(RTCSessionDescription(ans['sdp'], ans['type']));
        _hasRemoteDesc = true;
        for (final c in _iceQueue) {
          await _pc!.addCandidate(c);
        }
        _iceQueue.clear();
        _setConnected();
      }
    });
  }

  void _listenIce(DocumentReference<Map<String, dynamic>> doc, String col) {
    _iceSub?.cancel();
    _iceSub = doc.collection(col).snapshots().listen((snap) async {
      for (final ch in snap.docChanges) {
        if (ch.type == DocumentChangeType.added && ch.doc.data() != null) {
          final d = ch.doc.data()!;
          final cand = RTCIceCandidate(d['candidate'], d['sdpMid'], d['sdpMLineIndex']);
          if (_hasRemoteDesc && _pc != null) {
            await _pc!.addCandidate(cand);
          } else {
            _iceQueue.add(cand);
          }
        }
      }
    });
  }

  void _setConnected() {
    if (activeCall == null || activeCall!.status == 'connected') return;
    activeCall = CallStateData(
      callId: activeCall!.callId,
      peerUid: activeCall!.peerUid,
      peerName: activeCall!.peerName,
      peerPhoto: activeCall!.peerPhoto,
      isVideo: activeCall!.isVideo,
      isIncoming: activeCall!.isIncoming,
      status: 'connected',
    );
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      callDuration += const Duration(seconds: 1);
      notifyListeners();
    });
    notifyListeners();
  }

  void toggleMute() {
    isMuted = !isMuted;
    _localStream?.getAudioTracks().forEach((t) => t.enabled = !isMuted);
    notifyListeners();
  }

  Future<void> toggleSpeaker() async {
    isSpeakerOn = !isSpeakerOn;
    await Helper.setSpeakerphoneOn(isSpeakerOn);
    notifyListeners();
  }

  Future<void> toggleCamera() async {
    if (activeCall != null && !activeCall!.isVideo) {
      final granted = await _requestCallPermissions(true);
      if (!granted) return;
      final videoStream = await navigator.mediaDevices.getUserMedia({
        'video': {'facingMode': 'user', 'width': {'ideal': 1280}, 'height': {'ideal': 720}},
      });
      final vTrack = videoStream.getVideoTracks().first;
      _localStream?.addTrack(vTrack);
      localRenderer.srcObject = _localStream;
      if (_pc != null && _localStream != null) {
        await _pc!.addTrack(vTrack, _localStream!);
        final offer = await _pc!.createOffer({'offerToReceiveAudio': true, 'offerToReceiveVideo': true});
        await _pc!.setLocalDescription(offer);
        await FirebaseFirestore.instance.collection('calls').doc(activeCall!.callId).update({
          'isVideo': true,
          'offer': {'sdp': offer.sdp, 'type': offer.type},
        });
      }
      activeCall = CallStateData(
        callId: activeCall!.callId,
        peerUid: activeCall!.peerUid,
        peerName: activeCall!.peerName,
        peerPhoto: activeCall!.peerPhoto,
        isVideo: true,
        isIncoming: activeCall!.isIncoming,
        status: activeCall!.status,
      );
      isCameraOff = false;
      isSpeakerOn = true;
      await Helper.setSpeakerphoneOn(true);
      notifyListeners();
      return;
    }
    isCameraOff = !isCameraOff;
    _localStream?.getVideoTracks().forEach((t) => t.enabled = !isCameraOff);
    notifyListeners();
  }

  void setMinimized(bool val) {
    isMinimized = val;
    notifyListeners();
  }

  void updateLocalVideoOffset(Offset delta, Size screenSize) {
    final dx = (localVideoOffset.dx + delta.dx).clamp(8.0, screenSize.width - 118.0);
    final dy = (localVideoOffset.dy + delta.dy).clamp(40.0, screenSize.height - 230.0);
    localVideoOffset = Offset(dx, dy);
    notifyListeners();
  }

  Future<void> toggleScreenLight() async {
    isScreenLightOn = !isScreenLightOn;
    try {
      if (isScreenLightOn) {
        await ScreenBrightness().setApplicationScreenBrightness(1.0);
      } else {
        await ScreenBrightness().resetApplicationScreenBrightness();
      }
    } catch (_) {}
    notifyListeners();
  }

  void setBeautyLevel(double val) {
    beautyLevel = val.clamp(0.0, 100.0);
    notifyListeners();
  }

  Future<void> switchCamera() async {
    final v = _localStream?.getVideoTracks() ?? [];
    if (v.isNotEmpty) await Helper.switchCamera(v.first);
  }

  Future<void> _cleanup() async {
    if (_disposing) return;
    _disposing = true;
    try {
      isMinimized = false;
      isScreenLightOn = false;
      beautyLevel = 0.0;
      try { ScreenBrightness().resetApplicationScreenBrightness(); } catch (_) {}
      _timer?.cancel();
      _timer = null;
      await _docSub?.cancel();
      _docSub = null;
      await _iceSub?.cancel();
      _iceSub = null;
      localRenderer.srcObject = null;
      remoteRenderer.srcObject = null;
      _localStream?.getTracks().forEach((t) => t.stop());
      await _localStream?.dispose();
      _localStream = null;
      _remoteStream?.getTracks().forEach((t) => t.stop());
      await _remoteStream?.dispose();
      _remoteStream = null;
      await _pc?.close();
      _pc = null;
      _iceQueue.clear();
      _hasRemoteDesc = false;
      activeCall = null;
      callDuration = Duration.zero;
      notifyListeners();
    } finally {
      _disposing = false;
    }
  }

  @override
  void dispose() {
    _callSub?.cancel();
    _cleanup();
    if (_renderersReady) {
      localRenderer.dispose();
      remoteRenderer.dispose();
    }
    super.dispose();
  }
}

class CallOverlayWrapper extends StatefulWidget {
  final Widget child;
  const CallOverlayWrapper({super.key, required this.child});
  @override
  State<CallOverlayWrapper> createState() => _CallOverlayWrapperState();
}

class _CallOverlayWrapperState extends State<CallOverlayWrapper> {
  @override
  void initState() {
    super.initState();
    CallController.instance.listenForIncomingCalls();
  }

  String _fmt(Duration d) =>
      '${d.inMinutes.remainder(60).toString().padLeft(2, '0')}:${d.inSeconds.remainder(60).toString().padLeft(2, '0')}';

@override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: CallController.instance,
      builder: (context, _) {
        final ctrl = CallController.instance;
        final call = ctrl.activeCall;
        return Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(fit: StackFit.expand, children: [
            widget.child,
            if (call != null && call.isIncoming && call.status == 'ringing')
              Material(
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFFF39C6B), Color(0xFFE07A4F), Color(0xFFD96B43)],
                    ),
                  ),
                  child: SafeArea(
                    child: Column(
                      children: [
                        const Spacer(flex: 2),
                        CircleAvatar(
                          radius: 56,
                          backgroundColor: Colors.white24,
                          backgroundImage: call.peerPhoto.isNotEmpty ? NetworkImage(call.peerPhoto) : null,
                          child: call.peerPhoto.isEmpty ? const Icon(Icons.person, size: 56, color: Colors.white) : null,
                        ),
                        const SizedBox(height: 18),
                        Text(call.peerName, style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        Text(
                          call.isVideo ? 'Video call from TokChat' : 'Audio call from TokChat',
                          style: const TextStyle(color: Colors.white70, fontSize: 16),
                        ),
                        const Spacer(flex: 3),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 52, vertical: 36),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                children: [
                                  GestureDetector(
                                    onTap: () => ctrl.declineCall(call.callId),
                                    child: const CircleAvatar(
                                      radius: 34,
                                      backgroundColor: Color(0xFFFF5722),
                                      child: Icon(Icons.close, color: Colors.white, size: 32),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  const Text('DECLINE', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: 0.8)),
                                ],
                              ),
                              Column(
                                children: [
                                  GestureDetector(
                                    onTap: () => ctrl.acceptCall(call.callId),
                                    child: const CircleAvatar(
                                      radius: 34,
                                      backgroundColor: Color(0xFF2ECC71),
                                      child: Icon(Icons.call, color: Colors.white, size: 32),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  const Text('ANSWER', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: 0.8)),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (call != null && (!call.isIncoming || call.status != 'ringing') && ctrl.isMinimized)
            Positioned(
              top: MediaQuery.of(context).padding.top + 8,
              left: 16,
              right: 16,
              child: GestureDetector(
                onTap: () => ctrl.setMinimized(false),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF00C853),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8)],
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.call, color: Colors.white, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Running Call • ${call.peerName} (${_fmt(ctrl.callDuration)})',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const Text('Return', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12)),
                    ],
                  ),
                ),
              ),
            ),
          if (call != null && (!call.isIncoming || call.status != 'ringing') && !ctrl.isMinimized)
            Material(
              color: const Color(0xFF101014),
              child: Stack(fit: StackFit.expand, children: [
                if (call.isVideo && call.status == 'connected')
                  RTCVideoView(ctrl.remoteRenderer, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
                else
                  Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFFF39C6B), Color(0xFFE07A4F), Color(0xFFC85A32)],
                      ),
                    ),
                  ),
                if (ctrl.beautyLevel > 0 && call.isVideo)
                  IgnorePointer(
                    child: Container(
                      color: Color.fromRGBO(255, 224, 210, (ctrl.beautyLevel / 100) * 0.22),
                    ),
                  ),
                if (ctrl.isScreenLightOn)
                  IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.white.withOpacity(0.92), width: 22),
                      ),
                    ),
                  ),
                SafeArea(
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      child: Row(
                        children: [
                          GestureDetector(
                            onTap: () => ctrl.setMinimized(true),
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: const BoxDecoration(color: Colors.black38, shape: BoxShape.circle),
                              child: const Icon(Icons.arrow_back, color: Colors.white, size: 22),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              call.peerName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                            ),
                          ),
                          if (call.isVideo && call.status == 'connected')
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(color: Colors.black38, borderRadius: BorderRadius.circular(12)),
                              child: Text(_fmt(ctrl.callDuration), style: const TextStyle(color: Colors.white, fontSize: 13)),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (!call.isVideo || call.status != 'connected')
                  SafeArea(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        CircleAvatar(
                          radius: 56,
                          backgroundColor: Colors.white24,
                          backgroundImage: call.peerPhoto.isNotEmpty ? NetworkImage(call.peerPhoto) : null,
                          child: call.peerPhoto.isEmpty ? const Icon(Icons.person, size: 58, color: Colors.white) : null,
                        ),
                        const SizedBox(height: 18),
                        Text(call.peerName, style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        Text(
                          call.status == 'connected' ? _fmt(ctrl.callDuration) : (call.status == 'ringing' ? 'Ringing...' : 'Calling...'),
                          style: const TextStyle(color: Colors.white70, fontSize: 15),
                        ),
                        const SizedBox(height: 80),
                      ],
                    ),
                  ),
                if (call.isVideo && !ctrl.isCameraOff)
                  Positioned(
                    left: ctrl.localVideoOffset.dx,
                    top: ctrl.localVideoOffset.dy,
                    width: 110,
                    height: 155,
                    child: GestureDetector(
                      onPanUpdate: (details) => ctrl.updateLocalVideoOffset(details.delta, MediaQuery.of(context).size),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Container(
                              color: Colors.black,
                              child: RTCVideoView(ctrl.localRenderer, mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
                            ),
                            if (ctrl.beautyLevel > 0)
                              Container(color: Color.fromRGBO(255, 224, 210, (ctrl.beautyLevel / 100) * 0.25)),
                          ],
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  bottom: MediaQuery.of(context).padding.bottom + 28,
                  left: 16,
                  right: 16,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                    decoration: BoxDecoration(color: const Color(0xFF1F2026), borderRadius: BorderRadius.circular(36)),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _btn(Icons.more_vert, ctrl.isScreenLightOn || ctrl.beautyLevel > 0, () {
                          showModalBottomSheet(
                            context: context,
                            backgroundColor: const Color(0xFF1F2026),
                            shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
                            builder: (ctx) => StatefulBuilder(
                              builder: (ctx, setSheetState) => Padding(
                                padding: const EdgeInsets.all(20),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SwitchListTile(
                                      title: const Text('Screen Light', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                                      subtitle: const Text('Brighten screen edge in dark', style: TextStyle(color: Colors.white60, fontSize: 12)),
                                      secondary: const Icon(Icons.wb_sunny_outlined, color: Colors.amber),
                                      value: ctrl.isScreenLightOn,
                                      onChanged: (_) async {
                                        await ctrl.toggleScreenLight();
                                        setSheetState(() {});
                                      },
                                    ),
                                    const Divider(color: Colors.white12),
                                    Row(
                                      children: [
                                        const Icon(Icons.face_retouching_natural, color: Color(0xFFFE2C55)),
                                        const SizedBox(width: 12),
                                        const Text('Beauty / Soft Glow', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                                        const Spacer(),
                                        Text('${ctrl.beautyLevel.round()}%', style: const TextStyle(color: Colors.white70)),
                                      ],
                                    ),
                                    Slider(
                                      min: 0,
                                      max: 100,
                                      activeColor: const Color(0xFFFE2C55),
                                      value: ctrl.beautyLevel,
                                      onChanged: (v) {
                                        ctrl.setBeautyLevel(v);
                                        setSheetState(() {});
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),
                        _btn(!call.isVideo || ctrl.isCameraOff ? Icons.videocam_off : Icons.videocam, !call.isVideo || ctrl.isCameraOff, ctrl.toggleCamera),
                        _btn(ctrl.isMuted ? Icons.mic_off : Icons.mic, ctrl.isMuted, ctrl.toggleMute),
                        if (call.isVideo) _btn(Icons.cameraswitch, false, ctrl.switchCamera),
                        _btn(ctrl.isSpeakerOn ? Icons.volume_up : Icons.volume_down, !ctrl.isSpeakerOn, ctrl.toggleSpeaker),
                        GestureDetector(
                          onTap: () => ctrl.endCall(call.callId),
                          child: const CircleAvatar(
                            radius: 24,
                            backgroundColor: Color(0xFFFF4500),
                            child: Icon(Icons.call_end, color: Colors.white, size: 22),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ]),
            ),
                ]),
              ),
          ]),
        );
      },
    );
  }

  Widget _btn(IconData icon, bool active, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: CircleAvatar(
          radius: 24,
          backgroundColor: active ? Colors.white24 : Colors.white,
          child: Icon(icon, color: active ? Colors.white : Colors.black, size: 24),
        ),
      );
}
