import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';
import 'package:uuid/uuid.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/services/currency_api.dart';
import '../../onboarding/controllers/demo_data_controller.dart';
import '../../onboarding/widgets/coach_mark_content.dart';
import '../controllers/group_controller.dart';
import '../controllers/payment_controller.dart';
import '../widgets/payment_form_widgets.dart';

class AddPaymentPage extends StatefulWidget {
  final String groupId;
  final String baseCurrency;
  final VoidCallback onSaved;

  /// When non-null the form opens in edit mode, pre-filled with seed values.
  final PaymentEditSeed? editSeed;

  /// Demo-tour mode — walks through the form section by section instead of
  /// accepting real input. See _AddPaymentPageState's tour methods below.
  /// Only ever used against the demo group.
  final bool tourMode;
  final VoidCallback? onTourFinished;
  final VoidCallback? onTourSkip;

  const AddPaymentPage({
    super.key,
    required this.groupId,
    required this.baseCurrency,
    required this.onSaved,
    this.editSeed,
    this.tourMode = false,
    this.onTourFinished,
    this.onTourSkip,
  });

  @override
  State<AddPaymentPage> createState() => _AddPaymentPageState();
}

class _AddPaymentPageState extends State<AddPaymentPage> {
  static const _uuid = Uuid();

  final _amountCtrl = TextEditingController();
  final _rateCtrl = TextEditingController();
  final _descCtrl = TextEditingController();

  String? _fromMemberId;
  String? _toMemberId;
  String? _selectedCurrency;
  DateTime? _date;
  bool _saving = false;
  bool _fetchingRate = false;

  String? _amountError;
  String? _currencyError;
  String? _fromError;
  String? _toError;
  String? _rateError;
  String? _rateApiError;
  String? _dateError;
  String? _saveError;

  List<Map<String, dynamic>> _members = [];
  bool _loadingMembers = true;

  // Coach-mark targets — only used in tour mode, one per section so each
  // can be spotlighted as a whole block. See _showTourCoachMarks below.
  final _basicInfoKey = GlobalKey();
  final _fromToKey = GlobalKey();
  final _amountCurrencyKey = GlobalKey();

  bool get _sameCurrency =>
      _selectedCurrency == null || _selectedCurrency == widget.baseCurrency;

  double? get _parsedAmount => double.tryParse(_amountCtrl.text.trim());
  double? get _parsedRate => double.tryParse(_rateCtrl.text.trim());

  double? get _convertedAmount {
    final a = _parsedAmount;
    if (a == null) return null;
    if (_sameCurrency) return a;
    final r = _parsedRate;
    if (r == null || r <= 0) return null;
    return double.parse((a * r).toStringAsFixed(2));
  }

  @override
  void initState() {
    super.initState();

    if (widget.tourMode) {
      // Only the currency is seeded — USD, deliberately different from the
      // demo group's base currency (MYR) — so the Exchange Rate block is
      // visible to spotlight in step 3. Everything else (from/to, amount,
      // date, description) is left at its normal empty/placeholder state;
      // nothing is fillable anyway once IgnorePointer goes on in build().
      _selectedCurrency = 'USD';
      _members = DemoDataController.instance
          .demoMembers(Supabase.instance.client.auth.currentUser?.id ?? '');
      _loadingMembers = false;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        // Same 300ms settle rule AddExpensePage's own tour uses (see its
        // initState) — measuring GlobalKey positions before the push
        // transition finishes catches a target that isn't mounted yet.
        // Without this, _showBasicInfoCoachMark below would throw "It was
        // not possible to obtain target position (payment_basic_info)".
        await Future.delayed(const Duration(milliseconds: 300));
        if (!mounted) return;
        _showTourCoachMarks();
      });
      _amountCtrl.addListener(() => setState(() {}));
      _rateCtrl.addListener(() => setState(() {}));
      return;
    }

    final seed = widget.editSeed;
    if (seed != null) {
      _selectedCurrency = seed.currency;
      _fromMemberId = seed.fromMemberId;
      _toMemberId = seed.toMemberId;
      _date = seed.date;
      _amountCtrl.text = seed.oriAmount.toStringAsFixed(2);
      if (seed.exchangeRate != null) {
        _rateCtrl.text = seed.exchangeRate!.toStringAsFixed(4);
      }
      _descCtrl.text = seed.description ?? '';
    } else {
      _selectedCurrency = widget.baseCurrency;
      _date = DateTime.now();
    }
    _loadMembers();
    _amountCtrl.addListener(() => setState(() {}));
    _rateCtrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _rateCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMembers() async {
    try {
      final list =
          await GroupController.instance.getMembersByGroup(widget.groupId);
      if (mounted) {
        setState(() {
          _members = list;
          _loadingMembers = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingMembers = false);
    }
  }

  bool _validate() {
    bool ok = true;

    final amount = _parsedAmount;
    if (amount == null || amount <= 0) {
      _amountError = 'Enter a valid amount.';
      ok = false;
    } else {
      _amountError = null;
    }

    if (_selectedCurrency == null) {
      _currencyError = 'Select a currency.';
      ok = false;
    } else {
      _currencyError = null;
    }

    if (_fromMemberId == null) {
      _fromError = 'Select the payer.';
      ok = false;
    } else {
      _fromError = null;
    }

    if (_toMemberId == null) {
      _toError = 'Select the receiver.';
      ok = false;
    } else if (_toMemberId == _fromMemberId) {
      _toError = 'Payer and receiver must differ.';
      ok = false;
    } else {
      _toError = null;
    }

    if (!_sameCurrency) {
      final rate = _parsedRate;
      if (rate == null || rate <= 0) {
        _rateError = 'Enter a valid rate.';
        ok = false;
      } else {
        _rateError = null;
      }
    } else {
      _rateError = null;
    }

    if (_date == null) {
      _dateError = 'Select a date.';
      ok = false;
    } else {
      _dateError = null;
    }

    return ok;
  }

  /// Formats [d] as a plain `YYYY-MM-DD` calendar date, with no time-of-day
  /// or timezone component. `payments.payment_date` is a Postgres `date`
  /// column, not `timestamptz` — sending a bare date string means there's no
  /// time/timezone left for any session or connection setting to convert
  /// against, so this can't roll over to the adjacent day.
  String _dateOnlyString(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  Future<void> _save() async {
    setState(() => _saveError = null);
    final valid = _validate();
    setState(() {});
    if (!valid) return;

    setState(() => _saving = true);

    try {
      final amount = _parsedAmount!;
      final isSame = _sameCurrency;
      final rate = isSame ? 1.0 : _parsedRate!;
      final converted = isSame ? amount : _convertedAmount!;

      final payload = {
        'from_member_id': _fromMemberId,
        'to_member_id': _toMemberId,
        'group_id': widget.groupId,
        'description':
            _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
        'ori_amount': amount,
        'converted_amount': converted,
        'currency': _selectedCurrency,
        'exchange_rate': rate,
        'payment_date': _dateOnlyString(_date!),
      };

      final seed = widget.editSeed;
      if (seed != null) {
        // Edit — update the existing row. Offline-first: writes locally
        // immediately, best-effort push right after.
        await PaymentController.instance.updatePayment(
          paymentId: seed.paymentId,
          fields: payload,
        );
      } else {
        // New — insert with a fresh UUID. Offline-first: same shape.
        await PaymentController.instance.createPayment({
          'payment_id': _uuid.v4(),
          ...payload,
        });
      }

      if (mounted) {
        Navigator.pop(context);
        widget.onSaved();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveError =
              'Something went wrong and the payment wasn\'t saved. Check your connection and try again.';
        });
      }
    }
  }

  Future<void> _fetchRate() async {
    final currency = _selectedCurrency;
    final date = _date;

    if (currency == null || currency == widget.baseCurrency) return;

    if (date == null) {
      setState(() => _dateError = 'Pick the date this payment was made.');
      return;
    }

    setState(() {
      _fetchingRate = true;
      _rateError = null;
    });

    try {
      double rate;
      if (widget.baseCurrency == 'MYR') {
        rate = await CurrencyApi.fetchMiddleRate(
          currencyCode: currency,
          date: date,
        );
      } else {
        rate = await CurrencyApi.fetchCrossRate(
          fromCurrency: currency,
          toCurrency: widget.baseCurrency,
          date: date,
        );
      }

      if (mounted) {
        setState(() {
          _rateCtrl.text = rate.toStringAsFixed(4);
          _rateApiError = null;
        });
      }
    } on CurrencyApiException catch (e) {
      if (mounted) setState(() => _rateApiError = e.message);
    } catch (_) {
      if (mounted) {
        setState(
            () => _rateApiError = 'Something went wrong. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _fetchingRate = false);
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: const ColorScheme.light(primary: AppColors.primary),
        ),
        child: child!,
      ),
    );
    if (picked != null) {
      setState(() {
        _date = picked;
        _dateError = null;
      });
    }
  }

  // ── Tour mode: walk through the form section by section ──────────────────
  // Values are seeded above (currency only) purely so the Exchange Rate
  // block is visible for step 3. Nothing here is user-editable — see the
  // IgnorePointer wrap in build() — so no field, dropdown, or button ever
  // fires a real callback while the tour is active.

  void _showTourCoachMarks() {
    if (!mounted) return;
    _showBasicInfoCoachMark();
  }

  /// Scrolls the target into view and gives the scroll animation time to
  /// settle before the spotlight measures its position — same 300ms rule
  /// used by every other bottom-sheet/scrollable coach mark in this app.
  Future<void> _scrollToKey(GlobalKey key) async {
    final ctx = key.currentContext;
    if (ctx == null) return;
    await Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
    );
    await Future.delayed(const Duration(milliseconds: 300));
  }

  void _showBasicInfoCoachMark() async {
    await _scrollToKey(_basicInfoKey);
    if (!mounted) return;

    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'payment_basic_info',
          keyTarget: _basicInfoKey,
          shape: ShapeLightFocus.RRect,
          radius: 14,
          paddingFocus: 4,
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.bottom,
              builder: (context, controller) => const CoachMarkContent(
                title: 'Basic Information',
                description:
                    'Enter the payment date and an optional description.',
                hint: 'Tap anywhere to continue',
              ),
            ),
          ],
        ),
      ],
      hideSkip: false,
      alignSkip: Alignment.topRight,
      colorShadow: Colors.black,
      opacityShadow: 0.8,
      focusAnimationDuration: const Duration(milliseconds: 700),
      unFocusAnimationDuration: const Duration(milliseconds: 700),
      pulseEnable: false,
      onFinish: () => _showFromToCoachMark(),
      onSkip: () {
        widget.onTourSkip?.call();
        return true;
      },
    ).show(context: context);
  }

  void _showFromToCoachMark() async {
    await _scrollToKey(_fromToKey);
    if (!mounted) return;

    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'payment_from_to',
          keyTarget: _fromToKey,
          shape: ShapeLightFocus.RRect,
          radius: 14,
          paddingFocus: 4,
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.bottom,
              builder: (context, controller) => const CoachMarkContent(
                title: 'From → To',
                description: 'Select who paid and who received the payment.',
                hint: 'Tap anywhere to continue',
              ),
            ),
          ],
        ),
      ],
      hideSkip: false,
      alignSkip: Alignment.topRight,
      colorShadow: Colors.black,
      opacityShadow: 0.8,
      focusAnimationDuration: const Duration(milliseconds: 700),
      unFocusAnimationDuration: const Duration(milliseconds: 700),
      pulseEnable: false,
      onFinish: () => _showAmountCurrencyCoachMark(),
      onSkip: () {
        widget.onTourSkip?.call();
        return true;
      },
    ).show(context: context);
  }

  void _showAmountCurrencyCoachMark() async {
    await _scrollToKey(_amountCurrencyKey);
    if (!mounted) return;

    TutorialCoachMark(
      targets: [
        TargetFocus(
          identify: 'payment_amount_currency',
          keyTarget: _amountCurrencyKey,
          shape: ShapeLightFocus.RRect,
          radius: 14,
          paddingFocus: 4,
          enableOverlayTab: true,
          enableTargetTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.top,
              builder: (context, controller) => const CoachMarkContent(
                title: 'Amount & Currency',
                description:
                    """Enter the amount and currency. If it differs from the group currency, enter the exchange rate manually or tap the refresh icon to fetch it automatically.""",
                hint: 'Tap anywhere to continue',
              ),
            ),
          ],
        ),
      ],
      hideSkip: false,
      alignSkip: Alignment.topRight,
      colorShadow: Colors.black,
      opacityShadow: 0.8,
      focusAnimationDuration: const Duration(milliseconds: 700),
      unFocusAnimationDuration: const Duration(milliseconds: 700),
      pulseEnable: false,
      onFinish: () {
        // Closes this tour copy of the page — lands back on whatever
        // pushed it (the Activity tab) — then hands control to whatever
        // step comes next in the tour.
        if (mounted) Navigator.pop(context);
        widget.onTourFinished?.call();
      },
      onSkip: () {
        widget.onTourSkip?.call();
        return true;
      },
    ).show(context: context);
  }

  @override
  Widget build(BuildContext context) {
    final form = PaymentFormTemplate(
      title: widget.editSeed != null ? 'Edit Payment' : 'Record Payment',
      saveLabel: widget.editSeed != null ? 'Update Payment' : 'Save Payment',
      members: _members,
      loadingMembers: _loadingMembers,
      fromMemberId: _fromMemberId,
      toMemberId: _toMemberId,
      selectedCurrency: _selectedCurrency,
      date: _date,
      amountCtrl: _amountCtrl,
      rateCtrl: _rateCtrl,
      descCtrl: _descCtrl,
      baseCurrency: widget.baseCurrency,
      sameCurrency: _sameCurrency,
      convertedAmount: _convertedAmount,
      saving: _saving,
      fetchingRate: _fetchingRate,
      amountError: _amountError,
      currencyError: _currencyError,
      fromError: _fromError,
      toError: _toError,
      rateError: _rateError,
      rateApiError: _rateApiError,
      dateError: _dateError,
      saveError: _saveError,
      basicInfoKey: widget.tourMode ? _basicInfoKey : null,
      fromToKey: widget.tourMode ? _fromToKey : null,
      amountCurrencyKey: widget.tourMode ? _amountCurrencyKey : null,
      onPickDate: _pickDate,
      onFetchRate: _fetchRate,
      onSave: _save,
      onFromChanged: (v) => setState(() {
        _fromMemberId = v;
        _fromError = null;
        if (_toMemberId == v) _toMemberId = null;
      }),
      onToChanged: (v) => setState(() {
        _toMemberId = v;
        _toError = null;
      }),
      onCurrencyChanged: (v) => setState(() {
        _selectedCurrency = v;
        _currencyError = null;
        _rateCtrl.clear();
        _rateError = null;
        _rateApiError = null;
      }),
    );

    // Tour mode: freeze all interaction. The coach mark overlay renders in
    // Flutter's Overlay, above this subtree, so step advancement still
    // works — nothing beneath it (dropdowns, text fields, date picker,
    // Fetch Rate, Save) is ever reachable by a real tap.
    return widget.tourMode ? IgnorePointer(child: form) : form;
  }
}
