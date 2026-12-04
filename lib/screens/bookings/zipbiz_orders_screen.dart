import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../common/constants.dart';
import '../../common/tools.dart';
import '../../core/api/zipbiz_api_service.dart';
import '../../core/theme/zipbiz_colors.dart';
import '../../core/theme/zipbiz_typography.dart';
import '../../models/user_model.dart';
import '../../routes/flux_navigate.dart';
import '../../services/service_config.dart';
import '../../widgets/common/zipbiz_button.dart';
import '../../widgets/common/zipbiz_card.dart';
import '../../widgets/common/zipbiz_header.dart';

class ZipBizOrdersScreen extends StatefulWidget {
  const ZipBizOrdersScreen({super.key});

  @override
  State<ZipBizOrdersScreen> createState() => _ZipBizOrdersScreenState();
}

class _ZipBizOrdersScreenState extends State<ZipBizOrdersScreen> {
  bool _isLoading = false;
  List<Map<String, dynamic>> _orders = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadOrders());
  }

  Future<void> _loadOrders() async {
    final user = Provider.of<UserModel>(context, listen: false).user;
    if (user == null) return;
    setState(() => _isLoading = true);
    try {
      final list = await ZipBizApiService().getCustomerOrders(user: user);
      if (mounted) {
        setState(() {
          _orders = list;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _downloadInvoice(Map<String, dynamic> order) {
    final user = Provider.of<UserModel>(context, listen: false).user;
    final bookingId = order['booking_id'] ?? order['id'];
    final rawUrl = (order['invoice_url'] ?? '').toString();
    final base = ServerConfig().url.replaceAll(RegExp(r'/$'), '');
    final baseUrl = rawUrl.isNotEmpty ? rawUrl : '$base/api/v1/bookings/$bookingId/invoice';
    final sep = baseUrl.contains('?') ? '&' : '?';
    final fullUrl = (user?.cookie?.isNotEmpty ?? false)
        ? '$baseUrl${sep}token=${Uri.encodeComponent(user!.cookie!)}'
        : baseUrl;
    Tools.launchURL(fullUrl);
  }

  void _showOrderDetailsModal(Map<String, dynamic> order) {
    final services = (order['service_items'] as List? ?? []).whereType<Map>().toList();
    final subtotal = double.tryParse((order['services_subtotal'] ?? '0').toString()) ?? 0.0;
    final vendorFee = double.tryParse((order['vendor_fee'] ?? '0').toString()) ?? 0.0;
    final platformFee = double.tryParse((order['platform_fee'] ?? '0').toString()) ?? 0.0;
    final vendorFees = (order['vendor_fees'] as List? ?? []).whereType<Map>().toList();
    final adminFees = (order['admin_fees'] as List? ?? []).whereType<Map>().toList();
    final discount = double.tryParse((order['discount_amount'] ?? '0').toString()) ?? 0.0;
    final total = double.tryParse((order['total_price'] ?? '0').toString()) ?? 0.0;
    final paid = double.tryParse((order['advance_paid'] ?? '0').toString()) ?? 0.0;
    final due = double.tryParse((order['balance_due'] ?? '0').toString()) ?? 0.0;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Order ${order['order_ref'] ?? '#${order['id']}'}', style: ZipBizTypography.headlineSmall),
                      Text((order['listing_title'] ?? 'Service Order').toString(), style: ZipBizTypography.bodySmall),
                    ],
                  ),
                  IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                ],
              ),
              const Divider(height: 20),
              if (services.isNotEmpty) ...[
                const Text('SERVICES BREAKDOWN', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.grey)),
                const SizedBox(height: 8),
                ...services.map((s) {
                  final qty = int.tryParse((s['quantity'] ?? '1').toString()) ?? 1;
                  final price = double.tryParse((s['price'] ?? '0').toString()) ?? 0.0;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(child: Text('${s['name']} x $qty', style: const TextStyle(fontSize: 13))),
                        Text('₹${(price * qty).toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      ],
                    ),
                  );
                }),
                const Divider(height: 20),
              ],
              _summaryRow('Services Subtotal', '₹${subtotal.toStringAsFixed(0)}'),
              if (vendorFees.isNotEmpty)
                ...vendorFees.map((vf) {
                  final amt = double.tryParse('${vf['price'] ?? vf['amount'] ?? 0}') ?? 0.0;
                  final name = (vf['title'] ?? vf['label'] ?? 'Partner Fee').toString();
                  return amt > 0 ? _summaryRow(name, '₹${amt.toStringAsFixed(0)}') : const SizedBox.shrink();
                })
              else if (vendorFee > 0)
                _summaryRow('Visiting Fee', '₹${vendorFee.toStringAsFixed(0)}'),
              if (adminFees.isNotEmpty)
                ...adminFees.map((af) {
                  final amt = double.tryParse('${af['amount'] ?? af['value'] ?? 0}') ?? 0.0;
                  final name = (af['label'] ?? af['title'] ?? 'Platform Fee').toString();
                  return amt > 0 ? _summaryRow(name, '₹${amt.toStringAsFixed(0)}') : const SizedBox.shrink();
                })
              else if (platformFee > 0)
                _summaryRow('Platform Fee', '₹${platformFee.toStringAsFixed(0)}'),
              if (discount > 0)
                _summaryRow(
                  'Coupon Discount ${(order['coupon_code'] ?? '').toString().isNotEmpty ? "(${order['coupon_code']})" : ""}',
                  '-₹${discount.toStringAsFixed(0)}',
                  color: Colors.green.shade700,
                ),
              const Divider(height: 16),
              _summaryRow('Order Total', '₹${total.toStringAsFixed(0)}', bold: true),
              _summaryRow('Amount Paid', '₹${paid.toStringAsFixed(0)}', color: Colors.green.shade700),
              if (due > 0) _summaryRow('Balance Due', '₹${due.toStringAsFixed(0)}', color: ZipBizColors.primaryContainer, bold: true),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: const Text('Download Invoice (PDF)', style: TextStyle(fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: ZipBizColors.primaryContainer,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _downloadInvoice(order);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _summaryRow(String label, String val, {bool bold = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(fontSize: 13, fontWeight: bold ? FontWeight.w800 : FontWeight.w500, color: color)),
          Text(val, style: TextStyle(fontSize: 13.5, fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: color)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = Provider.of<UserModel>(context).user;
    if (user == null) {
      return Scaffold(
        backgroundColor: ZipBizColors.surface,
        appBar: const ZipBizTopHeader(showBackButton: true),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.receipt_long, size: 64, color: ZipBizColors.primaryContainer),
                const SizedBox(height: 16),
                Text('Your Order Invoices', style: ZipBizTypography.headlineSmall),
                const SizedBox(height: 8),
                Text('Sign in to view your completed orders and download invoices.', textAlign: TextAlign.center, style: ZipBizTypography.bodySmall),
                const SizedBox(height: 20),
                ZipBizButton(
                  text: 'Sign In to ZipBiz',
                  onPressed: () => FluxNavigate.pushNamed(RouteList.login, context: context),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: ZipBizColors.surface,
      appBar: const ZipBizTopHeader(showBackButton: true),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('My Orders', style: ZipBizTypography.headlineMedium.copyWith(fontSize: 22)),
                const SizedBox(height: 2),
                Text('View payment breakdowns & download GST invoices', style: ZipBizTypography.bodySmall.copyWith(fontSize: 12)),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadOrders,
              color: ZipBizColors.primaryContainer,
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator(color: ZipBizColors.primaryContainer))
                  : _orders.isEmpty
                      ? ListView(
                          children: [
                            const SizedBox(height: 80),
                            Center(
                              child: Column(
                                children: [
                                  Icon(Icons.receipt_long_outlined, size: 58, color: Colors.grey.shade400),
                                  const SizedBox(height: 12),
                                  Text('No orders yet', style: ZipBizTypography.headlineSmall.copyWith(fontSize: 17)),
                                  const SizedBox(height: 4),
                                  Text('Your service orders and PDF invoices will appear here.', style: ZipBizTypography.bodySmall),
                                ],
                              ),
                            ),
                          ],
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                          itemCount: _orders.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 12),
                          itemBuilder: (_, idx) {
                            final o = _orders[idx];
                            final payStatus = (o['payment_status'] ?? 'unpaid').toString().toLowerCase();
                            final isPaid = payStatus == 'paid';
                            final total = double.tryParse((o['total_price'] ?? '0').toString()) ?? 0.0;
                            final statusLabel = (o['status'] ?? o['booking_status'] ?? 'pending').toString().toUpperCase();

                            return ZipBizCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        (o['order_ref'] ?? '#${o['id']}').toString(),
                                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: ZipBizColors.primaryContainer),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: isPaid ? Colors.green.shade50 : Colors.orange.shade50,
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          '$statusLabel • ${payStatus.toUpperCase()}',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: isPaid ? Colors.green.shade800 : Colors.orange.shade800,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text((o['listing_title'] ?? 'Service Order').toString(), style: ZipBizTypography.labelLarge.copyWith(fontSize: 15)),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${o['booking_date'] ?? ''} ${o['time_slot'] != null ? "• ${o['time_slot']}" : ""}',
                                    style: ZipBizTypography.bodySmall.copyWith(fontSize: 12),
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text('Total: ₹${total.toStringAsFixed(0)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: ZipBizColors.primary)),
                                      Row(
                                        children: [
                                          OutlinedButton(
                                            onPressed: () => _showOrderDetailsModal(o),
                                            style: OutlinedButton.styleFrom(
                                              minimumSize: Size.zero,
                                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                              alignment: Alignment.center,
                                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                            ),
                                            child: const Center(
                                              child: Text(
                                                'Details',
                                                textAlign: TextAlign.center,
                                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, height: 1.1),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Material(
                                            color: ZipBizColors.primaryContainer,
                                            borderRadius: BorderRadius.circular(8),
                                            child: InkWell(
                                              onTap: () => _downloadInvoice(o),
                                              borderRadius: BorderRadius.circular(8),
                                              child: const Padding(
                                                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                                child: Center(
                                                  child: Text(
                                                    'Invoice',
                                                    textAlign: TextAlign.center,
                                                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Colors.white, height: 1.1),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ),
        ],
      ),
    );
  }
}
