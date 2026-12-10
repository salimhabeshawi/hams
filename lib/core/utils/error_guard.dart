// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/foundation.dart';

/// Holds the latest uncaught Flutter/platform error so the UI can show a
/// recoverable error screen with a Retry button instead of crashing.
class AppErrorGuard {
  static final ValueNotifier<String?> error = ValueNotifier<String?>(null);

  static void install() {
    FlutterError.onError = (FlutterErrorDetails details) {
      debugPrint('Hams FlutterError: ${details.exceptionAsString()}');
      report(details.exceptionAsString());
    };
    PlatformDispatcher.instance.onError = (Object err, StackTrace stack) {
      debugPrint('Hams PlatformError: $err\n$stack');
      report(err.toString());
      return true;
    };
  }

  static void report(String message) {
    error.value = message;
  }

  static void clear() {
    error.value = null;
  }
}
