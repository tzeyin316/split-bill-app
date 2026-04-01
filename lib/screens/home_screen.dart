// lib/screens/home_screen.dart

import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/expense.dart';
import '../services/database_service.dart';
import '../services/nanonets_service.dart';
import 'add_expense_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  List<Expense> _expenses = [];
  bool _isLoading = false;
  final _db = DatabaseService();
  final _nanonets = NanonetsService();
  final _picker = ImagePicker();

  static const List<String> _members = ['Alex (me)', 'Brian', 'Julia', 'Thomas'];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadExpenses();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadExpenses() async {
    final expenses = await _db.getAllExpenses();
    setState(() => _expenses = expenses);
  }

  double get _myExpenses {
    return _expenses
        .where((e) => e.paidBy == 'Alex (me)')
        .fold(0.0, (sum, e) => sum + e.totalAmount);
  }

  double get _totalExpenses {
    return _expenses.fold(0.0, (sum, e) => sum + e.totalAmount);
  }

  String _formatCurrency(double amount, String currency) {
    final symbol = currency == 'MYR' ? 'RM' : (currency == 'EUR' ? '€' : '\$');
    return '$symbol${amount.toStringAsFixed(2)}';
  }

  IconData _categoryIcon(String category) {
    switch (category.toLowerCase()) {
      case 'hotel':
      case 'accommodation':
        return Icons.hotel;
      case 'food':
      case 'picnic':
        return Icons.restaurant;
      case 'transport':
      case 'car':
        return Icons.directions_car;
      case 'medical':
        return Icons.local_hospital;
      case 'education':
        return Icons.school;
      case 'lifestyle':
        return Icons.sports;
      default:
        return Icons.receipt;
    }
  }

  Color _categoryColor(String category) {
    switch (category.toLowerCase()) {
      case 'hotel':
      case 'accommodation':
        return const Color(0xFFE84393);
      case 'food':
      case 'picnic':
        return const Color(0xFFFF9500);
      case 'transport':
      case 'car':
        return const Color(0xFF30D158);
      case 'medical':
        return const Color(0xFFFF3B30);
      case 'education':
        return const Color(0xFF007AFF);
      default:
        return const Color(0xFF5E5CE6);
    }
  }

  Map<String, List<Expense>> get _groupedByDate {
    final Map<String, List<Expense>> grouped = {};
    for (final expense in _expenses) {
      grouped.putIfAbsent(expense.date, () => []).add(expense);
    }
    return grouped;
  }

  void _showAddOptions() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1C1C1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              _OptionTile(
                icon: Icons.upload_file_rounded,
                color: const Color(0xFF5E5CE6),
                label: 'Upload Image',
                subtitle: 'Pick from gallery',
                onTap: () {
                  Navigator.pop(ctx);
                  _pickImage(ImageSource.gallery);
                },
              ),
              _OptionTile(
                icon: Icons.camera_alt_rounded,
                color: const Color(0xFF30D158),
                label: 'Capture Image',
                subtitle: 'Take a photo',
                onTap: () {
                  Navigator.pop(ctx);
                  _pickImage(ImageSource.camera);
                },
              ),
              _OptionTile(
                icon: Icons.edit_note_rounded,
                color: const Color(0xFFFF9500),
                label: 'Manual Record',
                subtitle: 'Enter details manually',
                onTap: () {
                  Navigator.pop(ctx);
                  _openAddExpense(null);
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1920,
      );
      if (picked == null) return;

      setState(() => _isLoading = true);

      final expense = await _nanonets.extractFromFile(File(picked.path));

      setState(() => _isLoading = false);

      if (expense != null && mounted) {
        _openAddExpense(expense);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not extract receipt data. Please enter manually.'),
            backgroundColor: Color(0xFFFF3B30),
          ),
        );
        _openAddExpense(null);
      }
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: const Color(0xFFFF3B30),
          ),
        );
      }
    }
  }

  void _openAddExpense(Expense? prefill) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AddExpenseScreen(
          prefill: prefill,
          members: _members,
        ),
      ),
    );
    if (result == true) {
      _loadExpenses();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          SafeArea(
            child: Column(
              children: [
                _buildHeader(),
                _buildTabBar(),
                Expanded(child: _buildBody()),
              ],
            ),
          ),
          if (_isLoading) _buildLoadingOverlay(),
        ],
      ),
      floatingActionButton: _buildFab(),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                onPressed: () {},
              ),
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.search, color: Colors.white),
                    onPressed: () {},
                  ),
                  IconButton(
                    icon: const Icon(Icons.more_vert, color: Colors.white),
                    onPressed: () {},
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 4),
          // Trip icon
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFE84393), Color(0xFFFF9500)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Icons.location_city, color: Colors.white, size: 32),
          ),
          const SizedBox(height: 8),
          const Text(
            'City trip',
            style: TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  Widget _buildTabBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(10),
        ),
        child: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Expenses'),
            Tab(text: 'Balances'),
            Tab(text: 'Photos'),
          ],
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white54,
          indicator: BoxDecoration(
            color: const Color(0xFF2C2C2E),
            borderRadius: BorderRadius.circular(8),
          ),
          indicatorSize: TabBarIndicatorSize.tab,
          dividerColor: Colors.transparent,
          labelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          padding: const EdgeInsets.all(4),
        ),
      ),
    );
  }

  Widget _buildBody() {
    return TabBarView(
      controller: _tabController,
      children: [
        _buildExpensesTab(),
        _buildBalancesTab(),
        _buildPhotosTab(),
      ],
    );
  }

  Widget _buildExpensesTab() {
    return RefreshIndicator(
      onRefresh: _loadExpenses,
      color: const Color(0xFF5E5CE6),
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: _buildSummaryRow(),
          ),
          if (_expenses.isEmpty)
            const SliverFillRemaining(
              child: Center(
                child: Text(
                  'No expenses yet.\nTap + to add one.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white38, fontSize: 16),
                ),
              ),
            )
          else
            ..._buildExpenseGroups(),
          const SliverToBoxAdapter(child: SizedBox(height: 80)),
        ],
      ),
    );
  }

  Widget _buildSummaryRow() {
    final currency = _expenses.isNotEmpty ? _expenses.first.currency : 'EUR';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('My Expenses',
                    style: TextStyle(color: Colors.white38, fontSize: 11)),
                const SizedBox(height: 2),
                Text(
                  _formatCurrency(_myExpenses, currency),
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Text('Total Expenses',
                    style: TextStyle(color: Colors.white38, fontSize: 11)),
                const SizedBox(height: 2),
                Text(
                  _formatCurrency(_totalExpenses, currency),
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildExpenseGroups() {
    final grouped = _groupedByDate;
    return grouped.entries.map((entry) {
      return SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Text(
                _formatDateLabel(entry.key),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            ...entry.value.map((expense) => _buildExpenseCard(expense)),
          ],
        ),
      );
    }).toList();
  }

  String _formatDateLabel(String date) {
    try {
      final parts = date.split('/');
      if (parts.length == 3) {
        final months = ['', 'January', 'February', 'March', 'April', 'May', 'June',
            'July', 'August', 'September', 'October', 'November', 'December'];
        final month = int.parse(parts[1]);
        final day = int.parse(parts[0]);
        final year = parts[2];
        return '$day ${months[month]} $year';
      }
    } catch (_) {}
    return date;
  }

  Widget _buildExpenseCard(Expense expense) {
    final isMe = expense.paidBy == 'Alex (me)';
    final color = _categoryColor(expense.category.isNotEmpty ? expense.category : expense.description);
    final icon = _categoryIcon(expense.category.isNotEmpty ? expense.category : expense.description);

    return Dismissible(
      key: Key('expense_${expense.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: const Color(0xFFFF3B30),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      onDismissed: (_) async {
        if (expense.id != null) {
          await _db.deleteExpense(expense.id!);
          _loadExpenses();
        }
      },
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(14),
        ),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          leading: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: color.withOpacity(0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          title: Text(
            expense.description,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w500,
              fontSize: 15,
            ),
          ),
          subtitle: Text(
            'Paid by ${expense.paidBy}',
            style: TextStyle(
              color: isMe ? const Color(0xFF5E5CE6) : Colors.white38,
              fontSize: 12,
            ),
          ),
          trailing: Text(
            _formatCurrency(expense.totalAmount, expense.currency),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
              fontSize: 16,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBalancesTab() {
    return const Center(
      child: Text(
        'Balances coming soon',
        style: TextStyle(color: Colors.white38),
      ),
    );
  }

  Widget _buildPhotosTab() {
    return const Center(
      child: Text(
        'Photos coming soon',
        style: TextStyle(color: Colors.white38),
      ),
    );
  }

  Widget _buildFab() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FloatingActionButton(
          onPressed: _showAddOptions,
          backgroundColor: const Color(0xFF5E5CE6),
          shape: const CircleBorder(),
          elevation: 8,
          child: const Icon(Icons.add, color: Colors.white, size: 28),
        ),
        const SizedBox(height: 6),
        const Text(
          'Add Expense',
          style: TextStyle(color: Colors.white54, fontSize: 11),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _buildLoadingOverlay() {
    return Container(
      color: Colors.black54,
      child: const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Color(0xFF5E5CE6)),
            SizedBox(height: 16),
            Text(
              'Extracting receipt data...',
              style: TextStyle(color: Colors.white, fontSize: 16),
            ),
          ],
        ),
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String subtitle;
  final VoidCallback onTap;

  const _OptionTile({
    required this.icon,
    required this.color,
    required this.label,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
      leading: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: color.withOpacity(0.15),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: color, size: 24),
      ),
      title: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle, style: const TextStyle(color: Colors.white38, fontSize: 12)),
      onTap: onTap,
    );
  }
}
