import 'dart:async';
import 'package:socket_io_client/socket_io_client.dart' as IO;
import '../models/message.dart';
import 'api_service.dart';

class SocketService {
  IO.Socket? _socket;
  final _messageController = StreamController<Message>.broadcast();
  final _userStatusController = StreamController<Map<String, dynamic>>.broadcast();
  final _typingController = StreamController<Map<String, dynamic>>.broadcast();
  final _callController = StreamController<Map<String, dynamic>>.broadcast();
  final _messageDeletedController = StreamController<String>.broadcast();
  final _conversationDeletedController = StreamController<String>.broadcast();

  Stream<Message> get messageStream => _messageController.stream;
  Stream<Map<String, dynamic>> get userStatusStream => _userStatusController.stream;
  Stream<Map<String, dynamic>> get typingStream => _typingController.stream;
  Stream<Map<String, dynamic>> get callStream => _callController.stream;
  Stream<String> get messageDeletedStream => _messageDeletedController.stream;
  Stream<String> get conversationDeletedStream => _conversationDeletedController.stream;
  IO.Socket? get socket => _socket;

  void connect(String userId) {
    // If already connected, just identify and return
    if (_socket != null && _socket!.connected) {
      _socket?.emit('identify', userId);
      return;
    }

    // Only create a new socket if it doesn't exist
    if (_socket == null) {
      _socket = IO.io(ApiService.serverUrl, IO.OptionBuilder()
        .setTransports(['websocket'])
        .enableAutoConnect()
        .build());
    }

    // Clear previous listeners to avoid duplicates
    _socket?.off('connect');
    _socket?.off('new_message');
    _socket?.off('user_status');
    _socket?.off('user_typing');
    _socket?.off('user_stop_typing');
    _socket?.off('call-made');
    _socket?.off('message-deleted');
    _socket?.off('conversation-deleted');
    _socket?.off('disconnect');

    _socket?.onConnect((_) {
      print('Connected to Socket.io');
      _socket?.emit('identify', userId);
    });

    _socket?.on('new_message', (data) {
      print('New message received via socket: $data');
      final message = Message.fromJson(data as Map<String, dynamic>, currentUserId: userId);
      _messageController.add(message);
    });

    _socket?.on('user_status', (data) {
      print('User status update received: $data');
      _userStatusController.add(data as Map<String, dynamic>);
    });

    _socket?.on('user_typing', (data) {
      _typingController.add({'userId': data['from'], 'isTyping': true});
    });

    _socket?.on('user_stop_typing', (data) {
      _typingController.add({'userId': data['from'], 'isTyping': false});
    });

    _socket?.on('call-made', (data) {
      print('Incoming call received: $data');
      _callController.add(data as Map<String, dynamic>);
    });

    _socket?.on('message-deleted', (data) {
      print('Message deleted via socket: $data');
      _messageDeletedController.add(data['messageId'].toString());
    });

    _socket?.on('conversation-deleted', (data) {
      print('Conversation deleted via socket: $data');
      _conversationDeletedController.add(data['from'].toString());
    });

    _socket?.onDisconnect((_) => print('Disconnected from Socket.io'));
    
    _socket?.connect();
  }

  void emitTyping(String from, String to) {
    _socket?.emit('typing', {'from': from, 'to': to});
  }

  void emitStopTyping(String from, String to) {
    _socket?.emit('stop_typing', {'from': from, 'to': to});
  }

  void disconnect() {
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
  }

  void dispose() {
    disconnect();
    _messageController.close();
    _userStatusController.close();
    _typingController.close();
    _callController.close();
    _messageDeletedController.close();
    _conversationDeletedController.close();
  }
}
