import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/controllers/auth_controller.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _supabase = Supabase.instance.client;

  String? _username;
  String? _email;
  bool _loading = true;
  bool _saving = false;
  bool _signingOut = false;
  bool _deletingAccount = false;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final user = _supabase.auth.currentUser;
    if (user == null) return;

    try {
      final data = await _supabase
          .from('profile')
          .select('username, email')
          .eq('user_id', user.id)
          .single();

      if (mounted) {
        setState(() {
          _username = data['username'] as String?;
          _email = data['email'] as String? ?? user.email;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _email = user.email;
          _loading = false;
        });
      }
    }
  }

  // ── Edit username ─────────────────────────────────────────────────────────

  Future<void> _showEditUsernameSheet() async {
    final controller = TextEditingController(text: _username);
    final formKey = GlobalKey<FormState>();
    String? serverError;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(
            left: 24,
            right: 24,
            top: 24,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 32,
          ),
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Handle bar
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 20),
                    decoration: BoxDecoration(
                      color: AppColors.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const Text(
                  'Edit Username',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'This is how other members see you in groups.',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 20),
                StatefulBuilder(
                  builder: (ctx, setSheetState) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextFormField(
                          controller: controller,
                          autofocus: true,
                          textInputAction: TextInputAction.done,
                          style: const TextStyle(
                            fontSize: 15,
                            color: AppColors.textPrimary,
                          ),
                          decoration: const InputDecoration(
                            hintText: 'Enter username',
                            prefixIcon: Icon(Icons.person_outline_rounded,
                                size: 18, color: AppColors.textHint),
                          ),
                          // Clear any server-side error as soon as the user
                          // starts editing again, matching the rest of the app.
                          onChanged: (_) {
                            if (serverError != null) {
                              setSheetState(() => serverError = null);
                            }
                          },
                          validator: (v) {
                            final val = v?.trim() ?? '';
                            if (val.isEmpty) return 'Username cannot be empty';
                            if (val.length < 2) {
                              return 'At least 2 characters required';
                            }
                            if (val.length > 30) return 'Max 30 characters';
                            return null;
                          },
                        ),
                        // Server / non-input errors are shown as a distinct
                        // error box beneath the field instead of inline.
                        if (serverError != null) ...[
                          const SizedBox(height: 8),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: AppColors.error.withValues(alpha: 0.07),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: AppColors.error.withValues(alpha: 0.35),
                                width: 1,
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.info_outline_rounded,
                                  size: 15,
                                  color: AppColors.error,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    serverError!,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: AppColors.error,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        ElevatedButton(
                          onPressed: _saving
                              ? null
                              : () async {
                                  if (!formKey.currentState!.validate()) {
                                    return;
                                  }
                                  final newName = controller.text.trim();

                                  setSheetState(() => _saving = true);

                                  final error = await _updateUsername(newName);

                                  if (error != null) {
                                    setSheetState(() {
                                      _saving = false;
                                      serverError = error;
                                    });
                                    return;
                                  }

                                  setSheetState(() => _saving = false);

                                  if (ctx.mounted) {
                                    Navigator.of(ctx).pop();
                                  }
                                },
                          child: _saving
                              ? const SizedBox(
                                  height: 18,
                                  width: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text('Save Changes'),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Updates the username. Returns `null` on success, or a non-technical
  /// error message to show under the field on failure.
  Future<String?> _updateUsername(String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) {
      return 'Username cannot be empty';
    }

    final user = _supabase.auth.currentUser;
    if (user == null) {
      return 'Couldn\'t update username. Please try again.';
    }

    try {
      await _supabase
          .from('profile')
          .update({'username': trimmed}).eq('user_id', user.id);

      if (mounted) setState(() => _username = trimmed);
      _showSnack('Username updated', success: true);
      return null;
    } on PostgrestException catch (e) {
      return _friendlyMessage(e,
          fallback: 'Couldn\'t update username. Please try again.');
    } catch (e) {
      return _friendlyMessage(e,
          fallback: 'Couldn\'t update username. Please try again.');
    }
  }

  // ── Sign out ──────────────────────────────────────────────────────────────

  Future<void> _signOut() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    try {
      // AuthController.signOut() clears the local session regardless of
      // network availability, so this succeeds offline on the first try.
      await AuthController.instance.signOut();
      if (mounted) context.go(AppConstants.routeLogin);
    } catch (e) {
      if (mounted) {
        setState(() => _signingOut = false);
        _showSnack(_friendlyMessage(e,
            fallback: 'Failed to sign out. Please try again.'));
      }
    }
  }

  // ── Delete account ────────────────────────────────────────────────────────

  Future<void> _confirmDeleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Delete Account',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        content: const Text(
          'This will permanently delete your account and all associated data. '
          'This action cannot be undone.',
          style: TextStyle(
            fontSize: 14,
            color: AppColors.textSecondary,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(
              'Cancel',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              'Delete',
              style: TextStyle(
                color: AppColors.error,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) await _deleteAccount();
  }

  Future<void> _deleteAccount() async {
    final user = _supabase.auth.currentUser;
    if (user == null) return;

    setState(() => _deletingAccount = true);

    try {
      // 1. Mark all group memberships as 'left'
      await _supabase
          .from('member')
          .update({'status': 'left'}).eq('user_id', user.id);

      // 2. Call Edge Function to delete the auth user via admin API
      await _supabase.functions.invoke('delete-user');

      // 3. Sign out locally (clears local session even if offline)
      await AuthController.instance.signOut();

      if (mounted) {
        context.go(AppConstants.routeLogin);
      }
    } on PostgrestException catch (e) {
      if (mounted) {
        setState(() => _deletingAccount = false);
        _showSnack(_friendlyMessage(e,
            fallback: 'Couldn\'t delete your account. Please try again.'));
      }
    } on FunctionException catch (e) {
      if (mounted) {
        setState(() => _deletingAccount = false);
        _showSnack(_friendlyMessage(e,
            fallback: 'Couldn\'t delete your account. Please try again.'));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _deletingAccount = false);
        _showSnack(_friendlyMessage(e,
            fallback: 'Couldn\'t delete your account. Please try again.'));
      }
    }
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  /// Converts any exception into a short, non-technical message. Network
  /// issues get a specific message; everything else falls back to [fallback]
  /// so raw Postgrest/Function/SDK error text never reaches the user.
  String _friendlyMessage(Object error, {required String fallback}) {
    final msg = error.toString().toLowerCase();
    if (msg.contains('network') ||
        msg.contains('socket') ||
        msg.contains('host lookup') ||
        msg.contains('connection') ||
        msg.contains('failed host')) {
      return 'No internet connection. Please check your network and try again.';
    }
    return fallback;
  }

  void _showSnack(String message, {bool success = false}) {
    if (!mounted) return;
    final color = success ? AppColors.success : AppColors.error;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(
                success
                    ? Icons.check_circle_outline_rounded
                    : Icons.info_outline_rounded,
                size: 20,
                color: color,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor: color.withValues(alpha: 0.08),
          elevation: 0,
          behavior: SnackBarBehavior.floating,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: color.withValues(alpha: 0.35), width: 1),
          ),
          margin: const EdgeInsets.all(16),
          duration: const Duration(seconds: 4),
        ),
      );
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return _loading
        ? const Center(
            child: CircularProgressIndicator(color: AppColors.primary))
        : CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── Header bar ────────────────────────────────────────
                    Container(
                      color: AppColors.background,
                      width: double.infinity,
                      padding: EdgeInsets.only(
                        top: MediaQuery.of(context).padding.top + 14,
                        left: 20,
                        right: 20,
                        bottom: 14,
                      ),
                      child: Center(
                        child: Text(
                          'Profile',
                          style: GoogleFonts.inter(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ),

                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Center(
                            child: Column(
                              children: [
                                _Avatar(username: _username),
                                const SizedBox(height: 12),
                                Text(
                                  _username ?? '—',
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _email ?? '',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 32),

                          // ── Account info card ────────────────────────────
                          _SectionLabel('Account'),
                          const SizedBox(height: 8),
                          _InfoCard(
                            children: [
                              _InfoRow(
                                icon: Icons.person_outline_rounded,
                                label: 'Username',
                                value: _username ?? '—',
                                onTap: _showEditUsernameSheet,
                                trailing: const Icon(
                                  Icons.edit_outlined,
                                  size: 16,
                                  color: AppColors.textHint,
                                ),
                              ),
                              const _Divider(),
                              _InfoRow(
                                icon: Icons.mail_outline_rounded,
                                label: 'Email',
                                value: _email ?? '—',
                              ),
                            ],
                          ),

                          const SizedBox(height: 32),

                          // ── Sign Out button ───────────────────────────────
                          _ActionButton(
                            label: 'Sign Out',
                            onTap: _signOut,
                            loading: _signingOut,
                          ),

                          const SizedBox(height: 12),

                          // ── Delete Account button ─────────────────────────
                          _ActionButton(
                            label: 'Delete Account',
                            onTap: _confirmDeleteAccount,
                            destructive: true,
                            loading: _deletingAccount,
                          ),

                          const SizedBox(height: 32),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
  }
}

// ── Sub-widgets ───────────────────────────────────────────────────────────────

class _Avatar extends StatelessWidget {
  final String? username;
  const _Avatar({this.username});

  @override
  Widget build(BuildContext context) {
    final initials =
        (username?.isNotEmpty == true) ? username![0].toUpperCase() : '?';

    return Container(
      width: 76,
      height: 76,
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.12),
        shape: BoxShape.circle,
        border: Border.all(
            color: AppColors.primary.withValues(alpha: 0.25), width: 2),
      ),
      alignment: Alignment.center,
      child: Text(
        initials,
        style: const TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w700,
          color: AppColors.primary,
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: const TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: AppColors.textHint,
        letterSpacing: 0.8,
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final List<Widget> children;
  const _InfoCard({required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border, width: 0.8),
      ),
      child: Column(children: children),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Color iconColor;
  final Color labelColor;

  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
    this.trailing,
    this.iconColor = AppColors.textSecondary,
    this.labelColor = AppColors.textPrimary,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 18, color: iconColor),
            const SizedBox(width: 12),
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: labelColor,
              ),
            ),
            const Spacer(),
            if (value.isNotEmpty)
              Text(
                value,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
            if (trailing != null) ...[
              const SizedBox(width: 6),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

class _ActionButton extends StatefulWidget {
  final String label;
  final VoidCallback? onTap;
  final bool destructive;
  final bool loading;

  const _ActionButton({
    required this.label,
    this.onTap,
    this.destructive = false,
    this.loading = false,
  });

  @override
  State<_ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<_ActionButton> {
  bool _pressed = false;

  Future<void> _handleTap() async {
    if (widget.onTap == null || widget.loading) return;
    setState(() => _pressed = true);
    await Future.delayed(const Duration(milliseconds: 120));
    if (mounted) setState(() => _pressed = false);
    widget.onTap!();
  }

  @override
  Widget build(BuildContext context) {
    // Sign out → solid black. Delete → solid dark red (no border on either).
    const signOutColor = Color(0xFF1A1A1A);
    const deleteColor = Color(0xFFE05C5C);

    final bgColor = widget.destructive ? deleteColor : signOutColor;
    final pressed = _pressed || widget.loading;

    return GestureDetector(
      onTap: _handleTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 80),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: bgColor.withValues(alpha: pressed ? 0.80 : 1.0),
          borderRadius: BorderRadius.circular(14),
        ),
        alignment: Alignment.center,
        child: widget.loading
            ? const SizedBox(
                height: 16,
                width: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Text(
                widget.label,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(left: 15, right: 15),
      child: Divider(height: 0.8, thickness: 0.8, color: AppColors.border),
    );
  }
}
