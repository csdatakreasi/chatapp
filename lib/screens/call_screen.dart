import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:provider/provider.dart';
import '../services/socket_service.dart';
import '../providers/auth_provider.dart';
import '../models/user.dart';

class CallScreen extends StatefulWidget {
  final User otherUser;
  final bool isCaller;
  final bool isVideo;
  final dynamic offer;

  const CallScreen({
    super.key,
    required this.otherUser,
    required this.isCaller,
    this.isVideo = false,
    this.offer,
  });

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  final _localRenderer = RTCVideoRenderer();
  final _remoteRenderer = RTCVideoRenderer();
  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  bool _isMuted = false;
  bool _isSpeakerOn = true;
  bool _isVideoOn = true;
  bool _isConnected = false;
  bool _isDisposed = false;

  final Map<String, dynamic> _iceServers = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
      {'urls': 'stun:stun2.l.google.com:19302'},
      {'urls': 'stun:stun3.l.google.com:19302'},
      {'urls': 'stun:stun4.l.google.com:19302'},
      {'urls': 'stun:stun.services.mozilla.com:3478'},
    ]
  };

  late final Map<String, dynamic> _config = {
    'mandatory': {
      'OfferToReceiveAudio': true,
      'OfferToReceiveVideo': widget.isVideo,
    },
    'optional': [],
  };

  @override
  void initState() {
    super.initState();
    _isVideoOn = widget.isVideo;
    if (!widget.isVideo) {
      _isSpeakerOn = true;
    }
    _initRenderers();
  }

  Future<void> _initRenderers() async {
    await _localRenderer.initialize();
    await _remoteRenderer.initialize();
    _startCall();
  }

  Future<void> _startCall() async {
    final socketService = context.read<SocketService>();
    final socket = socketService.socket;
    final myId = context.read<AuthProvider>().user!.id;
    final myName = context.read<AuthProvider>().user!.name;

    _peerConnection = await createPeerConnection(_iceServers, _config);

    _peerConnection!.onIceCandidate = (candidate) {
      if (candidate != null) {
        socket?.emit('ice-candidate', {
          'to': widget.otherUser.id,
          'from': myId,
          'candidate': candidate.toMap(),
        });
      }
    };

    _peerConnection!.onTrack = (event) {
      print('onTrack received: ${event.track.kind}, streams: ${event.streams.length}');
      if (event.streams.isNotEmpty) {
        final remoteStream = event.streams[0];
        setState(() {
          _remoteRenderer.srcObject = remoteStream;
          _isConnected = true;
        });
        
        if (event.track.kind == 'audio') {
          print('Audio track received from remote');
          event.track.enabled = true;
          remoteStream.getAudioTracks().forEach((track) {
            track.enabled = true;
            print('Audio track enabled: ${track.enabled}');
          });
        }
      }
    };

    _peerConnection!.onConnectionState = (state) {
      print('Connection State: $state');
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        _endCallLocally('Connection lost');
      }
    };

    // Get local stream
    final Map<String, dynamic> mediaConstraints = {
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': widget.isVideo ? {
        'facingMode': 'user',
        'width': {'ideal': 1280},
        'height': {'ideal': 720},
      } : false,
    };
    
    try {
      _localStream = await navigator.mediaDevices.getUserMedia(mediaConstraints);
      _localStream!.getTracks().forEach((track) {
        _peerConnection!.addTrack(track, _localStream!);
        if (track.kind == 'audio') {
          track.enabled = true;
          print('Local audio track enabled: ${track.enabled}');
        }
      });
      setState(() {
        _localRenderer.srcObject = _localStream;
      });
    } catch (e) {
      print('Error getting user media: $e');
      _endCallLocally('Media access failed');
      return;
    }

    // Handle signaling with specific named listeners to allow removal
    socket?.off('answer-made');
    socket?.off('ice-candidate');
    socket?.off('call-rejected');
    socket?.off('call-ended');

    socket?.on('answer-made', (data) async {
      if (_isDisposed) return;
      final answer = RTCSessionDescription(data['answer']['sdp'], data['answer']['type']);
      await _peerConnection!.setRemoteDescription(answer);
    });

    socket?.on('ice-candidate', (data) async {
      if (_isDisposed) return;
      final candidate = RTCIceCandidate(
        data['candidate']['candidate'],
        data['candidate']['sdpMid'],
        data['candidate']['sdpMLineIndex'],
      );
      await _peerConnection!.addCandidate(candidate);
    });

    socket?.on('call-rejected', (_) => _endCallLocally('Call Rejected'));
    socket?.on('call-ended', (_) => _endCallLocally('Call Ended'));

    if (widget.isCaller) {
      final offer = await _peerConnection!.createOffer();
      await _peerConnection!.setLocalDescription(offer);
      socket?.emit('call-user', {
        'to': widget.otherUser.id,
        'from': myId,
        'callerName': myName,
        'offer': offer.toMap(),
        'isVideo': widget.isVideo, // Inform receiver about video
      });
    } else {
      // Receiver side
      final remoteOffer = RTCSessionDescription(widget.offer['sdp'], widget.offer['type']);
      await _peerConnection!.setRemoteDescription(remoteOffer);
      final answer = await _peerConnection!.createAnswer();
      await _peerConnection!.setLocalDescription(answer);
      socket?.emit('make-answer', {
        'to': widget.otherUser.id,
        'from': myId,
        'answer': answer.toMap(),
      });
    }
  }

  void _endCall() {
    final socket = context.read<SocketService>().socket;
    final myId = context.read<AuthProvider>().user!.id;
    socket?.emit('end-call', {
      'to': widget.otherUser.id,
      'from': myId,
    });
    _endCallLocally('Call Ended');
  }

  void _endCallLocally(String message) {
    if (_isDisposed) return;
    _isDisposed = true;

    final socket = context.read<SocketService>().socket;
    socket?.off('answer-made');
    socket?.off('ice-candidate');
    socket?.off('call-rejected');
    socket?.off('call-ended');

    _localStream?.getTracks().forEach((track) => track.stop());
    _localStream?.dispose();
    _peerConnection?.close();
    _localRenderer.srcObject = null;
    _remoteRenderer.srcObject = null;
    
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      Navigator.of(context).maybePop();
    }
  }

  void _toggleMute() {
    if (_localStream != null) {
      final audioTrack = _localStream!.getAudioTracks()[0];
      _isMuted = !_isMuted;
      audioTrack.enabled = !_isMuted;
      setState(() {});
    }
  }

  void _toggleVideo() {
    if (_localStream != null && widget.isVideo) {
      final videoTracks = _localStream!.getVideoTracks();
      if (videoTracks.isNotEmpty) {
        _isVideoOn = !_isVideoOn;
        videoTracks[0].enabled = _isVideoOn;
        setState(() {});
      }
    }
  }

  void _switchCamera() {
    if (_localStream != null && widget.isVideo) {
      final videoTracks = _localStream!.getVideoTracks();
      if (videoTracks.isNotEmpty) {
        Helper.switchCamera(videoTracks[0]);
      }
    }
  }

  void _toggleSpeaker() {
    _isSpeakerOn = !_isSpeakerOn;
    if (_localStream != null && _localStream!.getAudioTracks().isNotEmpty) {
      try {
        _localStream!.getAudioTracks()[0].enableSpeakerphone(_isSpeakerOn);
      } catch (e) {
        print('Speaker toggle error: $e');
      }
    }
    setState(() {});
  }

  @override
  void dispose() {
    if (!_isDisposed) {
      _endCallLocally('Call ended');
    }
    _localRenderer.dispose();
    _remoteRenderer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // Remote Video
          if (widget.isVideo && _isConnected)
            Positioned.fill(
              child: RTCVideoView(
                _remoteRenderer,
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
              ),
            ),
          
          // Audio Call Overlay
          if (!widget.isVideo || !_isConnected)
            Positioned.fill(
              child: Container(
                color: Colors.blueGrey[900],
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircleAvatar(
                      radius: 60,
                      backgroundColor: Colors.blue,
                      child: Text(
                        widget.otherUser.name[0].toUpperCase(),
                        style: const TextStyle(fontSize: 40, color: Colors.white),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      widget.otherUser.name,
                      style: const TextStyle(fontSize: 24, color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _isConnected ? 'Connected' : (widget.isCaller ? 'Calling...' : 'Inbound Call'),
                      style: const TextStyle(fontSize: 16, color: Colors.white70),
                    ),
                  ],
                ),
              ),
            ),

          // Local Video (Small window)
          if (widget.isVideo)
            Positioned(
              right: 20,
              top: 20,
              width: 120,
              height: 160,
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white, width: 2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: _isVideoOn 
                    ? RTCVideoView(
                        _localRenderer,
                        mirror: true,
                        objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                      )
                    : Container(color: Colors.black, child: const Icon(Icons.videocam_off, color: Colors.white)),
                ),
              ),
            ),

          // Controls
          Positioned(
            left: 0,
            right: 0,
            bottom: 40,
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _CallActionButton(
                      icon: _isMuted ? Icons.mic_off : Icons.mic,
                      onPressed: _toggleMute,
                      color: _isMuted ? Colors.red : Colors.white24,
                    ),
                    if (widget.isVideo)
                      _CallActionButton(
                        icon: _isVideoOn ? Icons.videocam : Icons.videocam_off,
                        onPressed: _toggleVideo,
                        color: _isVideoOn ? Colors.white24 : Colors.red,
                      ),
                    _CallActionButton(
                      icon: Icons.call_end,
                      onPressed: _endCall,
                      color: Colors.red,
                      iconSize: 32,
                    ),
                    if (widget.isVideo)
                      _CallActionButton(
                        icon: Icons.switch_camera,
                        onPressed: _switchCamera,
                        color: Colors.white24,
                      ),
                    _CallActionButton(
                      icon: _isSpeakerOn ? Icons.volume_up : Icons.volume_off,
                      onPressed: _toggleSpeaker,
                      color: _isSpeakerOn ? Colors.blue : Colors.white24,
                    ),
                  ],
                ),
              ],
            ),
          ),
          
          // Header
          if (widget.isVideo && _isConnected)
            Positioned(
              left: 20,
              top: 40,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.otherUser.name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      shadows: [Shadow(blurRadius: 10, color: Colors.black)],
                    ),
                  ),
                  const Text(
                    'Connected',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 14,
                      shadows: [Shadow(blurRadius: 10, color: Colors.black)],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _CallActionButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onPressed;
  final Color color;
  final double iconSize;

  const _CallActionButton({
    required this.icon,
    required this.onPressed,
    required this.color,
    this.iconSize = 24,
  });

  @override
  Widget build(BuildContext context) {
    return RawMaterialButton(
      onPressed: onPressed,
      shape: const CircleBorder(),
      elevation: 2.0,
      fillColor: color,
      padding: const EdgeInsets.all(15.0),
      child: Icon(icon, color: Colors.white, size: iconSize),
    );
  }
}
