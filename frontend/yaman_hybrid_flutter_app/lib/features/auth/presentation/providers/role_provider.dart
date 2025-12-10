import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/user_role.dart';

const String _selectedRoleKey = 'selected_role';

final roleProvider = StateNotifierProvider<RoleNotifier, UserRole?>((ref) {
  return RoleNotifier();
});

class RoleNotifier extends StateNotifier<UserRole?> {
  RoleNotifier() : super(null) {
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final roleString = prefs.getString(_selectedRoleKey);

      if (roleString != null) {
        state = UserRoleExtension.fromString(roleString);
      }
    } catch (e) {
      debugPrint('❌ Error loading role: $e');
    }
  }

  Future<bool> setRole(UserRole role) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_selectedRoleKey, role.value);
      state = role;
      return true;
    } catch (e) {
      debugPrint('❌ Error saving role: $e');
      return false;
    }
  }

  Future<void> clearRole() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_selectedRoleKey);
      state = null;
    } catch (e) {
      debugPrint('❌ Error clearing role: $e');
    }
  }

  bool get hasSelectedRole => state != null;
}
