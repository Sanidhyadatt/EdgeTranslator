import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../features/translation/domain/models/chat_message.dart';
import '../utils/app_logger.dart';

/// Persists completed translation conversation history as JSON on device storage.
class HistoryStorageService {
  static const String _fileName = 'conversation_history.json';
  static const int _maxStoredMessages = 500;
  static final Map<String, Future<void>> _sharedPathQueues = {};

  final Future<Directory> Function() _directoryResolver;
  final bool _enabled;
  Future<void> _ioQueue = Future<void>.value();

  HistoryStorageService({
    Future<Directory> Function()? directoryResolver,
    bool? enabled,
  })  : _directoryResolver =
            directoryResolver ?? getApplicationDocumentsDirectory,
        _enabled = enabled ??
            (!kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST'));

  bool get isEnabled => _enabled;

  /// Waits for all queued history storage operations on this instance to complete.
  Future<void> flush() => _ioQueue;

  Future<T> _enqueue<T>(Future<T> Function() action) {
    Future<T> runWithPathLock() async {
      final file = await _resolveHistoryFile();
      final key = file.path;
      final prevPathQueue = _sharedPathQueues[key] ?? Future<void>.value();
      final nextPathFuture = prevPathQueue.then((_) => action(), onError: (_) => action());
      _sharedPathQueues[key] = nextPathFuture.then((_) {}, onError: (_) {});
      return nextPathFuture;
    }

    final next = _ioQueue.then((_) => runWithPathLock(), onError: (_) => runWithPathLock());
    _ioQueue = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<File> _resolveHistoryFile() async {
    final dir = await _directoryResolver();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  /// Loads saved completed messages from disk sorted chronologically (oldest first).
  Future<List<ChatMessage>> loadMessages() {
    if (!_enabled) return Future.value(const []);
    return _enqueue(() async {
      try {
        final file = await _resolveHistoryFile();
        if (!await file.exists()) return const [];

        final raw = await file.readAsString();
        if (raw.trim().isEmpty) return const [];

        final decoded = jsonDecode(raw);
        if (decoded is! List) return const [];

        final loaded = <ChatMessage>[];
        for (final entry in decoded) {
          if (entry is Map<String, dynamic>) {
            final msg = ChatMessage.fromJson(entry);
            if (!msg.isPending && msg.originalText.trim().isNotEmpty) {
              loaded.add(msg);
            }
          } else if (entry is Map) {
            final msg = ChatMessage.fromJson(
              entry.map((k, v) => MapEntry(k.toString(), v)),
            );
            if (!msg.isPending && msg.originalText.trim().isNotEmpty) {
              loaded.add(msg);
            }
          }
        }
        loaded.sort((a, b) => a.timestamp.compareTo(b.timestamp));
        return loaded;
      } catch (e, st) {
        AppLogger.warning(
          'HistoryStorage',
          'Failed reading persisted conversation history: $e\n$st',
        );
        return const [];
      }
    });
  }

  /// Persists completed messages atomically to disk, newest-capped to [_maxStoredMessages].
  Future<void> saveMessages(List<ChatMessage> messages) {
    if (!_enabled) return Future.value();
    final completed = messages.where((m) => !m.isPending).toList()
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    final trimmed = completed.length > _maxStoredMessages
        ? completed.sublist(completed.length - _maxStoredMessages)
        : completed;

    return _enqueue(() async {
      try {
        final file = await _resolveHistoryFile();
        final tmpFile = File('${file.path}.tmp');
        final payload = jsonEncode(
          trimmed.map((m) => m.toJson()).toList(growable: false),
        );
        await tmpFile.writeAsString(payload, flush: true);
        try {
          await tmpFile.rename(file.path);
        } on FileSystemException {
          await file.writeAsString(payload, flush: true);
          if (await tmpFile.exists()) {
            await tmpFile.delete();
          }
        }
      } catch (e, st) {
        AppLogger.warning(
          'HistoryStorage',
          'Failed saving persisted conversation history: $e\n$st',
        );
      }
    });
  }

  /// Removes all persisted conversation history from disk.
  Future<void> clear() {
    if (!_enabled) return Future.value();
    return _enqueue(() async {
      try {
        final file = await _resolveHistoryFile();
        final tmpFile = File('${file.path}.tmp');
        if (await tmpFile.exists()) {
          await tmpFile.delete();
        }
        if (await file.exists()) {
          await file.delete();
        }
      } catch (e, st) {
        AppLogger.warning(
          'HistoryStorage',
          'Failed clearing persisted conversation history: $e\n$st',
        );
      }
    });
  }
}
