import '../../../services/local_memory_service.dart';

abstract interface class MemoryRepository {
  Future<void> initialize();
  Future<List<LocalMemory>> recent();
  Future<int> count();
  Future<List<LocalMemory>> search(String query);
  Future<void> add(String text);
  Future<void> delete(int id);
}
