import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import '../models/chat_model.dart';
import '../core/services/api_service.dart';
import '../core/constants/api_constants.dart';

class ChatProvider extends ChangeNotifier {
  final List<ChatMessage> _messages = [];
  List<SavedChat> _savedPrompts = [];
  bool _isLoading = false;
  bool _isLoadingSaved = false;
  String? _errorMessage;
  late String _sessionId;

  List<ChatMessage> get messages => List.unmodifiable(_messages);
  List<SavedChat> get savedPrompts => List.unmodifiable(_savedPrompts);
  bool get isLoading => _isLoading;
  bool get isLoadingSaved => _isLoadingSaved;
  String? get errorMessage => _errorMessage;
  String get sessionId => _sessionId;

  ChatProvider() {
    _generateNewSessionId();
  }

  void _generateNewSessionId() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final rnd = Random().nextInt(90000) + 10000;
    _sessionId = 'SESSION-$now-$rnd';
  }

  void clearChat() {
    _messages.clear();
    _errorMessage = null;
    _generateNewSessionId();
    notifyListeners();
  }

  Future<void> askQuestion(String question, {required int userId}) async {
    final trimmed = question.trim();
    if (trimmed.isEmpty || _isLoading) return;

    final userMsgId = 'U-${DateTime.now().millisecondsSinceEpoch}';
    final aiLoadingId = 'AI-${DateTime.now().millisecondsSinceEpoch}';

    // 1. Add User Message
    _messages.add(
      ChatMessage(
        id: userMsgId,
        sender: MessageSender.user,
        text: trimmed,
      ),
    );

    // 2. Add AI Loading Placeholder
    _messages.add(
      ChatMessage(
        id: aiLoadingId,
        sender: MessageSender.ai,
        text: '',
        isLoading: true,
      ),
    );

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final payload = {
        'message': trimmed,
        'sessionId': _sessionId,
        'userId': userId,
      };

      final response = await ApiService.post(
        ApiConstants.chatAskEndpoint,
        body: payload,
        requiresAuth: false,
      );

      final dynamic data = response.body.isNotEmpty ? jsonDecode(response.body) : null;

      if (response.statusCode >= 200 && response.statusCode < 300 && data != null) {
        final Map<String, dynamic> jsonMap = data is Map<String, dynamic> ? data : {};

        AiVisualConfig? visual;
        if (jsonMap['aiVisual'] != null && jsonMap['aiVisual'] is Map) {
          try {
            visual = AiVisualConfig.fromJson(jsonMap['aiVisual'] as Map<String, dynamic>);
          } catch (e) {
            debugPrint('Failed to parse aiVisual: $e');
          }
        }

        final sql = jsonMap['sql']?.toString() ?? jsonMap['Sql']?.toString();
        final genPrompt = jsonMap['genPrompt']?.toString() ?? jsonMap['GenPrompt']?.toString();
        final html = jsonMap['html']?.toString() ?? jsonMap['Html']?.toString() ?? '';
        final randomId = jsonMap['randomId']?.toString() ?? jsonMap['RandomId']?.toString();
        final ctId = (jsonMap['ctId'] ?? jsonMap['CtId']) as int?;

        // Format clean text from HTML or response if available
        String displayText = html;
        if (displayText.isEmpty && visual != null) {
          if (visual.view == 'table') {
            displayText = 'Here is the data table you requested:';
          } else {
            displayText = 'Here is the ${visual.graph?.type ?? visual.view} chart visualization:';
          }
        }

        // Replace AI loading message with resolved content
        final aiIndex = _messages.indexWhere((m) => m.id == aiLoadingId);
        if (aiIndex != -1) {
          _messages[aiIndex] = ChatMessage(
            id: aiLoadingId,
            sender: MessageSender.ai,
            text: displayText,
            sql: (sql?.isNotEmpty ?? false) ? sql : null,
            genPrompt: (genPrompt?.isNotEmpty ?? false) ? genPrompt : null,
            aiVisual: visual,
            randomId: randomId,
            ctId: ctId,
            isLoading: false,
          );
        }
      } else {
        final errText = 'Server returned error ${response.statusCode}: ${response.reasonPhrase}';
        _setErrorOnAiMessage(aiLoadingId, errText);
      }
    } catch (e) {
      debugPrint('Error asking question to AI: $e');
      _setErrorOnAiMessage(aiLoadingId, 'Connection error: Could not reach AI server. Please verify network or server status.');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void _setErrorOnAiMessage(String messageId, String errorText) {
    final aiIndex = _messages.indexWhere((m) => m.id == messageId);
    if (aiIndex != -1) {
      _messages[aiIndex] = ChatMessage(
        id: messageId,
        sender: MessageSender.ai,
        text: 'Sorry, I encountered an issue retrieving that data.',
        errorMessage: errorText,
        isLoading: false,
      );
    }
  }

  Future<bool> savePrompt(ChatMessage msg) async {
    if (msg.ctId == null || msg.ctId == 0) return false;

    try {
      final response = await ApiService.post(
        ApiConstants.chatSavePromptEndpoint,
        body: msg.ctId,
        requiresAuth: true,
      );

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final idx = _messages.indexWhere((m) => m.id == msg.id);
        if (idx != -1) {
          _messages[idx] = _messages[idx].copyWith(isSaved: true);
          notifyListeners();
        }
        return true;
      }
    } catch (e) {
      debugPrint('Error saving prompt: $e');
    }
    return false;
  }

  Future<bool> reportPrompt(ChatMessage msg) async {
    if (msg.ctId == null || msg.ctId == 0) return false;

    try {
      final response = await ApiService.post(
        ApiConstants.chatReportPromptEndpoint,
        body: msg.ctId,
        requiresAuth: true,
      );

      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (e) {
      debugPrint('Error reporting prompt: $e');
      return false;
    }
  }

  Future<void> loadSavedPrompts(int userId) async {
    if (_isLoadingSaved) return;
    _isLoadingSaved = true;
    notifyListeners();

    try {
      final response = await ApiService.post(
        ApiConstants.chatGetMySavedChatsEndpoint,
        body: userId,
        requiresAuth: true,
      );

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final List<dynamic> list = jsonDecode(response.body);
        _savedPrompts = list.map((item) => SavedChat.fromJson(item)).toList();
      }
    } catch (e) {
      debugPrint('Error loading saved prompts: $e');
    } finally {
      _isLoadingSaved = false;
      notifyListeners();
    }
  }

  Future<bool> clearSavedPrompt(int ctId, int userId) async {
    try {
      final response = await ApiService.post(
        ApiConstants.chatClearSavedPromptEndpoint,
        body: ctId,
        requiresAuth: true,
      );

      if (response.statusCode >= 200 && response.statusCode < 300) {
        _savedPrompts.removeWhere((p) => p.ctId == ctId);
        notifyListeners();
        return true;
      }
    } catch (e) {
      debugPrint('Error clearing saved prompt: $e');
    }
    return false;
  }
}
