import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app/app_theme.dart';
import 'app/router/app_router.dart';
import 'services/app_error_reporter.dart';

void main() {
  runZonedGuarded(() {
    WidgetsFlutterBinding.ensureInitialized();
    AppErrorReporter.install();
    runApp(const ProviderScope(child: DemoApp()));
  }, (error, stack) => AppErrorReporter.report(error, stack));
}

class DemoApp extends ConsumerWidget {
  const DemoApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp.router(
    debugShowCheckedModeBanner: false,
    title: '本地 AI 实验室',
    theme: AppTheme.light,
    routerConfig: ref.watch(appRouterProvider),
  );
}
