import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

class CallStateData {
  final String callId, peerName, peerPhoto, status;
  final bool isVideo, isIncoming;
  const CallStateData({required this.callId, required this.peerName, required this.peerPhoto, required this.isVideo, required this.isIncoming, required this.status});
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
  final List<RTCIceCandidate> _iceQueue = [];
  CallStateData? activeCall;
  bool isMuted = false, isSpeakerOn = true, isCameraOff = false;
  Duration callDuration = Duration.zero;
  Timer? _timer;

  static const _rtcConfig = {
    'iceServers': [
      {'urls': 'stun:://google.com'},
      {'urls': 'stun:://google.com'},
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

  Future<void> startCall({required String receiverUid, required String receiverName, required String receiverPhoto, required bool isVideo}) async {
    final sender = FirebaseAuth.instance.currentUser;
    if (sender == null) return;
    await _cleanup();
    await _initRenderers();
    final doc = FirebaseFirestore.instance.collection('calls').doc();
    isMuted = false; isCameraOff = false; isSpeakerOn = isVideo; callDuration = Duration.zero;
    activeCall = CallStateData(callId: doc.id, peerName: receiverName, peerPhoto: receiverPhoto, isVideo: isVideo, isIncoming: false, status: 'ringing');
    notifyListeners();
    try {
      await _setupMedia(isVideo);
      await Helper.setSpeakerphoneOn(isSpeakerOn);
      await _setupPC(doc, true);
      final offer = await _pc!.createOffer({'offerToReceiveAudio': true, 'offerToReceiveVideo': isVideo});
      await _pc!.setLocalDescription(offer);
      await doc.set({
        'callerUid': sender.uid, 'callerName': sender.displayName ?? 'TokChat User', 'callerPhoto': sender.photoURL ?? '',
        'receiverUid': receiverUid, 'receiverName': receiverName, 'receiverPhoto': receiverPhoto,
        'isVideo': isVideo, 'status': 'ringing', 'offer': {'sdp': offer.sdp, 'type': offer.type}, 'createdAt': FieldValue.serverTimestamp(),
      });
      _listenIce(doc, 'calleeCandidates');
      _listenDoc(doc.id, true);
    } catch (_) { await endCall(doc.id); }
  }

  Future<void> listenForIncomingCalls() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    await _callSub?.cancel();
    _callSub = FirebaseFirestore.instance.collection('calls').where('receiverUid', isEqualTo: uid).where('status', isEqualTo: 'ringing').snapshots().listen((snap) {
      if (activeCall != null) return;
      for (final d in snap.docs) {
        final data = d.data();
        activeCall = CallStateData(callId: d.id, peerName: '${data['callerName'] ?? 'TokChat User'}', peerPhoto: '${data['callerPhoto'] ?? ''}', isVideo: data['isVideo'] == true, isIncoming: true, status: 'ringing');
        notifyListeners();
        _listenDoc(d.id, false);
        break;
      }
    });
  }

  Future<void> acceptCall(String callId) async {
    final doc = FirebaseFirestore.instance.collection('calls').doc(callId);
    final snap = await doc.get();
    if (!snap.exists) return;
    final data = snap.data()!;
    final isVideo = data['isVideo'] == true;
    final offer = data['offer'] as Map<String, dynamic>?;
    if (offer == null) return;
    await _initRenderers();
    isMuted = false; isCameraOff = false; isSpeakerOn = isVideo; callDuration = Duration.zero;
    activeCall = CallStateData(callId: callId, peerName: '${data['callerName'] ?? 'TokChat User'}', peerPhoto: '${data['callerPhoto'] ?? ''}', isVideo: isVideo, isIncoming: true, status: 'connecting');
    notifyListeners();
    try {
      await _setupMedia(isVideo);
      await Helper.setSpeakerphoneOn(isSpeakerOn);
      await _setupPC(doc, false);
      await _pc!.setRemoteDescription(RTCSessionDescription(offer['sdp'], offer['type']));
      _hasRemoteDesc = true;
      for (final c in _iceQueue) { await _pc!.addCandidate(c); }
      _iceQueue.clear();
      final ans = await _pc!.createAnswer({'offerToReceiveAudio': true, 'offerToReceiveVideo': isVideo});
      await _pc!.setLocalDescription(ans);
      await doc.update({'status': 'accepted', 'answer': {'sdp': ans.sdp, 'type': ans.type}, 'acceptedAt': FieldValue.serverTimestamp()});
      _listenIce(doc, 'callerCandidates');
      _setConnected();
    } catch (_) { await endCall(callId); }
  }

  Future<void> declineCall(String callId) async {
    try { await FirebaseFirestore.instance.collection('calls').doc(callId).update({'status': 'declined', 'endedAt': FieldValue.serverTimestamp()}); } catch (_) {}
    await _cleanup();
  }

  Future<void> endCall([String? callId]) async {
    final id = callId ?? activeCall?.callId;
    if (id != null) {
      try { await FirebaseFirestore.instance.collection('calls').doc(id).update({'status': 'ended', 'endedAt': FieldValue.serverTimestamp()}); } catch (_) {}
    }
    await _cleanup();
  }
  Future<void> _setupMedia(bool isVideo) async {
    _localStream = await navigator.mediaDevices.getUserMedia({
      'audio': {'echoCancellation': true, 'noiseSuppression': true, 'autoGainControl': true},
      'video': isVideo ? {'facingMode': 'user', 'width': {'min': 1280, 'ideal': 1920}, 'height': {'min': 720, 'ideal': 1080}, 'frameRate': {'min': 30, 'ideal': 60}} : false,
    });
    localRenderer.srcObject = _localStream;
  }

  Future<void> _setupPC(DocumentReference<Map<String, dynamic>> doc, bool isCaller) async {
    _hasRemoteDesc = false; _iceQueue.clear();
    _pc = await createPeerConnection(_rtcConfig);
    for (final t in _localStream?.getTracks() ?? []) { await _pc!.addTrack(t, _localStream!); }
    _pc!.onTrack = (e) {
      if (e.streams.isNotEmpty) { _remoteStream = e.streams.first; remoteRenderer.srcObject = _remoteStream; _setConnected(); }
    };
    _pc!.onIceCandidate = (c) {
      if (c.candidate != null) doc.collection(isCaller ? 'callerCandidates' : 'calleeCandidates').add({'candidate': c.candidate, 'sdpMid': c.sdpMid, 'sdpMLineIndex': c.sdpMLineIndex});
    };
    _pc!.onConnectionState = (s) {
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateConnected) _setConnected();
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed || s == RTCPeerConnectionState.RTCPeerConnectionStateClosed) endCall(doc.id);
    };
  }

  void _listenDoc(String id, bool isCaller) {
    _docSub?.cancel();
    _docSub = FirebaseFirestore.instance.collection('calls').doc(id).snapshots().listen((snap) async {
      if (!snap.exists) { await _cleanup(); return; }
      final data = snap.data()!;
      if (data['status'] == 'declined' || data['status'] == 'ended') { await _cleanup(); return; }
      if (isCaller && data['status'] == 'accepted' && !_hasRemoteDesc && data['answer'] != null && _pc != null) {
        final ans = data['answer'];
        await _pc!.setRemoteDescription(RTCSessionDescription(ans['sdp'], ans['type']));
        _hasRemoteDesc = true;
        for (final c in _iceQueue) { await _pc!.addCandidate(c); }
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
          if (_hasRemoteDesc && _pc != null) { await _pc!.addCandidate(cand); } else { _iceQueue.add(cand); }
        }
      }
    });
  }

  void _setConnected() {
    if (activeCall == null || activeCall!.status == 'connected') return;
    activeCall = CallStateData(callId: activeCall!.callId, peerName: activeCall!.peerName, peerPhoto: activeCall!.peerPhoto, isVideo: activeCall!.isVideo, isIncoming: activeCall!.isIncoming, status: 'connected');
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) { callDuration += const Duration(seconds: 1); notifyListeners(); });
    notifyListeners();
  }

  void toggleMute() { isMuted = !isMuted; _localStream?.getAudioTracks().forEach((t) => t.enabled = !isMuted); notifyListeners(); }
  Future<void> toggleSpeaker() async { isSpeakerOn = !isSpeakerOn; await Helper.setSpeakerphoneOn(isSpeakerOn); notifyListeners(); }
  void toggleCamera() { isCameraOff = !isCameraOff; _localStream?.getVideoTracks().forEach((t) => t.enabled = !isCameraOff); notifyListeners(); }
  Future<void> switchCamera() async { final v = _localStream?.getVideoTracks() ?? []; if (v.isNotEmpty) await Helper.switchCamera(v.first); }

  Future<void> _cleanup() async {
    if (_disposing) return;
    _disposing = true;
    try {
      _timer?.cancel(); _timer = null;
      await _docSub?.cancel(); _docSub = null;
      await _iceSub?.cancel(); _iceSub = null;
      localRenderer.srcObject = null; remoteRenderer.srcObject = null;
      _localStream?.getTracks().forEach((t) => t.stop()); await _localStream?.dispose(); _localStream = null;
      _remoteStream?.getTracks().forEach((t) => t.stop()); await _remoteStream?.dispose(); _remoteStream = null;
      await _pc?.close(); _pc = null;
      _iceQueue.clear(); _hasRemoteDesc = false; activeCall = null; callDuration = Duration.zero;
      notifyListeners();
    } finally { _disposing = false; }
  }

  @override
  void dispose() {
    _callSub?.cancel();
    _cleanup();
    if (_renderersReady) { localRenderer.dispose(); remoteRenderer.dispose(); }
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
  void initState() { super.initState(); CallController.instance.listenForIncomingCalls(); }

  String _fmt(Duration d) => '${d.inMinutes.remainder(60).toString().padLeft(2, '0')}:${d.inSeconds.remainder(60).toString().padLeft(2, '0')}';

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
              Positioned(
                top: MediaQuery.of(context).padding.top + 10, left: 12, right: 12,
                child: Material(
                  elevation: 10, borderRadius: BorderRadius.circular(18), color: const Color(0xFF1E1E1E),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(children: [
                      CircleAvatar(radius: 26, backgroundColor: const Color(0xFFFE2C55), backgroundImage: call.peerPhoto.isNotEmpty ? NetworkImage(call.peerPhoto) : null, child: call.peerPhoto.isEmpty ? const Icon(Icons.person, color: Colors.white) : null),
                      const SizedBox(width: 12),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(call.peerName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                        Text(call.isVideo ? 'TokChat 1080p HD Video Call...' : 'TokChat Voice Call...', style: const TextStyle(color: Colors.white70, fontSize: 13)),
                      ])),
                      CircleAvatar(backgroundColor: Colors.red, child: IconButton(onPressed: () => ctrl.declineCall(call.callId), icon: const Icon(Icons.call_end, color: Colors.white))),
                      const SizedBox(width: 10),
                      CircleAvatar(backgroundColor: Colors.green, child: IconButton(onPressed: () => ctrl.acceptCall(call.callId), icon: Icon(call.isVideo ? Icons.videocam : Icons.call, color: Colors.white))),
                    ]),
                  ),
                ),
              ),
            if (call != null && (!call.isIncoming || call.status != 'ringing'))
              Material(
                color: const Color(0xFF101014),
                child: Stack(fit: StackFit.expand, children: [
                  if (call.isVideo && call.status == 'connected') RTCVideoView(ctrl.remoteRenderer, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
                  else Container(decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF1F1C2C), Color(0xFF101014)]))),
                  if (!call.isVideo || call.status != 'connected')
                    SafeArea(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      CircleAvatar(radius: 54, backgroundColor: const Color(0xFFFE2C55), backgroundImage: call.peerPhoto.isNotEmpty ? NetworkImage(call.peerPhoto) : null, child: call.peerPhoto.isEmpty ? const Icon(Icons.person, size: 54, color: Colors.white) : null),
                      const SizedBox(height: 18),
                      Text(call.peerName, style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Text(call.status == 'connected' ? _fmt(ctrl.callDuration) : (call.status == 'connecting' ? 'Connecting...' : 'Ringing...'), style: const TextStyle(color: Colors.white70, fontSize: 16)),
                      const SizedBox(height: 80),
                    ])),
                  if (call.isVideo && call.status == 'connected')
                    Positioned(
                      top: MediaQuery.of(context).padding.top + 12, left: 16,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(call.peerName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                          const SizedBox(width: 8),
                          Text(_fmt(ctrl.callDuration), style: const TextStyle(color: Colors.greenAccent, fontSize: 13)),
                          const SizedBox(width: 8),
                          Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: const Color(0xFFFE2C55), borderRadius: BorderRadius.circular(6)), child: const Text('1080p HD', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold))),
                        ]),
                      ),
                    ),
                  if (call.isVideo && !ctrl.isCameraOff)
                    Positioned(top: MediaQuery.of(context).padding.top + 16, right: 16, width: 110, height: 155, child: ClipRRect(borderRadius: BorderRadius.circular(14), child: Container(color: Colors.black, child: RTCVideoView(ctrl.localRenderer, mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)))),
                  Positioned(
                    bottom: MediaQuery.of(context).padding.bottom + 28, left: 20, right: 20,
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                      decoration: BoxDecoration(color: Colors.black.withOpacity(0.65), borderRadius: BorderRadius.circular(32)),
                      child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                        _btn(ctrl.isMuted ? Icons.mic_off : Icons.mic, !ctrl.isMuted, ctrl.toggleMute),
                        if (call.isVideo) _btn(ctrl.isCameraOff ? Icons.videocam_off : Icons.videocam, !ctrl.isCameraOff, ctrl.toggleCamera),
                        if (call.isVideo) _btn(Icons.cameraswitch, true, ctrl.switchCamera),
                        if (!call.isVideo) _btn(ctrl.isSpeakerOn ? Icons.volume_up : Icons.hearing, ctrl.isSpeakerOn, ctrl.toggleSpeaker),
                        GestureDetector(onTap: () => ctrl.endCall(call.callId), child: const CircleAvatar(radius: 26, backgroundColor: Colors.red, child: Icon(Icons.call_end, color: Colors.white, size: 28))),
                      ]),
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
    child: CircleAvatar(radius: 24, backgroundColor: active ? Colors.white24 : Colors.white, child: Icon(icon, color: active ? Colors.white : Colors.black, size: 24)),
  );
}
