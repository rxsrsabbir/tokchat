import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

class CallStateData {
  final String callId;
  final String peerName;
  final String peerPhoto;
  final bool isVideo;
  final bool isIncoming;
  final String status; // 'ringing', 'connecting', 'connected'

  const CallStateData({
    required this.callId,
    required this.peerName,
    required this.peerPhoto,
    required this.isVideo,
    required this.isIncoming,
    required this.status,
  });
}

/// Controls outbound and inbound one-to-one 1080p Full HD WebRTC calls without lag.
class CallController extends ChangeNotifier {
  CallController._();
  static final CallController instance = CallController._();

  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  MediaStream? _remoteStream;

  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();
  bool _renderersInitialized = false;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _callSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _activeCallDocSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _iceSub;

  final List<RTCIceCandidate> _remoteIceQueue = [];
  bool _hasRemoteDescription = false;
  bool _isDisposing = false;

  CallStateData? activeCall;
  bool isMuted = false;
  bool isSpeakerOn = true;
  bool isCameraOff = false;
  Duration callDuration = Duration.zero;
  Timer? _durationTimer;

  static const Map<String, dynamic> _rtcConfig = {
    'iceServers': [
      {'urls': 'stun:://google.com'},
      {'urls': 'stun:://google.com'},
      {'urls': 'stun:://google.com'},
      {'urls': 'stun:://google.com'},
    ],
    'sdpSemantics': 'unified-plan',
  };

  Future<void> _ensureRenderers() async {
    if (!_renderersInitialized) {
      await localRenderer.initialize();
      await remoteRenderer.initialize();
      _renderersInitialized = true;
    }
  }

  Future<void> startCall({
    required String receiverUid,
    required String receiverName,
    required String receiverPhoto,
    required bool isVideo,
  }) async {
    final sender = FirebaseAuth.instance.currentUser;
    if (sender == null) return;

    await _cleanupResources();
    await _ensureRenderers();

    final callDoc = FirebaseFirestore.instance.collection('calls').doc();
    final callId = callDoc.id;

    isMuted = false;
    isCameraOff = false;
    isSpeakerOn = isVideo;
    callDuration = Duration.zero;

    activeCall = CallStateData(
      callId: callId,
      peerName: receiverName,
      peerPhoto: receiverPhoto,
      isVideo: isVideo,
      isIncoming: false,
      status: 'ringing',
    );
    notifyListeners();

    try {
      await _prepareLocalStream(isVideo);
      await Helper.setSpeakerphoneOn(isSpeakerOn);
      await _createPeerConnection(callDoc, isCaller: true);

      final offer = await _peerConnection!.createOffer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': isVideo,
      });
      await _peerConnection!.setLocalDescription(offer);

      await callDoc.set({
        'callerUid': sender.uid,
        'callerName': sender.displayName ?? 'TokChat User',
        'callerPhoto': sender.photoURL ?? '',
        'receiverUid': receiverUid,
        'receiverName': receiverName,
        'receiverPhoto': receiverPhoto,
        'isVideo': isVideo,
        'status': 'ringing',
        'offer': {'sdp': offer.sdp, 'type': offer.type},
        'createdAt': FieldValue.serverTimestamp(),
      });

      _listenToCalleeIceCandidates(callDoc);
      _listenForCallDocChanges(callId, isCaller: true);
    } catch (_) {
      await endCall(callId);
    }
  }

  Future<void> listenForIncomingCalls() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    await _callSubscription?.cancel();
    _callSubscription = FirebaseFirestore.instance
        .collection('calls')
        .where('receiverUid', isEqualTo: uid)
        .where('status', isEqualTo: 'ringing')
        .snapshots()
        .listen((snapshot) {
      if (activeCall != null) return;
      for (final doc in snapshot.docs) {
        final data = doc.data();
        activeCall = CallStateData(
          callId: doc.id,
          peerName: (data['callerName'] ?? 'TokChat User').toString(),
          peerPhoto: (data['callerPhoto'] ?? '').toString(),
          isVideo: data['isVideo'] == true,
          isIncoming: true,
          status: 'ringing',
        );
        notifyListeners();
        _listenForCallDocChanges(doc.id, isCaller: false);
        break;
      }
    });
  }

  Future<void> acceptCall(String callId) async {
    final callDoc = FirebaseFirestore.instance.collection('calls').doc(callId);
    final snapshot = await callDoc.get();
    if (!snapshot.exists) return;

    final data = snapshot.data()!;
    final isVideo = data['isVideo'] == true;
    final offerData = data['offer'] as Map<String, dynamic>?;
    if (offerData == null) return;

    await _ensureRenderers();

    isMuted = false;
    isCameraOff = false;
    isSpeakerOn = isVideo;
    callDuration = Duration.zero;

    activeCall = CallStateData(
      callId: callId,
      peerName: (data['callerName'] ?? 'TokChat User').toString(),
      peerPhoto: (data['callerPhoto'] ?? '').toString(),
      isVideo: isVideo,
      isIncoming: true,
      status: 'connecting',
    );
    notifyListeners();

    try {
      await _prepareLocalStream(isVideo);
      await Helper.setSpeakerphoneOn(isSpeakerOn);
      await _createPeerConnection(callDoc, isCaller: false);

      await _peerConnection!.setRemoteDescription(
        RTCSessionDescription(offerData['sdp'], offerData['type']),
      );
      _hasRemoteDescription = true;
      await _drainRemoteIceQueue();

      final answer = await _peerConnection!.createAnswer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': isVideo,
      });
      await _peerConnection!.setLocalDescription(answer);

      await callDoc.update({
        'status': 'accepted',
        'answer': {'sdp': answer.sdp, 'type': answer.type},
        'acceptedAt': FieldValue.serverTimestamp(),
      });

      _listenToCallerIceCandidates(callDoc);
      _markConnected();
    } catch (_) {
      await endCall(callId);
    }
  }

  Future<void> declineCall(String callId) async {
    try {
      await FirebaseFirestore.instance.collection('calls').doc(callId).update({
        'status': 'declined',
        'endedAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
    await _cleanupResources();
  }

  Future<void> endCall([String? callId]) async {
    final targetId = callId ?? activeCall?.callId;
    if (targetId != null) {
      try {
        await FirebaseFirestore.instance.collection('calls').doc(targetId).update({
          'status': 'ended',
          'endedAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {}
    }
    await _cleanupResources();
  }

  Future<void> _prepareLocalStream(bool isVideo) async {
    _localStream = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': isVideo
          ? {
              'facingMode': 'user',
              'width': {'min': 1280, 'ideal': 1920},
              'height': {'min': 720, 'ideal': 1080},
              'frameRate': {'min': 30, 'ideal': 60},
            }
          : false,
    });
    localRenderer.srcObject = _localStream;
  }

  Future<void> _createPeerConnection(
    DocumentReference<Map<String, dynamic>> callDoc, {
    required bool isCaller,
  }) async {
    _hasRemoteDescription = false;
    _remoteIceQueue.clear();

    _peerConnection = await createPeerConnection(_rtcConfig);

    if (_localStream != null) {
      for (final track in _localStream!.getTracks()) {
        await _peerConnection!.addTrack(track, _localStream!);
      }
    }

    _peerConnection!.onTrack = (RTCTrackEvent event) {
      if (event.streams.isNotEmpty) {
        _remoteStream = event.streams.first;
        remoteRenderer.srcObject = _remoteStream;
        _markConnected();
      }
    };

    _peerConnection!.onIceCandidate = (RTCIceCandidate candidate) {
      if (candidate.candidate == null) return;
      final subCol = isCaller ? 'callerCandidates' : 'calleeCandidates';
      callDoc.collection(subCol).add({
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      });
    };

    _peerConnection!.onConnectionState = (RTCPeerConnectionState state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _markConnected();
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        endCall(callDoc.id);
      }
    };
  }

  void _listenForCallDocChanges(String callId, {required bool isCaller}) {
    _activeCallDocSub?.cancel();
    _activeCallDocSub = FirebaseFirestore.instance
        .collection('calls')
        .doc(callId)
        .snapshots()
        .listen((snapshot) async {
      if (!snapshot.exists) {
        await _cleanupResources();
        return;
      }
      final data = snapshot.data()!;
      final status = data['status'];

      if (status == 'declined' || status == 'ended') {
        await _cleanupResources();
        return;
      }

      if (isCaller && status == 'accepted' && !_hasRemoteDescription) {
        final answerData = data['answer'] as Map<String, dynamic>?;
        if (answerData != null && _peerConnection != null) {
