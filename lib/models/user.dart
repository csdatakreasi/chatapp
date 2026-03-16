class User {
  final String id;
  final String email;
  final String name;
  final String? phone;
  final String? dateOfBirth;
  final String? gender;
  final String? address;
  final DateTime? createdAt;
  final String? lastMessage;
  final DateTime? lastMessageTime;
  final int unreadCount;
  final String? profilePictureUrl;
  final bool isOnline;

  User({
    required this.id,
    required this.email,
    required this.name,
    this.phone,
    this.dateOfBirth,
    this.gender,
    this.address,
    this.createdAt,
    this.lastMessage,
    this.lastMessageTime,
    this.unreadCount = 0,
    this.profilePictureUrl,
    this.isOnline = false,
  });

  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id']?.toString() ?? '',
      email: json['email'] ?? '',
      name: json['name'] ?? '',
      phone: json['phone'],
      dateOfBirth: json['date_of_birth'] ?? json['dateOfBirth'],
      gender: json['gender'],
      address: json['address'],
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'])
          : (json['createdAt'] != null ? DateTime.tryParse(json['createdAt']) : null),
      lastMessage: json['last_message'],
      lastMessageTime: json['last_message_time'] != null
          ? DateTime.tryParse(json['last_message_time']?.toString() ?? '')
          : null,
      unreadCount: int.tryParse(json['unread_count']?.toString() ?? '0') ?? 0,
      profilePictureUrl: json['profile_picture_url'],
      isOnline: json['is_online'] ?? false,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'email': email,
      'name': name,
      'phone': phone,
      'date_of_birth': dateOfBirth,
      'gender': gender,
      'address': address,
      'created_at': createdAt?.toIso8601String(),
      'last_message': lastMessage,
      'last_message_time': lastMessageTime?.toIso8601String(),
      'unread_count': unreadCount,
      'profile_picture_url': profilePictureUrl,
      'is_online': isOnline,
    };
  }

  factory User.fromMap(Map<String, dynamic> map) => User.fromJson(map);

  Map<String, dynamic> toMap() => toJson();

  User copyWith({
    String? id,
    String? email,
    String? name,
    String? phone,
    String? dateOfBirth,
    String? gender,
    String? address,
    DateTime? createdAt,
    String? profilePictureUrl,
    bool? isOnline,
  }) {
    return User(
      id: id ?? this.id,
      email: email ?? this.email,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      dateOfBirth: dateOfBirth ?? this.dateOfBirth,
      gender: gender ?? this.gender,
      address: address ?? this.address,
      createdAt: createdAt ?? this.createdAt,
      profilePictureUrl: profilePictureUrl ?? this.profilePictureUrl,
      isOnline: isOnline ?? this.isOnline,
    );
  }
}