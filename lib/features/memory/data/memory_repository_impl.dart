import '../../../services/local_memory_service.dart';
import '../domain/memory_repository.dart';

class MemoryRepositoryImpl implements MemoryRepository {
  MemoryRepositoryImpl([LocalMemoryService? service])
    : _service = service ?? LocalMemoryService.instance;
  final LocalMemoryService _service;
  @override
  Future<void> initialize() => _service.initialize();
  @override
  Future<List<LocalMemory>> recent() => _service.recent();
  @override
  Future<int> count() => _service.count();
  @override
  Future<List<LocalMemory>> search(String query) => _service.search(query);
  @override
  Future<void> add(String text) async {
    await _service.addMemory(text);
  }

  @override
  Future<void> delete(int id) => _service.delete(id);
}
