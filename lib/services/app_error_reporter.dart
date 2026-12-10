import 'dart:async';
import 'dart:io';

import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class AppErrorReporter {
  AppErrorReporter._();

  static final navigatorKey = GlobalKey<NavigatorState>();
  static bool _dialogOpen = false;
  static Future<void> _writeQueue = Future<void>.value();

  static void install() {
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      report(details.exception, details.stack ?? StackTrace.current);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      report(error, stack);
      return true;
    };
  }

  static void report(Object error, StackTrace stack) {
    final message =
        '${DateTime.now().toIso8601String()}\n'
        '错误：$error\n\n堆栈：\n$stack\n\n${'=' * 72}\n';
    _writeQueue = _writeQueue.then((_) async {
      try {
        final directory = await getApplicationSupportDirectory();
        final file = File(
          '${directory.path}${Platform.pathSeparator}crash.log',
        );
        await file.writeAsString(message, mode: FileMode.append, flush: true);
      } catch (_) {
        // Keep reporting visible even if local log storage is unavailable.
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _showDialog(message));
  }

  static void _showDialog(String message) {
    final context = navigatorKey.currentState?.overlay?.context;
    if (context == null || _dialogOpen) return;
    _dialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.error_outline_rounded, color: Colors.red),
            SizedBox(width: 8),
            Expanded(child: Text('应用遇到错误')),
          ],
        ),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: SelectableText(
              message,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: message));
              if (dialogContext.mounted) {
                ScaffoldMessenger.of(
                  dialogContext,
                ).showSnackBar(const SnackBar(content: Text('错误信息已复制')));
              }
            },
            icon: const Icon(Icons.copy_rounded),
            label: const Text('复制错误信息'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    ).whenComplete(() => _dialogOpen = false);
  }
}
