import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/auth_provider.dart';
import '../services/gh_db_service.dart';
import '../services/notification_service.dart';
import '../services/user_service.dart';
import '../theme.dart';

class ChangePasswordDialog extends ConsumerStatefulWidget {
  /// [forced]: password temporanea dell'admin, si esce solo cambiandola o
  /// dall'account (pop senza `true`).
  const ChangePasswordDialog({super.key, this.forced = false});

  final bool forced;

  @override
  ConsumerState<ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends ConsumerState<ChangePasswordDialog> {
  final _oldCtrl  = TextEditingController();
  final _newCtrl  = TextEditingController();
  final _confCtrl = TextEditingController();
  bool _obscureOld  = true;
  bool _obscureNew  = true;
  bool _obscureConf = true;
  bool _loading = false;
  bool _resetRequested = false;
  String? _error;

  @override
  void dispose() {
    _oldCtrl.dispose(); _newCtrl.dispose(); _confCtrl.dispose();
    super.dispose();
  }

  /// Stessa richiesta del login, con l'utente già noto.
  Future<void> _requestReset() async {
    final user = ref.read(authProvider).currentUser;
    if (user == null) return;
    setState(() { _loading = true; _error = null; });
    try {
      final name = await UserService().requestPasswordReset(user.username ?? '');
      if (name != null) await NotificationService().notifyPasswordResetRequested(name);
      if (mounted) setState(() { _loading = false; _resetRequested = true; });
    } catch (_) {
      if (mounted) setState(() { _error = 'Impossibile contattare il server. Riprova.'; _loading = false; });
    }
  }

  Future<void> _save() async {
    final user = ref.read(authProvider).currentUser;
    if (user == null) return;

    final db = GhDbService();

    // Verifica password attuale (gestisce hash legacy e PBKDF2)
    final raw = db.users.firstWhere(
      (u) => u['id'] == user.id,
      orElse: () => {},
    );
    final stored = raw['password_hash'] as String?;
    if (raw.isEmpty || stored == null ||
        !GhDbService.verifyPassword(_oldCtrl.text, stored)) {
      setState(() => _error = 'Password attuale non corretta.');
      return;
    }

    final newPwd = _newCtrl.text.trim();
    if (newPwd.length < 4) {
      setState(() => _error = 'La nuova password deve avere almeno 4 caratteri.');
      return;
    }
    if (newPwd != _confCtrl.text.trim()) {
      setState(() => _error = 'Le password non coincidono.');
      return;
    }
    if (widget.forced && newPwd == _oldCtrl.text) {
      setState(() => _error = 'Scegli una password diversa da quella temporanea.');
      return;
    }

    setState(() { _loading = true; _error = null; });
    try {
      await db.updateUserPassword(user.id, GhDbService.hashPassword(newPwd));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() { _error = 'Errore: $e'; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !widget.forced,
      child: AlertDialog(
      backgroundColor: kCard,
      title: Text(widget.forced ? 'Scegli una nuova password' : 'Cambia password',
          style: const TextStyle(color: kText)),
      content: SizedBox(
        width: wideDialogW(context, 320),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _pwdField(widget.forced ? 'Password temporanea' : 'Password attuale', _oldCtrl, _obscureOld,
                () => setState(() => _obscureOld = !_obscureOld)),
            Align(
              alignment: Alignment.centerRight,
              child: _resetRequested
                  ? const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'Richiesta inviata: gli amministratori ti daranno una password temporanea.',
                        style: TextStyle(color: kTextDim, fontSize: 12),
                      ),
                    )
                  : TextButton(
                      onPressed: _loading ? null : _requestReset,
                      child: const Text('Password dimenticata?', style: TextStyle(fontSize: 12)),
                    ),
            ),
            const SizedBox(height: 12),
            _pwdField('Nuova password', _newCtrl, _obscureNew,
                () => setState(() => _obscureNew = !_obscureNew)),
            const SizedBox(height: 12),
            _pwdField('Conferma nuova password', _confCtrl, _obscureConf,
                () => setState(() => _obscureConf = !_obscureConf)),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: kError, fontSize: 12)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _loading ? null : () => Navigator.pop(context),
          child: Text(widget.forced ? 'Esci' : 'Annulla', style: const TextStyle(color: kTextDim)),
        ),
        ElevatedButton(
          onPressed: _loading ? null : _save,
          child: _loading
              ? const SizedBox(width: 16, height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Salva'),
        ),
      ],
      ),
    );
  }

  Widget _pwdField(String label, TextEditingController ctrl, bool obscure, VoidCallback toggle) =>
      TextField(
        controller: ctrl,
        obscureText: obscure,
        style: const TextStyle(color: kText),
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          suffixIcon: IconButton(
            icon: Icon(obscure ? Icons.visibility_off : Icons.visibility, size: 18, color: kTextDim),
            onPressed: toggle,
          ),
        ),
      );
}
