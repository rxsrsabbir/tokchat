import 'dart:typed_data';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:audioplayers/audioplayers.dart';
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
    try { await _ringtonePlayer.stop(); } catch (_) {}
    final current = activeCall;
    try {
      await FirebaseFirestore.instance.collection('calls').doc(callId).update({
        'status': 'declined',
        'endedAt': FieldValue.serverTimestamp(),
      });
      if (current != null) {
        await _saveCallLog(current.peerUid, current.isVideo, true);
      }
    } catch (_) {}
    await _cleanup();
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

  void toggleCamera() {
    isCameraOff = !isCameraOff;
    _localStream?.getVideoTracks().forEach((t) => t.enabled = !isCameraOff);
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
            if (call != null && (!call.isIncoming || call.status != 'ringing'))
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
                          colors: [Color(0xFFF39C6B), Color(0xFFE07A4F), Color(0xFFD96B43)],
                        ),
                      ),
                    ),
                  SafeArea(
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        child: Row(
                          children: [
                            const Icon(Icons.arrow_back, color: Colors.white, size: 24),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                call.peerName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600),
                              ),
                            ),
                            if (call.isVideo && call.status == 'connected')
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(12)),
                                child: Text(_fmt(ctrl.callDuration), style: const TextStyle(color: Colors.greenAccent, fontSize: 13)),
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
                            child: call.peerPhoto.isEmpty ? const Icon(Icons.person, size: 56, color: Colors.white) : null,
                          ),
                          const SizedBox(height: 18),
                          Text(call.peerName, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          Text(
                            call.status == 'connected' ? _fmt(ctrl.callDuration) : (call.status == 'ringing' ? 'Ringing...' : 'Calling...'),
                            style: const TextStyle(color: Colors.white70, fontSize: 16),
                          ),
                          const SizedBox(height: 80),
                        ],
                      ),
                    ),
                  if (call.isVideo && !ctrl.isCameraOff)
                    Positioned(
                      top: MediaQuery.of(context).padding.top + 54,
                      right: 16,
                      width: 110,
                      height: 155,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Container(color: Colors.black, child: RTCVideoView(ctrl.localRenderer, mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)),
                      ),
                    ),
                  Positioned(
                    bottom: MediaQuery.of(context).padding.bottom + 28,
                    left: 20,
                    right: 20,
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                      decoration: BoxDecoration(color: const Color(0xFF3E2419).withOpacity(0.88), borderRadius: BorderRadius.circular(36)),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _btn(ctrl.isCameraOff ? Icons.videocam_off : Icons.videocam, !ctrl.isCameraOff, ctrl.toggleCamera),
                          _btn(ctrl.isMuted ? Icons.mic_off : Icons.mic, !ctrl.isMuted, ctrl.toggleMute),
                          if (call.isVideo) _btn(Icons.cameraswitch, true, ctrl.switchCamera),
                          _btn(ctrl.isSpeakerOn ? Icons.volume_up : Icons.hearing, ctrl.isSpeakerOn, ctrl.toggleSpeaker),
                          GestureDetector(
                            onTap: () => ctrl.endCall(call.callId),
                            child: const CircleAvatar(
                              radius: 24,
                              backgroundColor: Color(0xFFFF4500),
                              child: Icon(Icons.call_end, color: Colors.white, size: 24),
                            ),
                          ),
                        ],
                      ),
                    ),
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
