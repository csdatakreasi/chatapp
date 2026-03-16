import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/user.dart';
import '../providers/auth_provider.dart';
import '../services/user_service.dart';
import '../services/socket_service.dart';
import '../services/api_service.dart';
import 'chat_screen.dart';
import 'profile_screen.dart';
import 'call_screen.dart';

class UserListScreen extends StatefulWidget {
  const UserListScreen({super.key});

  @override
  State<UserListScreen> createState() => _UserListScreenState();
}

class _UserListScreenState extends State<UserListScreen> {
  final UserService _userService = UserService();
  late SocketService _socketService;
  StreamSubscription? _socketSubscription;
  StreamSubscription? _statusSubscription;
  late Future<List<User>> _usersFuture;
  
  List<User> _allUsers = [];
  List<User> _filteredUsers = [];
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();
  
  @override
  void initState() {
    super.initState();
    _socketService = context.read<SocketService>();
    _loadUsers();
    _initSocket();
  }

  void _loadUsers() {
    _usersFuture = _userService.getAllUsers();
    _usersFuture.then((users) {
      if (mounted) {
        setState(() {
          _allUsers = users;
          _filteredUsers = users;
        });
      }
    });
  }

  void _filterUsers(String query) {
    setState(() {
      if (query.isEmpty) {
        _filteredUsers = _allUsers;
      } else {
        _filteredUsers = _allUsers
            .where((user) =>
                user.name.toLowerCase().contains(query.toLowerCase()) ||
                user.email.toLowerCase().contains(query.toLowerCase()))
            .toList();
      }
    });
  }

  void _initSocket() {
    final authProvider = context.read<AuthProvider>();
    if (authProvider.user != null) {
      _socketService.connect(authProvider.user!.id);
      
      _socketSubscription = _socketService.messageStream.listen((_) {
        _refreshUsers();
      });

      _statusSubscription = _socketService.userStatusStream.listen((data) {
        if (mounted) {
          setState(() {
            final userId = data['userId'];
            final status = data['status'];
            
            // Update in all users
            final index = _allUsers.indexWhere((u) => u.id == userId);
            if (index != -1) {
              _allUsers[index] = _allUsers[index].copyWith(isOnline: status == 'online');
            }
            
            // Update in filtered users
            final fIndex = _filteredUsers.indexWhere((u) => u.id == userId);
            if (fIndex != -1) {
              _filteredUsers[fIndex] = _filteredUsers[fIndex].copyWith(isOnline: status == 'online');
            }
          });
        }
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _socketSubscription?.cancel();
    _statusSubscription?.cancel();
    super.dispose();
  }

  void _refreshUsers() {
    if (mounted) {
      _userService.getAllUsers().then((users) {
        if (mounted) {
          setState(() {
            _allUsers = users;
            if (!_isSearching) {
              _filteredUsers = users;
            } else {
              _filterUsers(_searchController.text);
            }
          });
        }
      });
    }
  }

  String _formatTime(DateTime? time) {
    if (time == null) return '';
    final now = DateTime.now();
    if (time.day == now.day && time.month == now.month && time.year == now.year) {
      return DateFormat.Hm().format(time);
    }
    return DateFormat.yMd().format(time);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Search contacts...',
                  border: InputBorder.none,
                  hintStyle: TextStyle(color: Colors.white70),
                ),
                style: const TextStyle(color: Colors.white),
                onChanged: _filterUsers,
              )
            : const Text('Contacts'),
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: Icon(_isSearching ? Icons.close : Icons.search),
            onPressed: () {
              setState(() {
                if (_isSearching) {
                  _isSearching = false;
                  _searchController.clear();
                  _filteredUsers = _allUsers;
                } else {
                  _isSearching = true;
                }
              });
            },
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _refreshUsers,
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'profile') {
                final user = context.read<AuthProvider>().user;
                if (user != null) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => ProfileScreen(profileUser: user),
                    ),
                  );
                }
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
                    Text('My Profile'),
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
      body: FutureBuilder<List<User>>(
        future: _usersFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting && _allUsers.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError && _allUsers.isEmpty) {
            return Center(child: Text('Error: ${snapshot.error}'));
          }

          if (_filteredUsers.isEmpty) {
            return Center(
              child: Text(_isSearching ? 'No results found.' : 'No users found. Invite some friends!'),
            );
          }

          return ListView.builder(
            itemCount: _filteredUsers.length,
            itemBuilder: (context, index) {
              final user = _filteredUsers[index];
              return ListTile(
                leading: Hero(
                  tag: 'profile_${user.id}',
                  child: CircleAvatar(
                    backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                    backgroundImage: user.profilePictureUrl != null
                        ? CachedNetworkImageProvider('${ApiService.serverUrl}${user.profilePictureUrl}')
                        : null,
                    child: user.profilePictureUrl == null
                        ? Text(user.name[0].toUpperCase())
                        : null,
                  ),
                ),
                title: Text(
                  user.name,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  user.lastMessage ?? user.email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: user.unreadCount > 0 ? FontWeight.bold : FontWeight.normal,
                    color: user.unreadCount > 0 ? Colors.black87 : Colors.grey,
                  ),
                ),
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (user.lastMessageTime != null)
                      Text(
                        _formatTime(user.lastMessageTime),
                        style: const TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    const SizedBox(height: 4),
                    if (user.unreadCount > 0)
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(
                          color: Colors.green,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '${user.unreadCount}',
                          style: const TextStyle(color: Colors.white, fontSize: 10),
                        ),
                      ),
                  ],
                ),
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => ChatScreen(receiverUser: user),
                    ),
                  );
                  _refreshUsers();
                },
              );
            },
          );
        },
      ),
    );
  }
}
