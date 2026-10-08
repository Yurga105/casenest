import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/auth_controller.dart';
import '../../shared/widgets.dart';
import '../tree/tree_panel.dart';

/// Оболочка приложения: панель дерева слева + содержимое справа.
class HomeShell extends ConsumerWidget {
  const HomeShell({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);

    if (auth.status == AuthStatus.loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (auth.memberships.isEmpty) {
      return const _NoClientView();
    }

    return Scaffold(
      // Обход движкового бага flutter/flutter#193235: если TreePanel идёт в
      // дереве РАНЬШЕ route-контейнера (Navigator/ModalScope), семантический
      // апдейт падает и панель навсегда исчезает из a11y-дерева. Stack
      // гарантирует, что панель стоит в порядке обхода ПОСЛЕ route-контента,
      // оставаясь визуально слева.
      body: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 301),
            child: child,
          ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: TreePanel(),
          ),
          const Positioned(
            left: 300,
            top: 0,
            bottom: 0,
            width: 1,
            child: VerticalDivider(width: 1),
          ),
        ],
      ),
    );
  }
}

/// Стартовая страница без выбранного модуля.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.checklist_outlined,
              size: 56, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 12),
          Text(
            'Выберите модуль в дереве слева',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            'Там появятся тест-кейсы и чек-листы этого модуля',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// Нет доступа ни к одному клиенту: создаём первого клиента (self-serve)
/// или выходим.
class _NoClientView extends ConsumerWidget {
  const _NoClientView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Нет доступа ни к одному клиенту',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            const Text('Создайте своего первого клиента — вы станете его админом.'),
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: const Icon(Icons.add_business_outlined),
              label: const Text('Создать клиента'),
              onPressed: () async {
                final name =
                    await promptDialog(context, title: 'Название клиента');
                if (name == null) return;
                try {
                  await ref
                      .read(authControllerProvider.notifier)
                      .createClient(name);
                } catch (e) {
                  if (context.mounted) {
                    showSnack(context, 'Ошибка: $e', error: true);
                  }
                }
              },
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () async {
                await Supabase.instance.client.auth.signOut();
              },
              child: const Text('Выйти'),
            ),
          ],
        ),
      ),
    );
  }
}
