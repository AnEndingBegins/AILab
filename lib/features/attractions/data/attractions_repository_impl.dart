import 'package:geolocator/geolocator.dart';
import '../../../services/attraction_service.dart';
import '../domain/attractions_repository.dart';

class AttractionsRepositoryImpl implements AttractionsRepository {
  AttractionsRepositoryImpl([AttractionService? service])
    : _service = service ?? AttractionService.instance;
  final AttractionService _service;
  @override
  Future<void> initialize() => _service.initialize();
  @override
  Future<Position?> currentPosition() => _service.currentPosition();
  @override
  Future<AttractionQueryResult> search(String text, {Position? position}) =>
      _service.search(text, position: position);
}
