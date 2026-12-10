import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../services/app_error_reporter.dart';

import '../../features/home/presentation/home_page.dart';
import '../../features/home/presentation/startup_page.dart';
import '../../features/asr/presentation/asr_page.dart';
import '../../features/attractions/presentation/attractions_page.dart';
import '../../features/conversation/presentation/conversation_page.dart';
import '../../features/memory/presentation/local_memory_page.dart';
import '../../features/ocr/presentation/ocr_page.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    navigatorKey: AppErrorReporter.navigatorKey,
    initialLocation: '/startup',
    routes: [
      GoRoute(path: '/startup', builder: (_, _) => const StartupPage()),
      GoRoute(path: '/home', builder: (_, _) => const HomePage()),
      GoRoute(path: '/attractions', builder: (_, _) => const AttractionsPage()),
      GoRoute(
        path: '/conversation',
        builder: (_, _) => const ConversationPage(),
      ),
      GoRoute(path: '/memory', builder: (_, _) => const LocalMemoryPage()),
      GoRoute(path: '/asr', builder: (_, _) => const AsrTestPage()),
      GoRoute(path: '/ocr', builder: (_, _) => const OcrPage()),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
