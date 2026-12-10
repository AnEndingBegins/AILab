import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'home_view_model.dart';

final homeViewModelProvider = Provider<HomeViewModel>(
  (ref) => const HomeViewModel(),
);
