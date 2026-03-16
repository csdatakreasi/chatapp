import '../models/message.dart';
import 'api_service.dart';
import 'auth_service.dart';

class ChatService {
  final ApiService _apiService;
  final AuthService _authService;

  ChatService({ApiService? apiService, AuthService? authService})
      : _apiService = apiService ?? ApiService(),
        _authService = authService ?? AuthService();

  Future<List<Message>> getChatHistory(String otherUserId) async {
    try {
      final token = await _authService.getToken();
      final currentUser = await _authService.getCurrentUser();
      
      if (token == null || currentUser == null) return [];

      final response = await _apiService.get(
        '/messages/$otherUserId',
        token: token,
      );

      final List<dynamic> messagesJson = response as List<dynamic>;
      return messagesJson
          .map((json) => Message.fromJson(
                json as Map<String, dynamic>,
                currentUserId: currentUser.id,
              ))
          .toList();
    } catch (e) {
      print('Error fetching chat history: $e');
      return [];
    }
  }

  Future<Message?> sendMessage(String receiverId, String text, {String type = 'text', String? mediaUrl}) async {
    try {
      final token = await _authService.getToken();
      final currentUser = await _authService.getCurrentUser();

      if (token == null || currentUser == null) return null;

      final response = await _apiService.post(
        '/messages',
        token: token,
        body: {
          'receiver_id': receiverId,
          'text': text,
          'type': type,
          'media_url': mediaUrl,
        },
      );

      return Message.fromJson(
        response as Map<String, dynamic>,
        currentUserId: currentUser.id,
      );
    } catch (e) {
      print('Error sending message: $e');
      return null;
    }
  }

  Future<String?> uploadMedia(List<int> bytes, String filename) async {
    try {
      final token = await _authService.getToken();
      if (token == null) return null;

      final response = await _apiService.postMultipart(
        '/messages/upload',
        bytes: bytes,
        filename: filename,
        fieldName: 'file',
        token: token,
      );

      return response['url'] as String?;
    } catch (e) {
      print('Error uploading message media: $e');
      return null;
    }
  }

  Future<bool> markMessagesAsRead(String senderId) async {
    try {
      final token = await _authService.getToken();
      if (token == null) return false;

      await _apiService.post(
        '/messages/read/$senderId',
        token: token,
      );
      return true;
    } catch (e) {
      print('Error marking messages as read: $e');
      return false;
    }
  }

  Future<bool> deleteMessage(String messageId) async {
    try {
      final token = await _authService.getToken();
      if (token == null) return false;

      await _apiService.delete(
        '/messages/$messageId',
        token: token,
      );
      return true;
    } catch (e) {
      print('Error deleting message: $e');
      return false;
    }
  }

  Future<bool> deleteConversation(String otherUserId) async {
    try {
      final token = await _authService.getToken();
      if (token == null) return false;

      await _apiService.delete(
        '/conversations/$otherUserId',
        token: token,
      );
      return true;
    } catch (e) {
      print('Error deleting conversation: $e');
      return false;
    }
  }
}
