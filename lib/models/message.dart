enum MessageType { text, image, video }

class Message {
  final String id;
  final String? text;
  final String senderId;
  final String receiverId;
  final bool isMe;
  final DateTime timestamp;
  final String? senderName;
  final String? senderAvatar;
  final MessageType type;
  final String? mediaPath;
  final String? mediaUrl;
  final bool isRead;

  Message({
    required this.id,
    this.text,
    required this.senderId,
    required this.receiverId,
    required this.isMe,
    required this.timestamp,
    this.senderName,
    this.senderAvatar,
    this.type = MessageType.text,
    this.mediaPath,
    this.mediaUrl,
    this.isRead = false,
  });

  bool get isMedia => type == MessageType.image || type == MessageType.video;

  factory Message.fromJson(Map<String, dynamic> json, {String? currentUserId}) {
    final senderId = json['sender_id'] ?? '';
    return Message(
      id: json['id']?.toString() ?? '',
      text: json['text'],
      senderId: senderId,
      receiverId: json['receiver_id'] ?? '',
      isMe: currentUserId != null && senderId == currentUserId,
      timestamp: json['created_at'] != null 
          ? DateTime.tryParse(json['created_at']) ?? DateTime.now()
          : DateTime.now(),
      type: MessageType.values.firstWhere(
        (e) => e.name == (json['type'] ?? 'text'),
        orElse: () => MessageType.text,
      ),
      mediaUrl: json['media_url'],
      isRead: json['is_read'] ?? false,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'text': text,
      'sender_id': senderId,
      'receiver_id': receiverId,
      'type': type.name,
      'media_url': mediaUrl,
      'created_at': timestamp.toIso8601String(),
      'is_read': isRead,
    };
  }

  factory Message.fromMap(Map<String, dynamic> map, {String? currentUserId}) => 
      Message.fromJson(map, currentUserId: currentUserId);

  Map<String, dynamic> toMap() => toJson();
}
