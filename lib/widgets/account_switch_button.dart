import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/user_models.dart';
import '../providers/auth_provider.dart';
import '../theme.dart';

/// Cambio account come in AVES Tecnici: passa senza password a un altro
/// account già entrato su questo dispositivo (es. TM, direttore, istruttore,
/// frequentatore di prova). Compare solo al TM o a chi ha altri account
/// salvati: per tutti gli altri non c'è.
class AccountSwitchButton extends ConsumerWidget {
  const AccountSwitchButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final user = auth.currentUser;
    final others = auth.otherAccounts;
    if (user == null ||
        (others.isEmpty && user.userRole != UserRole.adminMaster)) {
      return const SizedBox.shrink();
    }

    Widget item(IconData icon, String text) => Row(
          children: [
            Icon(icon, color: kTextDim, size: 20),
            const SizedBox(width: 12),
            Flexible(
              child: Text(text,
                  style: const TextStyle(color: kText, fontSize: 13)),
            ),
          ],
        );

    return PopupMenuButton<String>(
      color: kSurface,
      tooltip: 'Cambia account',
      icon: const Icon(Icons.switch_account_outlined, color: kTextDim),
      onSelected: (v) async {
        final auth = ref.read(authProvider);
        if (v == '+') {
          await auth.signOut(keepAccount: true);
          if (context.mounted) context.go('/login');
          return;
        }
        final next = await auth.switchAccount(v);
        if (next != null && context.mounted) context.go(next.userRole.home);
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          enabled: false,
          child: item(Icons.account_circle_outlined,
              '${user.fullName} · ${user.userRole.label}'),
        ),
        for (final o in others)
          PopupMenuItem(
            value: o.id,
            child: item(
                Icons.swap_horiz, 'Passa a ${o.fullName} · ${o.userRole.label}'),
          ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: '+',
          child: item(Icons.person_add_alt, 'Aggiungi account'),
        ),
      ],
    );
  }
}
