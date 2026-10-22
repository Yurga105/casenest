import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../artifacts/artifact_detail_page.dart';
import '../artifacts/artifacts_list_page.dart';
import '../artifacts/models.dart';
import '../home/home_shell.dart';
import '../import_export/import_page.dart';
import '../members/members_page.dart';
import '../runs/plan_editor_page.dart';
import '../runs/plans_page.dart';
import '../runs/run_detail_page.dart';
import '../runs/test_player_page.dart';
import 'login_page.dart';

enum AuthStatus { loading, authenticated, unauthenticated }

/// Состояние авторизации. Имя AppAuthState, чтобы не путать с AuthState
/// из supabase_flutter (элемент потока onAuthStateChange).
class AppAuthState {
  const AppAuthState({
    this.status = AuthStatus.loading,
    this.memberships = const [],
  });

  final AuthStatus status;
  final List<Membership> memberships;

  bool get isAuthenticated => status == AuthStatus.authenticated;
}

/// Auth + членства в клиентах. StateNotifier сам является Listenable —
/// используется как refreshListenable для go_router.
class AuthController extends StateNotifier<AppAuthState> {
  AuthController(this._supabase) : super(const AppAuthState()) {
    _subscription = _supabase.auth.onAuthStateChange.listen((data) {
      switch (data.event) {
        case AuthChangeEvent.initialSession:
        case AuthChangeEvent.signedIn:
        case AuthChangeEvent.signedOut:
        case AuthChangeEvent.tokenRefreshed:
          _reload();
        default:
          break;
      }
    });
    _reload();
  }

  final SupabaseClient _supabase;
  StreamSubscription<AuthState>? _subscription;

  Membership? get currentMembership {
    final list = state.memberships;
    return list.isEmpty ? null : list.first;
  }

  Future<void> _reload() async {
    final user = _supabase.auth.currentUser;
    if (user == null) {
      state = const AppAuthState(status: AuthStatus.unauthenticated);
      return;
    }
    try {
      // Только свои членства: RLS даёт участнику читать все членства его
      // клиента (это нужно странице «Участники»), поэтому без фильтра по
      // user_id переключатель клиентов показывал название клиента по разу
      // на каждого участника (находка e2e №3).
      final rows = await _supabase
          .from('client_members')
          .select('client_id, role, client:clients(id, name)')
          .eq('user_id', user.id)
          // ВАЖНО: ascending обязателен — postgrest-dart в order() по
          // умолчанию сортирует по УБЫВАНИЮ (в отличие от SQL и postgrest-js),
          // и дефолтным клиентом становился последний по id («Лютик» вместо
          // «Ромашки»), что ломало e2e-сценарий и ожидания чеклиста.
          .order('client_id', ascending: true);
      state = AppAuthState(
        status: AuthStatus.authenticated,
        memberships:
            rows.map<Membership>((r) => Membership.fromJson(r)).toList(),
      );
    } catch (_) {
      // Сессия есть, но членства не читаются — UI покажет «нет доступа».
      state = const AppAuthState(status: AuthStatus.authenticated);
    }
  }

  Future<void> signIn(String email, String password) async {
    await _supabase.auth.signInWithPassword(email: email, password: password);
    // onAuthStateChange перезагрузит состояние
  }

  /// Self-serve создание клиента: создатель становится admin (триггер БД).
  /// Без .select(): PostgREST выполняет INSERT ... RETURNING, а PostgreSQL
  /// проверяет возвращаемые строки и по SELECT-политике clients_select_member
  /// («ты участник клиента»). Членство создаёт AFTER-триггер handle_new_client,
  /// который срабатывает позже вычисления RETURNING, поэтому insert().select()
  /// падал с «new row violates row-level security policy» и клиент вообще не
  /// создавался (находка e2e №5). Новый клиент подтянется в _reload() —
  /// отдельным запросом, уже после срабатывания триггера.
  ///
  /// Возвращает id созданного клиента (разность членств до/после перезагрузки)
  /// либо null, если определить его не удалось; вызывающий код сразу
  /// переключается на нового клиента.
  Future<String?> createClient(String name) async {
    final before = state.memberships.map((m) => m.clientId).toSet();
    await _supabase.from('clients').insert({'name': name.trim()});
    await _reload();
    final newIds = state.memberships
        .map((m) => m.clientId)
        .where((id) => !before.contains(id))
        .toList();
    return newIds.isEmpty ? null : newIds.first;
  }

  Future<void> signOut() async {
    await _supabase.auth.signOut();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}

final authControllerProvider =
    StateNotifierProvider<AuthController, AppAuthState>((ref) {
  return AuthController(Supabase.instance.client);
});

// Мост StateNotifier → ChangeNotifier: go_router refreshListenable требует
// Listenable, а StateNotifier им не является после отказа от миксина.
class _RouterListenable extends ChangeNotifier {
  _RouterListenable(StateNotifier<AppAuthState> notifier) {
    notifier.addListener((_) => notifyListeners());
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final controller = ref.watch(authControllerProvider.notifier);
  final router = GoRouter(
    initialLocation: '/',
    refreshListenable: _RouterListenable(controller),
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      final loggedIn = auth.isAuthenticated;
      final onLogin = state.matchedLocation == '/login';
      if (!loggedIn) {
        return onLogin ? null : '/login';
      }
      if (onLogin) return '/';
      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginPage(),
      ),
      ShellRoute(
        builder: (context, state, child) => HomeShell(child: child),
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const HomePage(),
          ),
          GoRoute(
            path: '/m/:moduleId',
            builder: (context, state) => ArtifactsListPage(
              moduleId: state.pathParameters['moduleId']!,
            ),
          ),
          GoRoute(
            path: '/a/:artifactId',
            builder: (context, state) => ArtifactDetailPage(
              artifactId: state.pathParameters['artifactId']!,
            ),
          ),
          GoRoute(
            path: '/import',
            builder: (context, state) => const ImportPage(),
          ),
          GoRoute(
            path: '/members',
            builder: (context, state) => const MembersPage(),
          ),
          GoRoute(
            path: '/plans/:projectId',
            builder: (context, state) => PlansPage(
              projectId: state.pathParameters['projectId']!,
            ),
          ),
          GoRoute(
            path: '/plans/:projectId/plan/:planId',
            builder: (context, state) => PlanEditorPage(
              projectId: state.pathParameters['projectId']!,
              planId: state.pathParameters['planId']!,
            ),
          ),
          GoRoute(
            path: '/runs/:runId',
            builder: (context, state) => RunDetailPage(
              runId: state.pathParameters['runId']!,
            ),
          ),
          GoRoute(
            path: '/runs/:runId/player',
            builder: (context, state) => TestPlayerPage(
              runId: state.pathParameters['runId']!,
              // ?item= — старт с конкретного элемента (тап по строке
              // таблицы прогона); иначе Player сам resume'ится.
              startItemId: state.uri.queryParameters['item'],
            ),
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

