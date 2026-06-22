import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/theme/app_theme.dart';

// Currency list sourced from local_database.dart
const kPaymentCurrencies = [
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

const kPaymentMonths = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

// ─────────────────────────────────────────────────────────────────────────────
// Seed data for pre-filling the form in edit mode
// ─────────────────────────────────────────────────────────────────────────────

class PaymentEditSeed {
  final String paymentId;
  final String fromMemberId;
  final String toMemberId;
  final double oriAmount;
  final String currency;
  final double exchangeRate;
  final DateTime paymentDate;
  final String? description;

  const PaymentEditSeed({
    required this.paymentId,
    required this.fromMemberId,
    required this.toMemberId,
    required this.oriAmount,
    required this.currency,
    required this.exchangeRate,
    required this.paymentDate,
    this.description,
  });
}

// ─────────────────────────────────────────────────────────────────────────────
// PaymentFormTemplate — pure UI, zero Supabase logic
// ─────────────────────────────────────────────────────────────────────────────

class PaymentFormTemplate extends StatelessWidget {
  final String title;
  final String saveLabel;

  // Members
  final List<Map<String, dynamic>> members;
  final bool loadingMembers;

  // Field values
  final String? fromMemberId;
  final String? toMemberId;
  final String? selectedCurrency;
  final DateTime? date;
  final TextEditingController amountCtrl;
  final TextEditingController rateCtrl;
  final TextEditingController descCtrl;

  // Derived state
  final String baseCurrency;
  final bool sameCurrency;
  final double? convertedAmount;

  // Loading / saving
  final bool saving;
  final bool fetchingRate;

  // Per-field errors
  final String? amountError;
  final String? currencyError;
  final String? fromError;
  final String? toError;
  final String? rateError;
  final String? rateApiError;
  final String? dateError;
  final String? saveError;

  // Callbacks
  final VoidCallback onPickDate;
  final VoidCallback onFetchRate;
  final VoidCallback onSave;
  final ValueChanged<String?> onFromChanged;
  final ValueChanged<String?> onToChanged;
  final ValueChanged<String?> onCurrencyChanged;

  const PaymentFormTemplate({
    super.key,
    required this.title,
    required this.saveLabel,
    required this.members,
    required this.loadingMembers,
    required this.fromMemberId,
    required this.toMemberId,
    required this.selectedCurrency,
    required this.date,
    required this.amountCtrl,
    required this.rateCtrl,
    required this.descCtrl,
    required this.baseCurrency,
    required this.sameCurrency,
    required this.convertedAmount,
    required this.saving,
    required this.fetchingRate,
    required this.amountError,
    required this.currencyError,
    required this.fromError,
    required this.toError,
    required this.rateError,
    required this.rateApiError,
    required this.dateError,
    required this.saveError,
    required this.onPickDate,
    required this.onFetchRate,
    required this.onSave,
    required this.onFromChanged,
    required this.onToChanged,
    required this.onCurrencyChanged,
  });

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
            // ── Drag handle ─────────────────────────────────────────────────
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

            // ── Title row ───────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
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
                      decoration: const BoxDecoration(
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

            if (loadingMembers)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: CircularProgressIndicator(
                      color: AppColors.primary, strokeWidth: 2),
                ),
              )
            else ...[
              // ── Date ───────────────────────────────────────────────────────
              const _SheetLabel('Date'),
              _SheetPad(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      onTap: onPickDate,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 14),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: dateError != null
                                ? AppColors.error
                                : AppColors.border,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.calendar_today_rounded,
                              size: 16,
                              color: dateError != null
                                  ? AppColors.error
                                  : AppColors.textSecondary,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              date == null
                                  ? 'Select a date'
                                  : '${kPaymentMonths[date!.month - 1]} ${date!.day}, ${date!.year}',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: date == null
                                    ? AppColors.textHint
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (dateError != null) _FieldError(dateError!),
                  ],
                ),
              ),

              // ── Description ─────────────────────────────────────────────
              const _SheetLabel('Description'),
              _SheetPad(
                child: TextField(
                  controller: descCtrl,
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

              // ── From → To ──────────────────────────────────────────────
              const _SheetLabel('From → To'),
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
                                value: fromMemberId,
                                members: members,
                                hasError: fromError != null,
                                onChanged: onFromChanged,
                              ),
                              if (fromError != null) _FieldError(fromError!),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: const BoxDecoration(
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
                                value: toMemberId,
                                members: members
                                    .where((m) =>
                                        m['member_id'] != fromMemberId)
                                    .toList(),
                                hasError: toError != null,
                                onChanged: onToChanged,
                              ),
                              if (toError != null) _FieldError(toError!),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // ── Amount + Currency ───────────────────────────────────────
              const _SheetLabel('Amount'),
              _SheetPad(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Currency dropdown
                          Container(
                            width: 100,
                            padding:
                                const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: currencyError != null
                                    ? AppColors.error
                                    : AppColors.border,
                              ),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: selectedCurrency,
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
                                      fontSize: 13,
                                      color: AppColors.textHint),
                                ),
                                items: kPaymentCurrencies
                                    .map((c) => DropdownMenuItem<String>(
                                          value: c,
                                          child: Text(c),
                                        ))
                                    .toList(),
                                onChanged: onCurrencyChanged,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          // Amount field
                          Expanded(
                            child: TextField(
                              controller: amountCtrl,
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
                                  borderSide: const BorderSide(
                                      color: AppColors.border),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide(
                                    color: amountError != null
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
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (currencyError != null || amountError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (currencyError != null)
                              _FieldError(currencyError!),
                            if (amountError != null)
                              _FieldError(amountError!),
                          ],
                        ),
                      ),
                  ],
                ),
              ),

              // ── Exchange rate (only when currency differs from base) ─────
              if (!sameCurrency) ...[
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
                        '(1 ${selectedCurrency ?? ''} = ? $baseCurrency)',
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
                            // Rate input
                            Expanded(
                              child: TextField(
                                controller: rateCtrl,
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
                                      color: rateError != null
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
                              ),
                            ),
                            const SizedBox(width: 8),
                            // Fetch rate button
                            GestureDetector(
                              onTap: fetchingRate ? null : onFetchRate,
                              child: Container(
                                width: 44,
                                decoration: BoxDecoration(
                                  color: fetchingRate
                                      ? AppColors.charcoal
                                          .withValues(alpha: 0.6)
                                      : AppColors.charcoal,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                alignment: Alignment.center,
                                child: fetchingRate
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
                      // Validation error
                      if (rateError != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: _FieldError(rateError!),
                        ),
                      // API error banner
                      if (rateApiError != null)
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
                                    rateApiError!,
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
                      if (convertedAmount != null)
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
                                    size: 14,
                                    color: AppColors.textSecondary),
                                const SizedBox(width: 8),
                                Text(
                                  '≈ $baseCurrency ${convertedAmount!.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Text(
                                  '(converted amount)',
                                  style: TextStyle(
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

              // ── Save error banner ─────────────────────────────────────────
              if (saveError != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: PaymentErrorBanner(message: saveError!),
                ),

              // ── Save button ───────────────────────────────────────────────
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: PaymentSaveButton(
                  label: saveLabel,
                  loading: saving,
                  onTap: onSave,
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
// Shared supporting widgets (exported so sheets don't need to duplicate them)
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

// Public so callers can use them outside the template if needed
class PaymentSaveButton extends StatelessWidget {
  final String label;
  final bool loading;
  final VoidCallback onTap;
  const PaymentSaveButton(
      {super.key,
      required this.label,
      required this.loading,
      required this.onTap});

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

class PaymentErrorBanner extends StatelessWidget {
  final String message;
  const PaymentErrorBanner({super.key, required this.message});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.error.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border:
              Border.all(color: AppColors.error.withValues(alpha: 0.25)),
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
