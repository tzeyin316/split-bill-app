// tax_pdf_generator.dart

import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../../core/utils/expense_utils.dart';
import '../../../models/tax_relief_model.dart';

class TaxPdfGenerator {
  TaxPdfGenerator._();

  // ── Colours ────────────────────────────────────────────────────────────────

  static const _black = PdfColor(0.10, 0.10, 0.10); // #1A1A1A
  static const _grey = PdfColor(0.53, 0.53, 0.53); // #888888
  static const _lightGrey = PdfColor(0.95, 0.95, 0.95); // #F2F2F2
  static const _midGrey = PdfColor(0.75, 0.75, 0.75); // #BFBFBF
  static const _divider = PdfColor(0.87, 0.87, 0.87); // #DDDDDD
  static const _textPrimary = PdfColor(0.10, 0.10, 0.10); // #1A1A1A
  static const _textSecondary = PdfColor(0.40, 0.40, 0.40); // #666666

  // ── Entry point ────────────────────────────────────────────────────────────

  static Future<Uint8List> generate({
    required List<TaxGroupSummary> groups,
    required int year,
    required String userName,
    required String userEmail,
    required Map<String, Uint8List> imageCache,
  }) async {
    final doc = pw.Document();

    doc.addPage(_summaryPage(
      groups: groups,
      year: year,
      userName: userName,
      userEmail: userEmail,
    ));

    for (final group in groups) {
      if (group.expenses.isEmpty) continue;
      doc.addPage(_detailPage(group: group, imageCache: imageCache));
    }

    return doc.save();
  }

  // ── Page 1: Summary ────────────────────────────────────────────────────────

  static pw.Page _summaryPage({
    required List<TaxGroupSummary> groups,
    required int year,
    required String userName,
    required String userEmail,
  }) {
    final totalClaimable = groups.fold(0.0, (sum, g) => sum + g.claimable);

    return pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      build: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          _pageHeader(year: year, userName: userName, userEmail: userEmail),
          pw.SizedBox(height: 20),
          if (groups.isEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 24),
              child: pw.Text(
                'No tax data available for selected period',
                style: pw.TextStyle(
                  fontSize: 11,
                  fontStyle: pw.FontStyle.italic,
                  color: _textSecondary,
                ),
              ),
            )
          else ...[
            _summaryTable(groups),
            pw.SizedBox(height: 12),
            // Total row — outer border only, matches table outer border
            pw.Container(
              padding:
                  const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: pw.BoxDecoration(
                color: _lightGrey,
                border: pw.Border.all(color: _midGrey, width: 0.5),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('Total Claimable (MYR)',
                      style: pw.TextStyle(
                          fontWeight: pw.FontWeight.bold,
                          fontSize: 11,
                          color: _textPrimary)),
                  pw.Text('RM ${_fmt(totalClaimable)}',
                      style: pw.TextStyle(
                          fontWeight: pw.FontWeight.bold,
                          fontSize: 11,
                          color: _black)),
                ],
              ),
            ),
          ],
          pw.Spacer(),
          _disclaimer(year),
        ],
      ),
    );
  }

  // ── Summary table ──────────────────────────────────────────────────────────
  //
  // Layout per cap group:
  //   [header row]  "2 - Parents & Grandparents"         (light-grey bg)
  //   [sub-code row] "2.1 - Medical / Carer"   claimable (indented, no spent)
  //   [sub-code row] "2.2 - Medical Exam"       claimable
  //
  // Only outer border. No per-row inner vertical lines.

  static pw.Widget _summaryTable(List<TaxGroupSummary> groups) {
    final rows = <pw.TableRow>[];

    // Column header
    rows.add(pw.TableRow(
      decoration: const pw.BoxDecoration(
        color: _lightGrey,
        border: pw.Border(bottom: pw.BorderSide(color: _midGrey, width: 0.5)),
      ),
      children: [
        _th('Category'),
        _th('Spent (RM)', align: pw.TextAlign.right),
        _th('Claimable (RM)', align: pw.TextAlign.right),
      ],
    ));

    for (int gi = 0; gi < groups.length; gi++) {
      final group = groups[gi];
      final cap =
          kTaxReliefCaps.where((c) => c.capGroup == group.capGroup).firstOrNull;
      final codeOrder = cap?.codes ?? [];
      final byCode = <String, List<TaxExpenseRow>>{};
      for (final e in group.expenses) {
        byCode.putIfAbsent(e.incomeTaxCategory, () => []).add(e);
      }
      final activeCodes = codeOrder.where(byCode.containsKey).toList();

      // Compute claimable per sub-code
      final rawTotals = <String, double>{
        for (final code in activeCodes)
          code: byCode[code]!.fold(0.0, (s, e) => s + e.myrAmount),
      };
      final claimableByCode = applyReliefCaps(rawTotals);

      final groupRawTotal = activeCodes.fold(
          0.0, (s, c) => s + (byCode[c]!.fold(0.0, (a, e) => a + e.myrAmount)));
      final groupClaimableTotal =
          activeCodes.fold(0.0, (s, c) => s + (claimableByCode[c] ?? 0.0));

      // Pooled-limit note — once, above the first card of a shared-cap group
      if (group.poolLimit != null &&
          (gi == 0 || groups[gi - 1].capGroup != group.capGroup)) {
        final poolClaimable = groups
            .where((g) => g.capGroup == group.capGroup && g.poolLimit != null)
            .fold(0.0, (s, g) => s + g.claimable);
        rows.add(pw.TableRow(
          children: [
            pw.Padding(
              padding:
                  const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: pw.Text(
                'Pooled limit (categories ${_poolCodesLabel(group.capGroup)}): '
                'RM ${_fmt(poolClaimable)} / RM ${_fmtLimit(group.poolLimit!)}',
                style: pw.TextStyle(
                    fontSize: 8, fontStyle: pw.FontStyle.italic, color: _grey),
              ),
            ),
            pw.SizedBox(),
            pw.SizedBox(),
          ],
        ));
      }

      // No borders between groups
      const groupTopBorder = pw.BoxDecoration();

      // Single-code group: show everything on one row, no sub-code split
      if (activeCodes.length == 1) {
        final code = activeCodes.first;
        final claimableAmt = claimableByCode[code] ?? 0.0;
        final rawAmt = byCode[code]!.fold(0.0, (s, e) => s + e.myrAmount);
        final isCapped = rawAmt > claimableAmt + 0.005;
        final cappedNote =
            isCapped ? '  (capped at ${_fmtLimit(claimableAmt)})' : '';

        rows.add(pw.TableRow(
          decoration: groupTopBorder,
          children: [
            pw.Padding(
              padding:
                  const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              child: pw.Text(
                '${_headerCode(group)} - ${group.label}$cappedNote',
                style: pw.TextStyle(
                    fontWeight: pw.FontWeight.bold,
                    fontSize: 9,
                    color: _textPrimary),
              ),
            ),
            pw.Padding(
              padding:
                  const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              child: pw.Text(
                _fmt(rawAmt),
                textAlign: pw.TextAlign.right,
                style: const pw.TextStyle(fontSize: 9, color: _textSecondary),
              ),
            ),
            pw.Padding(
              padding:
                  const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              child: pw.Text(
                _fmt(claimableAmt),
                textAlign: pw.TextAlign.right,
                style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                    color: isCapped ? _grey : _textPrimary),
              ),
            ),
          ],
        ));
        continue; // no subtotal row needed for single-code groups
      }

      // Multi-code group: header row (white bg, no amounts)
      rows.add(pw.TableRow(
        decoration: groupTopBorder,
        children: [
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: pw.Text(
              '${_headerCode(group)} - ${group.label}',
              style: pw.TextStyle(
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 9,
                  color: _textPrimary),
            ),
          ),
          pw.SizedBox(),
          pw.SizedBox(),
        ],
      ));

      // Sub-code rows — no dividers between them, white bg
      for (final code in activeCodes) {
        final claimableSubTotal = claimableByCode[code] ?? 0.0;
        final rawSubTotal = byCode[code]!.fold(0.0, (s, e) => s + e.myrAmount);
        final isCapped = rawSubTotal > claimableSubTotal + 0.005;

        final label = kTaxReliefEntries
                .where((en) => en.code == code)
                .firstOrNull
                ?.label ??
            code;

        final cappedNote = isCapped
            ? '  (capped at ${_fmtLimit(claimableSubTotal)})'
            : '';

        rows.add(pw.TableRow(
          // No decoration — no dividers between sub-code rows
          children: [
            pw.Padding(
              padding: const pw.EdgeInsets.only(
                  left: 20, right: 8, top: 3, bottom: 3),
              child: pw.Text(
                '$code - $label$cappedNote',
                style: const pw.TextStyle(fontSize: 8, color: _textSecondary),
              ),
            ),
            pw.Padding(
              padding:
                  const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              child: pw.Text(
                _fmt(rawSubTotal),
                textAlign: pw.TextAlign.right,
                style: const pw.TextStyle(fontSize: 8, color: _textSecondary),
              ),
            ),
            pw.Padding(
              padding:
                  const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              child: pw.Text(
                _fmt(claimableSubTotal),
                textAlign: pw.TextAlign.right,
                style: pw.TextStyle(
                    fontSize: 8,
                    fontWeight: pw.FontWeight.bold,
                    color: isCapped ? _grey : _textPrimary),
              ),
            ),
          ],
        ));
      }

      // Category Total row (light-grey bg, top separator)
      rows.add(pw.TableRow(
        decoration: const pw.BoxDecoration(color: _lightGrey),
        children: [
          pw.Padding(
            padding:
                const pw.EdgeInsets.only(left: 20, right: 8, top: 4, bottom: 4),
            child: pw.Text(
              'Category Total',
              style: pw.TextStyle(
                  fontSize: 8,
                  fontWeight: pw.FontWeight.bold,
                  color: _textPrimary),
            ),
          ),
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: pw.Text(
              _fmt(groupRawTotal),
              textAlign: pw.TextAlign.right,
              style: pw.TextStyle(
                  fontSize: 8,
                  fontWeight: pw.FontWeight.bold,
                  color: _textPrimary),
            ),
          ),
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: pw.Text(
              _fmt(groupClaimableTotal),
              textAlign: pw.TextAlign.right,
              style: pw.TextStyle(
                  fontSize: 8,
                  fontWeight: pw.FontWeight.bold,
                  color: _textPrimary),
            ),
          ),
        ],
      ));
    }

    // Outer border only — no inner lines
    return pw.Table(
      columnWidths: const {
        0: pw.FlexColumnWidth(3.5),
        1: pw.FlexColumnWidth(1.5),
        2: pw.FlexColumnWidth(1.5),
      },
      border: const pw.TableBorder(
        bottom: pw.BorderSide(color: _midGrey, width: 0.5),
        horizontalInside: pw.BorderSide.none,
        verticalInside: pw.BorderSide.none,
      ),
      children: rows,
    );
  }

  // ── Detail pages (page 2+) ─────────────────────────────────────────────────

  static pw.Page _detailPage({
    required TaxGroupSummary group,
    required Map<String, Uint8List> imageCache,
  }) {
    final cap =
        kTaxReliefCaps.where((c) => c.capGroup == group.capGroup).firstOrNull;
    final codeOrder = cap?.codes ?? [];
    final byCode = <String, List<TaxExpenseRow>>{};
    for (final e in group.expenses) {
      byCode.putIfAbsent(e.incomeTaxCategory, () => []).add(e);
    }
    final activeCodes = codeOrder.where(byCode.containsKey).toList();
    final hasMultiple = activeCodes.length > 1;

    final content = <pw.Widget>[];

    // ── Page title ───────────────────────────────────────────────────────────
    content.add(pw.Text(
      'Category Expense Details',
      style: const pw.TextStyle(fontSize: 9, color: _grey),
    ));
    content.add(pw.SizedBox(height: 4));

    // ── Group title ──────────────────────────────────────────────────────────
    content.add(pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 8),
      decoration: const pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: _divider, width: 1))),
      child: pw.Text(
        '${_headerCode(group)} - ${group.label}',
        style: pw.TextStyle(
            fontSize: 13, fontWeight: pw.FontWeight.bold, color: _textPrimary),
      ),
    ));
    if (group.poolLimit != null) {
      content.add(pw.SizedBox(height: 4));
      content.add(pw.Text(
        'Shares a pooled RM ${_fmtLimit(group.poolLimit!)} limit with '
        'categories ${_poolCodesLabel(group.capGroup)}.',
        style: pw.TextStyle(
            fontSize: 8, fontStyle: pw.FontStyle.italic, color: _grey),
      ));
    }
    content.add(pw.SizedBox(height: 12));

    // Figure numbers assigned in order across all codes
    int figureCounter = 1;
    final figureNumbers = <String, int>{};
    for (final code in activeCodes) {
      for (final e in byCode[code]!) {
        if (e.hasReceipt) {
          figureNumbers[e.expenseId] = figureCounter++;
        }
      }
    }

    // ── Expense tables ───────────────────────────────────────────────────────
    for (final code in activeCodes) {
      if (hasMultiple) {
        content.add(_subCodeHeader(code, cap));
        content.add(pw.SizedBox(height: 6));
      }
      content.add(_expenseTable(byCode[code]!));
      content.add(pw.SizedBox(height: 16));
    }

    // ── Receipts section ─────────────────────────────────────────────────────
    final allExpenses = [
      for (final code in activeCodes) ...byCode[code]!,
    ];
    final receiptExpenses = allExpenses.where((e) => e.hasReceipt).toList();

    if (receiptExpenses.isNotEmpty) {
      content.add(pw.Container(
        padding: const pw.EdgeInsets.only(bottom: 6),
        decoration: const pw.BoxDecoration(
            border:
                pw.Border(bottom: pw.BorderSide(color: _divider, width: 0.5))),
        child: pw.Text('Receipts',
            style: pw.TextStyle(
                fontSize: 10,
                fontWeight: pw.FontWeight.bold,
                color: _textPrimary)),
      ));
      content.add(pw.SizedBox(height: 10));

      for (final e in receiptExpenses) {
        final figNum = figureNumbers[e.expenseId]!;
        final bytes = imageCache[e.expenseId];

        if (bytes != null) {
          content.add(pw.Center(
            child: pw.ConstrainedBox(
              constraints: const pw.BoxConstraints(maxHeight: 260),
              child: pw.Image(
                pw.MemoryImage(bytes),
                fit: pw.BoxFit.contain,
              ),
            ),
          ));
        } else {
          content.add(pw.Text('  Receipt image unavailable',
              style: pw.TextStyle(
                  fontSize: 7, color: _grey, fontStyle: pw.FontStyle.italic)));
        }
        // Caption under the image
        content.add(pw.SizedBox(height: 4));
        content.add(pw.Center(
          child: pw.Text(
            'Figure $figNum. ${e.description}',
            style: pw.TextStyle(
                fontSize: 8,
                fontStyle: pw.FontStyle.italic,
                color: _textSecondary),
          ),
        ));
        content.add(pw.SizedBox(height: 16));
      }
    }

    return pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      build: (ctx) => content,
    );
  }

  // ── Sub-code section header (detail pages, multi-code groups) ──────────────

  static pw.Widget _subCodeHeader(String code, TaxReliefCap? cap) {
    final label =
        kTaxReliefEntries.where((e) => e.code == code).firstOrNull?.label ??
            code;
    final isGroupKey = code == '7' || code == '8';
    final double? subCap = isGroupKey ? null : cap?.subCaps?[code];

    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: const pw.BoxDecoration(color: _lightGrey),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('$code - $label',
              style: pw.TextStyle(
                  fontSize: 9,
                  fontWeight: pw.FontWeight.bold,
                  color: _textSecondary)),
          if (subCap != null)
            pw.Text('Cap: RM ${_fmtLimit(subCap)}',
                style: const pw.TextStyle(fontSize: 8, color: _grey)),
        ],
      ),
    );
  }

  // ── Expense table (detail pages) ───────────────────────────────────────────
  //
  // Columns: Date | Description | Amount (RM) | Receipt
  // - Receipt column: "/" if receipt exists, "x" if not
  // - No figure reference in the table — caption appears under the image
  // - Header row same vertical padding as data rows (compact)

  static pw.Widget _expenseTable(List<TaxExpenseRow> expenses) {
    const rowPadV = pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4);

    final rows = <pw.Widget>[];

    // ── Column header ────────────────────────────────────────────────────────
    rows.add(pw.Container(
      decoration: const pw.BoxDecoration(color: _lightGrey),
      child: pw.Row(
        children: [
          pw.Expanded(
              flex: 2,
              child: pw.Padding(padding: rowPadV, child: _thText('Date'))),
          pw.Expanded(
              flex: 4,
              child:
                  pw.Padding(padding: rowPadV, child: _thText('Description'))),
          pw.Expanded(
              flex: 2,
              child: pw.Padding(
                  padding: rowPadV,
                  child: _thText('Amount (RM)', align: pw.TextAlign.right))),
          pw.Expanded(
              flex: 1,
              child: pw.Padding(
                  padding: rowPadV,
                  child: _thText('Receipt', align: pw.TextAlign.center))),
        ],
      ),
    ));

    // ── Data rows ────────────────────────────────────────────────────────────
    for (final e in expenses) {
      rows.add(pw.Container(
        decoration: const pw.BoxDecoration(
            border:
                pw.Border(bottom: pw.BorderSide(color: _divider, width: 0.5))),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Expanded(
              flex: 2,
              child: pw.Padding(
                padding: rowPadV,
                child: pw.Text(_fmtDateFull(e.date),
                    style: const pw.TextStyle(fontSize: 8, color: _textSecondary)),
              ),
            ),
            pw.Expanded(
              flex: 4,
              child: pw.Padding(
                padding: rowPadV,
                child: pw.Text(
                  e.description,
                  // no maxLines limit — show full description
                  style: const pw.TextStyle(fontSize: 8, color: _textPrimary),
                ),
              ),
            ),
            pw.Expanded(
              flex: 2,
              child: pw.Padding(
                padding: rowPadV,
                child: pw.Text(_fmt(e.myrAmount),
                    textAlign: pw.TextAlign.right,
                    style: pw.TextStyle(
                        fontSize: 8,
                        fontWeight: pw.FontWeight.bold,
                        color: _textPrimary)),
              ),
            ),
            pw.Expanded(
              flex: 1,
              child: pw.Padding(
                padding: rowPadV,
                child: pw.Align(
                  alignment: pw.Alignment.center,
                  child: pw.Text(
                    e.hasReceipt ? '/' : 'x',
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(
                        fontSize: 9,
                        fontWeight: pw.FontWeight.bold,
                        color: e.hasReceipt ? _black : _grey),
                  ),
                ),
              ),
            ),
          ],
        ),
      ));
    }

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: rows,
    );
  }

  // ── Shared widgets ─────────────────────────────────────────────────────────

  static pw.Widget _pageHeader({
    required int year,
    required String userName,
    required String userEmail,
  }) {
    final now = DateTime.now();
    final dateStr = '${now.day} ${_monthName(now.month)} ${now.year}';

    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('Income Tax Relief Claim Summary $year',
                  style: pw.TextStyle(
                      fontSize: 16,
                      fontWeight: pw.FontWeight.bold,
                      color: _textPrimary)),
              pw.SizedBox(height: 3),
              pw.Text('Generated $dateStr',
                  style: const pw.TextStyle(fontSize: 9, color: _grey)),
            ],
          ),
        ),
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            if (userName.isNotEmpty)
              pw.Text(userName,
                  style: pw.TextStyle(
                      fontSize: 10,
                      fontWeight: pw.FontWeight.bold,
                      color: _textPrimary)),
            if (userEmail.isNotEmpty)
              pw.Text(userEmail,
                  style: const pw.TextStyle(fontSize: 9, color: _textSecondary)),
          ],
        ),
      ],
    );
  }

  static pw.Widget _disclaimer(int year) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: const pw.BoxDecoration(
        color: _lightGrey,
        borderRadius: pw.BorderRadius.all(pw.Radius.circular(4)),
      ),
      child: pw.Text(
        '* Amount shown is the capped claimable portion. '
        'All amounts are in MYR based on BNM exchange rates at the '
        'transaction date. Claimable amounts are estimates based on '
        'YA $year caps. Verify all figures in e-Filing / MyTax '
        'before submitting your tax return.',
        style: const pw.TextStyle(fontSize: 7, color: _grey),
      ),
    );
  }

  /// Bold header cell used in the summary table (pw.Table based).
  static pw.Widget _th(String text, {pw.TextAlign align = pw.TextAlign.left}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: pw.Text(text,
            textAlign: align,
            style: pw.TextStyle(
                fontSize: 8,
                fontWeight: pw.FontWeight.bold,
                color: _textSecondary)),
      );

  /// Bold header text used inside the detail-page Column-based table.
  static pw.Widget _thText(String text,
          {pw.TextAlign align = pw.TextAlign.left}) =>
      pw.Text(text,
          textAlign: align,
          style: pw.TextStyle(
              fontSize: 8,
              fontWeight: pw.FontWeight.bold,
              color: _textSecondary));

  // ── Format helpers ─────────────────────────────────────────────────────────

  static String _headerCode(TaxGroupSummary group) =>
      group.mainCode ?? group.capGroup;

  static String _poolCodesLabel(String capGroup) {
    final codes = mainCategoryCodesFor(capGroup);
    if (codes.length <= 1) return capGroup;
    return '${codes.sublist(0, codes.length - 1).join(', ')} & ${codes.last}';
  }

  static String _fmt(double v) => v
      .toStringAsFixed(2)
      .replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+\.)'), (m) => '${m[1]},');

  static String _fmtLimit(double v) => v == v.truncateToDouble()
      ? v
          .toInt()
          .toString()
          .replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},')
      : _fmt(v);

  static String _fmtDateFull(DateTime d) =>
      '${d.day} ${kExpenseMonths[d.month - 1]} ${d.year}';

  static String _monthName(int month) => kExpenseMonths[month - 1];
}
