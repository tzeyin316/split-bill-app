import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/services/currency_api.dart';
import '../widgets/payment_form_widgets.dart';

class AddPaymentPage extends StatefulWidget {
  final String groupId;
  final String baseCurrency;
  final VoidCallback onSaved;

  /// When non-null the form opens in edit mode, pre-filled with seed values.
  final PaymentEditSeed? editSeed;

  const AddPaymentPage({
    super.key,
    required this.groupId,
    required this.baseCurrency,
    required this.onSaved,
    this.editSeed,
  });

  @override
  State<AddPaymentPage> createState() => _AddPaymentPageState();
}

class _AddPaymentPageState extends State<AddPaymentPage> {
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
        'payment_date': _date!.toUtc().toIso8601String(),
      };

      final seed = widget.editSeed;
      if (seed != null) {
        // Edit — update the existing row.
        await _client
            .from('payment')
            .update(payload)
            .eq('payment_id', seed.paymentId);
      } else {
        // New — insert with a fresh UUID.
        await _client.from('payment').insert({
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

  @override
  Widget build(BuildContext context) {
    return PaymentFormTemplate(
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
  }
}
