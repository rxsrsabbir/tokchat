import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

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
  final List<RTCIceCandidate> _iceQueue = [];
  CallStateData? activeCall;
  bool isMuted = false, isSpeakerOn = true, isCameraOff = false;
  Duration callDuration = Duration.zero;
  Timer? _timer;

  static const _rtcConfig = {
    'iceServers': [
      {'urls': 'stun:://google.com'},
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

    await _cleanup();
    await _initRenderers();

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
      await endCall(doc.id);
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
      _listenIce(doc, 'callerCandidates');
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
