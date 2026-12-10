import 'package:flutter/foundation.dart';

abstract class BaseViewModel extends ChangeNotifier {
  bool _loading = false;
  String? _error;
  bool get isLoading => _loading;
  String? get errorMessage => _error;
  @protected
  void setLoading(bool value) {
    _loading = value;
    notifyListeners();
  }

  @protected
  void setError(Object error) {
    _error = error.toString();
    notifyListeners();
  }

  @protected
  void clearError() {
    _error = null;
  }
}
