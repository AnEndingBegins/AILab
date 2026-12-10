import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/base/base_view_model.dart';
import '../data/attractions_repository_impl.dart';
import '../domain/attractions_repository.dart';
import '../../../services/attraction_service.dart';

class AttractionsViewModel extends BaseViewModel {
  AttractionsViewModel({AttractionsRepository? repository})
    : _repository = repository ?? AttractionsRepositoryImpl();
  final AttractionsRepository _repository;
  AttractionQueryResult? result;
  bool busy = false;
  String? error;
  Future<void> search(String text) async {
    if (text.trim().isEmpty || busy) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await _repository.initialize();
      final position = RegExp(r'附近|周边|离我最近').hasMatch(text)
          ? await _repository.currentPosition()
          : null;
      result = await _repository.search(text, position: position);
    } catch (e) {
      error = e.toString().replaceFirst('Bad state: ', '');
    } finally {
      busy = false;
      notifyListeners();
    }
  }
}

final attractionsViewModelProvider =
    ChangeNotifierProvider.autoDispose<AttractionsViewModel>(
      (ref) => AttractionsViewModel(),
    );
