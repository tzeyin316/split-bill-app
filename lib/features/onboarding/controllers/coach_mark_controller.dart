import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/constants/app_constants.dart';

/// Tracks which one-time contextual coach marks the user has already seen.
///
/// This is a device-local UI concern, not user data, so it's backed by
/// SharedPreferences directly rather than going through SQLite/Supabase —
/// no need for it to sync across devices.
///
/// Add one constant per coach-marked screen below, then call [hasSeen] /
/// [markSeen] with that key from the screen's state.
class CoachMarkController {
  CoachMarkController._();
  static final CoachMarkController instance = CoachMarkController._();

  static const _keyPrefix = AppConstants.prefCoachMarkSeenPrefix;

  // ── Screen keys ────────────────────────────────────────────────────────
  static const groupList = 'group_list';
  static const createGroup = 'create_group';
  static const joinGroup = 'join_group';
  static const groupHome = 'group_home';
  static const groupActivity = 'group_activity';
  static const groupAnalysis = 'group_analysis';
  static const expenseForm = 'expense_form';
  static const paymentForm = 'payment_form';
  static const tax = 'tax';

  static const _allKeys = [
    groupList,
    createGroup,
    joinGroup,
    groupHome,
    groupActivity,
    groupAnalysis,
    expenseForm,
    paymentForm,
    tax,
  ];

  Future<bool> hasSeen(String screenKey) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('$_keyPrefix$screenKey') ?? false;
  }

  Future<void> markSeen(String screenKey) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('$_keyPrefix$screenKey', true);
  }

  /// Dev helper — clears every coach mark flag so they all replay.
  /// Handy to wire to a debug button in ProfilePage while testing.
  Future<void> resetAll() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in _allKeys) {
      await prefs.remove('$_keyPrefix$key');
    }
  }
}
