import 'dart:io';
import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:video_player/video_player.dart';
import 'package:permission_handler/permission_handler.dart';
import '../models/message.dart';
import '../models/user.dart';
import '../providers/auth_provider.dart';
import '../services/chat_service.dart';
import '../services/socket_service.dart';
import '../services/api_service.dart';
import 'profile_screen.dart';
import 'call_screen.dart';

class ChatScreen extends StatefulWidget {
  final User? receiverUser;

  const ChatScreen({super.key, this.receiverUser});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<Message> _messages = [];
  final ImagePicker _imagePicker = ImagePicker();
  final ChatService _chatService = ChatService();
  late SocketService _socketService;
  StreamSubscription? _socketSubscription;
  StreamSubscription? _statusSubscription;
  StreamSubscription? _typingSubscription;
  StreamSubscription? _deleteMessageSubscription;
  StreamSubscription? _deleteConversationSubscription;
  Timer? _typingTimer;
  bool _isSending = false;
  bool _isLoading = true;
  bool _isReceiverTyping = false;
  late User _receiverUser;

  static const String _botId = '00000000-0000-0000-0000-000000000000';

  String get _receiverId => widget.receiverUser?.id ?? _botId;
  String get _receiverName => widget.receiverUser?.name ?? 'Chat Bot';

  @override
  void initState() {
    super.initState();
    _socketService = context.read<SocketService>();
    _receiverUser = widget.receiverUser ?? User(
      id: _botId,
      name: 'Chat Bot',
      email: 'bot@chatapp.com',
      isOnline: true,
    );
    _loadChatHistory();
    _initSocket();
    _markAsRead();
  }

  void _markAsRead() {
    if (widget.receiverUser != null) {
      _chatService.markMessagesAsRead(_receiverId);
    }
  }

  void _initSocket() {
    final authProvider = context.read<AuthProvider>();
    if (authProvider.user != null) {
      _socketService.connect(authProvider.user!.id);
      _socketSubscription = _socketService.messageStream.listen((message) {
        if (message.senderId == _receiverId) {
          setState(() {
            _messages.add(message);
          });
          _scrollToBottom();
        }
      });

      _statusSubscription = _socketService.userStatusStream.listen((data) {
        if (data['userId'] == _receiverId) {
          setState(() {
            _receiverUser = _receiverUser.copyWith(isOnline: data['status'] == 'online');
          });
        }
      });

      _typingSubscription = _socketService.typingStream.listen((data) {
        if (data['userId'] == _receiverId) {
          setState(() {
            _isReceiverTyping = data['isTyping'];
          });
        }
      });

      _deleteMessageSubscription = _socketService.messageDeletedStream.listen((messageId) {
        setState(() {
          _messages.removeWhere((m) => m.id == messageId);
        });
      });

      _deleteConversationSubscription = _socketService.conversationDeletedStream.listen((fromId) {
        if (fromId == _receiverId) {
          setState(() {
            _messages.clear();
          });
        }
      });
    }
  }

  Future<void> _loadChatHistory() async {
    final messages = await _chatService.getChatHistory(_receiverId);
    if (mounted) {
      setState(() {
        _messages.clear();
        _messages.addAll(messages);
        _isLoading = false;
      });
      _scrollToBottom();
    }
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    _socketSubscription?.cancel();
    _statusSubscription?.cancel();
    _typingSubscription?.cancel();
    _deleteMessageSubscription?.cancel();
    _deleteConversationSubscription?.cancel();
    _typingTimer?.cancel();
    super.dispose();
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    final authProvider = context.read<AuthProvider>();
    if (authProvider.user == null) return;

    final currentUserId = authProvider.user!.id;

    final tempMessage = Message(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      text: text,
      senderId: currentUserId,
      receiverId: _receiverId,
      isMe: true,
      timestamp: DateTime.now(),
    );

    setState(() {
      _messages.add(tempMessage);
    });

    _messageController.clear();
    _scrollToBottom();

    final savedMessage = await _chatService.sendMessage(_receiverId, text);
    
    if (savedMessage != null) {
      setState(() {
        final index = _messages.indexOf(tempMessage);
        if (index != -1) {
          _messages[index] = savedMessage;
        }
      });
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final XFile? image = await _imagePicker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );

      if (image == null) return;

      setState(() {
        _isSending = true;
      });

      final bytes = await image.readAsBytes();
      final String? mediaUrl = await _chatService.uploadMedia(bytes, image.name);

      if (mediaUrl != null) {
        final savedMessage = await _chatService.sendMessage(
          _receiverId, 
          '📷 Image', 
          type: 'image', 
          mediaUrl: mediaUrl
        );
        if (savedMessage != null) {
          setState(() {
            _messages.add(savedMessage);
          });
          _scrollToBottom();
        }
      }

      setState(() {
        _isSending = false;
      });
    } catch (e) {
      setState(() { _isSending = false; });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to pick image: $e')),
        );
      }
    }
  }

  Future<void> _pickVideo(ImageSource source) async {
    try {
      final XFile? video = await _imagePicker.pickVideo(
        source: source,
        maxDuration: const Duration(minutes: 2),
      );

      if (video == null) return;

      setState(() {
        _isSending = true;
      });

      final bytes = await video.readAsBytes();
      final String? mediaUrl = await _chatService.uploadMedia(bytes, video.name);

      if (mediaUrl != null) {
        final savedMessage = await _chatService.sendMessage(
          _receiverId, 
          '🎬 Video', 
          type: 'video', 
          mediaUrl: mediaUrl
        );
        if (savedMessage != null) {
          setState(() {
            _messages.add(savedMessage);
          });
          _scrollToBottom();
        }
      }

      setState(() {
        _isSending = false;
      });
    } catch (e) {
      setState(() { _isSending = false; });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to pick video: $e')),
        );
      }
    }
  }

  void _showMediaOptions() {
    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('Photo from Gallery'),
              onTap: () {
                Navigator.pop(context);
                _pickImage(ImageSource.gallery);
              },
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt),
              title: const Text('Take Photo'),
              onTap: () {
                Navigator.pop(context);
                _pickImage(ImageSource.camera);
              },
            ),
            ListTile(
              leading: const Icon(Icons.video_library),
              title: const Text('Video from Gallery'),
              onTap: () {
                Navigator.pop(context);
                _pickVideo(ImageSource.gallery);
              },
            ),
            ListTile(
              leading: const Icon(Icons.videocam),
              title: const Text('Record Video'),
              onTap: () {
                Navigator.pop(context);
                _pickVideo(ImageSource.camera);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _openImageViewer(String imageUrl) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => _FullScreenImageViewer(imageUrl: imageUrl),
      ),
    );
  }

  void _openVideoPlayer(String videoUrl) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => _FullScreenVideoPlayer(videoUrl: videoUrl),
      ),
    );
  }

  void _onTextChanged() {
    if (_receiverId == _botId) return;

    final authProvider = context.read<AuthProvider>();
    if (authProvider.user == null) return;

    final myId = authProvider.user!.id;

    if (_typingTimer == null || !_typingTimer!.isActive) {
      _socketService.emitTyping(myId, _receiverId);
    }

    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(seconds: 2), () {
      _socketService.emitStopTyping(myId, _receiverId);
    });
  }

  void _openReceiverProfile() {
    if (widget.receiverUser != null) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => ProfileScreen(profileUser: widget.receiverUser!),
        ),
      );
    } else {
      // It's the bot
      final botUser = User(
        id: _botId,
        name: 'Chat Bot',
        email: 'bot@chatapp.com',
        phone: '+0 000 000 000',
        address: 'Cloud Server',
        profilePictureUrl: '/uploads/profiles/bot.png',
      );
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => ProfileScreen(profileUser: botUser),
        ),
      );
    }
  }

  Future<void> _deleteMessage(Message message) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Message'),
        content: const Text('Are you sure you want to delete this message?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      final success = await _chatService.deleteMessage(message.id);
      if (success) {
        setState(() {
          _messages.removeWhere((m) => m.id == message.id);
        });
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Failed to delete message')),
          );
        }
      }
    }
  }

  Future<void> _deleteConversation() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Conversation'),
        content: const Text('Are you sure you want to delete the entire conversation? This action cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete All', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      final success = await _chatService.deleteConversation(_receiverId);
      if (success) {
        setState(() {
          _messages.clear();
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Conversation deleted')),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Failed to delete conversation')),
          );
        }
      }
    }
  }

  Future<void> _startCall({bool isVideo = false}) async {
    if (widget.receiverUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cannot call the bot')),
      );
      return;
    }

    final micStatus = await Permission.microphone.request();
    if (micStatus != PermissionStatus.granted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Microphone permission denied')),
        );
      }
      return;
    }

    if (isVideo) {
      final camStatus = await Permission.camera.request();
      if (camStatus != PermissionStatus.granted) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Camera permission denied')),
          );
        }
        return;
      }
    }

    if (mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => CallScreen(
            otherUser: widget.receiverUser!,
            isCaller: true,
            isVideo: isVideo,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Colors.white,
        title: GestureDetector(
          onTap: _openReceiverProfile,
          child: Row(
            children: [
              Hero(
                tag: 'profile_${widget.receiverUser?.id}',
                child: CircleAvatar(
                  backgroundColor: Colors.white,
                  backgroundImage: widget.receiverUser?.profilePictureUrl != null
                      ? CachedNetworkImageProvider('${ApiService.serverUrl}${widget.receiverUser!.profilePictureUrl}')
                      : (widget.receiverUser == null ? CachedNetworkImageProvider('${ApiService.serverUrl}/uploads/profiles/bot.png') : null),
                  child: (widget.receiverUser?.profilePictureUrl == null && widget.receiverUser != null)
                      ? const Icon(Icons.person, color: Colors.blue)
                      : null,
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _receiverName,
                    style: const TextStyle(fontSize: 16),
                  ),
                  Text(
                    _isReceiverTyping ? 'Typing...' : (_receiverUser.isOnline ? 'Online' : 'Offline'),
                    style: TextStyle(
                      fontSize: 12, 
                      color: _isReceiverTyping || _receiverUser.isOnline ? Colors.white70 : Colors.white54,
                      fontStyle: _isReceiverTyping ? FontStyle.italic : FontStyle.normal,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.videocam), 
            onPressed: () => _startCall(isVideo: true),
          ),
          IconButton(
            icon: const Icon(Icons.call), 
            onPressed: _startCall,
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'profile') {
                _openReceiverProfile();
              } else if (value == 'delete_conv') {
                _deleteConversation();
              } else if (value == 'logout') {
                context.read<AuthProvider>().logout();
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'profile',
                child: Row(
                  children: [
                    Icon(Icons.person),
                    SizedBox(width: 8),
                    Text('User Profile'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'delete_conv',
                child: Row(
                  children: [
                    Icon(Icons.delete_forever, color: Colors.red),
                    SizedBox(width: 8),
                    Text('Delete Conversation', style: TextStyle(color: Colors.red)),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'logout',
                child: Row(
                  children: [
                    Icon(Icons.logout),
                    SizedBox(width: 8),
                    Text('Logout'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: _isLoading 
        ? const Center(child: CircularProgressIndicator())
        : Column(
            children: [
              Expanded(
                child: _messages.isEmpty
                    ? const Center(
                        child: Text(
                          'No messages yet. Start a conversation!',
                          style: TextStyle(color: Colors.grey),
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.all(16),
                        itemCount: _messages.length,
                        itemBuilder: (context, index) {
                          final message = _messages[index];
                          return _MessageBubble(
                            message: message,
                            onTapImage: _openImageViewer,
                            onTapVideo: _openVideoPlayer,
                            onDelete: () => _deleteMessage(message),
                          );
                        },
                      ),
              ),
              if (_isSending)
                const Padding(
                  padding: EdgeInsets.all(8.0),
                  child: Row(
                    children: [
                      SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                      SizedBox(width: 8),
                      Text('Sending media...', style: TextStyle(color: Colors.grey)),
                    ],
                  ),
                ),
              _buildMessageInput(),
            ],
          ),
    );
  }

  Widget _buildMessageInput() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withValues(alpha: 0.2),
            spreadRadius: 1,
            blurRadius: 5,
            offset: const Offset(0, -1),
          ),
        ],
      ),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.attach_file),
            onPressed: _showMediaOptions,
          ),
          Expanded(
            child: TextField(
              controller: _messageController,
              onChanged: (_) => _onTextChanged(),
              decoration: InputDecoration(
                hintText: 'Type a message...',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
                filled: true,
                fillColor: Colors.grey[100],
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
              ),
              onSubmitted: (_) => _sendMessage(),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.camera_alt),
            onPressed: () => _pickImage(ImageSource.camera),
          ),
          Container(
            margin: const EdgeInsets.only(left: 4),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary,
              shape: BoxShape.circle,
            ),
            child: IconButton(
              icon: const Icon(Icons.send, color: Colors.white),
              onPressed: _sendMessage,
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final Message message;
  final Function(String) onTapImage;
  final Function(String) onTapVideo;
  final VoidCallback onDelete;

  const _MessageBubble({
    required this.message,
    required this.onTapImage,
    required this.onTapVideo,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: message.isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: onDelete,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.75,
          ),
          decoration: BoxDecoration(
            color: message.isMe
                ? Theme.of(context).colorScheme.primary
                : Colors.grey[200],
            borderRadius: BorderRadius.circular(16).copyWith(
              bottomRight: message.isMe ? const Radius.circular(0) : null,
              bottomLeft: message.isMe ? null : const Radius.circular(0),
            ),
          ),
          child: Column(
            crossAxisAlignment: message.isMe
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              if (message.type == MessageType.image && message.mediaUrl != null)
                GestureDetector(
                  onTap: () => onTapImage('${ApiService.serverUrl}${message.mediaUrl!}'),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: CachedNetworkImage(
                      imageUrl: '${ApiService.serverUrl}${message.mediaUrl!}',
                      width: 200,
                      height: 200,
                      fit: BoxFit.cover,
                      placeholder: (context, url) => Container(
                        width: 200,
                        height: 200,
                        color: Colors.grey[300],
                        child: const Center(child: CircularProgressIndicator()),
                      ),
                      errorWidget: (context, url, error) => _buildImageError(),
                    ),
                  ),
                ),
              if (message.type == MessageType.video && message.mediaUrl != null)
                GestureDetector(
                  onTap: () => onTapVideo('${ApiService.serverUrl}${message.mediaUrl!}'),
                  child: Container(
                    width: 200,
                    height: 150,
                    decoration: BoxDecoration(
                      color: Colors.black87,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.play_circle_fill, color: Colors.white, size: 50),
                        SizedBox(height: 8),
                        Text('Video Message', style: TextStyle(color: Colors.white, fontSize: 12)),
                      ],
                    ),
                  ),
                ),
              if (message.text != null && message.text!.isNotEmpty && message.type == MessageType.text)
                Text(
                  message.text!,
                  style: TextStyle(
                    color: message.isMe ? Colors.white : Colors.black87,
                  ),
                ),
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _formatTime(message.timestamp),
                    style: TextStyle(
                      fontSize: 10,
                      color: message.isMe ? Colors.white70 : Colors.grey[600],
                    ),
                  ),
                  if (message.isMe) ...[
                    const SizedBox(width: 4),
                    Icon(
                      message.isRead ? Icons.done_all : Icons.done,
                      size: 14,
                      color: message.isRead ? Colors.blue[100] : Colors.white70,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildImageError() {
    return Container(
      width: 200,
      height: 200,
      color: Colors.grey[300],
      child: const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.broken_image, color: Colors.grey),
          SizedBox(height: 8),
          Text(
            'Could not load image',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }

  String _formatTime(DateTime timestamp) {
    return '${timestamp.hour.toString().padLeft(2, '0')}:${timestamp.minute.toString().padLeft(2, '0')}';
  }
}

class _FullScreenImageViewer extends StatelessWidget {
  final String imageUrl;

  const _FullScreenImageViewer({required this.imageUrl});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: InteractiveViewer(
          minScale: 0.5,
          maxScale: 4.0,
          child: CachedNetworkImage(
            imageUrl: imageUrl,
            placeholder: (context, url) => const CircularProgressIndicator(),
            errorWidget: (context, url, error) => const Icon(Icons.error),
          ),
        ),
      ),
    );
  }
}

class _FullScreenVideoPlayer extends StatefulWidget {
  final String videoUrl;

  const _FullScreenVideoPlayer({required this.videoUrl});

  @override
  State<_FullScreenVideoPlayer> createState() => _FullScreenVideoPlayerState();
}

class _FullScreenVideoPlayerState extends State<_FullScreenVideoPlayer> {
  late VideoPlayerController _controller;
  bool _isError = false;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(Uri.parse(widget.videoUrl))
      ..initialize().then((_) {
        setState(() {});
        _controller.play();
      }).catchError((error) {
        setState(() {
          _isError = true;
        });
        print('Video Error: $error');
      });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: _isError
            ? const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.error, color: Colors.white, size: 50),
                  SizedBox(height: 16),
                  Text('Error playing video', style: TextStyle(color: Colors.white)),
                ],
              )
            : _controller.value.isInitialized
                ? AspectRatio(
                    aspectRatio: _controller.value.aspectRatio,
                    child: Stack(
                      alignment: Alignment.bottomCenter,
                      children: [
                        VideoPlayer(_controller),
                        _VideoControls(controller: _controller),
                        VideoProgressIndicator(_controller, allowScrubbing: true),
                      ],
                    ),
                  )
                : const CircularProgressIndicator(),
      ),
    );
  }
}

class _VideoControls extends StatefulWidget {
  final VideoPlayerController controller;

  const _VideoControls({required this.controller});

  @override
  State<_VideoControls> createState() => _VideoControlsState();
}

class _VideoControlsState extends State<_VideoControls> {
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        setState(() {
          widget.controller.value.isPlaying
              ? widget.controller.pause()
              : widget.controller.play();
        });
      },
      child: Container(
        color: Colors.transparent,
        child: Center(
          child: AnimatedOpacity(
            opacity: widget.controller.value.isPlaying ? 0.0 : 1.0,
            duration: const Duration(milliseconds: 300),
            child: const Icon(
              Icons.play_arrow,
              color: Colors.white,
              size: 80.0,
            ),
          ),
        ),
      ),
    );
  }
}
