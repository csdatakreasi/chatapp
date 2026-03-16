import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:provider/provider.dart';
import 'package:just_audio/just_audio.dart';
import '../services/socket_service.dart';
import '../providers/auth_provider.dart';
import '../models/user.dart';
import '../screens/call_screen.dart';
import '../main.dart'; // Import MyApp to access navigatorKey

class CallWrapper extends StatefulWidget {
  final Widget child;

  const CallWrapper({super.key, required this.child});

  @override
  State<CallWrapper> createState() => _CallWrapperState();
}

class _CallWrapperState extends State<CallWrapper> {
  late SocketService _socketService;
  StreamSubscription? _callSubscription;
  final AudioPlayer _ringtonePlayer = AudioPlayer();
  bool _audioUnlocked = false;
  bool _isDialogShowing = false;

  @override
  void initState() {
    super.initState();
    _socketService = context.read<SocketService>();
    _initCallListener();
    _unlockAudio();
  }

  Future<void> _unlockAudio() async {
    if (kIsWeb && !_audioUnlocked) {
      try {
        // On web, we try to "prime" the player
        await _ringtonePlayer.setAsset('assets/sounds/ringtone.mp3');
        await _ringtonePlayer.setVolume(0);
        await _ringtonePlayer.play();
        await _ringtonePlayer.pause();
        await _ringtonePlayer.setVolume(1.0);
        _audioUnlocked = true;
        if (mounted) setState(() {});
        print('Audio unlocked in initState');
      } catch (e) {
        print('Audio unlock in initState deferred: User interaction required');
      }
    }
  }

  Future<void> _unlockAudioOnGesture() async {
    if (kIsWeb && !_audioUnlocked) {
      try {
        print('Attempting to unlock audio via gesture...');
        // Try both possible asset paths on web
        try {
          await _ringtonePlayer.setAsset('assets/sounds/ringtone.mp3');
        } catch (e) {
          print('First path failed, trying fallback path...');
          await _ringtonePlayer.setUrl('assets/sounds/ringtone.mp3');
        }
        
        await _ringtonePlayer.setVolume(0);
        await _ringtonePlayer.play();
        await _ringtonePlayer.pause();
        await _ringtonePlayer.setVolume(1.0);
        _audioUnlocked = true;
        if (mounted) setState(() {});
        print('Audio unlocked successfully via user gesture');
      } catch (e) {
        print('Audio unlock on gesture failed: $e');
      }
    }
  }

  void _initCallListener() {
    _callSubscription = _socketService.callStream.listen((data) {
      print('Call stream received data in CallWrapper: $data');
      _showCallDialog(data);
    });
  }

  Future<void> _playRingtone() async {
    try {
      if (kIsWeb && !_audioUnlocked) {
        print('Warning: Audio not unlocked yet, ringtone might not play');
        // We can't await this if it's not from a direct gesture, 
        // but we try anyway.
        _unlockAudioOnGesture();
      }
      
      String assetUrl = 'assets/sounds/ringtone.mp3';
      print('Playing ringtone: $assetUrl');
      
      await _ringtonePlayer.setVolume(1.0);
      
      try {
        await _ringtonePlayer.setAsset(assetUrl);
      } catch (e) {
        print('setAsset failed, trying setUrl: $e');
        // On Web release, relative path might need to be exact
        await _ringtonePlayer.setUrl(assetUrl);
      }

      await _ringtonePlayer.setLoopMode(LoopMode.one);
      await _ringtonePlayer.play();
      print('Ringtone is now playing');
    } catch (e, stack) {
      print('Error playing ringtone: $e');
      print('Stack trace: $stack');
    }
  }

  Future<void> _stopRingtone() async {
    try {
      await _ringtonePlayer.stop();
    } catch (e) {
      print('Error stopping ringtone: $e');
    }
  }

  void _showCallDialog(Map<String, dynamic> data) {
    if (_isDialogShowing) {
      print('Call dialog already showing, ignoring new call event');
      return;
    }

    final callerId = data['from'];
    final callerName = data['callerName'] ?? 'Unknown Caller';
    final offer = data['offer'];
    final isVideoCall = data['isVideo'] ?? false;

    print('Showing call dialog for: $callerName');
    _isDialogShowing = true;
    _playRingtone();

    // Use the global navigator key to ensure the dialog shows regardless of current route
    final navContext = MyApp.navigatorKey.currentContext;
    if (navContext == null) {
      print('Error: Navigator context is null, cannot show dialog');
      _isDialogShowing = false;
      _stopRingtone();
      return;
    }

    showDialog(
      context: navContext,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Row(
          children: [
            Icon(isVideoCall ? Icons.videocam : Icons.call, color: Colors.blue),
            const SizedBox(width: 10),
            Text(isVideoCall ? 'Incoming Video Call' : 'Incoming Audio Call'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircleAvatar(
              radius: 40,
              child: Icon(Icons.person, size: 50),
            ),
            const SizedBox(height: 20),
            Text(
              '$callerName',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            const Text('is calling you...'),
          ],
        ),
        actions: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              FloatingActionButton(
                heroTag: 'reject_btn',
                onPressed: () {
                  _isDialogShowing = false;
                  _stopRingtone();
                  final authProvider = navContext.read<AuthProvider>();
                  if (authProvider.user != null) {
                    final myId = authProvider.user!.id;
                    _socketService.socket?.emit('reject-call', {
                      'to': callerId,
                      'from': myId,
                    });
                  }
                  Navigator.of(dialogContext).pop();
                },
                backgroundColor: Colors.red,
                child: const Icon(Icons.call_end, color: Colors.white),
              ),
              FloatingActionButton(
                heroTag: 'accept_btn',
                onPressed: () {
                  _isDialogShowing = false;
                  _stopRingtone();
                  Navigator.of(dialogContext).pop();
                  
                  final callerUser = User(
                    id: callerId,
                    name: callerName,
                    email: '',
                  );
                  
                  Navigator.of(navContext).push(
                    MaterialPageRoute(
                      builder: (context) => CallScreen(
                        otherUser: callerUser,
                        isCaller: false,
                        offer: offer,
                        isVideo: isVideoCall,
                      ),
                    ),
                  );
                },
                backgroundColor: Colors.green,
                child: const Icon(Icons.call, color: Colors.white),
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],
      ),
    ).then((_) {
      _isDialogShowing = false;
    });
  }

  @override
  void dispose() {
    _callSubscription?.cancel();
    _ringtonePlayer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isAuthenticated = context.watch<AuthProvider>().isAuthenticated;
    
    return Stack(
      children: [
        Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) {
            if (kIsWeb && !_audioUnlocked) {
              _unlockAudioOnGesture();
            }
          },
          child: widget.child,
        ),
        if (kIsWeb && !_audioUnlocked && isAuthenticated)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Material(
              color: Colors.orange.withOpacity(0.9),
              child: SafeArea(
                child: InkWell(
                  onTap: _unlockAudioOnGesture,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
                    child: const Row(
                      children: [
                        Icon(Icons.volume_off, color: Colors.white),
                        SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Audio is blocked by browser. Tap here to enable ringtone.',
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                          ),
                        ),
                        Icon(Icons.touch_app, color: Colors.white),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
