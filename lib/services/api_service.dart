import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter_dotenv/flutter_dotenv.dart';

class ApiService {
  static String get serverUrl => dotenv.env['SERVER_URL'] ?? 'https://datakreasi.com:3000';
  static String get baseUrl => '$serverUrl/api';

  final http.Client _client;

  ApiService({http.Client? client}) : _client = client ?? http.Client();

  Map<String, String> _getHeaders({String? token}) {
    final headers = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (token != null) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  Future<dynamic> postMultipart(
    String endpoint, {
    required List<int> bytes,
    required String filename,
    String fieldName = 'image',
    String? token,
  }) async {
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$baseUrl$endpoint'),
      );
      if (token != null) {
        request.headers['Authorization'] = 'Bearer $token';
      }

      request.files.add(
        http.MultipartFile.fromBytes(fieldName, bytes, filename: filename),
      );

      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);

      return _handleResponse(response);
    } catch (e) {
      throw ApiException(message: 'Upload error: $e', statusCode: 0);
    }
  }

  Future<dynamic> get(String endpoint, {String? token}) async {
    try {
      final response = await _client.get(
        Uri.parse('$baseUrl$endpoint'),
        headers: _getHeaders(token: token),
      );

      return _handleResponse(response);
    } catch (e) {
      throw ApiException(message: 'Network error: $e', statusCode: 0);
    }
  }

  Future<dynamic> post(
    String endpoint, {
    Map<String, dynamic>? body,
    String? token,
  }) async {
    try {
      final response = await _client.post(
        Uri.parse('$baseUrl$endpoint'),
        headers: _getHeaders(token: token),
        body: jsonEncode(body ?? {}),
      );

      return _handleResponse(response);
    } catch (e) {
      throw ApiException(message: 'Network error: $e', statusCode: 0);
    }
  }

  Future<dynamic> put(
    String endpoint, {
    Map<String, dynamic>? body,
    String? token,
  }) async {
    try {
      final response = await _client.put(
        Uri.parse('$baseUrl$endpoint'),
        headers: _getHeaders(token: token),
        body: jsonEncode(body ?? {}),
      );

      return _handleResponse(response);
    } catch (e) {
      throw ApiException(message: 'Network error: $e', statusCode: 0);
    }
  }

  Future<dynamic> delete(String endpoint, {String? token}) async {
    try {
      final response = await _client.delete(
        Uri.parse('$baseUrl$endpoint'),
        headers: _getHeaders(token: token),
      );

      return _handleResponse(response);
    } catch (e) {
      throw ApiException(message: 'Network error: $e', statusCode: 0);
    }
  }

  dynamic _handleResponse(http.Response response) {
    dynamic body;
    try {
      if (response.body.isNotEmpty) {
        body = jsonDecode(response.body);
      }
    } catch (e) {
      // If it's not JSON, we'll handle it below as an error
      print('Failed to decode response body as JSON: ${response.body.take(100)}...');
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return body;
    }

    String errorMessage = 'An error occurred (Status: ${response.statusCode})';
    if (body is Map && body.containsKey('message')) {
      errorMessage = body['message'].toString();
    } else if (response.body.isNotEmpty) {
      // If we couldn't parse JSON, but there's a body, it might be an HTML error
      if (response.body.contains('<!DOCTYPE html>') || response.body.contains('<html>')) {
        errorMessage = 'Server returned HTML instead of JSON. Check if the API path is correct and proxied properly.';
      } else {
        errorMessage = response.body.take(200);
      }
    }

    throw ApiException(
      message: errorMessage,
      statusCode: response.statusCode,
    );
  }

  void dispose() {
    _client.close();
  }
}

extension StringExtension on String {
  String take(int n) => length > n ? substring(0, n) : this;
}

class ApiException implements Exception {
  final String message;
  final int statusCode;

  ApiException({required this.message, required this.statusCode});

  @override
  String toString() => 'ApiException: $message (status: $statusCode)';
}
