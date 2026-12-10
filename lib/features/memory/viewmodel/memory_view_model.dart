import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/base/base_view_model.dart';
import '../data/memory_repository_impl.dart';
import '../domain/memory_repository.dart';
import '../../../services/local_memory_service.dart';

class MemoryViewModel extends BaseViewModel {
  MemoryViewModel({MemoryRepository? repository})
    : _repository = repository ?? MemoryRepositoryImpl();
  final MemoryRepository _repository;
  List<LocalMemory> items = const [];
  bool loading = true, searching = false, hasSearched = false;
  int count = 0;
  String? error;
  Future<void> loadRecent() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      await _repository.initialize();
      items = await _repository.recent();
      count = await _repository.count();
      hasSearched = false;
    } catch (e) {
      error = '本地记忆准备失败：$e';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> search(String query) async {
    if (query.trim().isEmpty || searching) return;
    searching = true;
    hasSearched = true;
    error = null;
    notifyListeners();
    try {
      items = await _repository.search(query.trim());
    } catch (e) {
      error = '检索失败：$e';
    } finally {
      searching = false;
      notifyListeners();
    }
  }

  Future<bool> add(String text) async {
    try {
      await _repository.add(text);
      await loadRecent();
      return error == null;
    } catch (e) {
      error = '保存失败：$e';
      notifyListeners();
      return false;
    }
  }

  Future<bool> delete(LocalMemory item) async {
    try {
      await _repository.delete(item.id);
      await loadRecent();
      return error == null;
    } catch (e) {
      error = '删除失败：$e';
      notifyListeners();
      return false;
    }
  }
}

final memoryViewModelProvider =
    ChangeNotifierProvider.autoDispose<MemoryViewModel>(
      (ref) => MemoryViewModel(),
    );
