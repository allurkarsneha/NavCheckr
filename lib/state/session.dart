import 'package:flutter/foundation.dart';

/// App-level session state that Firebase Auth can't express on its own:
/// whether the user chose "Continue as guest" (browse-only, cannot write).
class SessionProvider extends ChangeNotifier {
  bool _isGuest = false;
  bool get isGuest => _isGuest;

  void enterGuestMode() {
    _isGuest = true;
    notifyListeners();
  }

  void exitGuestMode() {
    _isGuest = false;
    notifyListeners();
  }
}
