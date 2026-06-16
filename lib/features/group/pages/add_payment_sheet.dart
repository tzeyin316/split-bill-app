import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/services/currency_api.dart';

// Currency list sourced from local_database.dart
const _kCurrencies = [
  'MYR',
  'USD',
  'EUR',
  'GBP',
  'SGD',
  'CHF',
  'CAD',
  'AUD',
  'BND',
  'CNY',
  'JPY',
  'KRW',
  'THB',
  'IDR',
  'VND',
  'HKD',
  'TWD',
  'INR',
  'PHP',
  'PKR',
  'SAR',
  'NPR',
  'AED',
  'MMK',
  'KHR',
  'EGP',
  'NZD',
  'SDR',
];

const _kMonths = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

class AddPaymentSheet extends StatefulWidget {
  final String groupId;
  final String baseCurrency;
  final VoidCallback onSaved;

  const AddPaymentSheet({
    super.key,
    required this.groupId,
    required this.baseCurrency,
    required this.onSaved,
  });

  @override
  State<AddPaymentSheet> createState() => _AddPaymentSheetState();
}

class _AddPaymentSheetState extends State<AddPaymentSheet> {
  final _client = Supabase.instance.client;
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

  // Per-field errors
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
    _selectedCurrency = widget.baseCurrency;
    _loadMembers();
    _amountCtrl.addListener(() => setState(() {}));
    _rateCtrl.addListener(() => setState(() {}));
  }

  Future<void> _loadMembers() async {
    try {
      final rows = await _client
          .from('member')
          .select('member_id, display_name, user_id')
          .eq('group_id', widget.groupId)
          .eq('status', 'active');
      final list = List<Map<String, dynamic>>.from(rows as List);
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

  @override
  void dispose() {
    _amountCtrl.dispose();
    _rateCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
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

      await _client.from('payment').insert({
        'payment_id': _uuid.v4(),
        'from_member_id': _fromMemberId,
        'to_member_id': _toMemberId,
        'group_id': widget.groupId,
        'description':
            _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
        'ori_amount': amount,
        'converted_amount': converted,
        'currency': _selectedCurrency,
        'exchange_rate': rate,
        'payment_date': _date!.toUtc().toIso8601String(),
      });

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

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      margin: EdgeInsets.fromLTRB(12, 0, 12, 12 + bottom),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Drag handle
            Center(
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
            // Title row with close button
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 16),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Record Payment',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceVariant,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            if (_loadingMembers)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: CircularProgressIndicator(
                      color: AppColors.primary, strokeWidth: 2),
                ),
              )
            else ...[
              // ── Date ─────────────────────────────────────────────────────
              _SheetLabel('Date'),
              _SheetPad(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      onTap: _pickDate,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 14),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _dateError != null
                                ? AppColors.error
                                : AppColors.border,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.calendar_today_rounded,
                              size: 16,
                              color: _dateError != null
                                  ? AppColors.error
                                  : AppColors.textSecondary,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              _date == null
                                  ? 'Select a date'
                                  : '${_kMonths[_date!.month - 1]} ${_date!.day}, ${_date!.year}',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: _date == null
                                    ? AppColors.textHint
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_dateError != null) _FieldError(_dateError!),
                  ],
                ),
              ),

              // ── Description (optional) ───────────────────────────────────
              _SheetLabel('Description'),
              _SheetPad(
                child: TextField(
                  controller: _descCtrl,
                  style: const TextStyle(
                      fontSize: 14, color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    hintText: 'e.g. Settling dinner bill',
                    hintStyle: const TextStyle(
                        color: AppColors.textHint, fontSize: 14),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(
                          color: AppColors.charcoal, width: 1.5),
                    ),
                    filled: true,
                    fillColor: AppColors.surface,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                  ),
                ),
              ),

              // ── From → To ────────────────────────────────────────────────
              _SheetLabel('From → To'),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _MemberDropdown(
                                label: 'Payer',
                                value: _fromMemberId,
                                members: _members,
                                hasError: _fromError != null,
                                onChanged: (v) => setState(() {
                                  _fromMemberId = v;
                                  _fromError = null;
                                  // Reset to if same person
                                  if (_toMemberId == v) _toMemberId = null;
                                }),
                              ),
                              if (_fromError != null) _FieldError(_fromError!),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: AppColors.surfaceVariant,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.arrow_forward_rounded,
                              size: 14,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _MemberDropdown(
                                label: 'Receiver',
                                value: _toMemberId,
                                members: _members
                                    .where(
                                        (m) => m['member_id'] != _fromMemberId)
                                    .toList(),
                                hasError: _toError != null,
                                onChanged: (v) => setState(() {
                                  _toMemberId = v;
                                  _toError = null;
                                }),
                              ),
                              if (_toError != null) _FieldError(_toError!),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // ── Amount + Currency (same row, same height) ────────────────
              _SheetLabel('Amount'),
              _SheetPad(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Currency dropdown — stretches to match amount field
                          Container(
                            width: 100,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _currencyError != null
                                    ? AppColors.error
                                    : AppColors.border,
                              ),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: _selectedCurrency,
                                isExpanded: true,
                                dropdownColor: AppColors.surface,
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  color: AppColors.textSecondary,
                                  size: 18,
                                ),
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                                hint: const Text(
                                  'CCY',
                                  style: TextStyle(
                                      fontSize: 13, color: AppColors.textHint),
                                ),
                                items: _kCurrencies
                                    .map((c) => DropdownMenuItem<String>(
                                          value: c,
                                          child: Text(c),
                                        ))
                                    .toList(),
                                onChanged: (v) => setState(() {
                                  _selectedCurrency = v;
                                  _currencyError = null;
                                  _rateCtrl.clear();
                                  _rateError = null;
                                  _rateApiError = null;
                                }),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          // Amount text field (flex)
                          Expanded(
                            child: TextField(
                              controller: _amountCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                    RegExp(r'^\d*\.?\d{0,2}')),
                              ],
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: AppColors.textPrimary,
                              ),
                              decoration: InputDecoration(
                                hintText: '0.00',
                                hintStyle: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w400,
                                  color: AppColors.textHint,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide:
                                      const BorderSide(color: AppColors.border),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide(
                                    color: _amountError != null
                                        ? AppColors.error
                                        : AppColors.border,
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: const BorderSide(
                                      color: AppColors.charcoal, width: 1.5),
                                ),
                                errorBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide:
                                      const BorderSide(color: AppColors.error),
                                ),
                                focusedErrorBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: const BorderSide(
                                      color: AppColors.error, width: 1.5),
                                ),
                                filled: true,
                                fillColor: AppColors.surface,
                                contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 12),
                              ),
                              onChanged: (_) =>
                                  setState(() => _amountError = null),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Errors sit outside the IntrinsicHeight row so they
                    // never affect its height when triggered after save.
                    if (_currencyError != null || _amountError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_currencyError != null)
                              _FieldError(_currencyError!),
                            if (_amountError != null)
                              _FieldError(_amountError!),
                          ],
                        ),
                      ),
                  ],
                ),
              ),

              // ── Exchange rate (only when currency differs from base) ──────
              if (!_sameCurrency) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
                  child: Row(
                    children: [
                      const Text(
                        'Exchange Rate',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                          letterSpacing: 0.3,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '(1 ${_selectedCurrency ?? ''} = ? ${widget.baseCurrency})',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
                _SheetPad(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Rate input field
                            Expanded(
                              child: TextField(
                                controller: _rateCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                inputFormatters: [
                                  FilteringTextInputFormatter.allow(
                                      RegExp(r'^\d*\.?\d{0,6}')),
                                ],
                                style: const TextStyle(
                                  fontSize: 14,
                                  color: AppColors.textPrimary,
                                ),
                                decoration: InputDecoration(
                                  hintText: 'e.g. 4.06',
                                  hintStyle: const TextStyle(
                                    color: AppColors.textHint,
                                    fontSize: 14,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: const BorderSide(
                                        color: AppColors.border),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide(
                                      color: _rateError != null
                                          ? AppColors.error
                                          : AppColors.border,
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: const BorderSide(
                                        color: AppColors.charcoal, width: 1.5),
                                  ),
                                  errorBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: const BorderSide(
                                        color: AppColors.error),
                                  ),
                                  focusedErrorBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: const BorderSide(
                                        color: AppColors.error, width: 1.5),
                                  ),
                                  filled: true,
                                  fillColor: AppColors.surface,
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 12),
                                ),
                                onChanged: (_) => setState(() {
                                  _rateError = null;
                                  _rateApiError = null;
                                }),
                              ),
                            ),
                            const SizedBox(width: 8),
                            // Fetch rate button
                            GestureDetector(
                              onTap: _fetchingRate ? null : _fetchRate,
                              child: Container(
                                width: 44,
                                decoration: BoxDecoration(
                                  color: _fetchingRate
                                      ? AppColors.charcoal
                                          .withValues(alpha: 0.6)
                                      : AppColors.charcoal,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                alignment: Alignment.center,
                                child: _fetchingRate
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          color: Colors.white,
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.currency_exchange_rounded,
                                        size: 18,
                                        color: Colors.white,
                                      ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Validation error (save-time, red inline)
                      if (_rateError != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: _FieldError(_rateError!),
                        ),
                      // API error (black bg, white text — always in front)
                      if (_rateApiError != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: AppColors.charcoal,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(Icons.info_outline_rounded,
                                    size: 14, color: Colors.white70),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _rateApiError!,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.white,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      // Live converted amount preview
                      if (_convertedAmount != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceVariant,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.swap_horiz_rounded,
                                    size: 14, color: AppColors.textSecondary),
                                const SizedBox(width: 8),
                                Text(
                                  '≈ ${widget.baseCurrency} ${_convertedAmount!.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '(converted amount)',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],

              // ── Save error banner ────────────────────────────────────────
              if (_saveError != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: _ErrorBanner(message: _saveError!),
                ),

              // ── Save button ──────────────────────────────────────────────
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: _SaveButton(
                  label: 'Save Payment',
                  loading: _saving,
                  onTap: _save,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Supporting widgets
// ─────────────────────────────────────────────────────────────────────────────

class _MemberDropdown extends StatelessWidget {
  final String label;
  final String? value;
  final List<Map<String, dynamic>> members;
  final bool hasError;
  final ValueChanged<String?> onChanged;

  const _MemberDropdown({
    required this.label,
    required this.value,
    required this.members,
    required this.onChanged,
    this.hasError = false,
  });

  @override
  Widget build(BuildContext context) {
    final safeValue =
        members.any((m) => m['member_id'] == value) ? value : null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: hasError ? AppColors.error : AppColors.border,
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: safeValue,
          hint: Text(
            label,
            style: const TextStyle(fontSize: 13, color: AppColors.textHint),
          ),
          isExpanded: true,
          dropdownColor: AppColors.surface,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: AppColors.textSecondary,
            size: 18,
          ),
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: AppColors.textPrimary,
          ),
          items: members
              .map((m) => DropdownMenuItem<String>(
                    value: m['member_id'] as String,
                    child: Text(
                      m['display_name'] as String? ?? '',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ))
              .toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class _FieldError extends StatelessWidget {
  final String message;
  const _FieldError(this.message);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 4, left: 4),
        child: Text(
          message,
          style: const TextStyle(
            fontSize: 12,
            color: AppColors.error,
            fontWeight: FontWeight.w500,
          ),
        ),
      );
}

class _SheetLabel extends StatelessWidget {
  final String text;
  const _SheetLabel(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
            letterSpacing: 0.3,
          ),
        ),
      );
}

class _SheetPad extends StatelessWidget {
  final Widget child;
  const _SheetPad({required this.child});

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 0), child: child);
}

class _SaveButton extends StatelessWidget {
  final String label;
  final bool loading;
  final VoidCallback onTap;
  const _SaveButton(
      {required this.label, required this.loading, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: loading ? null : onTap,
        child: Container(
          width: double.infinity,
          height: 52,
          decoration: BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: loading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                      color: Colors.white, strokeWidth: 2),
                )
              : Text(
                  label,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
        ),
      );
}

class _ErrorBanner extends StatelessWidget {
  final String message;
  const _ErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.error.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.error.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            const Icon(Icons.info_outline_rounded,
                size: 15, color: AppColors.error),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.error,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      );
}
