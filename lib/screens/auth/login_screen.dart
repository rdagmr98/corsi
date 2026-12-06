import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../../models/user_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/course_service.dart';
import '../../services/notification_service.dart';
import '../../services/user_service.dart';
import '../../theme.dart';
import '../../widgets/caae_title.dart' show devCredit;
import '../../widgets/birth_dialog.dart';
import '../../widgets/change_password_dialog.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  static const _bgDecoration = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Color(0xFF060D14),
        kBg,
        kSurface,
      ],
    ),
  );

  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _usernameFocus = FocusNode();
  final _passwordFocus = FocusNode();
  final _userService = UserService();
  final _courseService = CourseService();
  bool _obscure = true;
  bool _restoring = true;

  Widget _fieldLabel(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          text,
          style: const TextStyle(
            color: kTextDim,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      );

  @override
  void initState() {
    super.initState();
    ref.read(authProvider).restore().then((ok) {
      if (!mounted) return;
      if (ok) {
        _goHome(ref.read(authProvider).currentUser!);
      } else {
        setState(() => _restoring = false);
      }
    });
  }

  @override
  void dispose() {
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    final auth = ref.read(authProvider);
    final ok = await auth.login(_usernameCtrl.text.trim(), _passwordCtrl.text);
    if (!ok || !mounted) return;
    _goHome(auth.currentUser!);
  }

  Future<void> _goHome(AppUser user) async {
    // Vale anche per la sessione ripristinata: restore e login passano entrambi da qui.
    if (user.mustChangePassword) {
      final changed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const ChangePasswordDialog(forced: true),
      );
      if (!mounted) return;
      if (changed != true) {
        await ref.read(authProvider).signOut();
        if (mounted) setState(() => _restoring = false);
        return;
      }
    }
    // Frequentatori registrati prima che servissero: data e luogo di nascita
    // per il certificato, chiesti a ogni apertura finché mancano («Più tardi» passa).
    if (user.userRole == UserRole.attendee &&
        _userService.birthOf(user.id).isEmpty) {
      final birth = await askBirthData(context);
      if (!mounted) return;
      if (birth != null) await _userService.setBirth(user.id, birth);
      if (!mounted) return;
    }
    context.go(user.userRole.home);
  }

  Future<void> _forgotPassword() async {
    final ctrl = TextEditingController(text: _usernameCtrl.text.trim());
    final send = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCard,
        title: const Text('Password dimenticata', style: TextStyle(color: kText, fontSize: 16)),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'La richiesta arriva agli amministratori, che ti daranno una password temporanea.',
                style: TextStyle(color: kTextDim, fontSize: 13),
              ),
              const SizedBox(height: 14),
              _fieldLabel('Username'),
              TextField(
                controller: ctrl,
                decoration: const InputDecoration(
                  hintText: 'Inserisci username',
                  isDense: true,
                ),
                style: const TextStyle(color: kText),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annulla', style: TextStyle(color: kTextDim)),
          ),
          ElevatedButton(
            onPressed: () {
              if (ctrl.text.trim().isNotEmpty) Navigator.pop(ctx, true);
            },
            child: const Text('Invia richiesta'),
          ),
        ],
      ),
    );
    final username = ctrl.text.trim();
    ctrl.dispose();
    if (send != true || !mounted) return;
    var message = 'Se l\'utente esiste, la richiesta è stata inviata agli amministratori.';
    try {
      await ref.read(authProvider).initDb();
      final name = await _userService.requestPasswordReset(username);
      if (name != null) await NotificationService().notifyPasswordResetRequested(name);
    } catch (_) {
      message = 'Impossibile contattare il server. Riprova.';
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _register() async {
    final nomeCtrl = TextEditingController();
    final cognomeCtrl = TextEditingController();
    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final placeCtrl = TextEditingController();
    DateTime? birthDate;
    UserRole role = UserRole.attendee;
    String? error;
    bool busy = false;
    bool obscure = true;

    await ref.read(authProvider).initDb();
    if (!mounted) {
      nomeCtrl.dispose();
      cognomeCtrl.dispose();
      userCtrl.dispose();
      passCtrl.dispose();
      placeCtrl.dispose();
      return;
    }
    final courses = _courseService
        .getAllCourses()
        .where((c) => c.status == 'planning' || c.status == 'active')
        .toList();
    String? selectedCourseId = courses.isNotEmpty ? courses.first.id : null;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: kCard,
          title: const Text('Registrazione', style: TextStyle(color: kText, fontSize: 16)),
          content: SizedBox(
            width: 340,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _fieldLabel('Nome'),
                  TextField(
                    controller: nomeCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Nome',
                      isDense: true,
                    ),
                    style: const TextStyle(color: kText),
                  ),
                  const SizedBox(height: 12),
                  _fieldLabel('Cognome'),
                  TextField(
                    controller: cognomeCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Cognome',
                      isDense: true,
                    ),
                    style: const TextStyle(color: kText),
                  ),
                  const SizedBox(height: 12),
                  _fieldLabel('Username'),
                  TextField(
                    controller: userCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Username',
                      isDense: true,
                    ),
                    style: const TextStyle(color: kText),
                  ),
                  const SizedBox(height: 12),
                  _fieldLabel('Password'),
                  TextField(
                    controller: passCtrl,
                    obscureText: obscure,
                    decoration: InputDecoration(
                      hintText: 'Almeno 4 caratteri',
                      isDense: true,
                      suffixIcon: IconButton(
                        icon: Icon(
                          obscure ? Icons.visibility_off : Icons.visibility,
                          color: kTextDim,
                          size: 18,
                        ),
                        onPressed: () => setDlg(() => obscure = !obscure),
                      ),
                    ),
                    style: const TextStyle(color: kText),
                  ),
                  const SizedBox(height: 12),
                  _fieldLabel('Ruolo'),
                  DropdownButtonFormField<UserRole>(
                    initialValue: role,
                    dropdownColor: kSurface,
                    isExpanded: true,
                    style: const TextStyle(color: kText),
                    decoration: const InputDecoration(isDense: true),
                    items: const [
                      DropdownMenuItem(
                        value: UserRole.attendee,
                        child: Text('Frequentatore'),
                      ),
                      DropdownMenuItem(
                        value: UserRole.instructor,
                        child: Text('Istruttore'),
                      ),
                    ],
                    onChanged: (v) => setDlg(() => role = v ?? UserRole.attendee),
                  ),
                  if (role == UserRole.attendee) ...[
                    // Servono al certificato di fine corso (ES-04/05).
                    const SizedBox(height: 12),
                    _fieldLabel('Data di nascita'),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.calendar_today_outlined, size: 16),
                      label: Text(
                        birthDate == null
                            ? 'Scegli la data'
                            : DateFormat('dd/MM/yyyy').format(birthDate!),
                      ),
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: ctx,
                          initialDate: birthDate ?? DateTime(2000),
                          firstDate: DateTime(1950),
                          lastDate: DateTime.now(),
                          initialEntryMode: DatePickerEntryMode.input,
                        );
                        if (d != null) setDlg(() => birthDate = d);
                      },
                    ),
                    const SizedBox(height: 12),
                    _fieldLabel('Luogo di nascita'),
                    TextField(
                      controller: placeCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Comune (provincia)',
                        isDense: true,
                      ),
                      style: const TextStyle(color: kText),
                    ),
                    const SizedBox(height: 12),
                    if (courses.isEmpty)
                      const Text(
                        'Nessun corso disponibile al momento.',
                        style: TextStyle(color: kWarning, fontSize: 11),
                      )
                    else ...[
                      _fieldLabel('Corso'),
                      DropdownButtonFormField<String>(
                        initialValue: selectedCourseId,
                        dropdownColor: kSurface,
                        isExpanded: true,
                        style: const TextStyle(color: kText),
                        decoration: const InputDecoration(isDense: true),
                        items: courses
                            .map((c) => DropdownMenuItem(
                                value: c.id,
                                child: Text(c.title,
                                    overflow: TextOverflow.ellipsis)))
                            .toList(),
                        onChanged: (v) => setDlg(() => selectedCourseId = v),
                      ),
                    ],
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Center(
                      child: Text(error!,
                          style: const TextStyle(color: kError, fontSize: 12),
                          textAlign: TextAlign.center),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(ctx),
              child: const Text('Annulla', style: TextStyle(color: kTextDim)),
            ),
            ElevatedButton(
              onPressed: busy
                  ? null
                  : () async {
                      final nome = nomeCtrl.text.trim();
                      final cognome = cognomeCtrl.text.trim();
                      final username = userCtrl.text.trim();
                      final password = passCtrl.text;
                      final place = placeCtrl.text.trim();
                      final attendee = role == UserRole.attendee;
                      if (nome.isEmpty ||
                          cognome.isEmpty ||
                          username.isEmpty ||
                          password.length < 4 ||
                          (attendee && (birthDate == null || place.isEmpty))) {
                        setDlg(() => error =
                            'Compila tutti i campi (password di almeno 4 caratteri).');
                        return;
                      }
                      setDlg(() {
                        busy = true;
                        error = null;
                      });
                      try {
                        await ref.read(authProvider).initDb();
                        if (_userService.usernameExists(username)) {
                          setDlg(() {
                            busy = false;
                            error = 'Username già in uso.';
                          });
                          return;
                        }
                        final newUser = await _userService.createUser(
                          nome: nome,
                          cognome: cognome,
                          username: username,
                          password: password,
                          role: role,
                          // Come la scrive il certificato: «1 January 2000, Viterbo».
                          nascita:
                              attendee ? formatBirth(birthDate!, place) : null,
                        );
                        if (role == UserRole.attendee && selectedCourseId != null) {
                          final course = _courseService.findById(selectedCourseId!);
                          if (course != null) {
                            await _courseService.updateCourse(course.copyWith(
                              attendeeIds: [...course.attendeeIds, newUser.id],
                            ));
                          }
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                        _usernameCtrl.text = username;
                        _passwordCtrl.text = password;
                        await _login();
                      } catch (e) {
                        setDlg(() {
                          busy = false;
                          error = 'Errore di registrazione: $e';
                        });
                      }
                    },
              child: busy
                  ? const SizedBox(
                      height: 16,
                      width: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Registrati'),
            ),
          ],
        ),
      ),
    );

    nomeCtrl.dispose();
    cognomeCtrl.dispose();
    userCtrl.dispose();
    passCtrl.dispose();
    placeCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    if (_restoring) {
      return Scaffold(
        backgroundColor: kBg,
        body: Container(
          decoration: _bgDecoration,
          child: const Center(child: CircularProgressIndicator()),
        ),
      );
    }
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    final logoSize = isMobile ? 96.0 : 120.0;
    final cardPadding = isMobile ? 20.0 : 28.0;

    return Scaffold(
      backgroundColor: kBg,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: _bgDecoration,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Image.asset(
                        'assets/images/smam_logo.png',
                        width: logoSize,
                        height: logoSize,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Gestione Corsi',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontSize: 22,
                            color: kText,
                            letterSpacing: 0.4,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Manutenzione Aeronautica',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            letterSpacing: 0.6,
                          ),
                    ),
                    const SizedBox(height: 28),
                    Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: EdgeInsets.all(cardPadding),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'ACCESSO',
                              style: TextStyle(
                                color: kText,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.6,
                              ),
                            ),
                            const SizedBox(height: 18),
                            _fieldLabel('Username'),
                            TextField(
                              controller: _usernameCtrl,
                              focusNode: _usernameFocus,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.username],
                              decoration: const InputDecoration(
                                hintText: 'Inserisci username',
                                prefixIcon: Icon(Icons.person_outline,
                                    color: kTextDim),
                                isDense: true,
                              ),
                              style: const TextStyle(color: kText),
                              onSubmitted: (_) => FocusScope.of(context)
                                  .requestFocus(_passwordFocus),
                            ),
                            const SizedBox(height: 16),
                            _fieldLabel('Password'),
                            TextField(
                              controller: _passwordCtrl,
                              focusNode: _passwordFocus,
                              textInputAction: TextInputAction.done,
                              autofillHints: const [AutofillHints.password],
                              obscureText: _obscure,
                              decoration: InputDecoration(
                                hintText: 'Inserisci password',
                                prefixIcon: const Icon(Icons.lock_outline,
                                    color: kTextDim),
                                isDense: true,
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscure
                                        ? Icons.visibility_off
                                        : Icons.visibility,
                                    color: kTextDim,
                                  ),
                                  onPressed: () =>
                                      setState(() => _obscure = !_obscure),
                                ),
                              ),
                              style: const TextStyle(color: kText),
                              onSubmitted: (_) => _login(),
                            ),
                            if (auth.error != null) ...[
                              const SizedBox(height: 14),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: kError.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                      color: kError.withValues(alpha: 0.35)),
                                ),
                                child: Text(
                                  auth.error!,
                                  style: const TextStyle(
                                      color: kError, fontSize: 12),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ],
                            const SizedBox(height: 22),
                            ElevatedButton(
                              onPressed: auth.isLoading ? null : _login,
                              child: auth.isLoading
                                  ? const SizedBox(
                                      height: 18,
                                      width: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text('Accedi'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextButton(
                      onPressed: auth.isLoading ? null : _forgotPassword,
                      child: const Text(
                        'Password dimenticata?',
                        style: TextStyle(color: kTextDim, fontSize: 13),
                      ),
                    ),
                    TextButton(
                      onPressed: auth.isLoading ? null : _register,
                      child: const Text(
                        'Non hai un account? Registrati',
                        style: TextStyle(color: kTextDim, fontSize: 13),
                      ),
                    ),
                    const SizedBox(height: 20),
                    const Text(devCredit,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: kTextDim, fontSize: 12)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
