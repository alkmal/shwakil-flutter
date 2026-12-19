import 'package:flutter/material.dart';

import '../services/index.dart';
import '../utils/app_permissions.dart';
import '../utils/app_theme.dart';
import '../utils/currency_formatter.dart';
import '../utils/date_time_formatter.dart';
import '../widgets/app_sidebar.dart';
import '../widgets/app_top_actions.dart';
import '../widgets/admin/admin_load_error_card.dart';
import '../widgets/responsive_scaffold_container.dart';
import '../widgets/shwakel_card.dart';

class AdminPrepaidMultipayApprovalsScreen extends StatefulWidget {
  const AdminPrepaidMultipayApprovalsScreen({super.key});

  @override
  State<AdminPrepaidMultipayApprovalsScreen> createState() =>
      _AdminPrepaidMultipayApprovalsScreenState();
}

class _AdminPrepaidMultipayApprovalsScreenState
    extends State<AdminPrepaidMultipayApprovalsScreen> {
  final ApiService _api = ApiService();
  final AuthService _auth = AuthService();
  final TextEditingController _searchController = TextEditingController();

  Map<String, dynamic>? _user;
  List<Map<String, dynamic>> _cards = const [];
  bool _isLoading = true;
  bool _showFilters = false;
  String? _loadError;
  String? _actingCardId;
  String _statusFilter = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loadError = null;
      _isLoading = _user == null;
    });
    try {
      final user = await _auth.currentUser();
      final payload = await _api.getAdminPendingPrepaidMultipayApprovals(
        status: _statusFilter,
        search: _searchController.text,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _user = user;
        _loadError = null;
        _cards = (payload['cards'] as List? ?? const [])
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _loadError = ErrorMessageService.sanitize(error));
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openRoute(String routeName) {
    final currentRoute = ModalRoute.of(context)?.settings.name;
    if (currentRoute == routeName) {
      return;
    }
    Navigator.pushNamed(context, routeName);
  }

  bool _lockCardAction(Map<String, dynamic> card) {
    if (_actingCardId != null) {
      return false;
    }
    final id = card['id']?.toString() ?? '';
    if (id.isEmpty) {
      return false;
    }
    setState(() => _actingCardId = id);
    return true;
  }

  Future<void> _reviewCard(Map<String, dynamic> card, String action) async {
    if (!_lockCardAction(card)) return;
    final l = context.loc;
    final noteController = TextEditingController();
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(action == 'approve' ? 'اعتماد البطاقة' : 'رفض البطاقة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                card['label']?.toString() ?? 'بطاقة دفع مسبق',
                style: AppTheme.bodyBold,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: noteController,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: l.text(
                    'ملاحظة للإدارة أو المستخدم',
                    'Note for admin or user',
                  ),
                  hintText: l.text('اختيارية', 'Optional'),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l.text('إلغاء', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(
                action == 'approve'
                    ? l.text('اعتماد', 'Approve')
                    : l.text('رفض', 'Reject'),
              ),
            ),
          ],
        ),
      );

      if (confirmed != true) {
        return;
      }
      if (!mounted) {
        return;
      }

      final security = await TransferSecurityService.confirmTransfer(
        context,
        allowOtpFallback: true,
      );
      if (!mounted || !security.isVerified) {
        return;
      }

      await _api.reviewAdminPrepaidMultipayApproval(
        cardId: card['id']?.toString() ?? '',
        action: action,
        note: noteController.text,
        otpCode: security.otpCode,
        securityPin: security.securityPin,
        localAuthMethod: security.method,
      );
      await _load();
      if (!mounted) {
        return;
      }
      await AppAlertService.showSuccess(
        context,
        title: action == 'approve' ? 'تم اعتماد البطاقة' : 'تم رفض البطاقة',
        message: action == 'approve'
            ? 'أصبحت البطاقة جاهزة للاستخدام.'
            : 'تم رفض البطاقة وإرجاع الرصيد إلى صاحبها.',
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      await AppAlertService.showError(
        context,
        title: l.text('تعذر تنفيذ المراجعة', 'Review failed'),
        message: ErrorMessageService.sanitize(error),
      );
    } finally {
      noteController.dispose();
      if (mounted) {
        setState(() => _actingCardId = null);
      }
    }
  }

  Future<void> _setCardStatus(Map<String, dynamic> card, String action) async {
    if (!_lockCardAction(card)) return;
    final security = await TransferSecurityService.confirmTransfer(
      context,
      allowOtpFallback: true,
    );
    if (!mounted || !security.isVerified) {
      if (mounted) setState(() => _actingCardId = null);
      return;
    }

    await _runAdminAction(
      card,
      title: action == 'freeze' ? 'تجميد البطاقة' : 'تفعيل البطاقة',
      action: () => _api.updateAdminPrepaidMultipayCardStatus(
        cardId: card['id']?.toString() ?? '',
        action: action,
        otpCode: security.otpCode,
        securityPin: security.securityPin,
        localAuthMethod: security.method,
      ),
    );
  }

  Future<void> _adjustBalance(Map<String, dynamic> card) async {
    if (!_lockCardAction(card)) return;
    final l = context.loc;
    final amountController = TextEditingController();
    final noteController = TextEditingController();
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(l.text('تعديل رصيد البطاقة', 'Edit card balance')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amountController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: InputDecoration(
                  labelText: l.text('المبلغ', 'Amount'),
                  hintText: l.text(
                    'اكتب موجبًا للشحن أو سالبًا للخصم',
                    'Positive to add, negative to deduct',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: noteController,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: l.text('ملاحظة', 'Note'),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l.text('إلغاء', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l.text('حفظ', 'Save')),
            ),
          ],
        ),
      );
      if (confirmed != true) {
        return;
      }
      if (!mounted) {
        return;
      }
      final amount = double.tryParse(amountController.text.trim()) ?? 0;
      if (amount.abs() < 0.01) {
        await AppAlertService.showError(
          context,
          title: l.text('قيمة غير صالحة', 'Invalid amount'),
          message: l.text(
            'أدخل قيمة موجبة للإضافة أو سالبة للخصم.',
            'Enter a positive value to credit or a negative value to debit.',
          ),
        );
        return;
      }
      final security = await TransferSecurityService.confirmTransfer(
        context,
        allowOtpFallback: true,
      );
      if (!mounted || !security.isVerified) {
        return;
      }
      await _runAdminAction(
        card,
        title: l.text('تعديل رصيد البطاقة', 'Edit card balance'),
        action: () => _api.adjustAdminPrepaidMultipayCardBalance(
          cardId: card['id']?.toString() ?? '',
          amount: amount,
          note: noteController.text,
          otpCode: security.otpCode,
          securityPin: security.securityPin,
          localAuthMethod: security.method,
        ),
      );
    } finally {
      amountController.dispose();
      noteController.dispose();
    }
  }

  Future<void> _cancelCard(Map<String, dynamic> card) async {
    if (!_lockCardAction(card)) return;
    final l = context.loc;
    final noteController = TextEditingController();
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(l.text('إلغاء البطاقة', 'Cancel card')),
          content: TextField(
            controller: noteController,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: l.text('سبب الإلغاء', 'Cancellation reason'),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l.text('رجوع', 'Back')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l.text('تأكيد الإلغاء', 'Confirm cancellation')),
            ),
          ],
        ),
      );
      if (confirmed != true) {
        return;
      }
      if (!mounted) {
        return;
      }
      final security = await TransferSecurityService.confirmTransfer(
        context,
        allowOtpFallback: true,
      );
      if (!mounted || !security.isVerified) {
        return;
      }
      await _runAdminAction(
        card,
        title: l.text('إلغاء البطاقة', 'Cancel card'),
        action: () => _api.cancelAdminPrepaidMultipayCard(
          cardId: card['id']?.toString() ?? '',
          note: noteController.text,
          otpCode: security.otpCode,
          securityPin: security.securityPin,
          localAuthMethod: security.method,
        ),
      );
    } finally {
      noteController.dispose();
    }
  }

  Future<void> _configureNotifications(Map<String, dynamic> card) async {
    if (!_lockCardAction(card)) return;
    final l = context.loc;
    final current = Map<String, dynamic>.from(
      card['notifications'] as Map? ?? const {},
    );
    final phoneController = TextEditingController(
      text: current['phone']?.toString() ?? '',
    );
    var enabled = current['enabled'] == true;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(
              l.text('إشعارات حركات البطاقة', 'Card transaction alerts'),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: enabled,
                  title: Text(l.text('تفعيل الإشعارات', 'Enable alerts')),
                  subtitle: Text(
                    l.text(
                      'أول 10 إشعارات شهريًا مجانية، ثم 0.20 شيكل للإشعار.',
                      'First 10 alerts each month are free, then 0.20 ILS per alert.',
                    ),
                  ),
                  onChanged: (value) => setDialogState(() => enabled = value),
                ),
                TextField(
                  controller: phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: l.text(
                      'رقم الهاتف المرتبط',
                      'Linked phone number',
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l.text(
                    'الحركات الأقل من 5 شيكل تُجمع حتى يتجاوز مجموعها 5 شيكل.',
                    'Transactions below 5 ILS are grouped until their total exceeds 5 ILS.',
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(l.text('إلغاء', 'Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(l.text('حفظ', 'Save')),
              ),
            ],
          ),
        ),
      );
      if (confirmed != true || !mounted) return;
      final security = await TransferSecurityService.confirmTransfer(
        context,
        allowOtpFallback: true,
      );
      if (!mounted || !security.isVerified) return;
      await _api.updateAdminPrepaidCardNotifications(
        cardId: card['id']?.toString() ?? '',
        enabled: enabled,
        phone: phoneController.text,
        otpCode: security.otpCode,
        securityPin: security.securityPin,
        localAuthMethod: security.method,
      );
      await _load();
      if (mounted) {
        await AppAlertService.showSuccess(
          context,
          title: l.text('تم الحفظ', 'Saved'),
          message: l.text(
            'تم تحديث إعدادات إشعارات البطاقة.',
            'Card alert settings updated.',
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        await AppAlertService.showError(
          context,
          title: l.text('تعذر الحفظ', 'Save failed'),
          message: ErrorMessageService.sanitize(error),
        );
      }
    } finally {
      phoneController.dispose();
      if (mounted) setState(() => _actingCardId = null);
    }
  }

  Future<void> _runAdminAction(
    Map<String, dynamic> card, {
    required String title,
    required Future<Map<String, dynamic>> Function() action,
  }) async {
    final l = context.loc;
    try {
      setState(() => _actingCardId = card['id']?.toString());
      await action();
      await _load();
      if (!mounted) {
        return;
      }
      await AppAlertService.showSuccess(
        context,
        title: l.text('تم التنفيذ', 'Done'),
        message: title,
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      await AppAlertService.showError(
        context,
        title: l.text('تعذر التنفيذ', 'Operation failed'),
        message: ErrorMessageService.sanitize(error),
      );
    } finally {
      if (mounted) {
        setState(() => _actingCardId = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.loc;
    final permissions = AppPermissions.fromUser(_user);
    final canManage = permissions.canManagePrepaidMultipayApprovals;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(l.text('بطاقات مسبقة', 'Prepaid cards')),
        actions: [
          if (permissions.canUsePrepaidMultipayCards)
            IconButton(
              onPressed: () => _openRoute('/prepaid-multipay-cards'),
              tooltip: l.text('إضافة بطاقة', 'Add card'),
              icon: const Icon(Icons.add_card_rounded),
            ),
          IconButton(
            onPressed: () => setState(() => _showFilters = !_showFilters),
            icon: Icon(
              _showFilters ? Icons.filter_list_off_rounded : Icons.tune_rounded,
              color: _statusFilter != 'all' || _searchController.text.isNotEmpty
                  ? AppTheme.primary
                  : null,
            ),
            tooltip: l.text('الفلاتر', 'Filters'),
          ),
          IconButton(
            onPressed: _isLoading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: l.text('تحديث', 'Refresh'),
          ),
          const AppNotificationAction(),
          const QuickLogoutAction(),
        ],
      ),
      drawer: AppSidebar.drawerFor(context),
      body: RefreshIndicator(
        onRefresh: _load,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ResponsiveScaffoldContainer(
            padding: const EdgeInsets.all(AppTheme.spacingLg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_isLoading)
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_loadError != null && _user == null)
                  AdminLoadErrorCard(message: _loadError!, onRetry: _load)
                else if (!canManage)
                  ShwakelCard(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      'لا تملك صلاحية مراجعة بطاقات الدفع المسبق.',
                      style: AppTheme.bodyAction,
                    ),
                  )
                else ...[
                  if (_loadError != null) ...[
                    AdminLoadErrorCard(message: _loadError!, onRetry: _load),
                    const SizedBox(height: 12),
                  ],
                  if (_showFilters) ...[
                    _buildFilters(),
                    const SizedBox(height: 12),
                  ],
                  if (_cards.isEmpty)
                    ShwakelCard(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        'لا توجد بطاقات ضمن هذا الفلتر.',
                        style: AppTheme.bodyAction,
                      ),
                    )
                  else
                    LayoutBuilder(
                      builder: (context, constraints) =>
                          constraints.maxWidth >= 1100
                          ? _buildApprovalTable()
                          : ListView.separated(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: _cards.length,
                              separatorBuilder: (context, index) =>
                                  const SizedBox(height: 12),
                              itemBuilder: (context, index) =>
                                  _buildApprovalCard(_cards[index]),
                            ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFilters() {
    final l = context.loc;
    return ShwakelCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _statusFilter,
            decoration: InputDecoration(labelText: l.text('الحالة', 'Status')),
            items: [
              DropdownMenuItem(
                value: 'all',
                child: Text(l.text('كل البطاقات', 'All cards')),
              ),
              DropdownMenuItem(
                value: 'pending_approval',
                child: Text(l.text('معلقة', 'Pending')),
              ),
              DropdownMenuItem(
                value: 'active',
                child: Text(l.text('نشطة', 'Active')),
              ),
              DropdownMenuItem(
                value: 'frozen',
                child: Text(l.text('مجمدة', 'Frozen')),
              ),
              DropdownMenuItem(
                value: 'spent',
                child: Text(l.text('مستهلكة', 'Spent')),
              ),
              DropdownMenuItem(
                value: 'cancelled',
                child: Text(l.text('ملغاة', 'Cancelled')),
              ),
              DropdownMenuItem(
                value: 'rejected',
                child: Text(l.text('مرفوضة', 'Rejected')),
              ),
            ],
            onChanged: (value) {
              setState(() => _statusFilter = value ?? 'all');
              _load();
            },
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _searchController,
            onSubmitted: (_) => _load(),
            decoration: InputDecoration(
              labelText: l.text('بحث', 'Search'),
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: IconButton(
                onPressed: _load,
                icon: const Icon(Icons.arrow_forward_rounded),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _info(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.surfaceVariant,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTheme.caption),
          const SizedBox(height: 4),
          Text(value, style: AppTheme.bodyBold),
        ],
      ),
    );
  }

  Widget _buildApprovalTable() {
    final l = context.loc;
    return ShwakelCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columnSpacing: 24,
          headingRowHeight: 48,
          dataRowMinHeight: 58,
          dataRowMaxHeight: 76,
          headingTextStyle: AppTheme.bodyBold,
          dataTextStyle: AppTheme.bodyAction,
          columns: [
            DataColumn(label: Text(l.text('بطاقة', 'Card'))),
            DataColumn(label: Text(l.text('المالك', 'Owner'))),
            DataColumn(label: Text(l.text('الرصيد', 'Balance'))),
            DataColumn(label: Text(l.text('الحالة', 'Status'))),
            DataColumn(label: Text(l.text('تاريخ الانتهاء', 'Expires'))),
            DataColumn(label: Text(l.text('الإجراءات', 'Actions'))),
          ],
          rows: _cards.map((card) {
            final ownerName = card['ownerFullName']?.toString().trim() ?? '';
            final ownerUsername =
                card['ownerUsername']?.toString().trim() ?? '';
            final status = card['status']?.toString() ?? '';
            return DataRow(
              cells: [
                DataCell(
                  SizedBox(
                    width: 190,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          card['label']?.toString() ??
                              l.text('بطاقة دفع مسبق', 'Prepaid card'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.bodyBold,
                        ),
                        Text(
                          card['cardNumber']?.toString() ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.caption.copyWith(
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                DataCell(
                  SizedBox(
                    width: 160,
                    child: Text(
                      [
                        ownerName,
                        if (ownerUsername.isNotEmpty) '@$ownerUsername',
                      ].where((part) => part.isNotEmpty).join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                DataCell(
                  Text(
                    CurrencyFormatter.ils(
                      (card['balance'] as num?)?.toDouble() ?? 0,
                    ),
                  ),
                ),
                DataCell(Text(_statusLabel(status))),
                DataCell(Text(card['expiryLabel']?.toString() ?? '-')),
                DataCell(_buildApprovalTableActions(card, status)),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildApprovalTableActions(Map<String, dynamic> card, String status) {
    final acting = _actingCardId == card['id']?.toString();
    Widget action({
      required String tooltip,
      required IconData icon,
      required VoidCallback onPressed,
      Color? color,
    }) => IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      onPressed: acting ? null : onPressed,
      icon: Icon(icon, color: color),
    );

    return Wrap(
      spacing: 2,
      children: [
        if (status == 'pending_approval') ...[
          action(
            tooltip: 'اعتماد',
            icon: Icons.check_circle_outline_rounded,
            color: AppTheme.success,
            onPressed: () => _reviewCard(card, 'approve'),
          ),
          action(
            tooltip: 'رفض',
            icon: Icons.cancel_outlined,
            color: AppTheme.error,
            onPressed: () => _reviewCard(card, 'reject'),
          ),
        ],
        if (status == 'active')
          action(
            tooltip: 'تجميد',
            icon: Icons.pause_circle_outline_rounded,
            onPressed: () => _setCardStatus(card, 'freeze'),
          ),
        if (status == 'frozen')
          action(
            tooltip: 'تفعيل',
            icon: Icons.play_circle_outline_rounded,
            onPressed: () => _setCardStatus(card, 'activate'),
          ),
        if (['pending_approval', 'active', 'frozen'].contains(status))
          action(
            tooltip: 'إلغاء',
            icon: Icons.block_rounded,
            color: AppTheme.error,
            onPressed: () => _cancelCard(card),
          ),
        action(
          tooltip: 'تعديل الرصيد',
          icon: Icons.account_balance_wallet_outlined,
          onPressed: () => _adjustBalance(card),
        ),
        action(
          tooltip: 'إشعارات البطاقة',
          icon: Icons.notifications_active_outlined,
          onPressed: () => _configureNotifications(card),
        ),
      ],
    );
  }

  Widget _buildApprovalCard(Map<String, dynamic> card) {
    final l = context.loc;
    final acting = _actingCardId == card['id']?.toString();
    final ownerName = card['ownerFullName']?.toString().trim();
    final ownerUsername = card['ownerUsername']?.toString().trim() ?? '';

    return ShwakelCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      card['label']?.toString() ?? 'بطاقة دفع مسبق',
                      style: AppTheme.bodyBold,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      card['cardNumber']?.toString() ?? '',
                      style: AppTheme.caption,
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  _statusLabel(card['status']?.toString() ?? ''),
                  style: AppTheme.caption.copyWith(color: AppTheme.warning),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              _info(
                'المالك',
                ownerName?.isNotEmpty == true ? ownerName! : ownerUsername,
              ),
              _info('المستخدم', ownerUsername.isNotEmpty ? ownerUsername : '-'),
              _info(
                'الرصيد',
                CurrencyFormatter.ils(
                  (card['balance'] as num?)?.toDouble() ?? 0,
                ),
              ),
              _info('الانتهاء', card['expiryLabel']?.toString() ?? '-'),
              _info(
                l.text('أنشئت', 'Created'),
                DisplayDateTimeFormatter.format(card['createdAt']),
              ),
            ],
          ),
          if ((card['approvalNote']?.toString().trim() ?? '').isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              card['approvalNote']?.toString() ?? '',
              style: AppTheme.bodyAction,
            ),
          ],
          const SizedBox(height: 8),
          Builder(
            builder: (context) {
              final alerts = Map<String, dynamic>.from(
                card['notifications'] as Map? ?? const {},
              );
              return Row(
                children: [
                  Icon(
                    alerts['enabled'] == true
                        ? Icons.notifications_active_rounded
                        : Icons.notifications_off_rounded,
                    size: 18,
                    color: alerts['enabled'] == true
                        ? AppTheme.success
                        : Theme.of(context).colorScheme.outline,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      alerts['enabled'] == true
                          ? 'إشعارات مفعلة · مجاني متبقٍ: ${alerts['freeRemainingThisMonth'] ?? 0}'
                          : 'إشعارات الحركات متوقفة',
                    ),
                  ),
                  TextButton(
                    onPressed: acting
                        ? null
                        : () => _configureNotifications(card),
                    child: const Text('الإشعارات'),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if ((card['status']?.toString() ?? '') == 'pending_approval') ...[
                FilledButton.icon(
                  onPressed: acting ? null : () => _reviewCard(card, 'approve'),
                  icon: acting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check_circle_rounded),
                  label: Text(l.text('اعتماد', 'Approve')),
                ),
                OutlinedButton.icon(
                  onPressed: acting ? null : () => _reviewCard(card, 'reject'),
                  icon: const Icon(Icons.cancel_rounded),
                  label: Text(l.text('رفض', 'Reject')),
                ),
              ],
              if ((card['status']?.toString() ?? '') == 'active')
                OutlinedButton.icon(
                  onPressed: acting
                      ? null
                      : () => _setCardStatus(card, 'freeze'),
                  icon: const Icon(Icons.pause_circle_rounded),
                  label: Text(l.text('تجميد', 'Freeze')),
                ),
              if ((card['status']?.toString() ?? '') == 'frozen')
                FilledButton.icon(
                  onPressed: acting
                      ? null
                      : () => _setCardStatus(card, 'activate'),
                  icon: const Icon(Icons.play_circle_rounded),
                  label: Text(l.text('تفعيل', 'Activate')),
                ),
              OutlinedButton.icon(
                onPressed: acting ? null : () => _adjustBalance(card),
                icon: const Icon(Icons.account_balance_wallet_rounded),
                label: Text(l.text('شحن/خصم', 'Credit/Debit')),
              ),
              if ([
                'pending_approval',
                'active',
                'frozen',
              ].contains(card['status']?.toString() ?? ''))
                OutlinedButton.icon(
                  onPressed: acting ? null : () => _cancelCard(card),
                  icon: const Icon(Icons.block_rounded),
                  label: Text(l.text('إلغاء', 'Cancel')),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'pending_approval':
        return 'بانتظار الموافقة';
      case 'active':
        return 'نشطة';
      case 'frozen':
        return 'مجمدة';
      case 'spent':
        return 'مستهلكة';
      case 'cancelled':
        return 'ملغاة';
      case 'rejected':
        return 'مرفوضة';
      case 'expired':
        return 'منتهية';
      default:
        return status.isEmpty ? '-' : status;
    }
  }
}
