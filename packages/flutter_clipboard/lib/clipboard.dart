library clipboard;

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

// Conditional imports for web support
import 'src/clipboard_web_stub.dart'
    if (dart.library.js) 'src/clipboard_web.dart';

/// Custom exception for clipboard operations
class ClipboardException implements Exception {
  final String message;
  final String? code;

  ClipboardException(this.message, [this.code]);

  @override
  String toString() =>
      'ClipboardException: $message${code != null ? ' (Code: $code)' : ''}';
}

/// Enhanced data class for clipboard content
class EnhancedClipboardData {
  final String? text;
  final String? html;
  final Uint8List? imageBytes;
  final List<String>? filePaths;
  final Map<String, dynamic>? customData;
  final DateTime? timestamp;

  EnhancedClipboardData({
    this.text,
    this.html,
    this.imageBytes,
    this.filePaths,
    this.customData,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  /// Factory constructor from platform channel map
  factory EnhancedClipboardData.fromMap(Map<dynamic, dynamic> map) {
    Uint8List? imageBytes;
    if (map['imageBytes'] != null) {
      final List<dynamic> bytes = map['imageBytes'] as List<dynamic>;
      imageBytes = Uint8List.fromList(bytes.cast<int>());
    }

    List<String>? filePaths;
    if (map['filePaths'] != null) {
      filePaths = List<String>.from(map['filePaths'] as List);
    }

    return EnhancedClipboardData(
      text: map['text'] as String?,
      html: map['html'] as String?,
      imageBytes: imageBytes,
      filePaths: filePaths,
      customData: map['customData'] as Map<String, dynamic>?,
      timestamp: map['timestamp'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['timestamp'] as int)
          : null,
    );
  }

  /// Convert to map for platform channel
  Map<String, dynamic> toMap() {
    return {
      'text': text,
      'html': html,
      'imageBytes': imageBytes?.toList(),
      'filePaths': filePaths,
      'customData': customData,
      'timestamp': timestamp?.millisecondsSinceEpoch,
    };
  }

  bool get isEmpty =>
      text?.isEmpty != false &&
      html?.isEmpty != false &&
      imageBytes?.isEmpty != false &&
      filePaths?.isEmpty != false;

  bool get hasText => text?.isNotEmpty == true;
  bool get hasHtml => html?.isNotEmpty == true;
  bool get hasImage => imageBytes?.isNotEmpty == true;
  bool get hasFiles => filePaths?.isNotEmpty == true;
}

/// Content type enumeration
enum ClipboardContentType { text, html, image, files, mixed, empty, unknown }

/// A Flutter Clipboard Plugin with enhanced functionality.
class FlutterClipboard {
  static final MethodChannel _channel =
      MethodChannel('net.cubiclab.clipboard/methods');
  static final EventChannel _eventChannel =
      EventChannel('net.cubiclab.clipboard/events');

  static final Set<Function(EnhancedClipboardData)> _listeners = {};
  static StreamSubscription<dynamic>? _clipboardChangeSubscription;
  static EnhancedClipboardData? _lastData;
  static bool _isMonitoring = false;

  // Private constructor to prevent instantiation
  FlutterClipboard._();

  static void _log(String message) {
    if (kDebugMode) {
      debugPrint('[ClipboardPlugin][Dart] $message');
    }
  }

  /// Copy text to clipboard
  /// Returns void
  static Future<void> copy(String text) async {
    _log('copy entry textLength=${text.length}');
    if (text.isEmpty) {
      _log('copy rejected EMPTY_TEXT');
      throw ClipboardException('Text cannot be empty', 'EMPTY_TEXT');
    }
    try {
      // Use platform channel for better cross-platform support
      final result = await _channel.invokeMethod<bool>('copy', {'text': text});
      _log('copy channel result=$result');
      if (result != true) {
        throw ClipboardException('Copy operation failed', 'COPY_ERROR');
      }
      final data = EnhancedClipboardData(text: text);
      _lastData = data;
      _notifyListeners(data);
      _log('copy success textLength=${text.length}');
    } on PlatformException catch (e) {
      _log('copy platformError code=${e.code} hasMessage=${e.message != null}');
      throw ClipboardException(
          'Failed to copy text: ${e.message}', 'COPY_ERROR');
    } catch (e) {
      // Fallback to Flutter's Clipboard API
      try {
        _log('copy fallback Clipboard.setData start');
        await Clipboard.setData(ClipboardData(text: text));
        final data = EnhancedClipboardData(text: text);
        _lastData = data;
        _notifyListeners(data);
        _log('copy fallback success textLength=${text.length}');
      } catch (fallbackError) {
        _log('copy fallbackError type=${fallbackError.runtimeType}');
        throw ClipboardException('Failed to copy text: $e', 'COPY_ERROR');
      }
    }
  }

  /// Copy rich text to clipboard with HTML support
  static Future<void> copyRichText({required String text, String? html}) async {
    _log('copyRichText entry textLength=${text.length} htmlLength=${html?.length ?? 0}');
    if (text.isEmpty && html?.isEmpty != false) {
      _log('copyRichText rejected EMPTY_CONTENT');
      throw ClipboardException(
        'Either text or html must be provided',
        'EMPTY_CONTENT',
      );
    }

    // Web platform support
    if (kIsWeb) {
      try {
        _log('copyRichText web implementation start');
        await copyRichTextWebImpl(text, html);
        final data = EnhancedClipboardData(text: text, html: html);
        _lastData = data;
        _notifyListeners(data);
        _log('copyRichText web success');
        return;
      } catch (e) {
        _log('copyRichText web error type=${e.runtimeType}');
        throw ClipboardException(
          'Failed to copy rich text on web: $e',
          'COPY_RICH_ERROR',
        );
      }
    }

    // Native platform support
    try {
      final result = await _channel.invokeMethod<bool>('copyRichText', {
        'text': text,
        'html': html,
      });
      _log('copyRichText channel result=$result');
      if (result != true) {
        throw ClipboardException(
            'Copy rich text operation failed', 'COPY_RICH_ERROR');
      }
      final data = EnhancedClipboardData(text: text, html: html);
      _lastData = data;
      _notifyListeners(data);
      _log('copyRichText success textLength=${text.length} htmlLength=${html?.length ?? 0}');
    } on PlatformException catch (e) {
      _log('copyRichText platformError code=${e.code} hasMessage=${e.message != null}');
      throw ClipboardException(
        'Failed to copy rich text: ${e.message}',
        'COPY_RICH_ERROR',
      );
    } catch (e) {
      // Fallback to Flutter's Clipboard API
      try {
        _log('copyRichText fallback Clipboard.setData start');
        await Clipboard.setData(
          ClipboardData(text: text.isNotEmpty ? text : html ?? ''),
        );
        final data = EnhancedClipboardData(text: text, html: html);
        _lastData = data;
        _notifyListeners(data);
        _log('copyRichText fallback success');
      } catch (fallbackError) {
        _log('copyRichText fallbackError type=${fallbackError.runtimeType}');
        throw ClipboardException(
          'Failed to copy rich text: $e',
          'COPY_RICH_ERROR',
        );
      }
    }
  }

  /// Copy multiple formats simultaneously
  static Future<void> copyMultiple(Map<String, dynamic> formats) async {
    _log("copyMultiple entry formatsCount=${formats.length} hasText=${formats.containsKey('text/plain')} hasHtml=${formats.containsKey('text/html')} hasImage=${formats.containsKey('image/png')}");
    if (formats.isEmpty) {
      _log('copyMultiple rejected EMPTY_FORMATS');
      throw ClipboardException(
        'At least one format must be provided',
        'EMPTY_FORMATS',
      );
    }

    try {
      final convertedFormats = Map<String, dynamic>.from(formats);

      final result = await _channel.invokeMethod<bool>(
        'copyMultiple',
        {'formats': convertedFormats},
      );
      _log('copyMultiple channel result=$result');
      if (result != true) {
        throw ClipboardException(
            'Copy multiple formats operation failed', 'COPY_MULTIPLE_ERROR');
      }

      final text = formats['text/plain']?.toString();
      final html = formats['text/html']?.toString();
      Uint8List? imageBytes;
      if (formats['image/png'] is Uint8List) {
        imageBytes = formats['image/png'] as Uint8List;
      } else if (formats['image/png'] is List<int>) {
        imageBytes = Uint8List.fromList(formats['image/png'] as List<int>);
      }

      final data = EnhancedClipboardData(
        text: text,
        html: html,
        imageBytes: imageBytes,
        customData: formats,
      );
      _lastData = data;
      _notifyListeners(data);
      _log('copyMultiple success textLength=${text?.length ?? 0} htmlLength=${html?.length ?? 0} imageBytes=${imageBytes?.length ?? 0}');
    } on PlatformException catch (e) {
      _log('copyMultiple platformError code=${e.code} hasMessage=${e.message != null}');
      throw ClipboardException(
        'Failed to copy multiple formats: ${e.message}',
        'COPY_MULTIPLE_ERROR',
      );
    } catch (e) {
      // Fallback: copy text only
      try {
        final text = formats['text/plain']?.toString() ?? '';
        _log('copyMultiple fallback Clipboard.setData textLength=${text.length}');
        await Clipboard.setData(ClipboardData(text: text));
        final data = EnhancedClipboardData(text: text, customData: formats);
        _lastData = data;
        _notifyListeners(data);
        _log('copyMultiple fallback success');
      } catch (fallbackError) {
        _log('copyMultiple fallbackError type=${fallbackError.runtimeType}');
        throw ClipboardException(
          'Failed to copy multiple formats: $e',
          'COPY_MULTIPLE_ERROR',
        );
      }
    }
  }

  /// Copy image to clipboard
  /// [imageBytes] should be PNG format bytes
  static Future<void> copyImage(Uint8List imageBytes) async {
    _log('copyImage entry bytesLength=${imageBytes.length}');
    if (imageBytes.isEmpty) {
      _log('copyImage rejected EMPTY_IMAGE');
      throw ClipboardException('Image bytes cannot be empty', 'EMPTY_IMAGE');
    }

    // Web platform support
    if (kIsWeb) {
      try {
        _log('copyImage web implementation start');
        await _copyImageWeb(imageBytes);
        final data = EnhancedClipboardData(imageBytes: imageBytes);
        _lastData = data;
        _notifyListeners(data);
        _log('copyImage web success bytesLength=${imageBytes.length}');
        return;
      } catch (e) {
        _log('copyImage web error type=${e.runtimeType}');
        throw ClipboardException(
          'Failed to copy image on web: $e',
          'COPY_IMAGE_ERROR',
        );
      }
    }

    // Native platform support
    try {
      final result = await _channel.invokeMethod<bool>(
        'copyImage',
        {'imageBytes': imageBytes},
      );
      _log('copyImage channel result=$result');
      if (result != true) {
        throw ClipboardException(
            'Copy image operation failed', 'COPY_IMAGE_ERROR');
      }
      final data = EnhancedClipboardData(imageBytes: imageBytes);
      _lastData = data;
      _notifyListeners(data);
      _log('copyImage success bytesLength=${imageBytes.length}');
    } on PlatformException catch (e) {
      _log('copyImage platformError code=${e.code} hasMessage=${e.message != null}');
      throw ClipboardException(
        'Failed to copy image: ${e.message}',
        'COPY_IMAGE_ERROR',
      );
    } catch (e) {
      _log('copyImage error type=${e.runtimeType}');
      throw ClipboardException('Failed to copy image: $e', 'COPY_IMAGE_ERROR');
    }
  }

  /// Web-specific image copy implementation
  static Future<void> _copyImageWeb(Uint8List imageBytes) async {
    // Use conditional import for web - function is imported from web stub/web implementation
    return copyImageWebImpl(imageBytes);
  }

  /// Copy with success/error callbacks
  static Future<void> copyWithCallback({
    required String text,
    void Function()? onSuccess,
    Function(String error)? onError,
  }) async {
    try {
      await copy(text);
      onSuccess?.call();
    } catch (e) {
      final error = e is ClipboardException ? e.message : e.toString();
      onError?.call(error);
      rethrow;
    }
  }

  /// Paste text from clipboard
  static Future<String> paste() async {
    _log('paste entry');
    // Web platform support
    if (kIsWeb) {
      try {
        final text = await pasteTextWebImpl();
        _log('paste web success textLength=${text.length}');
        return text;
      } catch (e) {
        _log('paste web error type=${e.runtimeType}, fallback start');
        // Fallback to Flutter's Clipboard API on web
        try {
          final data = await Clipboard.getData('text/plain');
          _log('paste web fallback success textLength=${data?.text?.length ?? 0}');
          return data?.text?.toString() ?? "";
        } catch (fallbackError) {
          _log('paste web fallbackError type=${fallbackError.runtimeType}');
          throw ClipboardException(
              'Failed to paste text on web: $e', 'PASTE_ERROR');
        }
      }
    }

    // Native platform support
    try {
      final result =
          await _channel.invokeMethod<Map<dynamic, dynamic>>('paste');
      _log("paste channel returned hasResult=${result != null} hasText=${result?['text'] != null}");
      if (result != null && result['text'] != null) {
        _log("paste success textLength=${(result['text'] as String).length}");
        return result['text'] as String;
      }
      // Fallback to Flutter's Clipboard API
      final data = await Clipboard.getData('text/plain');
      _log('paste fallback Clipboard.getData textLength=${data?.text?.length ?? 0}');
      return data?.text?.toString() ?? "";
    } on PlatformException catch (e) {
      _log('paste platformError code=${e.code} hasMessage=${e.message != null}, fallback start');
      // Fallback to Flutter's Clipboard API
      try {
        final data = await Clipboard.getData('text/plain');
        _log('paste platform fallback success textLength=${data?.text?.length ?? 0}');
        return data?.text?.toString() ?? "";
      } catch (fallbackError) {
        _log('paste platform fallbackError type=${fallbackError.runtimeType}');
        throw ClipboardException(
            'Failed to paste text: ${e.message}', 'PASTE_ERROR');
      }
    } catch (e) {
      _log('paste error type=${e.runtimeType}');
      throw ClipboardException('Failed to paste text: $e', 'PASTE_ERROR');
    }
  }

  /// Paste rich text from clipboard
  static Future<EnhancedClipboardData> pasteRichText() async {
    _log('pasteRichText entry');
    // Web platform support
    if (kIsWeb) {
      try {
        final result = await pasteRichTextWebImpl();
        // Convert Map to EnhancedClipboardData
        final data =
            EnhancedClipboardData.fromMap(result as Map<dynamic, dynamic>);
        _lastData = data;
        _log('pasteRichText web success hasText=${data.hasText} hasHtml=${data.hasHtml} hasImage=${data.hasImage}');
        return data;
      } catch (e) {
        _log('pasteRichText web error type=${e.runtimeType}, fallback start');
        // Fallback to Flutter's Clipboard API on web
        try {
          final data = await Clipboard.getData('text/plain');
          final htmlData = await Clipboard.getData('text/html');
          final clipboardData = EnhancedClipboardData(
            text: data?.text,
            html: htmlData?.text,
          );
          _lastData = clipboardData;
          _log('pasteRichText web fallback success textLength=${clipboardData.text?.length ?? 0} htmlLength=${clipboardData.html?.length ?? 0}');
          return clipboardData;
        } catch (fallbackError) {
          _log('pasteRichText web fallbackError type=${fallbackError.runtimeType}');
          throw ClipboardException(
            'Failed to paste rich text on web: $e',
            'PASTE_RICH_ERROR',
          );
        }
      }
    }

    // Native platform support
    try {
      final result =
          await _channel.invokeMethod<Map<dynamic, dynamic>>('pasteRichText');
      _log('pasteRichText channel returned hasResult=${result != null}');
      if (result != null) {
        final data = EnhancedClipboardData.fromMap(result);
        _lastData = data;
        _log('pasteRichText success hasText=${data.hasText} hasHtml=${data.hasHtml} hasImage=${data.hasImage}');
        return data;
      }
      // Fallback to Flutter's Clipboard API
      final data = await Clipboard.getData('text/plain');
      final htmlData = await Clipboard.getData('text/html');
      final clipboardData = EnhancedClipboardData(
        text: data?.text,
        html: htmlData?.text,
      );
      _lastData = clipboardData;
      _log('pasteRichText fallback success textLength=${clipboardData.text?.length ?? 0} htmlLength=${clipboardData.html?.length ?? 0}');
      return clipboardData;
    } on PlatformException catch (e) {
      _log('pasteRichText platformError code=${e.code} hasMessage=${e.message != null}, fallback start');
      // Fallback to Flutter's Clipboard API
      try {
        final data = await Clipboard.getData('text/plain');
        final htmlData = await Clipboard.getData('text/html');
        final clipboardData = EnhancedClipboardData(
          text: data?.text,
          html: htmlData?.text,
        );
        _lastData = clipboardData;
        _log('pasteRichText platform fallback success textLength=${clipboardData.text?.length ?? 0} htmlLength=${clipboardData.html?.length ?? 0}');
        return clipboardData;
      } catch (fallbackError) {
        _log('pasteRichText platform fallbackError type=${fallbackError.runtimeType}');
        throw ClipboardException(
          'Failed to paste rich text: ${e.message}',
          'PASTE_RICH_ERROR',
        );
      }
    } catch (e) {
      _log('pasteRichText error type=${e.runtimeType}');
      throw ClipboardException(
        'Failed to paste rich text: $e',
        'PASTE_RICH_ERROR',
      );
    }
  }

  /// Paste image from clipboard
  /// Returns the image bytes if available, null otherwise
  static Future<Uint8List?> pasteImage() async {
    _log('pasteImage entry');
    // Web platform support
    if (kIsWeb) {
      try {
        final imageBytes = await _pasteImageWeb();
        _log('pasteImage web result bytesLength=${imageBytes?.length ?? 0}');
        return imageBytes;
      } catch (e) {
        _log('pasteImage web error type=${e.runtimeType}, returning null');
        // Return null on web errors (clipboard might not have image)
        return null;
      }
    }

    // Native platform support
    try {
      final result =
          await _channel.invokeMethod<Map<dynamic, dynamic>>('pasteImage');
      _log("pasteImage channel returned hasResult=${result != null} hasImage=${result?['imageBytes'] != null}");
      if (result != null && result['imageBytes'] != null) {
        final bytes = result['imageBytes'] as List<dynamic>;
        final imageBytes = Uint8List.fromList(bytes.cast<int>());
        _log('pasteImage success bytesLength=${imageBytes.length}');
        return imageBytes;
      }
      _log('pasteImage no image data');
      return null;
    } on PlatformException catch (e) {
      _log('pasteImage platformError code=${e.code} hasMessage=${e.message != null}, returning null');
      return null;
    } catch (e) {
      _log('pasteImage error type=${e.runtimeType}, returning null');
      return null;
    }
  }

  /// Web-specific image paste implementation
  static Future<Uint8List?> _pasteImageWeb() async {
    // Use conditional import for web - function is imported from web stub/web implementation
    return pasteImageWebImpl();
  }

  /// Get clipboard content type
  /// Note: This method no longer accesses the clipboard automatically to avoid permission prompts.
  /// Call paste() or pasteRichText() first to access clipboard content.
  static Future<ClipboardContentType> getContentType() async {
    _log('getContentType entry');
    try {
      final result = await _channel.invokeMethod<String>('getContentType');
      _log('getContentType channel result=$result');
      if (result != null && result != 'unknown') {
        switch (result) {
          case 'text':
            return ClipboardContentType.text;
          case 'html':
            return ClipboardContentType.html;
          case 'image':
            return ClipboardContentType.image;
          case 'files':
            return ClipboardContentType.files;
          case 'mixed':
            return ClipboardContentType.mixed;
          case 'empty':
            return ClipboardContentType.empty;
          default:
            return ClipboardContentType.unknown;
        }
      }
      // Return unknown to avoid accessing clipboard automatically
      return ClipboardContentType.unknown;
    } catch (e) {
      _log('getContentType error type=${e.runtimeType}, returning unknown');
      return ClipboardContentType.unknown;
    }
  }

  /// Check if clipboard has content
  /// Note: This method no longer accesses the clipboard automatically to avoid permission prompts.
  /// Call paste() or pasteRichText() first to access clipboard content.
  static Future<bool> hasData() async {
    _log('hasData entry');
    try {
      final result = await _channel.invokeMethod<bool>('hasData');
      _log('hasData channel result=$result');
      if (result != null) {
        return result;
      }
      // Return false to avoid accessing clipboard automatically
      return false;
    } catch (e) {
      _log('hasData error type=${e.runtimeType}, returning false');
      return false;
    }
  }

  /// Check if clipboard is empty
  static Future<bool> isEmpty() async {
    return !(await hasData());
  }

  /// Clear clipboard
  static Future<void> clear() async {
    _log('clear entry');
    try {
      final result = await _channel.invokeMethod<bool>('clear');
      _log('clear channel result=$result');
      if (result != true) {
        throw ClipboardException('Clear operation failed', 'CLEAR_ERROR');
      }
      _lastData = EnhancedClipboardData();
      _notifyListeners(_lastData!);
      _log('clear success');
    } on PlatformException catch (e) {
      _log('clear platformError code=${e.code} hasMessage=${e.message != null}, fallback start');
      // Fallback
      try {
        await Clipboard.setData(const ClipboardData(text: ''));
        _lastData = EnhancedClipboardData();
        _notifyListeners(_lastData!);
        _log('clear fallback success');
      } catch (fallbackError) {
        _log('clear fallbackError type=${fallbackError.runtimeType}');
        throw ClipboardException(
            'Failed to clear clipboard: ${e.message}', 'CLEAR_ERROR');
      }
    } catch (e) {
      _log('clear error type=${e.runtimeType}');
      throw ClipboardException('Failed to clear clipboard: $e', 'CLEAR_ERROR');
    }
  }

  /// Get clipboard data size (approximate)
  /// Note: This method no longer accesses the clipboard automatically to avoid permission prompts.
  /// Call paste() or pasteRichText() first to access clipboard content.
  static Future<int> getDataSize() async {
    _log('getDataSize entry');
    try {
      final result = await _channel.invokeMethod<int>('getDataSize');
      _log('getDataSize channel result=$result');
      if (result != null) {
        return result;
      }
      // Return 0 to avoid accessing clipboard automatically
      return 0;
    } catch (e) {
      _log('getDataSize error type=${e.runtimeType}, returning 0');
      return 0;
    }
  }

  /// Validate input before copying
  static bool isValidInput(String text) {
    return text.isNotEmpty && text.trim().isNotEmpty;
  }

  /// Add clipboard change listener
  /// Returns a function to remove the listener
  static Function() addListener(Function(EnhancedClipboardData) listener) {
    _listeners.add(listener);
    _log('addListener listenersCount=${_listeners.length}');
    // Return a cleanup function
    return () => removeListener(listener);
  }

  /// Remove clipboard change listener
  static void removeListener(Function(EnhancedClipboardData) listener) {
    _listeners.remove(listener);
    _log('removeListener listenersCount=${_listeners.length}');
  }

  /// Remove all listeners
  static void removeAllListeners() {
    _listeners.clear();
    _log('removeAllListeners listenersCount=0');
  }

  /// Start monitoring clipboard changes using native notifications
  static Future<void> startMonitoring({
    Duration interval = const Duration(milliseconds: 500),
  }) async {
    _log('startMonitoring entry isMonitoring=$_isMonitoring intervalMs=${interval.inMilliseconds}');
    if (_isMonitoring) {
      _log('startMonitoring skipped alreadyMonitoring');
      return;
    }

    try {
      // Try to use native clipboard change notifications
      _clipboardChangeSubscription =
          _eventChannel.receiveBroadcastStream().listen(
        (dynamic event) {
          try {
            if (event is Map) {
              final data = EnhancedClipboardData.fromMap(event);
              _log('startMonitoring event received hasText=${data.hasText} hasHtml=${data.hasHtml} hasImage=${data.hasImage}');
              if (_lastData?.text != data.text ||
                  _lastData?.html != data.html ||
                  _lastData?.imageBytes != data.imageBytes) {
                _lastData = data;
                _notifyListeners(data);
                _log('startMonitoring event notified listeners=${_listeners.length}');
              }
            }
          } catch (e) {
            _log('startMonitoring event parse error type=${e.runtimeType}');
            // Ignore parsing errors
          }
        },
        onError: (error) {
          _log('startMonitoring streamError type=${error.runtimeType}, fallback polling');
          // If native monitoring fails, fall back to polling
          _startPollingMonitoring(interval);
        },
      );

      // Start native monitoring on platform
      await _channel.invokeMethod<bool>('startMonitoring');
      _isMonitoring = true;
      _log('startMonitoring native success');
    } catch (e) {
      _log('startMonitoring native error type=${e.runtimeType}, fallback polling');
      // Fallback to polling if native monitoring is not available
      _startPollingMonitoring(interval);
    }
  }

  /// Internal method for polling-based monitoring (fallback)
  static Timer? _monitoringTimer;
  static void _startPollingMonitoring(Duration interval) {
    _log('_startPollingMonitoring start intervalMs=${interval.inMilliseconds}');
    _monitoringTimer?.cancel();
    _monitoringTimer = Timer.periodic(interval, (timer) async {
      try {
        final currentData = await pasteRichText();
        if (_lastData?.text != currentData.text ||
            _lastData?.html != currentData.html ||
            _lastData?.imageBytes != currentData.imageBytes) {
          _lastData = currentData;
          _notifyListeners(currentData);
          _log('_startPollingMonitoring notified listeners=${_listeners.length}');
        }
      } catch (e) {
        _log('_startPollingMonitoring tick error type=${e.runtimeType}');
        // Ignore monitoring errors
      }
    });
    _isMonitoring = true;
    _log('_startPollingMonitoring active');
  }

  /// Stop monitoring clipboard changes
  static Future<void> stopMonitoring() async {
    _log('stopMonitoring entry isMonitoring=$_isMonitoring');
    _isMonitoring = false;
    _monitoringTimer?.cancel();
    _monitoringTimer = null;
    await _clipboardChangeSubscription?.cancel();
    _clipboardChangeSubscription = null;
    try {
      await _channel.invokeMethod<bool>('stopMonitoring');
      _log('stopMonitoring channel success');
    } catch (e) {
      _log('stopMonitoring channel error type=${e.runtimeType} ignored');
      // Ignore errors when stopping
    }
  }

  /// Get debug information
  static Future<Map<String, dynamic>> getDebugInfo() async {
    _log('getDebugInfo entry');
    try {
      final hasData = await FlutterClipboard.hasData();
      final contentType = await FlutterClipboard.getContentType();
      final dataSize = await FlutterClipboard.getDataSize();

      final info = <String, dynamic>{
        'hasData': hasData,
        'contentType': contentType.toString(),
        'dataSize': dataSize,
        'listenersCount': _listeners.length,
        'isMonitoring': _isMonitoring,
        'lastData': _lastData?.text,
        'hasNativeMonitoring': _clipboardChangeSubscription != null,
      };
      _log('getDebugInfo success hasData=$hasData contentType=$contentType dataSize=$dataSize listeners=${_listeners.length} isMonitoring=$_isMonitoring');
      return info;
    } catch (e) {
      _log('getDebugInfo error type=${e.runtimeType}');
      return {
        'error': e.toString(),
        'listenersCount': _listeners.length,
        'isMonitoring': _isMonitoring,
      };
    }
  }

  /// Set mock data for testing
  static Future<void> setMockData(String text) async {
    _log('setMockData entry textLength=${text.length}');
    _lastData = EnhancedClipboardData(text: text);
    _notifyListeners(_lastData!);
    _log('setMockData notified listeners=${_listeners.length}');
  }

  // Legacy methods for backward compatibility
  /// controlC receives a string text and saves to Clipboard
  /// returns boolean value
  static Future<bool> controlC(String text) async {
    _log('controlC entry textLength=${text.length}');
    try {
      await copy(text);
      _log('controlC success');
      return true;
    } catch (e) {
      _log('controlC error type=${e.runtimeType}');
      return false;
    }
  }

  /// controlV retrieves the data from clipboard.
  /// same as paste
  /// But returns dynamic data
  static Future<dynamic> controlV() async {
    _log('controlV entry');
    try {
      final data = await pasteRichText();
      _log('controlV success resultType=${data.runtimeType}');
      return data;
    } catch (e) {
      _log('controlV error type=${e.runtimeType}');
      return null;
    }
  }

  // Private helper methods
  static void _notifyListeners(EnhancedClipboardData data) {
    final listeners = List<Function(EnhancedClipboardData)>.from(_listeners);
    for (final listener in listeners) {
      try {
        listener(data);
      } catch (e) {
        // Ignore listener errors but log in debug mode
        _log('notifyListeners listener error type=${e.runtimeType}');
      }
    }
  }
}
