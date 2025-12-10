import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/domain/models/user_role.dart';
import '../../features/auth/presentation/providers/role_provider.dart';

final routeGuardProvider = Provider<RouteGuard>((ref) {
  return RouteGuard(ref);
});

class RouteGuard {
  final Ref _ref;

  RouteGuard(this._ref);

  bool canAccessProtectedRoute() {
    final selectedRole = _ref.read(roleProvider);
    return selectedRole != null;
  }

  bool canAccessRoute(String path, UserRole? selectedRole) {
    const publicPaths = [
      '/login',
      '/register',
      '/otp-verification',
      '/role-selection',
      '/unauthorized',
    ];

    if (publicPaths.contains(path)) {
      return true;
    }

    if (selectedRole == null) {
      return false;
    }

    final adminPaths = ['/admin_dashboard', '/users', '/analytics', '/settings'];
    final supervisorPaths = ['/dashboard/supervisor', '/work-orders/supervisor'];
    final engineerPaths = ['/dashboard/engineer', '/tasks', '/inspections'];
    const salesPaths = ['/sales_dashboard', '/quotes'];
    const clientPaths = ['/dashboard/customer'];

    switch (selectedRole) {
      case UserRole.admin:
        return true;
      case UserRole.supervisor:
        return supervisorPaths.any((p) => path.startsWith(p)) ||
            !adminPaths.any((p) => path.startsWith(p));
      case UserRole.engineer:
        return engineerPaths.any((p) => path.startsWith(p)) ||
            path.startsWith('/dashboard/engineer');
      case UserRole.sales:
        return salesPaths.any((p) => path.startsWith(p)) ||
            path.startsWith('/dashboard/sales');
      case UserRole.client:
        return clientPaths.any((p) => path.startsWith(p)) ||
            path.startsWith('/dashboard/customer');
    }
  }

  String? getRedirectPath(UserRole role) {
    switch (role) {
      case UserRole.client:
        return '/dashboard/customer';
      case UserRole.sales:
        return '/dashboard/sales';
      case UserRole.engineer:
        return '/dashboard/engineer';
      case UserRole.supervisor:
        return '/dashboard/supervisor';
      case UserRole.admin:
        return '/admin_dashboard';
    }
  }
}
