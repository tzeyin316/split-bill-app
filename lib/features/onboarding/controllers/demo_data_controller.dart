import '../../../models/tax_relief_model.dart';

/// Holds the single in-memory demo group shown while the tutorial is
/// running. Deliberately NOT persisted anywhere — no SQLite row, no
/// Supabase write, no sync exposure. [demoGroup] uses the same
/// `Map<String, dynamic>` shape GroupController.loadMyGroups() returns, so
/// it can be prepended straight into group_list_page's rendered list and
/// passed to GroupDetailPage exactly like a real group, with no separate
/// model class needed.
///
/// Turning the tutorial off is the entire teardown: flip [isActive] to
/// false and the demo group simply stops being rendered. There's nothing
/// to delete because nothing was ever saved.
class DemoDataController {
  DemoDataController._();
  static final DemoDataController instance = DemoDataController._();

  static const String demoGroupId = 'demo-group-tutorial';

  bool isActive = false;

  final Map<String, dynamic> demoGroup = const {
    'group_id': demoGroupId,
    'group_name': 'Bali Trip (Demo)',
    'base_currency': 'MYR',
    'is_demo': true,
  };

  // ── Member ids ────────────────────────────────────────────────────────────
  // Public — other controllers (AnalysisController, etc.) need to resolve
  // "my" member id for the demo group without a real fetchMemberId() call.
  static const meId = 'demo-member-me';
  static const friendId = 'demo-member-friend';

  /// [realUserId] is the actual signed-in user's id — needed so "You"
  /// resolves as the current user's own row the same way
  /// GroupHomeController identifies "me" in a real group (by matching
  /// member.user_id against the auth user's id).
  List<Map<String, dynamic>> demoMembers(String realUserId) => [
        {
          'member_id': meId,
          'user_id': realUserId,
          'display_name': 'You',
          'status': 'active',
        },
        {
          'member_id': friendId,
          'user_id': null,
          'display_name': 'Alex (Demo)',
          'status': 'active',
        },
      ];

  /// Three expenses, each a different category and a different (or
  /// absent) tax relief category, so both fields show real variety.
  ///
  /// A getter rather than a fixed field — dates are relative to "now" so
  /// the demo always looks recent regardless of when it's actually opened.
  List<Map<String, dynamic>> get demoExpenses {
    final now = DateTime.now();
    return [
      {
        'expense_id': 'demo-expense-1',
        'group_id': demoGroupId,
        'date': now.subtract(const Duration(days: 1)).toIso8601String(),
        'category': 'Food & Beverage',
        'income_tax_category': null,
        'income_tax_member_id': null,
        'total_amount': 120.0,
        'converted_amount': 120.0,
        'currency': 'MYR',
        'exchange_rate': 1.0,
        'split_method': 'equal',
        'discount': 0.0,
        'rounding': 0.0,
        'paid_by': meId,
        'description': 'Dinner at Nasi Kandar Pelita',
      },
      {
        'expense_id': 'demo-expense-2',
        'group_id': demoGroupId,
        'date': now.subtract(const Duration(days: 3)).toIso8601String(),
        'category': 'Healthcare',
        'income_tax_category': 'Medical Expenses (Self/Spouse/Child)',
        'income_tax_member_id': friendId,
        'total_amount': 300.0,
        'converted_amount': 300.0,
        'currency': 'MYR',
        'exchange_rate': 1.0,
        'split_method': 'equal',
        'discount': 0.0,
        'rounding': 0.0,
        'paid_by': friendId,
        'description': 'Clinic visit',
      },
      {
        'expense_id': 'demo-expense-3',
        'group_id': demoGroupId,
        'date': now.subtract(const Duration(days: 5)).toIso8601String(),
        'category': 'Transport',
        'income_tax_category': null,
        'income_tax_member_id': null,
        'total_amount': 45.0,
        'converted_amount': 45.0,
        'currency': 'MYR',
        'exchange_rate': 1.0,
        'split_method': 'equal',
        'discount': 0.0,
        'rounding': 0.0,
        'paid_by': meId,
        'description': 'Grab rides',
      },
    ];
  }

  /// One split row per non-payer share (the payer never owes themselves),
  /// matching how the real split table is populated for an equal split.
  /// Includes both amount_owed (raw) and converted_amt_owed since
  /// different screens read one or the other — identical here since
  /// there's no currency conversion involved in any demo expense.
  final List<Map<String, dynamic>> demoSplits = [
    {
      'split_id': 'demo-split-1',
      'expense_id': 'demo-expense-1',
      'debtor_id': friendId,
      'creditor_id': meId,
      'amount_owed': 60.0,
      'converted_amt_owed': 60.0,
    },
    {
      'split_id': 'demo-split-2',
      'expense_id': 'demo-expense-2',
      'debtor_id': meId,
      'creditor_id': friendId,
      'amount_owed': 150.0,
      'converted_amt_owed': 150.0,
    },
    {
      'split_id': 'demo-split-3',
      'expense_id': 'demo-expense-3',
      'debtor_id': friendId,
      'creditor_id': meId,
      'amount_owed': 22.5,
      'converted_amt_owed': 22.5,
    },
  ];

  /// Two partial settlements from "You" toward "Alex", so the balance
  /// isn't fully zeroed out — leaves something for the Home tab's
  /// balances list to actually show and be tapped.
  List<Map<String, dynamic>> get demoPayments {
    final now = DateTime.now();
    return [
      {
        'payment_id': 'demo-payment-1',
        'from_member_id': meId,
        'to_member_id': friendId,
        'group_id': demoGroupId,
        'payment_date': now.subtract(const Duration(days: 2)).toIso8601String(),
        'ori_amount': 30.0,
        'converted_amount': 30.0,
        'currency': 'MYR',
        'exchange_rate': 1.0,
        'description': 'Settlement',
      },
      {
        'payment_id': 'demo-payment-2',
        'from_member_id': meId,
        'to_member_id': friendId,
        'group_id': demoGroupId,
        'payment_date':
            now.subtract(const Duration(hours: 6)).toIso8601String(),
        'ori_amount': 10.0,
        'converted_amount': 10.0,
        'currency': 'MYR',
        'exchange_rate': 1.0,
        'description': 'Settlement',
      },
    ];
  }

  /// Category → total for the whole demo group — feeds the Analysis tab's
  /// "Group" view. Ignores date filtering entirely (always the full set)
  /// since the demo doesn't need to simulate period boundaries.
  Map<String, double> get demoCategoryTotals => {
        'Food & Beverage': 120.0,
        'Healthcare': 300.0,
        'Transport': 45.0,
      };

  /// Category → total for just "my" share — feeds the Analysis tab's
  /// "My Share" toggle. Matches the equal-split shares in [demoSplits]
  /// plus my own share of whatever I paid for.
  Map<String, double> get demoMyShareCategoryTotals => {
        'Food & Beverage': 60.0,
        'Healthcare': 150.0,
        'Transport': 22.5,
      };

  // ── Tax Relief demo data ────────────────────────────────────────────────
  //
  // Built directly as TaxGroupSummary/TaxExpenseRow rather than raw
  // income_tax_category codes run through TaxController's real cap-lookup
  // pipeline (kTaxReliefCaps / mainCategoryCodesFor in expense_utils.dart) —
  // that keeps this demo data fully self-contained and safe from drifting
  // out of sync with the real relief-cap definitions. TaxController.loadDemo()
  // uses this list as-is instead of querying the repository.

  /// Id of the one demo expense with a receipt — TaxController special-cases
  /// this id to load a bundled placeholder image instead of hitting
  /// Supabase Storage, since there's no real signed URL for demo data. The
  /// tour never actually opens the image (see TaxPageState's tour — the
  /// receipt-view step was dropped), so a bundled asset isn't required;
  /// this id only matters for the receipt *icon* rendering as present.
  static const demoTaxReceiptId = 'demo-tax-lifestyle';

  /// capGroup of the category the tour expands and spotlights (Lifestyle —
  /// the one with both a receipt-icon row and a "no receipt" row). Groups
  /// are sorted by relief-category number for display (see
  /// TaxController._sortByLabelNumber), so this card isn't reliably index 0
  /// — TaxPageState looks it up by this id instead of assuming a position.
  static const demoTourCapGroup = '9';

  /// Three relief categories, well under their caps. The first (Lifestyle)
  /// deliberately carries two expenses — one with a receipt, one without —
  /// so expanding that one card during the tour shows both the receipt
  /// icon and the "no receipt" X side by side, without needing a second
  /// category to make the contrast. The other two categories are there to
  /// make clear the first isn't a one-off.
  List<TaxGroupSummary> get demoTaxGroups {
    final now = DateTime.now();
    return [
      TaxGroupSummary(
        capGroup: '9',
        label: 'Lifestyle - Books / Tech / Internet',
        claimable: 345.0,
        limit: 2500.0,
        expenses: [
          TaxExpenseRow(
            expenseId: demoTaxReceiptId,
            incomeTaxCategory: '9',
            date: now.subtract(const Duration(days: 6)),
            description: 'New laptop for freelance work',
            myrAmount: 300.0,
            receiptPath: 'demo/receipt.jpg',
          ),
          TaxExpenseRow(
            expenseId: 'demo-tax-lifestyle-2',
            incomeTaxCategory: '9',
            date: now.subtract(const Duration(days: 20)),
            description: 'Monthly broadband subscription',
            myrAmount: 45.0,
          ),
        ],
      ),
      TaxGroupSummary(
        capGroup: '5',
        label: 'Education Fees (Self)',
        claimable: 1200.0,
        limit: 7000.0,
        expenses: [
          TaxExpenseRow(
            expenseId: 'demo-tax-education',
            incomeTaxCategory: '5',
            date: now.subtract(const Duration(days: 10)),
            description: 'Online certification course',
            myrAmount: 1200.0,
          ),
        ],
      ),
      TaxGroupSummary(
        capGroup: '19',
        label: 'Education & Medical Insurance',
        claimable: 800.0,
        limit: 3000.0,
        expenses: [
          TaxExpenseRow(
            expenseId: 'demo-tax-insurance',
            incomeTaxCategory: '19',
            date: now.subtract(const Duration(days: 14)),
            description: 'Medical insurance premium',
            myrAmount: 800.0,
          ),
        ],
      ),
    ];
  }

  /// Same shape as ExpenseRepository.getExpenseDetail — expense, items,
  /// taxes, splits, receipt, item_assignments — for the one expense whose
  /// id is passed in. No items/taxes/receipt on any demo expense (all
  /// three are plain equal-split expenses), so those come back empty.
  Map<String, dynamic> demoExpenseDetail(String expenseId) {
    final expense = demoExpenses.firstWhere(
      (e) => e['expense_id'] == expenseId,
      orElse: () => demoExpenses.first,
    );
    final splits =
        demoSplits.where((s) => s['expense_id'] == expenseId).toList();

    return {
      'expense': expense,
      'items': <Map<String, dynamic>>[],
      'taxes': <Map<String, dynamic>>[],
      'splits': splits,
      'receipt': null,
      'item_assignments': <String, Map<String, double>>{},
    };
  }

  void start() => isActive = true;

  /// Called from Skip Tutorial, from finishing the tour, or from leaving
  /// the demo group's detail page — always safe to call even if the
  /// tutorial was never started.
  void end() => isActive = false;
}
