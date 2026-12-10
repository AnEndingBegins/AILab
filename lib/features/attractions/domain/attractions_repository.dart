import 'package:geolocator/geolocator.dart';
import '../../../services/attraction_service.dart';

abstract interface class AttractionsRepository {
  Future<void> initialize();
  Future<Position?> currentPosition();
  Future<AttractionQueryResult> search(String text, {Position? position});
}
