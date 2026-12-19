import 'dart:async';

import 'package:flutter/material.dart';

import '../services/index.dart';
import '../utils/app_permissions.dart';
import '../utils/app_theme.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_time_formatter.dart';
import '../widgets/admin/admin_pagination_footer.dart';
import '../widgets/app_sidebar.dart';
import '../widgets/app_top_actions.dart';
import '../widgets/responsive_scaffold_container.dart';
import '../widgets/shwakel_button.dart';
import '../widgets/shwakel_card.dart';

class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key});

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  final ApiService _apiService = ApiService();
  final AuthService _authService = AuthService();
  final TextEditingController _searchController = TextEditingController();

  List<Map<String, dynamic>> _transactions = const [];
  double _currentBalance = 0;
  double _totalCredits = 0;
  double _totalDebits = 0;
  bool _isLoading = true;
  bool _isRefreshing = false;
  _TransactionAuditFilter _auditFilter = _TransactionAuditFilter.all;
  _TransactionDateFilter _dateFilter = _TransactionDateFilter.all;
  int _page = 1;
  static const int _perPage = 10;
  int _lastPage = 1;
  int _totalTransactions = 0;
  Timer? _searchDebounce;
  int _loadRequestId = 0;
  String _lastSubmittedQuery = '';
  bool _isAuthorized = true;
  StateSetter? _transactionToolsSetState;

  String _t(String key, {Map<String, String>? params}) =>
      context.loc.tr(key, params: params);

  @override
  void initState() {
    super.initState();
    _loadTransactions();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _transactionToolsSetState = null;
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadTransactions({bool preserveContent = false}) async {
    final currentUser = await _authService.currentUser();
    if (!AppPermissions.fromUser(currentUser).canViewTransactions) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isAuthorized = false;
        _transactions = const [];
        _isLoading = false;
        _isRefreshing = false;
      });
      return;
    }

    final requestId = ++_loadRequestId;
    final shouldKeepVisible = preserveContent && _transactions.isNotEmpty;
    setState(() {
      if (shouldKeepVisible) {
        _isRefreshing = true;
      } else {
        _isLoading = true;
      }
    });
    final requestedPage = _page;
    try {
      final payload = await _apiService.getMyTransactions(
        locationFilter: _apiLocationFilterValue,
        query: _searchController.text.trim(),
        dateFilter: _apiDateFilterValue,
        printingDebtOnly: _auditFilter == _TransactionAuditFilter.printingDebt,
        page: requestedPage,
        perPage: _perPage,
      );
      final summary = Map<String, dynamic>.from(
        payload['summary'] as Map? ?? const {},
      );
      final pagination = Map<String, dynamic>.from(
        payload['pagination'] as Map? ?? const {},
      );
      final transactions = List<Map<String, dynamic>>.from(
        (payload['transactions'] as List? ?? const []).map(
          (item) => Map<String, dynamic>.from(item as Map),
        ),
      );
      final lastPage = (pagination['lastPage'] as num?)?.toInt() ?? 1;
      final currentPage = (pagination['currentPage'] as num?)?.toInt() ?? 1;
      final normalizedPage = currentPage.clamp(1, lastPage);

      if (requestedPage > lastPage && lastPage > 0) {
        if (!mounted) {
          return;
        }
        setState(() => _page = lastPage);
        await _loadTransactions();
        return;
      }

      if (!mounted || requestId != _loadRequestId) {
        return;
      }

      setState(() {
        _isAuthorized = true;
        _transactions = transactions;
        _currentBalance = (summary['currentBalance'] as num?)?.toDouble() ?? 0;
        _totalCredits = (summary['totalCredits'] as num?)?.toDouble() ?? 0;
        _totalDebits = (summary['totalDebits'] as num?)?.toDouble() ?? 0;
        _page = normalizedPage;
        _lastPage = lastPage;
        _totalTransactions =
            (pagination['total'] as num?)?.toInt() ?? _transactions.length;
        _isLoading = false;
        _isRefreshing = false;
      });
    } catch (error) {
      if (!mounted || requestId != _loadRequestId) {
        return;
      }
      setState(() {
        _isLoading = false;
        _isRefreshing = false;
      });
      await _showMessage(
        ErrorMessageService.sanitize(error),
        isError: true,
        title: _t('screens_transactions_screen.001'),
      );
    }
  }

  Future<void> _showMessage(
    String text, {
    bool isError = false,
    String? title,
  }) {
    return isError
        ? AppAlertService.showError(
            context,
            title: title ?? _t('screens_transactions_screen.002'),
            message: text,
          )
        : AppAlertService.showSuccess(
            context,
            title: title ?? _t('screens_transactions_screen.003'),
            message: text,
          );
  }

  Future<void> _exportTransactions() async {
    if (_transactions.isEmpty) {
      await _showMessage(_t('screens_transactions_screen.048'), isError: true);
      return;
    }
    try {
      await _apiService.exportMyTransactionsCsv(transactions: _transactions);
      if (!mounted) {
        return;
      }
      await _showMessage(_t('screens_transactions_screen.049'));
    } catch (error) {
      if (!mounted) {
        return;
      }
      await _showMessage(
        ErrorMessageService.sanitize(error),
        isError: true,
        title: _t('screens_transactions_screen.004'),
      );
    }
  }

  String get _apiLocationFilterValue {
    return switch (_auditFilter) {
      _TransactionAuditFilter.nearBranch => 'near_branch',
      _TransactionAuditFilter.outsideBranches => 'outside_branches',
      _TransactionAuditFilter.printingDebt => 'all',
      _TransactionAuditFilter.all => 'all',
    };
  }

  String get _apiDateFilterValue {
    return switch (_dateFilter) {
      _TransactionDateFilter.today => 'today',
      _TransactionDateFilter.last7Days => 'last7days',
      _TransactionDateFilter.thisMonth => 'thismonth',
      _TransactionDateFilter.all => 'all',
    };
  }

  @override
  Widget build(BuildContext context) {
    if (!_isLoading && !_isAuthorized) {
      return Scaffold(
        backgroundColor: AppTheme.background,
        appBar: AppBar(
          title: Text(_t('screens_transactions_screen.005')),
          actions: const [AppNotificationAction(), QuickLogoutAction()],
        ),
        drawer: AppSidebar.drawerFor(context),
        body: ResponsiveScaffoldContainer(
          child: Center(
            child: ShwakelCard(
              padding: const EdgeInsets.all(24),
              child: Text(
                _t('screens_transactions_screen.062'),
                style: AppTheme.bodyAction,
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(_t('screens_transactions_screen.005')),
        actions: [
          if (_isRefreshing)
            const Padding(
              padding: EdgeInsetsDirectional.only(end: 6),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          IconButton(
            tooltip: _t('screens_transactions_screen.054'),
            onPressed: _openTransactionTools,
            icon: const Icon(Icons.tune_rounded),
          ),
          const AppNotificationAction(),
          const QuickLogoutAction(),
        ],
      ),
      drawer: AppSidebar.drawerFor(context),
      body: RefreshIndicator(
        onRefresh: _loadTransactions,
        child: ResponsiveScaffoldContainer(
          padding: AppTheme.pagePadding(context, top: 18),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final useTable = constraints.maxWidth >= 1050;
              if (useTable && !_isLoading && _transactions.isNotEmpty) {
                return ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    _buildDesktopTransactionTable(),
                    const SizedBox(height: 12),
                    AdminPaginationFooter(
                      currentPage: _page,
                      lastPage: _lastPage,
                      totalItems: _totalTransactions,
                      itemsPerPage: _perPage,
                      onPageChanged: (page) {
                        setState(() => _page = page);
                        _loadTransactions();
                      },
                    ),
                  ],
                );
              }

              return ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: _isLoading || _transactions.isEmpty
                    ? 1
                    : _transactions.length + 1,
                separatorBuilder: (context, index) =>
                    const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  if (_isLoading) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(40),
                        child: CircularProgressIndicator(),
                      ),
                    );
                  }

                  if (_transactions.isEmpty) {
                    return _buildEmptyState();
                  }

                  if (index < _transactions.length) {
                    final tx = _transactions[index];
                    return _buildLedgerTransactionCard(tx);
                  }

                  return AdminPaginationFooter(
                    currentPage: _page,
                    lastPage: _lastPage,
                    totalItems: _totalTransactions,
                    itemsPerPage: _perPage,
                    onPageChanged: (page) {
                      setState(() => _page = page);
                      _loadTransactions();
                    },
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopTransactionTable() {
    final l = context.loc;
    return ShwakelCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columnSpacing: 28,
          headingTextStyle: AppTheme.bodyBold,
          dataTextStyle: AppTheme.bodyAction,
          columns: [
            DataColumn(label: Text(l.text('التاريخ والوقت', 'Date and time'))),
            DataColumn(label: Text(l.text('العملية', 'Transaction'))),
            DataColumn(label: Text(l.text('المبلغ', 'Amount'))),
            DataColumn(label: Text(l.text('الرسوم', 'Fee'))),
            DataColumn(label: Text(l.text('التغيير', 'Balance change'))),
            DataColumn(label: Text(l.text('الرصيد بعد', 'Balance after'))),
          ],
          rows: _transactions.map((tx) {
            final metadata = Map<String, dynamic>.from(
              tx['metadata'] as Map? ?? const {},
            );
            final amount = (tx['amount'] as num?)?.toDouble() ?? 0;
            final fee = (tx['fee'] as num?)?.toDouble() ?? 0;
            final delta = (tx['balanceDelta'] as num?)?.toDouble() ?? 0;
            final balanceAfter = (tx['balanceAfter'] as num?)?.toDouble() ?? 0;
            return DataRow(
              onSelectChanged: (_) => _showTransactionDetails(tx),
              cells: [
                DataCell(
                  Text(DisplayDateTimeFormatter.format(tx['createdAt'])),
                ),
                DataCell(
                  Text(
                    _transactionTypeLabel(
                      tx['type']?.toString() ?? '',
                      metadata,
                    ),
                  ),
                ),
                DataCell(Text(CurrencyFormatter.ils(amount))),
                DataCell(Text(CurrencyFormatter.ils(fee))),
                DataCell(
                  Text(
                    '${delta >= 0 ? '+' : '-'}${CurrencyFormatter.ils(delta.abs())}',
                    style: AppTheme.bodyBold.copyWith(
                      color: _transactionAccentColor(
                        tx['type']?.toString() ?? '',
                        delta,
                      ),
                    ),
                  ),
                ),
                DataCell(Text(CurrencyFormatter.ils(balanceAfter))),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  Future<void> _openTransactionTools() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            _transactionToolsSetState = setSheetState;
            return DraggableScrollableSheet(
              initialChildSize: 0.82,
              minChildSize: 0.48,
              maxChildSize: 0.94,
              expand: false,
              builder: (context, scrollController) {
                return DecoratedBox(
                  decoration: const BoxDecoration(
                    color: AppTheme.background,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(24),
                    ),
                  ),
                  child: ListView(
                    controller: scrollController,
                    padding: const EdgeInsets.all(AppTheme.spacingLg),
                    children: [
                      Center(
                        child: Container(
                          width: 44,
                          height: 5,
                          decoration: BoxDecoration(
                            color: AppTheme.border,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      LayoutBuilder(
                        builder: (context, constraints) => _buildHeaderCard(
                          isCompact: constraints.maxWidth < 860,
                        ),
                      ),
                      const SizedBox(height: 12),
                      LayoutBuilder(
                        builder: (context, constraints) =>
                            _buildSearchAndFilters(
                              isCompact: constraints.maxWidth < 860,
                            ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
    _transactionToolsSetState = null;
  }

  Widget _buildHeaderCard({required bool isCompact}) {
    final net = _totalCredits - _totalDebits;
    final summaryItems = [
      (
        label: _t('screens_transactions_screen.058'),
        value: CurrencyFormatter.ils(_currentBalance),
        icon: Icons.account_balance_wallet_rounded,
        color: AppTheme.primary,
      ),
      (
        label: _t('screens_transactions_screen.059'),
        value: CurrencyFormatter.ils(_totalCredits),
        icon: Icons.south_west_rounded,
        color: AppTheme.success,
      ),
      (
        label: _t('screens_transactions_screen.060'),
        value: CurrencyFormatter.ils(_totalDebits),
        icon: Icons.north_east_rounded,
        color: AppTheme.warning,
      ),
      (
        label: _t('screens_transactions_screen.061'),
        value: CurrencyFormatter.ils(net),
        icon: Icons.analytics_rounded,
        color: AppTheme.primaryDark,
      ),
    ];

    return ShwakelCard(
      padding: EdgeInsets.all(isCompact ? 16 : 20),
      borderRadius: BorderRadius.circular(24),
      shadowLevel: ShwakelShadowLevel.soft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _t('screens_transactions_screen.005'),
            style: AppTheme.h2.copyWith(fontSize: isCompact ? 24 : 28),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: AppTheme.surfaceVariant,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(
              context.loc.tr(
                'screens_transactions_screen.041',
                params: {
                  'balance': CurrencyFormatter.ils(_currentBalance),
                  'in': CurrencyFormatter.ils(_totalCredits),
                  'out': CurrencyFormatter.ils(_totalDebits),
                  'net': CurrencyFormatter.ils(net),
                },
              ),
              style: AppTheme.caption.copyWith(height: 1.45),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: summaryItems
                .map(
                  (item) => _buildStatChip(
                    label: item.label,
                    value: item.value,
                    icon: item.icon,
                    color: item.color,
                    compact: isCompact,
                  ),
                )
                .toList(growable: false),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchAndFilters({required bool isCompact}) {
    return ShwakelCard(
      padding: EdgeInsets.all(isCompact ? 14 : 18),
      borderRadius: BorderRadius.circular(24),
      shadowLevel: ShwakelShadowLevel.soft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _t('screens_transactions_screen.054'),
            style: AppTheme.bodyBold.copyWith(
              color: AppTheme.primary,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _t('screens_transactions_screen.053'),
            style: AppTheme.caption.copyWith(height: 1.35),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _searchController,
            onChanged: (_) {
              _searchDebounce?.cancel();
              _searchDebounce = Timer(const Duration(milliseconds: 550), () {
                if (!mounted) return;
                _submitSearch();
              });
            },
            decoration: InputDecoration(
              labelText: _t('screens_transactions_screen.014'),
              hintText: _t('screens_transactions_screen.051'),
              prefixIcon: const Icon(Icons.search_rounded),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              SizedBox(
                width: isCompact ? double.infinity : 150,
                child: ShwakelButton(
                  label: _t('screens_transactions_screen.011'),
                  icon: Icons.refresh_rounded,
                  isSecondary: true,
                  onPressed: _loadTransactions,
                ),
              ),
              SizedBox(
                width: isCompact ? double.infinity : 150,
                child: ShwakelButton(
                  label: _t('screens_transactions_screen.012'),
                  icon: Icons.download_rounded,
                  isSecondary: true,
                  onPressed: _exportTransactions,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final filtersCompact = constraints.maxWidth < 860;
              if (filtersCompact) {
                return Column(
                  children: [
                    _buildFilterPanel(
                      title: _t('screens_transactions_screen.055'),
                      icon: Icons.calendar_month_rounded,
                      chips: [
                        _buildDateChip(
                          _t('screens_transactions_screen.016'),
                          _TransactionDateFilter.all,
                        ),
                        _buildDateChip(
                          _t('screens_transactions_screen.017'),
                          _TransactionDateFilter.today,
                        ),
                        _buildDateChip(
                          _t('screens_transactions_screen.018'),
                          _TransactionDateFilter.last7Days,
                        ),
                        _buildDateChip(
                          _t('screens_transactions_screen.019'),
                          _TransactionDateFilter.thisMonth,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _buildFilterPanel(
                      title: _t('screens_transactions_screen.056'),
                      icon: Icons.filter_alt_rounded,
                      chips: [
                        _buildAuditChip(
                          _t('screens_transactions_screen.021'),
                          _TransactionAuditFilter.all,
                        ),
                        _buildAuditChip(
                          _t('screens_transactions_screen.022'),
                          _TransactionAuditFilter.nearBranch,
                        ),
                        _buildAuditChip(
                          _t('screens_transactions_screen.023'),
                          _TransactionAuditFilter.outsideBranches,
                        ),
                        _buildAuditChip(
                          _t('screens_transactions_screen.024'),
                          _TransactionAuditFilter.printingDebt,
                        ),
                      ],
                    ),
                  ],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _buildFilterPanel(
                      title: _t('screens_transactions_screen.055'),
                      icon: Icons.calendar_month_rounded,
                      chips: [
                        _buildDateChip(
                          _t('screens_transactions_screen.026'),
                          _TransactionDateFilter.all,
                        ),
                        _buildDateChip(
                          _t('screens_transactions_screen.027'),
                          _TransactionDateFilter.today,
                        ),
                        _buildDateChip(
                          _t('screens_transactions_screen.028'),
                          _TransactionDateFilter.last7Days,
                        ),
                        _buildDateChip(
                          _t('screens_transactions_screen.029'),
                          _TransactionDateFilter.thisMonth,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _buildFilterPanel(
                      title: _t('screens_transactions_screen.056'),
                      icon: Icons.filter_alt_rounded,
                      chips: [
                        _buildAuditChip(
                          _t('screens_transactions_screen.031'),
                          _TransactionAuditFilter.all,
                        ),
                        _buildAuditChip(
                          _t('screens_transactions_screen.032'),
                          _TransactionAuditFilter.nearBranch,
                        ),
                        _buildAuditChip(
                          _t('screens_transactions_screen.033'),
                          _TransactionAuditFilter.outsideBranches,
                        ),
                        _buildAuditChip(
                          _t('screens_transactions_screen.034'),
                          _TransactionAuditFilter.printingDebt,
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  void _submitSearch() {
    final query = _searchController.text.trim();
    if (query == _lastSubmittedQuery) {
      return;
    }
    _lastSubmittedQuery = query;
    setState(() => _page = 1);
    _loadTransactions(preserveContent: true);
  }

  Widget _buildFilterPanel({
    required String title,
    required IconData icon,
    required List<Widget> chips,
  }) {
    return ShwakelCard(
      padding: const EdgeInsets.all(14),
      borderRadius: BorderRadius.circular(20),
      color: AppTheme.surfaceVariant,
      shadowLevel: ShwakelShadowLevel.none,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AppTheme.primary),
              const SizedBox(width: 8),
              Text(
                title,
                style: AppTheme.bodyBold.copyWith(
                  color: AppTheme.primary,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: chips),
        ],
      ),
    );
  }

  Widget _buildDateChip(String label, _TransactionDateFilter value) {
    return _buildChoiceChip<_TransactionDateFilter>(label, value, _dateFilter, (
      selected,
    ) {
      setState(() {
        _dateFilter = selected;
        _page = 1;
      });
      _transactionToolsSetState?.call(() {});
      _loadTransactions(preserveContent: true);
    });
  }

  Widget _buildAuditChip(String label, _TransactionAuditFilter value) {
    return _buildChoiceChip<_TransactionAuditFilter>(
      label,
      value,
      _auditFilter,
      (selected) {
        setState(() {
          _auditFilter = selected;
          _page = 1;
        });
        _transactionToolsSetState?.call(() {});
        _loadTransactions(preserveContent: true);
      },
    );
  }

  Widget _buildChoiceChip<T>(
    String label,
    T value,
    T current,
    ValueChanged<T> onSelected,
  ) {
    final isSelected = value == current;
    return ChoiceChip(
      selected: isSelected,
      label: Text(label),
      onSelected: (_) => onSelected(value),
      selectedColor: AppTheme.primary.withValues(alpha: 0.1),
      labelStyle: AppTheme.caption.copyWith(
        color: isSelected ? AppTheme.primary : AppTheme.textSecondary,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
      ),
    );
  }

  Widget _buildEmptyState() {
    return ShwakelCard(
      padding: const EdgeInsets.all(28),
      borderRadius: BorderRadius.circular(24),
      child: Center(
        child: Column(
          children: [
            Container(
              width: 86,
              height: 86,
              decoration: BoxDecoration(
                color: AppTheme.surfaceVariant,
                borderRadius: BorderRadius.circular(28),
              ),
              child: const Icon(
                Icons.receipt_long_rounded,
                size: 42,
                color: AppTheme.textTertiary,
              ),
            ),
            const SizedBox(height: 24),
            Text(_t('screens_transactions_screen.035'), style: AppTheme.h3),
            const SizedBox(height: 18),
            SizedBox(
              width: 220,
              child: ShwakelButton(
                label: _t('screens_transactions_screen.011'),
                icon: Icons.refresh_rounded,
                isSecondary: true,
                onPressed: _loadTransactions,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatChip({
    required String label,
    required String value,
    required IconData icon,
    required Color color,
    required bool compact,
  }) {
    return Container(
      constraints: BoxConstraints(minWidth: compact ? 145 : 170),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.12)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: AppTheme.caption.copyWith(fontSize: 11)),
              const SizedBox(height: 2),
              Text(
                value,
                style: AppTheme.bodyBold.copyWith(fontSize: 13, color: color),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLedgerTransactionCard(Map<String, dynamic> tx) {
    final metadata = Map<String, dynamic>.from(
      tx['metadata'] as Map? ?? const {},
    );
    final type = tx['type']?.toString() ?? '';
    final delta = (tx['balanceDelta'] as num?)?.toDouble() ?? 0;
    final accent = _transactionAccentColor(type, delta);
    final isPositive = delta >= 0;
    final performedBy = _transactionPerformedByLine(metadata);
    final source = _transactionSourceLine(metadata);
    final related = _transactionActorLine(type, metadata);
    final trailLine = _transactionTrailLine(
      performedBy: performedBy,
      source: source,
      related: related,
    );

    return ShwakelCard(
      onTap: () => _showTransactionDetails(tx),
      padding: const EdgeInsets.all(16),
      borderRadius: BorderRadius.circular(22),
      shadowLevel: ShwakelShadowLevel.soft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  _transactionIcon(type, delta),
                  color: accent,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _transactionTypeLabel(type, metadata),
                      style: AppTheme.bodyBold,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      DisplayDateTimeFormatter.format(tx['createdAt']),
                      style: AppTheme.bodyAction.copyWith(
                        fontSize: 13,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    if (trailLine != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        trailLine,
                        style: AppTheme.caption.copyWith(
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${isPositive ? '+' : '-'}${CurrencyFormatter.ils(delta.abs())}',
                  style: AppTheme.bodyBold.copyWith(color: accent),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showTransactionDetails(Map<String, dynamic> tx) async {
    final metadata = Map<String, dynamic>.from(
      tx['metadata'] as Map? ?? const {},
    );
    final type = tx['type']?.toString() ?? '';
    final amount = (tx['amount'] as num?)?.toDouble() ?? 0;
    final fee = (tx['fee'] as num?)?.toDouble() ?? 0;
    final previousBalance = (tx['previousBalance'] as num?)?.toDouble() ?? 0;
    final currentBalance = (tx['balanceAfter'] as num?)?.toDouble() ?? 0;
    final delta = (tx['balanceDelta'] as num?)?.toDouble() ?? 0;
    final accent = _transactionAccentColor(type, delta);
    final actor = _transactionActorLine(type, metadata);
    final performedBy = _transactionPerformedByLine(metadata);
    final source = _transactionSourceLine(metadata);
    final cardDetails = _transactionCardLine(metadata);

    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (context) => Scaffold(
          backgroundColor: AppTheme.background,
          appBar: AppBar(
            title: Text(_transactionTypeLabel(type, metadata)),
            actions: const [AppNotificationAction(), QuickLogoutAction()],
          ),
          body: ResponsiveScaffoldContainer(
            padding: const EdgeInsets.all(AppTheme.spacingLg),
            child: ListView(
              children: [
                Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Icon(
                        _transactionIcon(type, delta),
                        color: accent,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _transactionTypeLabel(type, metadata),
                            style: AppTheme.h3,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            DisplayDateTimeFormatter.format(tx['createdAt']),
                            style: AppTheme.caption.copyWith(
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                ShwakelCard(
                  padding: const EdgeInsets.all(16),
                  color: AppTheme.surfaceVariant,
                  borderRadius: BorderRadius.circular(20),
                  shadowLevel: ShwakelShadowLevel.none,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildDetailRow(
                        _t('screens_transactions_screen.068'),
                        _transactionConfirmationText(type, delta, metadata),
                        accent,
                      ),
                      const SizedBox(height: 10),
                      _buildDetailRow(
                        _t('screens_transactions_screen.063'),
                        CurrencyFormatter.ils(previousBalance),
                        AppTheme.textPrimary,
                      ),
                      const SizedBox(height: 10),
                      _buildDetailRow(
                        _t('screens_transactions_screen.064'),
                        CurrencyFormatter.ils(amount),
                        AppTheme.textPrimary,
                      ),
                      const SizedBox(height: 10),
                      _buildDetailRow(
                        _t('screens_transactions_screen.065'),
                        CurrencyFormatter.ils(fee),
                        AppTheme.textPrimary,
                      ),
                      const SizedBox(height: 10),
                      _buildDetailRow(
                        _t('screens_transactions_screen.069'),
                        '${delta >= 0 ? '+' : '-'}${CurrencyFormatter.ils(delta.abs())}',
                        accent,
                      ),
                      const SizedBox(height: 10),
                      _buildDetailRow(
                        _t('screens_transactions_screen.066'),
                        CurrencyFormatter.ils(currentBalance),
                        AppTheme.primary,
                      ),
                      if (performedBy != null) ...[
                        const SizedBox(height: 10),
                        _buildDetailRow(
                          _t('screens_transactions_screen.102'),
                          performedBy,
                          AppTheme.textPrimary,
                        ),
                      ],
                      if (source != null) ...[
                        const SizedBox(height: 10),
                        _buildDetailRow(
                          _t('screens_transactions_screen.103'),
                          source,
                          AppTheme.textPrimary,
                        ),
                      ],
                      if (actor != null) ...[
                        const SizedBox(height: 10),
                        _buildDetailRow(
                          _t('screens_transactions_screen.070'),
                          actor,
                          AppTheme.textPrimary,
                        ),
                      ],
                      if (cardDetails != null) ...[
                        const SizedBox(height: 10),
                        _buildDetailRow(
                          _t('screens_transactions_screen.115'),
                          cardDetails,
                          AppTheme.textPrimary,
                        ),
                      ],
                      if ((tx['description']?.toString().trim().isNotEmpty ??
                          false)) ...[
                        const SizedBox(height: 10),
                        _buildDetailRow(
                          _t('screens_transactions_screen.071'),
                          _transactionDescriptionText(
                            type: type,
                            rawDescription: tx['description']?.toString() ?? '',
                            metadata: metadata,
                            amount: amount,
                            fee: fee,
                          ),
                          AppTheme.textPrimary,
                        ),
                      ],
                      if ((tx['id']?.toString().trim().isNotEmpty ??
                          false)) ...[
                        const SizedBox(height: 10),
                        _buildDetailRow(
                          _t('screens_transactions_screen.072'),
                          tx['id'].toString(),
                          AppTheme.textPrimary,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDetailRow(String label, String value, Color valueColor) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < 430;
        final labelWidget = Text(
          label,
          style: AppTheme.bodyAction.copyWith(
            fontSize: 13,
            color: AppTheme.textSecondary,
          ),
        );
        final valueWidget = Text(
          value,
          textAlign: stacked ? TextAlign.start : TextAlign.end,
          style: AppTheme.bodyBold.copyWith(color: valueColor),
        );
        if (stacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [labelWidget, const SizedBox(height: 3), valueWidget],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 2, child: labelWidget),
            const SizedBox(width: 12),
            Expanded(flex: 3, child: valueWidget),
          ],
        );
      },
    );
  }

  String? _transactionTrailLine({
    required String? performedBy,
    required String? source,
    required String? related,
  }) {
    final parts = <String>[];
    if (performedBy != null && performedBy.isNotEmpty) {
      parts.add(
        _t('screens_transactions_screen.104', params: {'actor': performedBy}),
      );
    }
    if (source != null && source.isNotEmpty && source != performedBy) {
      parts.add(
        _t('screens_transactions_screen.105', params: {'source': source}),
      );
    }
    if (parts.isEmpty && related != null && related.isNotEmpty) {
      parts.add(related);
    }

    return parts.isEmpty ? null : parts.join(' · ');
  }

  String? _transactionPerformedByLine(Map<String, dynamic> metadata) {
    return _metadataPersonLabel(
          metadata,
          const [
            'byDisplayName',
            'byFullName',
            'byName',
            'byAdminDisplayName',
            'byAdminFullName',
            'actorDisplayName',
            'actorFullName',
            'approvedByDisplayName',
            'approvedByFullName',
            'issuerDisplayName',
            'issuedByDisplayName',
            'redeemedByDisplayName',
            'sellerDisplayName',
            'merchantDisplayName',
          ],
          const [
            'byUsername',
            'byAdminUsername',
            'actorUsername',
            'approvedByUsername',
            'issuerUsername',
            'issuedByUsername',
            'redeemedByUsername',
            'sellerUsername',
            'merchantUsername',
          ],
        ) ??
        _metadataPersonLabel(metadata, const [], const ['username']);
  }

  String? _transactionSourceLine(Map<String, dynamic> metadata) {
    final personSource = _metadataPersonLabel(
      metadata,
      const [
        'sourceDisplayName',
        'sourceFullName',
        'cardSourceDisplayName',
        'cardSourceFullName',
        'senderDisplayName',
        'buyerDisplayName',
        'ownerDisplayName',
        'targetDisplayName',
      ],
      const [
        'sourceUsername',
        'cardSourceUsername',
        'senderUsername',
        'buyerUsername',
        'ownerUsername',
        'targetUsername',
      ],
    );
    if (personSource != null) {
      return personSource;
    }

    final sourceType = metadata['sourceType']?.toString().trim();
    if (sourceType == null || sourceType.isEmpty) {
      return null;
    }

    return _sourceTypeLabel(sourceType);
  }

  String? _transactionCardLine(Map<String, dynamic> metadata) {
    final barcode = metadata['cardBarcode']?.toString().trim();
    final cardId = metadata['cardId']?.toString().trim();
    final usedBy = _metadataPersonLabel(
      metadata,
      const ['cardUsedByDisplayName', 'scannerDisplayName'],
      const ['cardUsedByUsername', 'scannerUsername'],
    );
    final customer = metadata['cardCustomerName']?.toString().trim();
    final usedAt = metadata['cardUsedAt']?.toString().trim();

    if ((barcode == null || barcode.isEmpty) &&
        (cardId == null || cardId.isEmpty) &&
        usedBy == null &&
        (customer == null || customer.isEmpty) &&
        (usedAt == null || usedAt.isEmpty)) {
      return null;
    }

    return <String>[
      if (barcode != null && barcode.isNotEmpty)
        _t(
          'widgets_admin_transaction_audit_card.038',
          params: {'card': barcode},
        )
      else if (cardId != null && cardId.isNotEmpty)
        _t(
          'widgets_admin_transaction_audit_card.038',
          params: {'card': cardId},
        ),
      if (usedBy != null)
        _t(
          'widgets_admin_transaction_audit_card.039',
          params: {'user': usedBy},
        ),
      if (customer != null && customer.isNotEmpty)
        _t(
          'widgets_admin_transaction_audit_card.040',
          params: {'customer': customer},
        ),
      if (usedAt != null && usedAt.isNotEmpty)
        _t(
          'widgets_admin_transaction_audit_card.041',
          params: {'time': usedAt},
        ),
    ].join(' - ');
  }

  String? _metadataPersonLabel(
    Map<String, dynamic> metadata,
    List<String> displayKeys,
    List<String> usernameKeys,
  ) {
    for (final key in displayKeys) {
      final value = metadata[key]?.toString().trim();
      if (value != null && value.isNotEmpty) {
        return value;
      }
    }
    for (final key in usernameKeys) {
      final value = metadata[key]?.toString().trim();
      if (value != null && value.isNotEmpty) {
        return value.startsWith('@') ? value : '@$value';
      }
    }
    return null;
  }

  String _sourceTypeLabel(String sourceType) {
    switch (sourceType) {
      case 'topup':
      case 'finance_topup':
        return _t('screens_transactions_screen.111');
      case 'transfer':
        return _t('screens_transactions_screen.112');
      case 'card_redeem':
      case 'redeem_card':
        return _t('screens_transactions_screen.113');
      case 'card_resell':
      case 'resell_card':
        return _t('screens_transactions_screen.114');
      case 'card_print_request':
        return _t('screens_transactions_screen.106');
      case 'admin_manual_credit':
        return _t('screens_transactions_screen.107');
      case 'admin_manual_deduction':
        return _t('screens_transactions_screen.108');
      case 'printing_debt_settlement':
        return _t('widgets_admin_transaction_audit_card.010');
      case 'prepaid_multipay_card':
        return _t('screens_transactions_screen.109');
      case 'prepaid_multipay_card_payment':
      case 'prepaid_multipay_nfc_payment':
        return _t('screens_transactions_screen.110');
      default:
        return sourceType;
    }
  }

  String _transactionTypeLabel(String type, Map<String, dynamic> metadata) {
    switch (type) {
      case 'topup':
        return _t('widgets_admin_transaction_audit_card.001');
      case 'transfer_out':
        return _t('widgets_admin_transaction_audit_card.002');
      case 'transfer_in':
        return _t('widgets_admin_transaction_audit_card.003');
      case 'redeem_card':
        return _t('widgets_admin_transaction_audit_card.004');
      case 'resell_card':
        return _t('widgets_admin_transaction_audit_card.005');
      case 'issue_cards':
        return _t('widgets_admin_transaction_audit_card.006');
      case 'withdrawal_request':
        return _t('widgets_admin_transaction_audit_card.007');
      case 'withdrawal_rejected':
        return _t('widgets_admin_transaction_audit_card.008');
      case 'withdrawal_completed':
        return _t('widgets_admin_transaction_audit_card.009');
      case 'balance_credit':
        return (metadata['sourceType']?.toString() ?? '') ==
                'printing_debt_settlement'
            ? _t('widgets_admin_transaction_audit_card.010')
            : _t('widgets_admin_transaction_audit_card.011');
      case 'app_fee_credit':
        return _t('widgets_admin_transaction_audit_card.012');
      default:
        return type.trim().isEmpty
            ? _t('widgets_admin_transaction_audit_card.013')
            : type;
    }
  }

  String? _transactionActorLine(String type, Map<String, dynamic> metadata) {
    final recipient = _metadataPersonLabel(
      metadata,
      const ['recipientDisplayName', 'recipientFullName'],
      const ['recipientUsername'],
    );
    final sender = _metadataPersonLabel(
      metadata,
      const ['senderDisplayName', 'senderFullName'],
      const ['senderUsername'],
    );
    final byUser = _metadataPersonLabel(
      metadata,
      const [
        'byDisplayName',
        'byFullName',
        'byAdminDisplayName',
        'byAdminFullName',
      ],
      const ['byUsername', 'byAdminUsername'],
    );
    final target = _metadataPersonLabel(
      metadata,
      const ['targetDisplayName', 'targetFullName'],
      const ['targetUsername'],
    );
    final sourceUser = _metadataPersonLabel(
      metadata,
      const ['sourceDisplayName', 'sourceFullName'],
      const ['sourceUsername'],
    );
    final sourceType = metadata['sourceType']?.toString().trim();
    if (recipient != null && recipient.isNotEmpty) {
      return _t(
        'widgets_admin_transaction_audit_card.015',
        params: {'username': recipient},
      );
    }
    if (sender != null && sender.isNotEmpty) {
      return _t(
        'widgets_admin_transaction_audit_card.016',
        params: {'username': sender},
      );
    }
    if (target != null && target.isNotEmpty) {
      return _t(
        'widgets_admin_transaction_audit_card.020',
        params: {'username': target},
      );
    }
    if (sourceUser != null && sourceUser.isNotEmpty) {
      return _t(
        'widgets_admin_transaction_audit_card.021',
        params: {'username': sourceUser},
      );
    }
    if (byUser != null && byUser.isNotEmpty) {
      if (type == 'issue_cards') {
        return _t(
          'widgets_admin_transaction_audit_card.018',
          params: {'username': byUser},
        );
      }
      return _t(
        'widgets_admin_transaction_audit_card.014',
        params: {'username': byUser},
      );
    }
    final customerName = metadata['customerName']?.toString().trim();
    if (customerName != null && customerName.isNotEmpty) {
      return _t(
        'widgets_admin_transaction_audit_card.017',
        params: {'name': customerName},
      );
    }
    if (sourceType != null && sourceType.isNotEmpty) {
      switch (sourceType) {
        case 'topup':
          return _t('widgets_admin_transaction_audit_card.022');
        case 'transfer':
          return _t('widgets_admin_transaction_audit_card.023');
        case 'card_redeem':
          return _t('widgets_admin_transaction_audit_card.024');
        case 'card_resell':
          return _t('widgets_admin_transaction_audit_card.025');
      }
    }
    return null;
  }

  String _transactionConfirmationText(
    String type,
    double delta,
    Map<String, dynamic> metadata,
  ) {
    if (type == 'transfer_out') {
      return _t('screens_transactions_screen.073');
    }
    if (type == 'transfer_in') {
      return _t('screens_transactions_screen.074');
    }
    if (type == 'withdrawal_request') {
      return _t('screens_transactions_screen.075');
    }
    if (type == 'withdrawal_rejected') {
      return _t('screens_transactions_screen.079');
    }
    if (type == 'withdrawal_completed') {
      return _t('screens_transactions_screen.080');
    }
    if (type == 'topup' || type == 'balance_credit') {
      if ((metadata['sourceType']?.toString() ?? '') ==
          'printing_debt_settlement') {
        return _t('screens_transactions_screen.081');
      }
      return _t('screens_transactions_screen.076');
    }
    if (type == 'issue_cards') {
      final usedDebt = (metadata['usedPrintingDebt'] as num?)?.toDouble() ?? 0;
      return usedDebt > 0
          ? _t('screens_transactions_screen.082')
          : _t('screens_transactions_screen.083');
    }
    if (type == 'redeem_card') {
      return _t('screens_transactions_screen.084');
    }
    if (type == 'resell_card') {
      return _t('screens_transactions_screen.085');
    }
    if (type == 'app_fee_credit') {
      return _t('screens_transactions_screen.086');
    }
    return delta >= 0
        ? _t('screens_transactions_screen.077')
        : _t('screens_transactions_screen.078');
  }

  String _transactionDescriptionText({
    required String type,
    required String rawDescription,
    required Map<String, dynamic> metadata,
    required double amount,
    required double fee,
  }) {
    final sanitized = rawDescription
        .replaceAll('₪', '')
        .replaceAll('شيكل', '')
        .replaceAll('ILS', '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final quantity = (metadata['quantity'] as num?)?.toInt();
    final sourceType = metadata['sourceType']?.toString().trim() ?? '';

    switch (type) {
      case 'withdrawal_request':
        final destinationTitle =
            metadata['destinationTitle']?.toString().trim() ??
            metadata['destinationTypeLabel']?.toString().trim() ??
            '';
        if (destinationTitle.isNotEmpty) {
          return _t(
            'screens_transactions_screen.087',
            params: {'destination': destinationTitle},
          );
        }
        return _t('screens_transactions_screen.088');
      case 'withdrawal_rejected':
        return _t('screens_transactions_screen.089');
      case 'withdrawal_completed':
        return _t('screens_transactions_screen.090');
      case 'issue_cards':
        if (quantity != null && quantity > 0) {
          return _t(
            'screens_transactions_screen.091',
            params: {'count': quantity.toString()},
          );
        }
        return _t('screens_transactions_screen.092');
      case 'redeem_card':
        return fee > 0
            ? _t('screens_transactions_screen.093')
            : _t('screens_transactions_screen.094');
      case 'resell_card':
        return fee > 0
            ? _t('screens_transactions_screen.095')
            : _t('screens_transactions_screen.096');
      case 'app_fee_credit':
        switch (sourceType) {
          case 'topup':
            return _t('screens_transactions_screen.097');
          case 'transfer':
            return _t('screens_transactions_screen.098');
          case 'redeem_card':
          case 'card_redeem':
            return _t('screens_transactions_screen.099');
          case 'resell_card':
          case 'card_resell':
            return _t('screens_transactions_screen.100');
        }
        return _t('screens_transactions_screen.101');
      default:
        return sanitized;
    }
  }

  IconData _transactionIcon(String type, double delta) {
    switch (type) {
      case 'transfer_out':
      case 'withdrawal_request':
      case 'resell_card':
        return Icons.north_east_rounded;
      case 'transfer_in':
      case 'topup':
      case 'balance_credit':
      case 'redeem_card':
        return Icons.south_west_rounded;
      case 'issue_cards':
        return Icons.add_card_rounded;
      default:
        return delta >= 0
            ? Icons.add_circle_rounded
            : Icons.remove_circle_rounded;
    }
  }

  Color _transactionAccentColor(String type, double delta) {
    switch (type) {
      case 'transfer_out':
      case 'withdrawal_request':
      case 'resell_card':
        return AppTheme.warning;
      case 'issue_cards':
        return AppTheme.accent;
      case 'withdrawal_rejected':
        return AppTheme.error;
      default:
        return delta >= 0 ? AppTheme.success : AppTheme.warning;
    }
  }
}

enum _TransactionAuditFilter { all, nearBranch, outsideBranches, printingDebt }

enum _TransactionDateFilter { all, today, last7Days, thisMonth }
