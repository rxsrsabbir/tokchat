import 'dart:async';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Controls outbound and inbound one-to-one WebRTC calls.
class CallController {
  CallController._();
  static final CallController instance = CallController._();

  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _callSubscription;

  Future<void> startCall({
    required String receiverUid,
    required String receiverName,
    required String receiverPhoto,
    required bool isVideo,
  }) async {
    final sender = FirebaseAuth.instance.currentUser;
    if (sender == null) return;

    await _disposeCall();
    final callId = FirebaseFirestore.instance.collection('calls').doc().id;

    await FirebaseFirestore.instance.collection('calls').doc(callId).set({
      'callerUid': sender.uid,
      'callerName': sender.displayName ?? 'TokChat User',
      'callerPhoto': sender.photoURL ?? '',
      'receiverUid': receiverUid,
      'receiverName': receiverName,
      'receiverPhoto': receiverPhoto,
      'isVideo': isVideo,
      'status': 'ringing',
      'createdAt': FieldValue.serverTimestamp(),
    });

    await _prepareLocalStream(isVideo);
    await _listenForCallEvents(callId);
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
        .listen((snapshot) async {
      for (final change in snapshot.docChanges) {
        if (change.type == DocumentChangeType.added) {
          await _listenForCallEvents(change.doc.id);
        }
      }
    });
  }

  Future<void> acceptCall(String callId) async {
    final callRef = FirebaseFirestore.instance.collection('calls').doc(callId);
    final call = await callRef.get();
    if (!call.exists) return;

    final isVideo = call.data()?['isVideo'] == true;
    await callRef.update({'status': 'accepted', 'acceptedAt': FieldValue.serverTimestamp()});
    await _prepareLocalStream(isVideo);
  }

  Future<void> declineCall(String callId) async {
    await FirebaseFirestore.instance.collection('calls').doc(callId).update({
      'status': 'declined',
      'endedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> endCall(String callId) async {
    await FirebaseFirestore.instance.collection('calls').doc(callId).update({
      'status': 'ended',
      'endedAt': FieldValue.serverTimestamp(),
    });
    await _disposeCall();
  }

  Future<void> _listenForCallEvents(String callId) async {
    FirebaseFirestore.instance.collection('calls').doc(callId).snapshots().listen((snapshot) {
      if (!snapshot.exists) return;
      final status = snapshot.data()?['status'];
      if (status == 'declined' || status == 'ended') {
        _disposeCall();
      }
    });
  }

  Future<void> _prepareLocalStream(bool isVideo) async {
    _localStream = await navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': isVideo
          ? {'facingMode': 'user', 'width': 1280, 'height': 720}
          : false,
    });
  }

  Future<void> _disposeCall() async {
    await _localStream?.dispose();
    _localStream = null;
    await _peerConnection?.close();
    _peerConnection = null;
  }

  void dispose() {
    _callSubscription?.cancel();
    _disposeCall();
  }
}

/// Keeps incoming-call listeners and an incoming-call overlay mounted while
/// the authenticated app is visible.
class CallOverlayWrapper extends StatefulWidget {
  final Widget child;
  const CallOverlayWrapper({super.key, required this.child});

  @override
  State<CallOverlayWrapper> createState() => _CallOverlayWrapperState();
}

class _CallOverlayWrapperState extends State<CallOverlayWrapper> {
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _incomingCalls;
  String? _visibleCallId;
  Map<String, dynamic>? _visibleCall;

  @override
  void initState() {
    super.initState();
    _listenForIncomingCalls();
  }

  @override
  void dispose() {
    _incomingCalls?.cancel();
    super.dispose();
  }

  Future<void> _listenForIncomingCalls() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    _incomingCalls = FirebaseFirestore.instance
        .collection('calls')
        .where('receiverUid', isEqualTo: uid)
        .where('status', isEqualTo: 'ringing')
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;
      if (snapshot.docs.isEmpty) {
        if (_visibleCallId != null) {
          setState(() {
            _visibleCallId = null;
            _visibleCall = null;
          });
        }
        return;
      }

      final doc = snapshot.docs.first;
      setState(() {
        _visibleCallId = doc.id;
        _visibleCall = doc.data();
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (_visibleCallId != null && _visibleCall != null)
            Positioned(
              top: MediaQuery.of(context).padding.top + 8,
              left: 12,
              right: 12,
              child: Material(
                elevation: 8,
                borderRadius: BorderRadius.circular(16),
                color: Theme.of(context).colorScheme.surface,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundImage: (_visibleCall!['callerPhoto'] ?? '').toString().isNotEmpty
                            ? NetworkImage(_visibleCall!['callerPhoto'])
                            : null,
                        child: (_visibleCall!['callerPhoto'] ?? '').toString().isEmpty
                            ? const Icon(Icons.person)
                            : null,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_visibleCall!['callerName'] ?? 'Incoming call', style: const TextStyle(fontWeight: FontWeight.bold)),
                            Text(_visibleCall!['isVideo'] == true ? 'Video call' : 'Voice call'),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Decline',
                        onPressed: () => CallController.instance.declineCall(_visibleCallId!),
                        icon: const Icon(Icons.call_end, color: Colors.red),
                      ),
                      IconButton(
                        tooltip: 'Accept',
                        onPressed: () => CallController.instance.acceptCall(_visibleCallId!),
                        icon: const Icon(Icons.call, color: Colors.green),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
