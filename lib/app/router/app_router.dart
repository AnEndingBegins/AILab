import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../services/app_error_reporter.dart';

import '../../features/digital_human/presentation/digital_human_page.dart';
import '../../features/home/presentation/startup_page.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    navigatorKey: AppErrorReporter.navigatorKey,
    initialLocation: '/startup',
    routes: [
      GoRoute(path: '/startup', builder: (_, _) => const StartupPage()),
      GoRoute(path: '/home', builder: (_, _) => const DigitalHumanPage()),
      GoRoute(
        path: '/digital-human',
        builder: (_, _) => const DigitalHumanPage(),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
