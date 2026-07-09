// expense_form_widgets.dart
//
// Shared UI primitives for the expense entry form.
// Used by AddExpenseSheet (add_expense_sheet.dart) and the edit sheet
// opened from GroupActivityTab (group_activity_tab.dart).
//
// ── What lives here ──────────────────────────────────────────────────────────
//   Constants   : kExpenseSplitMethods, kExpenseSplitMethodLabels, kNoneTaxCode
//                 (kExpenseCategories, kGroupCurrencies,
//                  kTaxReliefEntries, kSelectableTaxRelief → expense_utils.dart)
//   Layout atoms: ExpenseFieldLabel, ExpensePad, ExpenseTile,
//                 ExpenseSectionDivider, ExpenseSectionHeader,
//                 ExpenseColHeader, ExpenseTotalLine, ExpenseErrorBanner
//   Field atoms : ExpenseField, ExpenseInlineField, ExpenseDropdown
//   Form rows   : ExpenseItemRowWidget, ExpenseTaxRowWidget
//   Composite   : ExpenseTotalsBlock, ExpenseSplitMemberTile,
//                 ExpenseReceiptPicker, ExpenseModeChip,
//                 ExpenseStepDots, ExpenseWizardCard, ExpenseBottomNavBar
//   Tax Relief  : TaxReliefPickerField, TaxReliefPickerSheet
//   Data models : ExpenseItemRow, ExpenseTaxRow, ExpenseSplitMember
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/expense_utils.dart';

// Re-export everything from expense_utils so existing callers don't break.
export '../../../core/utils/expense_utils.dart'
    show
        expenseRound2,
        kExpenseMonths,
        kExpenseCategories,
        kGroupCurrencies,
        TaxReliefEntry,
        kTaxReliefEntries,
        kSelectableTaxRelief;

// ── Constants (local only) ────────────────────────────────────────────────────

const kExpenseSplitMethods = ['equal', 'amount', 'item'];
const kExpenseSplitMethodLabels = ['Equally', 'By Amount', 'By Item'];

const String kNoneTaxCode = '__none__';

// ── Data Models ───────────────────────────────────────────────────────────────

class ExpenseItemRow {
  final String id;
  final TextEditingController nameCtrl;
  final TextEditingController qtyCtrl;
  final TextEditingController priceCtrl;
  String? nameError;
  String? qtyError;
  String? priceError;

  ExpenseItemRow({
    required this.id,
    String name = '',
    String qty = '',
    String price = '',
  })  : nameCtrl = TextEditingController(text: name),
        qtyCtrl = TextEditingController(text: qty),
        priceCtrl = TextEditingController(text: price);

  double get subtotal {
    final q = double.tryParse(qtyCtrl.text) ?? 0;
    final p = double.tryParse(priceCtrl.text) ?? 0;
    return q * p;
  }

  void dispose() {
    nameCtrl.dispose();
    qtyCtrl.dispose();
    priceCtrl.dispose();
  }
}

class ExpenseTaxRow {
  final String id;
  final TextEditingController nameCtrl;
  final TextEditingController rateCtrl;
  final TextEditingController amountCtrl;

  /// True when the user's *last* edit on this row was the amount field —
  /// amount is then authoritative and rate is a derived display value.
  /// False (default) means rate is authoritative and amount is derived
  /// from it. Flipped by whichever field the user actually types into;
  /// recalculated (without flipping) whenever the pre-tax base changes
  /// for an unrelated reason (e.g. an item price edit) — see
  /// AddExpensePage._recalcTaxesForBaseChange.
  bool isAmountDriven = false;

  String? nameError;
  String? rateError;

  ExpenseTaxRow({
    required this.id,
    String name = '',
    String rate = '',
    String amount = '',
  })  : nameCtrl = TextEditingController(text: name),
        rateCtrl = TextEditingController(text: rate),
        amountCtrl = TextEditingController(text: amount);

  void dispose() {
    nameCtrl.dispose();
    rateCtrl.dispose();
    amountCtrl.dispose();
  }
}

class ExpenseSplitMember {
  final String memberId;
  final String displayName;
  bool included;
  final TextEditingController amountCtrl;
  Map<String, TextEditingController> itemAssignments = {};

  ExpenseSplitMember({
    required this.memberId,
    required this.displayName,
    this.included = true,
    String amount = '',
  }) : amountCtrl = TextEditingController(text: amount);

  void dispose() {
    amountCtrl.dispose();
    for (final ctrl in itemAssignments.values) {
      ctrl.dispose();
    }
  }
}

// ── Layout Atoms ──────────────────────────────────────────────────────────────

/// Field label with an optional sub-hint and an optional trailing widget
/// (e.g. an info tooltip) in the same row.
///
/// [trailing] is rendered inside this widget's own [Row], sharing the same
/// alignment context as the label text. Don't wrap [ExpenseFieldLabel] in an
/// outer `Row` alongside a sibling icon to achieve the same effect — the
/// icon would center against this widget's whole padded box (whose padding
/// is asymmetric, top: 14 / bottom: 5) rather than against the text
/// baseline, throwing off vertical alignment. Use [trailing] instead.
class ExpenseFieldLabel extends StatelessWidget {
  final String text;
  final String? hint;
  final Widget? trailing;
  const ExpenseFieldLabel(this.text, {this.hint, this.trailing, super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                  letterSpacing: 0.4),
            ),
            if (hint != null) ...[
              const SizedBox(width: 5),
              Text(
                hint!,
                style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w400,
                    color: AppColors.textSecondary),
              ),
            ],
            if (trailing != null) trailing!,
          ],
        ),
      );
}

/// Horizontal padding wrapper (16 px each side).
class ExpensePad extends StatelessWidget {
  final Widget child;
  const ExpensePad({required this.child, super.key});

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 0), child: child);
}

/// Bordered container used for date / non-editable chips.
class ExpenseTile extends StatelessWidget {
  final Widget child;
  const ExpenseTile({required this.child, super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border)),
      child: child,
    );
  }
}

/// Full-width horizontal divider inside form sections.
class ExpenseSectionDivider extends StatelessWidget {
  const ExpenseSectionDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 16),
      child: Divider(thickness: 1, height: 1, color: AppColors.border),
    );
  }
}

/// Uppercase section header with a circular "+" add button on the right.
class ExpenseSectionHeader extends StatelessWidget {
  final String label;
  final VoidCallback onAdd;

  const ExpenseSectionHeader(
      {required this.label, required this.onAdd, super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      child: Row(children: [
        Text(label,
            style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
                letterSpacing: 1.2)),
        const Spacer(),
        GestureDetector(
          onTap: onAdd,
          child: Container(
            width: 26,
            height: 26,
            decoration: const BoxDecoration(
                color: AppColors.charcoal, shape: BoxShape.circle),
            child: const Icon(Icons.add_rounded, size: 14, color: Colors.white),
          ),
        ),
      ]),
    );
  }
}

/// Small column header label for item/tax table grids.
class ExpenseColHeader extends StatelessWidget {
  final String text;
  final bool center;
  const ExpenseColHeader(this.text, {this.center = false, super.key});

  @override
  Widget build(BuildContext context) => Text(
        text,
        textAlign: center ? TextAlign.center : TextAlign.start,
        style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: AppColors.textHint,
            letterSpacing: 0.2),
      );
}

/// A single label + value row inside the totals block.
class ExpenseTotalLine extends StatelessWidget {
  final String label;
  final String value;
  const ExpenseTotalLine({required this.label, required this.value, super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(
                  fontSize: 12, color: AppColors.textSecondary)),
          Text(value,
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary)),
        ],
      ),
    );
  }
}

/// Red inline error banner.
class ExpenseErrorBanner extends StatelessWidget {
  final String message;
  const ExpenseErrorBanner({required this.message, super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.25)),
      ),
      child: Row(children: [
        const Icon(Icons.info_outline_rounded,
            size: 15, color: AppColors.error),
        const SizedBox(width: 8),
        Expanded(
          child: Text(message,
              style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.error,
                  fontWeight: FontWeight.w500)),
        ),
      ]),
    );
  }
}

// ── Field Atoms ───────────────────────────────────────────────────────────────

/// Standard outlined text field with optional error text.
class ExpenseField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final String? prefix;
  final String? errorText;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;
  final bool large;
  final bool enabled;

  const ExpenseField({
    required this.controller,
    required this.hint,
    this.prefix,
    this.errorText,
    this.keyboardType,
    this.inputFormatters,
    this.onChanged,
    this.large = false,
    this.enabled = true,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final isInvalid = errorText != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: controller,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          onChanged: onChanged,
          enabled: enabled,
          style: TextStyle(
              fontSize: large ? 18 : 14,
              fontWeight: large ? FontWeight.w700 : FontWeight.w500,
              color: enabled ? AppColors.textPrimary : AppColors.textHint),
          decoration: InputDecoration(
            hintText: hint,
            prefixText: prefix,
            hintStyle:
                TextStyle(fontSize: large ? 16 : 14, color: AppColors.textHint),
            prefixStyle: TextStyle(
                fontSize: large ? 16 : 14,
                fontWeight: FontWeight.w500,
                color: AppColors.textSecondary),
            contentPadding:
                EdgeInsets.symmetric(horizontal: 14, vertical: large ? 14 : 12),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                    color: isInvalid ? AppColors.error : AppColors.border,
                    width: isInvalid ? 1.5 : 1.0)),
            enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                    color: isInvalid ? AppColors.error : AppColors.border,
                    width: isInvalid ? 1.5 : 1.0)),
            disabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: AppColors.border)),
            focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                    color: isInvalid ? AppColors.error : AppColors.charcoal,
                    width: 1.8)),
            filled: true,
            fillColor: enabled ? AppColors.surface : AppColors.surfaceVariant,
          ),
        ),
        if (isInvalid)
          Padding(
            padding: const EdgeInsets.only(left: 6, top: 4),
            child: Text(
              errorText!,
              style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.error,
                  fontWeight: FontWeight.w500),
            ),
          ),
      ],
    );
  }
}

/// Compact field used inside item/tax table rows.
class ExpenseInlineField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;
  final TextAlign textAlign;
  final String? suffix;
  final bool enabled;
  final bool hasError;

  const ExpenseInlineField({
    required this.controller,
    required this.hint,
    this.keyboardType,
    this.inputFormatters,
    this.onChanged,
    this.textAlign = TextAlign.start,
    this.suffix,
    this.enabled = true,
    this.hasError = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      onChanged: onChanged,
      textAlign: textAlign,
      enabled: enabled,
      style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: AppColors.textPrimary),
      decoration: InputDecoration(
        hintText: hint,
        suffixText: suffix,
        hintStyle: const TextStyle(fontSize: 11, color: AppColors.textHint),
        suffixStyle:
            const TextStyle(fontSize: 11, color: AppColors.textSecondary),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(
                color: hasError ? AppColors.error : AppColors.border,
                width: hasError ? 1.2 : 1.0)),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(
                color: hasError ? AppColors.error : AppColors.border,
                width: hasError ? 1.2 : 1.0)),
        disabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: AppColors.border)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(
                color: hasError ? AppColors.error : AppColors.charcoal,
                width: 1.5)),
        filled: true,
        fillColor: enabled ? AppColors.surface : AppColors.surfaceVariant,
      ),
    );
  }
}

/// Bordered dropdown with optional null ("None") item.
class ExpenseDropdown<T> extends StatelessWidget {
  final T? value;
  final List<T> items;
  final String Function(T) labelOf;
  final ValueChanged<T?> onChanged;
  final String? hint;
  final bool nullable;

  /// Optional per-item enabled check. An item failing this still appears
  /// in the list (so a value that no longer qualifies — e.g. a group
  /// member who has since left — can still be *shown* as the current
  /// selection without tripping DropdownButton's "value must match
  /// exactly one item" assertion) but renders muted and can't be tapped
  /// to become the new selection. Defaults to null: every item enabled,
  /// same as before this existed.
  final bool Function(T)? isEnabled;

  const ExpenseDropdown({
    required this.value,
    required this.items,
    required this.labelOf,
    required this.onChanged,
    this.hint,
    this.nullable = false,
    this.isEnabled,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          dropdownColor: AppColors.surface,
          hint: hint != null
              ? Text(hint!,
                  style:
                      const TextStyle(fontSize: 13, color: AppColors.textHint))
              : null,
          style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.textPrimary),
          icon: const Icon(Icons.keyboard_arrow_down_rounded,
              size: 18, color: AppColors.textSecondary),
          items: [
            if (nullable)
              DropdownMenuItem<T>(
                value: null,
                child: Text(hint ?? '—',
                    style: const TextStyle(
                        fontSize: 13, color: AppColors.textHint)),
              ),
            ...items.map((item) {
              final enabled = isEnabled?.call(item) ?? true;
              return DropdownMenuItem<T>(
                value: item,
                enabled: enabled,
                child: Text(
                  labelOf(item),
                  overflow: TextOverflow.ellipsis,
                  style: enabled
                      ? null
                      : const TextStyle(color: AppColors.textHint),
                ),
              );
            }),
          ],
          onChanged: onChanged,
        ),
      ),
    );
  }
}

// ── Form Row Widgets ──────────────────────────────────────────────────────────

/// One item row inside the itemised entry table.
class ExpenseItemRowWidget extends StatelessWidget {
  final ExpenseItemRow row;
  final VoidCallback? onRemove;
  final VoidCallback onChanged;
  final bool attemptedValidation;

  const ExpenseItemRowWidget({
    required this.row,
    required this.onRemove,
    required this.onChanged,
    required this.attemptedValidation,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 4,
                child: ExpenseInlineField(
                  controller: row.nameCtrl,
                  hint: 'Item Name',
                  hasError: attemptedValidation && row.nameError != null,
                  onChanged: (_) => onChanged(),
                ),
              ),
              const SizedBox(width: 4),
              SizedBox(
                width: 40,
                child: ExpenseInlineField(
                  controller: row.qtyCtrl,
                  hint: '0',
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  hasError: attemptedValidation && row.qtyError != null,
                  onChanged: (_) => onChanged(),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 3,
                child: ExpenseInlineField(
                  controller: row.priceCtrl,
                  hint: '0.00',
                  textAlign: TextAlign.right,
                  hasError: attemptedValidation && row.priceError != null,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))
                  ],
                  onChanged: (_) => onChanged(),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 3,
                child: ExpenseInlineField(
                  controller: TextEditingController(
                      text: row.subtotal == 0
                          ? ''
                          : row.subtotal.toStringAsFixed(2)),
                  hint: '0.00',
                  textAlign: TextAlign.right,
                  enabled: false,
                ),
              ),
              const SizedBox(width: 4),
              if (onRemove != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: GestureDetector(
                    onTap: onRemove,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                          color: AppColors.error.withValues(alpha: 0.10),
                          shape: BoxShape.circle),
                      child: const Icon(Icons.remove_rounded,
                          size: 13, color: AppColors.error),
                    ),
                  ),
                )
              else
                const SizedBox(width: 24),
            ],
          ),
          if (attemptedValidation &&
              (row.nameError != null ||
                  row.qtyError != null ||
                  row.priceError != null))
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 4, bottom: 4),
              child: Text(
                row.nameError ?? row.qtyError ?? row.priceError ?? '',
                style: const TextStyle(
                    fontSize: 10,
                    color: AppColors.error,
                    fontWeight: FontWeight.w500),
              ),
            ),
        ],
      ),
    );
  }
}

/// One tax row inside the tax table. Rate (%) and Amount are both live,
/// editable fields — typing either one recalculates the other. This widget
/// is a dumb view: it reports *which* field changed via [onRateChanged] /
/// [onAmountChanged] and the parent (which owns the pre-tax base amount and
/// [ExpenseTaxRow.isAmountDriven]) does the actual math. See
/// AddExpensePage._onTaxRateChanged / _onTaxAmountChanged.
class ExpenseTaxRowWidget extends StatelessWidget {
  final ExpenseTaxRow row;
  final VoidCallback onRemove;
  final VoidCallback onNameChanged;
  final VoidCallback onRateChanged;
  final VoidCallback onAmountChanged;
  final bool attemptedValidation;

  const ExpenseTaxRowWidget({
    required this.row,
    required this.onRemove,
    required this.onNameChanged,
    required this.onRateChanged,
    required this.onAmountChanged,
    this.attemptedValidation = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final hasNameError = attemptedValidation && row.nameError != null;
    final hasRateError = attemptedValidation && row.rateError != null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              flex: 4,
              child: ExpenseInlineField(
                controller: row.nameCtrl,
                hint: 'e.g. SST',
                hasError: hasNameError,
                onChanged: (_) => onNameChanged(),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              flex: 2,
              child: ExpenseInlineField(
                controller: row.rateCtrl,
                hint: '0',
                suffix: '%',
                textAlign: TextAlign.center,
                hasError: hasRateError,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))
                ],
                onChanged: (_) => onRateChanged(),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              flex: 3,
              child: ExpenseInlineField(
                controller: row.amountCtrl,
                hint: '0.00',
                textAlign: TextAlign.right,
                hasError: hasRateError,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))
                ],
                onChanged: (_) => onAmountChanged(),
              ),
            ),
            const SizedBox(width: 4),
            GestureDetector(
              onTap: onRemove,
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.10),
                    shape: BoxShape.circle),
                child: const Icon(Icons.remove_rounded,
                    size: 13, color: AppColors.error),
              ),
            ),
          ]),
          if (hasNameError || hasRateError)
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 4, bottom: 2),
              child: Text(
                hasNameError ? row.nameError! : row.rateError!,
                style: const TextStyle(
                    fontSize: 10,
                    color: AppColors.error,
                    fontWeight: FontWeight.w500),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Composite Widgets ─────────────────────────────────────────────────────────

/// Subtotal / taxes / discount / rounding / grand-total summary block.
/// Subtotal / taxes / discount / rounding / grand-total summary block.
///
/// • Subtotal + taxes rows sit on a white background inside a bordered card.
/// • The grand-total sits in a rounded-bottom tinted section of the same card.
/// • When [useTotal] is true the user entered the subtotal directly, so
///   [itemsSubtotal] already holds the pre-tax value and is shown as-is.
/// • [currency] is the original (possibly foreign) currency; amounts are always
///   shown in it. The converted total is shown when [convertedGrandTotal] and
///   [baseCurrency] are supplied.
class ExpenseTotalsBlock extends StatelessWidget {
  final double itemsSubtotal;
  final double taxesTotal;
  final TextEditingController discountCtrl;
  final TextEditingController roundingCtrl;
  final double grandTotal;
  final String currency;
  final VoidCallback onChanged;
  final double? convertedGrandTotal;
  final String? baseCurrency;

  /// True when the user entered a flat total rather than itemised rows.
  final bool useTotal;

  const ExpenseTotalsBlock({
    required this.itemsSubtotal,
    required this.taxesTotal,
    required this.discountCtrl,
    required this.roundingCtrl,
    required this.grandTotal,
    required this.currency,
    required this.onChanged,
    this.convertedGrandTotal,
    this.baseCurrency,
    this.useTotal = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final discount = double.tryParse(discountCtrl.text) ?? 0;
    final rounding = double.tryParse(roundingCtrl.text) ?? 0;

    // Both modes supply the actual subtotal via itemsSubtotal.
    final displaySubtotal = itemsSubtotal;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Column(
        children: [
          // ── Bare breakdown rows: subtotal + taxes + adjustments ───────────
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
            child: Column(
              children: [
                _TotalRow(
                  label: 'Subtotal',
                  value: '$currency ${displaySubtotal.toStringAsFixed(2)}',
                ),
                if (taxesTotal > 0)
                  _TotalRow(
                    label: 'Taxes',
                    value: '+ $currency ${taxesTotal.toStringAsFixed(2)}',
                  ),
                const SizedBox(height: 8),
                Row(children: [
                  const Expanded(
                      flex: 3,
                      child: Text('Discount (−)',
                          style: TextStyle(
                              fontSize: 12, color: AppColors.textSecondary))),
                  Expanded(
                    flex: 3,
                    child: ExpenseInlineField(
                      controller: discountCtrl,
                      hint: '0.00',
                      textAlign: TextAlign.right,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))
                      ],
                      onChanged: (_) => onChanged(),
                    ),
                  ),
                ]),
                const SizedBox(height: 6),
                Row(children: [
                  const Expanded(
                      flex: 3,
                      child: Text('Rounding (±)',
                          style: TextStyle(
                              fontSize: 12, color: AppColors.textSecondary))),
                  Expanded(
                    flex: 3,
                    child: ExpenseInlineField(
                      controller: roundingCtrl,
                      hint: '0.00',
                      textAlign: TextAlign.right,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true, signed: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                            RegExp(r'^-?\d*\.?\d*'))
                      ],
                      onChanged: (_) => onChanged(),
                    ),
                  ),
                ]),
              ],
            ),
          ),
          // ── Independent black grand-total card ────────────────────────────
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: AppColors.charcoal,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Grand Total',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Colors.white70)),
                    Text(
                      '$currency ${grandTotal.toStringAsFixed(2)}',
                      style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: Colors.white),
                    ),
                  ],
                ),
                if (convertedGrandTotal != null && baseCurrency != null) ...[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('≈ in $baseCurrency',
                          style: const TextStyle(
                              fontSize: 11, color: Colors.white54)),
                      Text(
                        '$baseCurrency ${convertedGrandTotal!.toStringAsFixed(2)}',
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.white70),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Simple label + value row used inside the totals block.
class _TotalRow extends StatelessWidget {
  final String label;
  final String value;
  const _TotalRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(
                  fontSize: 12, color: AppColors.textSecondary)),
          Text(value,
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary)),
        ],
      ),
    );
  }
}

/// A member row in the split section showing a toggle checkbox + optional
/// amount field (for "by amount" mode) or a read-only amount (for "equal").
class ExpenseSplitMemberTile extends StatelessWidget {
  final ExpenseSplitMember split;
  final String splitMethod;
  final String currency;
  final ValueChanged<bool> onToggle;
  final VoidCallback onAmountChanged;
  final String? baseCurrency;
  final double exchangeRate;

  const ExpenseSplitMemberTile({
    required this.split,
    required this.splitMethod,
    required this.currency,
    required this.onToggle,
    required this.onAmountChanged,
    this.baseCurrency,
    this.exchangeRate = 1.0,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(children: [
        GestureDetector(
          onTap: () => onToggle(!split.included),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: split.included ? AppColors.primary : Colors.transparent,
              border: Border.all(
                  color: split.included ? AppColors.primary : AppColors.border,
                  width: 1.5),
            ),
            child: split.included
                ? const Icon(Icons.check_rounded, size: 13, color: Colors.white)
                : null,
          ),
        ),
        const SizedBox(width: 12),
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: split.included
                ? AppColors.primary.withValues(alpha: 0.12)
                : AppColors.surfaceVariant,
          ),
          child: Center(
            child: Text(
              split.displayName.isNotEmpty
                  ? split.displayName[0].toUpperCase()
                  : '?',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color:
                      split.included ? AppColors.primary : AppColors.textHint),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            split.displayName,
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: split.included
                    ? AppColors.textPrimary
                    : AppColors.textHint),
          ),
        ),
        SizedBox(
          width: 108,
          child: splitMethod != 'amount'
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '$currency ${split.amountCtrl.text.isEmpty ? "0.00" : split.amountCtrl.text}',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: split.included
                              ? AppColors.textPrimary
                              : AppColors.textHint),
                    ),
                    if (baseCurrency != null && exchangeRate != 1.0)
                      Text(
                        '≈ $baseCurrency ${((double.tryParse(split.amountCtrl.text) ?? 0) * exchangeRate).toStringAsFixed(2)}',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                            fontSize: 10,
                            color: split.included
                                ? AppColors.textSecondary
                                : AppColors.textHint),
                      ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    ExpenseInlineField(
                      controller: split.amountCtrl,
                      hint: '0.00',
                      textAlign: TextAlign.right,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))
                      ],
                      onChanged: (_) => onAmountChanged(),
                      enabled: split.included,
                    ),
                    if (baseCurrency != null && exchangeRate != 1.0)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          '≈ $baseCurrency ${((double.tryParse(split.amountCtrl.text) ?? 0) * exchangeRate).toStringAsFixed(2)}',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                              fontSize: 10,
                              color: split.included
                                  ? AppColors.textSecondary
                                  : AppColors.textHint),
                        ),
                      ),
                  ],
                ),
        ),
      ]),
    );
  }
}

/// Receipt upload / preview widget (no existing-online-receipt support;
/// for the edit-from-activity flow use [ExpenseEditReceiptSection]).
class ExpenseReceiptPicker extends StatelessWidget {
  final File? file;
  final VoidCallback onPick;
  final VoidCallback onView;
  final VoidCallback onRemove;

  const ExpenseReceiptPicker({
    required this.file,
    required this.onPick,
    required this.onView,
    required this.onRemove,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final hasFile = file != null;
    final fileName = hasFile ? file!.path.split('/').last : null;

    if (!hasFile) {
      return GestureDetector(
        onTap: onPick,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.25), width: 1.5),
          ),
          child: Column(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    shape: BoxShape.circle),
                child: const Icon(Icons.upload_rounded,
                    size: 22, color: AppColors.primary),
              ),
              const SizedBox(height: 8),
              const Text('Upload Receipt',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary)),
              const SizedBox(height: 2),
              const Text('Tap to choose from gallery',
                  style: TextStyle(fontSize: 11, color: AppColors.textHint)),
            ],
          ),
        ),
      );
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        GestureDetector(
          onTap: onView,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.surfaceVariant,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.border, width: 1),
                    ),
                    child: Image.file(
                      file!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const Icon(
                          Icons.broken_image_rounded,
                          color: AppColors.textHint),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fileName ?? '',
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      const Text('Tap to preview',
                          style: TextStyle(
                              fontSize: 11, color: AppColors.textHint)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          top: -8,
          right: -8,
          child: GestureDetector(
            onTap: onRemove,
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: AppColors.error,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.background, width: 2),
              ),
              child: const Icon(Icons.close_rounded,
                  size: 13, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }
}

/// Enter-Total / Add-Items toggle chip.
class ExpenseModeChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const ExpenseModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsets.all(3),
          decoration: BoxDecoration(
              color: selected ? AppColors.charcoal : Colors.transparent,
              borderRadius: BorderRadius.circular(9)),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : AppColors.textSecondary),
          ),
        ),
      ),
    );
  }
}

/// Three animated progress dots for the 3-step wizard.
class ExpenseStepDots extends StatelessWidget {
  final int current;
  const ExpenseStepDots({required this.current, super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(3, (i) {
        final active = i == current;
        final done = i < current;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (i > 0)
              Container(
                width: 20,
                height: 1.5,
                color: done ? AppColors.charcoal : AppColors.border,
              ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              width: active ? 26 : 20,
              height: active ? 26 : 20,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active
                    ? AppColors.primary
                    : done
                        ? AppColors.charcoal
                        : AppColors.textSecondary.withValues(alpha: 0.25),
              ),
              child: Center(
                child: done
                    ? const Icon(Icons.check_rounded,
                        size: 12, color: Colors.white)
                    : Text(
                        '${i + 1}',
                        style: TextStyle(
                            fontSize: active ? 11 : 10,
                            fontWeight: FontWeight.w700,
                            color: active
                                ? Colors.white
                                : AppColors.textSecondary),
                      ),
              ),
            ),
          ],
        );
      }),
    );
  }
}

/// The page body for each wizard step — scrollable content area with a step
/// subtitle strip and progress dots. Used inside [AddExpensePage]'s PageView.
/// The Scaffold AppBar and bottom nav bar live in the parent widget, so this
/// only owns the per-step form content and its optional inline error banner.
///
/// [onBack], [onNext], [isLast], [saving], and [onClose] are kept in the
/// constructor signature to remain drop-in compatible with the former sheet
/// version; the parent Scaffold now uses these directly in its own widgets.
class ExpenseWizardCard extends StatelessWidget {
  final int step;
  final String stepLabel;
  final String title;
  final bool isEditing;
  final VoidCallback onBack;
  final VoidCallback onNext;
  final bool isLast;
  final bool saving;
  final String? error;
  final VoidCallback onClose;
  final Widget child;

  const ExpenseWizardCard({
    required this.step,
    required this.stepLabel,
    required this.title,
    required this.isEditing,
    required this.onBack,
    required this.onNext,
    required this.isLast,
    this.saving = false,
    this.error,
    required this.onClose,
    required this.child,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Step header strip (grey bg, no shadow, no border line) ──────
        Container(
          decoration: const BoxDecoration(
            color: AppColors.background,
          ),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Row(
            children: [
              // Step number above title
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    stepLabel.toUpperCase(),
                    style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                        letterSpacing: 0.6),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    title,
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary),
                  ),
                ],
              ),
              const Spacer(),
              ExpenseStepDots(current: step),
            ],
          ),
        ),
        // ── Scrollable form body ─────────────────────────────────────────
        Expanded(
          child: ColoredBox(
            color: AppColors.background,
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 16),
              child: child,
            ),
          ),
        ),
        // ── Per-step inline error banner ─────────────────────────────────
        if (error != null)
          Container(
            color: AppColors.background,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: ExpenseErrorBanner(message: error!),
          ),
      ],
    );
  }
}

/// Bottom navigation bar shared by all wizard steps.
/// Respects the bottom safe-area inset for page usage (no bottom sheet
/// offset needed).  The back button is hidden (replaced by the AppBar
/// leading arrow) on step 0; on subsequent steps it steps back through
/// the wizard pages.
class ExpenseBottomNavBar extends StatelessWidget {
  final int step;
  final bool isLast;
  final bool saving;
  final bool isEditing;
  final VoidCallback? onBack;
  final VoidCallback onNext;

  const ExpenseBottomNavBar({
    required this.step,
    required this.isLast,
    required this.saving,
    required this.isEditing,
    this.onBack,
    required this.onNext,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final saveLabel = isEditing ? 'Save Changes' : 'Save Record';
    final safeBottom = MediaQuery.of(context).padding.bottom;

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.background,
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + safeBottom),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Back button — visible on steps > 0
          AnimatedOpacity(
            duration: const Duration(milliseconds: 180),
            opacity: onBack != null ? 1.0 : 0.0,
            child: GestureDetector(
              onTap: onBack,
              child: Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  color: AppColors.surfaceVariant,
                  border: Border.all(color: AppColors.border, width: 1),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.chevron_left_rounded,
                      size: 22,
                      color: AppColors.textPrimary,
                    ),
                    SizedBox(width: 2),
                    Text(
                      'Previous',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Continue / Save button
          GestureDetector(
            onTap: saving ? null : onNext,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 28),
              decoration: BoxDecoration(
                color: saving
                    ? AppColors.primary.withValues(alpha: 0.7)
                    : AppColors.primary,
                borderRadius: BorderRadius.circular(24),
              ),
              child: saving
                  ? const Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2),
                      ),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isLast ? saveLabel : 'Continue',
                          style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: Colors.white),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          isLast
                              ? Icons.check_rounded
                              : Icons.chevron_right_rounded,
                          size: 20,
                          color: Colors.white,
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Tax Relief Picker ─────────────────────────────────────────────────────────

/// Tappable field that shows the currently selected tax-relief category
/// and opens [TaxReliefPickerSheet] on tap.
class TaxReliefPickerField extends StatelessWidget {
  final String? selectedCode;
  final ValueChanged<String?> onChanged;

  const TaxReliefPickerField({
    required this.selectedCode,
    required this.onChanged,
    super.key,
  });

  String _labelFor(String? code) {
    if (code == null) return 'None / Not Applicable';
    try {
      return kSelectableTaxRelief.firstWhere((e) => e.code == code).numbered;
    } catch (_) {
      return code;
    }
  }

  Future<void> _open(BuildContext context) async {
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TaxReliefPickerSheet(selectedCode: selectedCode),
    );
    if (result != null) {
      onChanged(result == kNoneTaxCode ? null : result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = _labelFor(selectedCode);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _open(context),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: selectedCode == null
                        ? AppColors.textHint
                        : AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.keyboard_arrow_down_rounded,
                  size: 18, color: AppColors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-screen (82 %) bottom sheet listing all tax-relief categories with
/// search support.
class TaxReliefPickerSheet extends StatefulWidget {
  final String? selectedCode;
  const TaxReliefPickerSheet({required this.selectedCode, super.key});

  @override
  State<TaxReliefPickerSheet> createState() => _TaxReliefPickerSheetState();
}

class _TaxReliefPickerSheetState extends State<TaxReliefPickerSheet> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.trim().toLowerCase();
    final isSearching = query.isNotEmpty;
    final matchedLeaves = isSearching
        ? kSelectableTaxRelief
            .where((e) =>
                e.label.toLowerCase().contains(query) ||
                e.numbered.toLowerCase().contains(query))
            .toList()
        : const <TaxReliefEntry>[];

    return SafeArea(
      top: false,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.82,
        decoration: const BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Tax Relief Category',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                controller: _searchCtrl,
                autofocus: false,
                onChanged: (v) => setState(() => _query = v),
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'Search categories',
                  hintStyle:
                      const TextStyle(fontSize: 13, color: AppColors.textHint),
                  prefixIcon: const Icon(Icons.search_rounded,
                      size: 18, color: AppColors.textSecondary),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  filled: true,
                  fillColor: AppColors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide:
                        const BorderSide(color: AppColors.charcoal, width: 1.5),
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                children: [
                  if (!isSearching)
                    _TaxPickerTile(
                      label: 'None / Not Applicable',
                      selected: widget.selectedCode == null,
                      onTap: () => Navigator.pop(context, kNoneTaxCode),
                    ),
                  if (isSearching && matchedLeaves.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 40),
                      child: Center(
                        child: Text('No matching categories',
                            style: TextStyle(
                                fontSize: 13, color: AppColors.textHint)),
                      ),
                    ),
                  if (isSearching)
                    ...matchedLeaves.map((e) => _TaxPickerTile(
                          label: e.numbered,
                          selected: widget.selectedCode == e.code,
                          onTap: () => Navigator.pop(context, e.code),
                        ))
                  else
                    ...kTaxReliefEntries.map((e) {
                      if (e.isHeader) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(10, 16, 10, 6),
                          child: Text(
                            e.label,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textSecondary,
                              letterSpacing: 0.4,
                            ),
                          ),
                        );
                      }
                      return _TaxPickerTile(
                        label: e.numbered,
                        selected: widget.selectedCode == e.code,
                        onTap: () => Navigator.pop(context, e.code),
                      );
                    }),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TaxPickerTile extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TaxPickerTile({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.charcoal.withValues(alpha: 0.06)
                : AppColors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? AppColors.charcoal : AppColors.border,
              width: selected ? 1.3 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              if (selected)
                const Icon(Icons.check_circle_rounded,
                    size: 18, color: AppColors.charcoal),
            ],
          ),
        ),
      ),
    );
  }
}
