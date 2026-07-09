import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/confirm_delete_dialog.dart';
import '../../onboarding/controllers/coach_mark_controller.dart';
import '../../onboarding/controllers/demo_data_controller.dart';
import '../../onboarding/controllers/home_shell_controller.dart';
import '../../onboarding/widgets/coach_mark_content.dart';
import '../controllers/profile_controller.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  // Public so HomePageState can hold a GlobalKey<ProfilePageState> and call
  // showCoachMarkTutorial() once the tour switches to this tab.
  @override
  State<ProfilePage> createState() => ProfilePageState();
}

class ProfilePageState extends State<ProfilePage> {
  final _controller = ProfileController.instance;

  // Invisible, zero-size, centered on screen — same trick GroupListPage's
  // intro step uses. There's nothing to spotlight for an ending message,
  // so this anchors it to the middle of the screen with a full black
  // overlay instead of highlighting a real widget.
  final _endAnchorKey = GlobalKey();

  // ── Onboarding tour (demo group only) ────────────────────────────────────
  //
  // Called externally by HomePageState.continueTourToProfile() once the
  // Tax Relief tour hands off here. This is the genuine last leg of the
  // whole tour — rather than spotlighting anything on this page, it shows
  // one full-screen "the tutorial ends here" message; tapping anywhere
  // ends the tour and drops back to the Groups tab, where the demo group
  // visibly disappears from the list.
  void showCoachMarkTutorial() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _showEndCoachMark());
  }

  void _showEndCoachMark() {
    if (!mounted) return;
    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'tour_end',
          keyTarget: _endAnchorKey,
          shape: ShapeLightFocus.Circle,
          // Zero-size anchor + zero padding — no visible cutout, so the
          // dim covers the whole screen with nothing highlighted, same as
          // GroupListPage's intro step.
          radius: 0,
          paddingFocus: 0,
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.bottom,
              builder: (context, controller) => const CoachMarkContent(
                title: "You're all set!",
                description:
                    """That's the end of the tutorial !\n\nEverything shown was sample data. You're ready to explore the app and add your own records.""",
                hint: 'Tap anywhere to finish',
              ),
            ),
          ],
        ),
      ],
      // Nothing left to skip past — tapping anywhere already ends the
      // tour, so a separate Skip button would just be a second control
      // doing the same thing.
      hideSkip: true,
      colorShadow: Colors.black,
      opacityShadow: 0.8,
      focusAnimationDuration: const Duration(milliseconds: 700),
      unFocusAnimationDuration: const Duration(milliseconds: 700),
      onFinish: () => _endTutorial(),
      onSkip: () {
        _endTutorial();
        return true;
      },
    ).show(context: context);
  }

  /// Genuinely the last step of the whole tour. Routes through
  /// HomePageState.endTour() rather than just flipping the tab index —
  /// GroupListPage sits alive off-screen in HomePage's IndexedStack, so its
  /// build() (and the isActive check that hides the demo card) never
  /// re-runs from a tab switch alone. endTour() reaches into
  /// GroupListPageState.endTutorial(), which ends the demo data, marks the
  /// tour seen, and calls setState so the demo group visibly disappears,
  /// then switches the visible tab back to Groups.
  void _endTutorial() {
    // Redundant with endTour()'s own teardown, but kept as the fallback
    // for the (shouldn't-happen) case where the home shell key isn't
    // attached — the demo group must never survive the tour ending.
    DemoDataController.instance.end();
    CoachMarkController.instance.markSeen(CoachMarkController.profile);
    HomeShellController.instance.homeKey.currentState?.endTour();
  }

  // Scoped to this page only. If ProfilePage sits inside a bottom-nav shell
  // (branches kept alive off-screen rather than disposed), a plain
  // ScaffoldMessenger.of(context) call can resolve to a Scaffold shared by
  // every tab — so a slow username update finishing after the user has
  // switched tabs would pop its SnackBar on whatever tab is now visible.
  // Routing every snackbar through this page's own ScaffoldMessenger keeps
  // it confined to ProfilePage's own subtree instead.
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    _controller.loadProfile();
  }

  // ── Edit username ─────────────────────────────────────────────────────────

  Future<void> _showEditUsernameSheet() async {
    final controller = TextEditingController(text: _controller.username.value);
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
                    return ValueListenableBuilder<bool>(
                      valueListenable: _controller.saving,
                      builder: (ctx, saving, _) {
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
                                if (val.isEmpty)
                                  return 'Username cannot be empty';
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
                                  color:
                                      AppColors.error.withValues(alpha: 0.07),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color:
                                        AppColors.error.withValues(alpha: 0.35),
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
                              onPressed: saving
                                  ? null
                                  : () async {
                                      if (!formKey.currentState!.validate()) {
                                        return;
                                      }
                                      final newName = controller.text.trim();

                                      // ProfileController.updateUsername tries
                                      // Supabase first, then falls back to a
                                      // local-only pending write if offline —
                                      // either way it returns null here.
                                      final error = await _controller
                                          .updateUsername(newName);

                                      if (error != null) {
                                        setSheetState(
                                            () => serverError = error);
                                        return;
                                      }

                                      if (ctx.mounted) {
                                        _showSnack('Username updated',
                                            success: true);
                                        Navigator.of(ctx).pop();
                                      }
                                    },
                              child: saving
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

  // ── Sign out ──────────────────────────────────────────────────────────────

  Future<void> _signOut() async {
    if (_controller.signingOut.value) return;
    try {
      // ProfileController.signOut() clears the local session regardless of
      // network availability, so this succeeds offline on the first try.
      await _controller.signOut();
      if (mounted) context.go(AppConstants.routeLogin);
    } catch (e) {
      if (mounted) {
        _showSnack(_controller.friendlyMessage(e,
            fallback: 'Failed to sign out. Please try again.'));
      }
    }
  }

  // ── Delete account ────────────────────────────────────────────────────────

  Future<void> _confirmDeleteAccount() async {
    final confirmed = await ConfirmDeleteDialog.show(
      context,
      title: 'Delete Account',
      message: 'This will permanently delete your account and all associated '
          'data. This action cannot be undone.',
    );

    if (confirmed) await _deleteAccount();
  }

  Future<void> _deleteAccount() async {
    final error = await _controller.deleteAccount();

    if (!mounted) return;

    if (error != null) {
      _showSnack(error);
      return;
    }

    context.go(AppConstants.routeLogin);
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  void _showSnack(String message, {bool success = false}) {
    if (!mounted) return;
    final color = success ? AppColors.success : AppColors.error;
    _messengerKey.currentState
      ?..clearSnackBars()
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
    return ScaffoldMessenger(
      key: _messengerKey,
      child: Scaffold(
        // Transparent: this Scaffold exists only to anchor this page's own
        // SnackBars, not to repaint the background — the parent shell (or
        // whatever hosts this page) still provides the real background.
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            AnimatedBuilder(
              animation: Listenable.merge([
                _controller.loading,
                _controller.username,
                _controller.email,
                _controller.signingOut,
                _controller.deletingAccount,
              ]),
              builder: (context, _) {
                final username = _controller.username.value;
                final email = _controller.email.value;

                return _controller.loading.value
                    ? const Center(
                        child:
                            CircularProgressIndicator(color: AppColors.primary))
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
                                    top:
                                        MediaQuery.of(context).padding.top + 14,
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
                                  padding:
                                      const EdgeInsets.fromLTRB(20, 24, 20, 0),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Center(
                                        child: Column(
                                          children: [
                                            _Avatar(username: username),
                                            const SizedBox(height: 12),
                                            Text(
                                              username ?? '—',
                                              style: const TextStyle(
                                                fontSize: 20,
                                                fontWeight: FontWeight.w700,
                                                color: AppColors.textPrimary,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              email ?? '',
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
                                            value: username ?? '—',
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
                                            value: email ?? '—',
                                          ),
                                        ],
                                      ),

                                      const SizedBox(height: 32),

                                      // ── Sign Out button ───────────────────────────────
                                      _ActionButton(
                                        label: 'Sign Out',
                                        onTap: _signOut,
                                        loading: _controller.signingOut.value,
                                      ),

                                      const SizedBox(height: 12),

                                      // ── Delete Account button ─────────────────────────
                                      _ActionButton(
                                        label: 'Delete Account',
                                        onTap: _confirmDeleteAccount,
                                        destructive: true,
                                        loading:
                                            _controller.deletingAccount.value,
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
              },
            ),
            // Invisible anchor for the tour's ending step — see
            // _showEndCoachMark() above. Same zero-size, centered trick
            // GroupListPage's intro step uses.
            Center(
              child: IgnorePointer(
                child: SizedBox(key: _endAnchorKey, width: 0, height: 0),
              ),
            ),
          ],
        ),
      ),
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
