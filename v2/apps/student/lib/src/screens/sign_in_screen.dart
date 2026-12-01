import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mp_core/mp_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../providers.dart';
import '../widgets.dart';

/// Where links in auth emails send the student back to: the app on a phone, the page in a browser.
String? get _emailRedirect => kIsWeb ? null : AppConfig.authRedirect;

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _creating = false;
  bool _busy = false;
  bool _showPassword = false;

  /// Shown under the form instead of a pop-up.
  String? _error;

  /// The address a confirmation email was just sent to; switches to the "check your inbox" view.
  String? _sentTo;

  /// Signing in failed because the address was never confirmed: offer to resend.
  bool _unconfirmed = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  GoTrueClient get _auth => ref.read(supabaseProvider).auth;

  Future<void> _submit() async {
    setState(() {
      _error = null;
      _unconfirmed = false;
    });
    if (!_form.currentState!.validate()) return;
    final email = _email.text.trim();
    setState(() => _busy = true);
    try {
      if (_creating) {
        final response = await _auth.signUp(
          email: email,
          password: _password.text,
          data: {'full_name': _name.text.trim()},
          emailRedirectTo: _emailRedirect,
        );
        // With email confirmation on there is no session until the link is opened.
        if (response.session == null && mounted) setState(() => _sentTo = email);
      } else {
        await _auth.signInWithPassword(email: email, password: _password.text);
      }
    } on AuthException catch (e) {
      if (!mounted) return;
      final notConfirmed = e.code == 'email_not_confirmed' || e.message.toLowerCase().contains('not confirmed');
      setState(() {
        _unconfirmed = notConfirmed;
        _error = notConfirmed
            ? 'This email address has not been confirmed yet. Open the link we emailed you, or send a new one.'
            : e.code == 'invalid_credentials'
            ? 'That email and password do not match.'
            : friendlyError(e);
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend(String email) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _auth.resend(type: OtpType.signup, email: email, emailRedirectTo: _emailRedirect);
      if (mounted) setState(() => _sentTo = email);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _google() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _auth.signInWithOAuth(OAuthProvider.google, redirectTo: _emailRedirect);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: _sentTo != null ? _checkInbox(context, _sentTo!) : _formView(context),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _logo(BuildContext context) => Container(
    width: 52,
    height: 52,
    decoration: BoxDecoration(color: MpPalette.brand, borderRadius: BorderRadius.circular(14)),
    alignment: Alignment.center,
    child: const Text(
      'MP',
      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 21, letterSpacing: -0.5),
    ),
  );

  Widget _checkInbox(BuildContext context, String email) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      key: const ValueKey('inbox'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(16)),
            child: Icon(Icons.mark_email_unread_outlined, color: scheme.primary, size: 28),
          ),
        ),
        const SizedBox(height: 24),
        Text('Check your inbox', style: theme.textTheme.headlineMedium),
        const SizedBox(height: 10),
        Text.rich(
          TextSpan(
            style: theme.textTheme.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
            children: [
              const TextSpan(text: 'We sent a confirmation link to '),
              TextSpan(text: email, style: TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w600)),
              const TextSpan(text: '. Open it on this phone to finish creating your account.'),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: scheme.surfaceContainer, borderRadius: BorderRadius.circular(12)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, size: 20, color: scheme.onSurfaceVariant),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'No email after a few minutes? Check the spam or promotions folder, then send it again.',
                  style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
        if (_error != null) ...[const SizedBox(height: 16), _ErrorBox(_error!)],
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _busy
              ? null
              : () => setState(() {
                  _sentTo = null;
                  _creating = false;
                  _error = null;
                  _password.clear();
                }),
          child: const Text('I have confirmed, sign in'),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: _busy ? null : () => _resend(email),
          child: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2))
              : const Text('Send the email again'),
        ),
        const SizedBox(height: 6),
        TextButton(
          onPressed: _busy
              ? null
              : () => setState(() {
                  _sentTo = null;
                  _creating = true;
                  _error = null;
                }),
          child: const Text('Use a different email'),
        ),
      ],
    );
  }

  Widget _formView(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Form(
      key: _form,
      child: Column(
        key: const ValueKey('form'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(alignment: Alignment.centerLeft, child: _logo(context)),
          const SizedBox(height: 24),
          Text(_creating ? 'Create your account' : 'Welcome back', style: theme.textTheme.headlineMedium),
          const SizedBox(height: 6),
          Text(
            'Maths Partner · Kerala PSC practice and mock tests',
            style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 28),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('Sign in')),
              ButtonSegment(value: true, label: Text('Create account')),
            ],
            selected: {_creating},
            onSelectionChanged: _busy
                ? null
                : (v) => setState(() {
                    _creating = v.first;
                    _error = null;
                    _unconfirmed = false;
                  }),
          ),
          const SizedBox(height: 20),
          if (_creating) ...[
            _Label('Name'),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(hintText: 'Your full name'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Enter your name' : null,
            ),
            const SizedBox(height: 14),
          ],
          _Label('Email'),
          TextFormField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.email],
            decoration: const InputDecoration(hintText: 'you@example.com'),
            validator: (v) => (v ?? '').contains('@') ? null : 'Enter your email address',
          ),
          const SizedBox(height: 14),
          _Label('Password'),
          TextFormField(
            controller: _password,
            obscureText: !_showPassword,
            decoration: InputDecoration(
              hintText: _creating ? 'At least 6 characters' : 'Your password',
              suffixIcon: IconButton(
                tooltip: _showPassword ? 'Hide password' : 'Show password',
                icon: Icon(_showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                onPressed: () => setState(() => _showPassword = !_showPassword),
              ),
            ),
            validator: (v) => (v ?? '').length >= 6 ? null : 'Use at least 6 characters',
            onFieldSubmitted: (_) => _submit(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            _ErrorBox(_error!),
            if (_unconfirmed)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _busy ? null : () => _resend(_email.text.trim()),
                  child: const Text('Send the confirmation email again'),
                ),
              ),
          ],
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: _busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4))
                : Text(_creating ? 'Create account' : 'Sign in'),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Row(
              children: [
                const Expanded(child: Divider()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text('or', style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                ),
                const Expanded(child: Divider()),
              ],
            ),
          ),
          OutlinedButton.icon(
            onPressed: _busy ? null : _google,
            icon: const Icon(Icons.g_mobiledata_rounded, size: 28),
            label: const Text('Continue with Google'),
          ),
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(text, style: Theme.of(context).textTheme.labelLarge),
  );
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFFEF2F2),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFFECACA)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.error_outline, size: 20, color: MpPalette.danger),
        const SizedBox(width: 10),
        Expanded(
          child: Text(message, style: const TextStyle(color: Color(0xFF7F1D1D), height: 1.4)),
        ),
      ],
    ),
  );
}
