import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import '../../common/constants.dart';
import '../../common/tools.dart';
import '../../core/api/zipbiz_api_service.dart';
import '../../core/payment/zipbiz_razorpay_web.dart';
import '../../core/theme/zipbiz_colors.dart';
import '../../core/theme/zipbiz_typography.dart';
import '../../models/entities/listing_booking.dart';
import '../../models/user_model.dart';
import '../../routes/flux_navigate.dart';
import '../../services/index.dart';
import '../../services/service_config.dart';
import '../../widgets/common/zipbiz_badge.dart';
import '../../widgets/common/zipbiz_button.dart';
import '../../widgets/common/zipbiz_card.dart';
import '../../widgets/common/zipbiz_header.dart';

class ZipBizBookingsDashboardScreen extends StatefulWidget {
  static final ValueNotifier<int> refreshNotifier = ValueNotifier<int>(0);

  const ZipBizBookingsDashboardScreen({super.key});

  @override
  State<ZipBizBookingsDashboardScreen> createState() =>
      _ZipBizBookingsDashboardScreenState();
}

class _ZipBizBookingsDashboardScreenState
    extends State<ZipBizBookingsDashboardScreen> {
  String _activeTab = 'upcoming'; // 'upcoming', 'completed', 'cancelled'
  bool _isLoading = false;
  bool _hasLoadedOnce = false;
  String? _loadError;
  List<ListingBooking> _allBookings = [];
  final RefreshController _refreshController = RefreshController();
  String? _lastUserId;

  @override
  void initState() {
    super.initState();
    ZipBizBookingsDashboardScreen.refreshNotifier.addListener(_handleRefreshSignal);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final user = Provider.of<UserModel>(context, listen: false).user;
        _lastUserId = user?.id;
        _loadBookings();
      }
    });
  }

  void _handleRefreshSignal() {
    if (!mounted) return;
    _loadBookings();
  }

  @override
  void dispose() {
    ZipBizBookingsDashboardScreen.refreshNotifier.removeListener(_handleRefreshSignal);
    _refreshController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final user = Provider.of<UserModel>(context).user;
    if (user != null && user.id != _lastUserId) {
      _lastUserId = user.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadBookings();
      });
    }
  }

  String _formatBookingId(ListingBooking booking) {
    final oId = (booking.orderId ?? '').trim();
    if (oId.isNotEmpty && oId != '0') return '#$oId';
    final bId = (booking.id ?? '').trim();
    if (bId.isNotEmpty && bId != '0') return '#$bId';
    return '';
  }

  Future<void> _loadBookings() async {
    final user = Provider.of<UserModel>(context, listen: false).user;
    if (user == null) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _hasLoadedOnce = true;
          _loadError = null;
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }
    try {
      final list2Raw = await ZipBizApiService().getCustomerBookings(user: user, status: 'all');
      final parsed = <ListingBooking>[];
      for (final item in list2Raw) {
        if (item is Map) {
          parsed.add(ListingBooking.fromJson(item));
        }
      }

      if (mounted) {
        setState(() {
          _allBookings = parsed;
          _isLoading = false;
          _hasLoadedOnce = true;
          _loadError = null;
        });
        _refreshController.refreshCompleted();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _hasLoadedOnce = true;
          _loadError = e.toString().replaceFirst('Exception: ', '');
        });
        _refreshController.refreshFailed();
      }
    }
  }

  List<ListingBooking> get _filteredBookings {
    return _allBookings.where((b) {
      final status = (b.status ?? '').toLowerCase();
      if (_activeTab == 'upcoming') {
        return status.contains('confirm') ||
            status.contains('wait') ||
            status.contains('pend') ||
            status.contains('progress') ||
            status.contains('paid') ||
            status.contains('schedule') ||
            status.isEmpty;
      }
      if (_activeTab == 'completed') {
        return status.contains('complete') || status.contains('finish');
      }
      if (_activeTab == 'cancelled') {
        return status.contains('cancel') || status.contains('reject');
      }
      return true;
    }).toList();
  }

  int _countFor(String tab) {
    return _allBookings.where((b) {
      final status = (b.status ?? '').toLowerCase();
      if (tab == 'upcoming') {
        return status.contains('confirm') ||
            status.contains('wait') ||
            status.contains('pend') ||
            status.contains('progress') ||
            status.contains('paid') ||
            status.contains('schedule') ||
            status.isEmpty;
      }
      if (tab == 'completed') {
        return status.contains('complete') || status.contains('finish');
      }
      if (tab == 'cancelled') {
        return status.contains('cancel') || status.contains('reject');
      }
      return false;
    }).length;
  }

  @override
  Widget build(BuildContext context) {
    final user = Provider.of<UserModel>(context).user;
    final canPop = Navigator.of(context).canPop();

    if (user == null) {
      return Scaffold(
        backgroundColor: ZipBizColors.surface,
        appBar: ZipBizTopHeader(showBackButton: canPop),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.calendar_month, size: 64, color: ZipBizColors.primaryContainer),
                const SizedBox(height: 16),
                Text('Track Your Bookings', style: ZipBizTypography.headlineSmall),
                const SizedBox(height: 8),
                Text(
                  'Please sign in to view your scheduled services, track live technicians, and download receipts.',
                  textAlign: TextAlign.center,
                  style: ZipBizTypography.bodySmall,
                ),
                const SizedBox(height: 24),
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

    final bookings = _filteredBookings;

    return Scaffold(
      backgroundColor: ZipBizColors.surface,
      appBar: ZipBizTopHeader(showBackButton: canPop),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Sub-Header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('My Bookings', style: ZipBizTypography.headlineMedium.copyWith(fontSize: 22)),
                    const SizedBox(height: 2),
                    Text('Track services, manage appointments & review pros', style: ZipBizTypography.bodySmall.copyWith(fontSize: 12)),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.filter_list, color: ZipBizColors.onSurface),
                  onPressed: () {},
                ),
              ],
            ),
          ),

          // Segmented Filter Bar
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: ZipBizColors.surfaceContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                _buildSegmentButton('Upcoming', 'upcoming', _countFor('upcoming')),
                _buildSegmentButton('Completed', 'completed', _countFor('completed')),
                _buildSegmentButton('Cancelled', 'cancelled', _countFor('cancelled')),
              ],
            ),
          ),

          // Bookings List
          Expanded(
            child: SmartRefresher(
              controller: _refreshController,
              onRefresh: _loadBookings,
              child: (_isLoading && !_hasLoadedOnce)
                  ? const Center(child: CircularProgressIndicator(color: ZipBizColors.primaryContainer))
                  : (_loadError != null && _allBookings.isEmpty)
                      ? _buildErrorState()
                      : (bookings.isEmpty)
                          ? _buildEmptyState()
                          : ListView.builder(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                              itemCount: bookings.length,
                              itemBuilder: (context, idx) => _buildBookingCard(bookings[idx]),
                            ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentButton(String label, String key, int count) {
    final isSelected = (_activeTab == key);
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _activeTab = key),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? ZipBizColors.primaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            boxShadow: isSelected
                ? [BoxShadow(color: ZipBizColors.primaryContainer.withOpacity(0.3), blurRadius: 4, offset: const Offset(0, 2))]
                : null,
          ),
          alignment: Alignment.center,
          child: Text(
            '$label ($count)',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
              color: isSelected ? Colors.white : ZipBizColors.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBookingCard(ListingBooking booking) {
    final status = (booking.status ?? 'waiting').toUpperCase();
    final isConfirmed = status.contains('CONFIRM') || status.contains('PAID') || status.contains('APPROV');
    final isWaiting = status.contains('WAIT') || status.contains('PEND');
    final isInProgress = status.contains('PROGRESS');
    final isCompleted = status.contains('COMPLET');
    final isCancelled = status.contains('CANCEL') || status.contains('REJECT');

    String statusLabel = 'Pending Approval';
    Color statusColor = const Color(0xFFF59E0B);
    Color statusBg = const Color(0xFFFEF3C7);
    IconData statusIcon = Icons.hourglass_top_rounded;

    if (isConfirmed) {
      statusLabel = 'Confirmed';
      statusColor = const Color(0xFF10B981);
      statusBg = const Color(0xFFD1FAE5);
      statusIcon = Icons.check_circle_rounded;
    } else if (isInProgress) {
      statusLabel = 'In Progress';
      statusColor = const Color(0xFF3B82F6);
      statusBg = const Color(0xFFDBEAFE);
      statusIcon = Icons.timelapse_rounded;
    } else if (isCompleted) {
      statusLabel = 'Completed';
      statusColor = const Color(0xFF10B981);
      statusBg = const Color(0xFFD1FAE5);
      statusIcon = Icons.task_alt_rounded;
    } else if (isCancelled) {
      statusLabel = 'Cancelled';
      statusColor = const Color(0xFFEF4444);
      statusBg = const Color(0xFFFEE2E2);
      statusIcon = Icons.cancel_rounded;
    }

    return InkWell(
      onTap: () => _showBookingDetailsDialog(booking),
      borderRadius: BorderRadius.circular(12),
      child: ZipBizCard(
        margin: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Row: Status badge & Booking ID
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        statusIcon,
                        size: 13,
                        color: statusColor,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        statusLabel,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: statusColor,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(_formatBookingId(booking), style: ZipBizTypography.labelSmall.copyWith(letterSpacing: 1.1)),
              ],
            ),
            const SizedBox(height: 10),

            // Service Info
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    width: 56,
                    height: 56,
                    color: ZipBizColors.surfaceContainer,
                    child: (booking.featuredImage != null && booking.featuredImage!.isNotEmpty)
                        ? Image.network(booking.featuredImage!, fit: BoxFit.cover)
                        : const Icon(Icons.handyman, color: ZipBizColors.primaryContainer),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(booking.title ?? 'Service Booking', style: ZipBizTypography.labelLarge.copyWith(fontSize: 15)),
                      if (booking.isVendorConfirmed && (booking.vendorName ?? '').isNotEmpty)
                        Text('Partner: ${booking.vendorName}', style: ZipBizTypography.bodySmall.copyWith(fontSize: 11.5, color: Colors.grey.shade700))
                      else if (isWaiting)
                        Text('Partner details unlock after confirmation', style: ZipBizTypography.bodySmall.copyWith(fontSize: 11, color: Colors.grey.shade500, fontStyle: FontStyle.italic)),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Text('₹${booking.totalPrice > 0 ? booking.totalPrice.toStringAsFixed(0) : (booking.price ?? '0')}', style: ZipBizTypography.headlineSmall.copyWith(fontSize: 16, color: ZipBizColors.primary, fontWeight: FontWeight.bold)),
                          const SizedBox(width: 8),
                          Builder(
                            builder: (context) {
                              final paySt = (booking.orderStatus ?? '').toLowerCase();
                              final isPaid = paySt == 'paid' || booking.balanceDue <= 0 && booking.advancePaid > 0;
                              final isPartial = paySt == 'partially_paid' || (booking.advancePaid > 0 && booking.balanceDue > 0);
                              final paymentText = isPaid
                                  ? 'Paid'
                                  : (isPartial ? 'Due ₹${booking.balanceDue.toStringAsFixed(0)}' : 'Unpaid');
                              final paymentColor = isPaid ? ZipBizColors.statusOpen : const Color(0xFFF59E0B);
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: paymentColor.withOpacity(0.12),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  paymentText,
                                  style: TextStyle(fontSize: 10, color: paymentColor, fontWeight: FontWeight.bold),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 20),

            // Schedule Date & Location
            Row(
              children: [
                const Icon(Icons.calendar_today, size: 14, color: Colors.grey),
                const SizedBox(width: 6),
                Text(booking.bookingDate ?? booking.createdDate ?? 'Scheduled Slot', style: ZipBizTypography.bodySmall.copyWith(fontSize: 12)),
                const Spacer(),
                const Icon(Icons.location_on, size: 14, color: ZipBizColors.primaryContainer),
                const SizedBox(width: 4),
                Text(
                  (booking.address != null && (booking.address!['city'] != null || booking.address!['area'] != null))
                      ? '${booking.address!['area'] ?? booking.address!['city'] ?? "Mohali"}'
                      : 'Mohali / Chandigarh',
                  style: ZipBizTypography.bodySmall.copyWith(fontSize: 12),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Action Buttons
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    icon: Icon((isCompleted || isCancelled) ? Icons.receipt_long : Icons.key, size: 15),
                    label: Text((isCompleted || isCancelled) ? 'View Details' : 'View OTP & Details', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: ZipBizColors.primaryContainer,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    onPressed: () => _showBookingDetailsDialog(booking),
                  ),
                ),
                if (!isCompleted && !isCancelled) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red.shade700,
                        side: BorderSide(color: Colors.red.shade300),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: () {
                        _showCancelConfirm(booking);
                      },
                      child: const Text('Cancel / Modify', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showBookingDetailsDialog(ListingBooking booking) {
    final startOtp = (booking.startOtp != null && booking.startOtp!.trim().isNotEmpty)
        ? booking.startOtp!.trim()
        : '----';
    final finishOtp = (booking.finishOtp != null && booking.finishOtp!.trim().isNotEmpty)
        ? booking.finishOtp!.trim()
        : '----';

    final status = (booking.status ?? 'pending').toUpperCase();
    final isFinalized = status.contains('COMPLET') || status.contains('FINISH') || status.contains('CANCEL') || status.contains('REJECT');
    final paySt = (booking.orderStatus ?? '').toLowerCase();
    final isPaid = paySt == 'paid' || (booking.balanceDue <= 0 && booking.advancePaid > 0);
    final outstanding = booking.balanceDue > 0 ? booking.balanceDue : booking.totalPrice;

    // Address extraction
    String addressStr = 'Mohali / Chandigarh';
    if (booking.address != null && booking.address!.isNotEmpty) {
      final addr = booking.address!;
      final parts = <String>[];
      if (addr['house_no'] != null && addr['house_no'].toString().isNotEmpty) parts.add(addr['house_no'].toString());
      if (addr['street'] != null && addr['street'].toString().isNotEmpty) parts.add(addr['street'].toString());
      if (addr['area'] != null && addr['area'].toString().isNotEmpty) parts.add(addr['area'].toString());
      if (addr['city'] != null && addr['city'].toString().isNotEmpty) parts.add(addr['city'].toString());
      if (addr['pincode'] != null && addr['pincode'].toString().isNotEmpty) parts.add(addr['pincode'].toString());
      if (parts.isNotEmpty) {
        addressStr = parts.join(', ');
      } else if (addr['address'] != null) {
        addressStr = addr['address'].toString();
      }
    }

    final timingStr = booking.timeSlot ?? 'Scheduled Slot';
    final dateStr = booking.bookingDate ?? booking.createdDate ?? 'Scheduled Date';
    final hoursStr = booking.hours ?? '2 Hours';

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header: Title and Close button
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_formatBookingId(booking), style: ZipBizTypography.labelSmall.copyWith(color: Colors.grey.shade600, letterSpacing: 1.1)),
                          const SizedBox(height: 2),
                          Text(booking.title ?? 'Service Appointment', style: ZipBizTypography.headlineMedium.copyWith(fontSize: 18)),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // OTP Verification Box (hidden for completed & cancelled bookings)
                if (!isFinalized)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [ZipBizColors.primaryContainer.withOpacity(0.08), ZipBizColors.primary.withOpacity(0.04)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: ZipBizColors.primaryContainer.withOpacity(0.25)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: const [
                          Icon(Icons.shield_outlined, size: 18, color: ZipBizColors.primaryContainer),
                          SizedBox(width: 6),
                          Text('Service Security OTPs', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: ZipBizColors.primaryContainer)),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.blue.shade100),
                                boxShadow: [
                                  BoxShadow(color: Colors.black.withOpacity(0.02), blurRadius: 4, offset: const Offset(0, 2)),
                                ],
                              ),
                              child: Column(
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: const [
                                      Icon(Icons.play_circle_fill, size: 14, color: Colors.blue),
                                      SizedBox(width: 4),
                                      Text('Start OTP', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.blue)),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    startOtp,
                                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, letterSpacing: 3, color: Color(0xFF1E3A8A)),
                                  ),
                                  const SizedBox(height: 2),
                                  Text('Share to start service', textAlign: TextAlign.center, style: TextStyle(fontSize: 9, color: Colors.grey.shade600)),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.green.shade100),
                                boxShadow: [
                                  BoxShadow(color: Colors.black.withOpacity(0.02), blurRadius: 4, offset: const Offset(0, 2)),
                                ],
                              ),
                              child: Column(
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: const [
                                      Icon(Icons.check_circle, size: 14, color: Colors.green),
                                      SizedBox(width: 4),
                                      Text('Finish OTP', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.green)),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    finishOtp,
                                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, letterSpacing: 3, color: Color(0xFF065F46)),
                                  ),
                                  const SizedBox(height: 2),
                                  Text('Share when completed', textAlign: TextAlign.center, style: TextStyle(fontSize: 9, color: Colors.grey.shade600)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (!isFinalized) const SizedBox(height: 16),

                // Appointment & Schedule Section
                Text('APPOINTMENT DETAILS', style: ZipBizTypography.labelSmall.copyWith(letterSpacing: 1.1, color: Colors.grey.shade600)),
                const SizedBox(height: 8),
                _buildDetailRow(Icons.calendar_today, 'Date', dateStr),
                _buildDetailRow(Icons.access_time, 'Timing', timingStr),
                if (booking.isVendorConfirmed && (booking.vendorName ?? '').isNotEmpty)
                  _buildDetailRow(Icons.storefront, 'Service Partner', '${booking.vendorName}${(booking.vendorPhone ?? '').isNotEmpty ? " (${booking.vendorPhone})" : ""}')
                else if (!isFinalized)
                  _buildDetailRow(Icons.lock_clock, 'Service Partner', 'Details shared once confirmed'),
                _buildDetailRow(Icons.location_on_outlined, 'Service Address', addressStr),
                const Divider(height: 24),

                // Services Breakdown
                if (booking.services.isNotEmpty) ...[
                  Text('SERVICES BOOKED', style: ZipBizTypography.labelSmall.copyWith(letterSpacing: 1.1, color: Colors.grey.shade600)),
                  const SizedBox(height: 8),
                  ...booking.services.map((s) {
                    final qty = s['quantity'] ?? '1';
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(child: Text('${s['name'] ?? ''} x $qty', style: ZipBizTypography.bodySmall)),
                          if ((s['price'] ?? '').isNotEmpty)
                            Text('₹${s['price']}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                        ],
                      ),
                    );
                  }),
                  const Divider(height: 24),
                ],

                // Payment & Price Section
                Text('PAYMENT SUMMARY', style: ZipBizTypography.labelSmall.copyWith(letterSpacing: 1.1, color: Colors.grey.shade600)),
                const SizedBox(height: 8),
                _buildDetailRow(
                  Icons.payment,
                  'Payment Method',
                  (booking.paymentMethod?.toLowerCase() == 'razorpay') ? 'Pay Online' : 'Cash on Service',
                ),
                _buildDetailRow(
                  Icons.verified_outlined,
                  'Payment Status',
                  isPaid ? 'Paid' : (booking.advancePaid > 0 ? 'Partially Paid' : 'Unpaid'),
                  valueColor: isPaid ? ZipBizColors.statusOpen : const Color(0xFFF59E0B),
                ),
                if (booking.servicesSubtotal > 0)
                  _buildDetailRow(Icons.design_services, 'Services Subtotal', '₹${booking.servicesSubtotal.toStringAsFixed(0)}'),
                if (booking.vendorFees.isNotEmpty)
                  ...booking.vendorFees.map((vf) {
                    final amt = double.tryParse('${vf['price'] ?? vf['amount'] ?? 0}') ?? 0.0;
                    final title = (vf['title'] ?? vf['label'] ?? 'Partner Fee').toString();
                    return amt > 0 ? _buildDetailRow(Icons.receipt_long, title, '₹${amt.toStringAsFixed(0)}') : const SizedBox.shrink();
                  })
                else if (booking.vendorFee > 0)
                  _buildDetailRow(Icons.receipt_long, 'Visiting Fee', '₹${booking.vendorFee.toStringAsFixed(0)}'),
                if (booking.adminFees.isNotEmpty)
                  ...booking.adminFees.map((af) {
                    final amt = double.tryParse('${af['amount'] ?? af['value'] ?? 0}') ?? 0.0;
                    final label = (af['label'] ?? af['title'] ?? 'Platform Fee').toString();
                    return amt > 0 ? _buildDetailRow(Icons.account_balance, label, '₹${amt.toStringAsFixed(0)}') : const SizedBox.shrink();
                  })
                else if (booking.platformFee > 0)
                  _buildDetailRow(Icons.account_balance, 'Platform Fee', '₹${booking.platformFee.toStringAsFixed(0)}'),
                if (booking.discountAmount > 0)
                  _buildDetailRow(Icons.local_offer, 'Discount', '-₹${booking.discountAmount.toStringAsFixed(0)}', valueColor: Colors.green.shade700),
                _buildDetailRow(
                  Icons.currency_rupee,
                  'Total Amount',
                  '₹${booking.totalPrice > 0 ? booking.totalPrice.toStringAsFixed(0) : (booking.price ?? '0')}',
                  isBold: true,
                  valueColor: ZipBizColors.primary,
                ),
                if (booking.advancePaid > 0)
                  _buildDetailRow(Icons.check_circle_outline, 'Paid', '₹${booking.advancePaid.toStringAsFixed(0)}', valueColor: Colors.green.shade700),
                if (!isPaid && outstanding > 0)
                  _buildDetailRow(Icons.pending_actions, 'Outstanding Due', '₹${outstanding.toStringAsFixed(0)}', isBold: true, valueColor: ZipBizColors.primaryContainer),
                const SizedBox(height: 20),

                // Close & Action buttons
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Close'),
                      ),
                    ),
                    if (!isPaid && !isFinalized) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: ZipBizColors.primaryContainer,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _payUnpaidBooking(booking);
                          },
                          child: const Text('Pay Now', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                    if (!isFinalized) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.red.shade600,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _showCancelConfirm(booking);
                          },
                          child: const Text('Cancel Booking', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDetailRow(IconData icon, String label, String value, {bool isBold = false, Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: ZipBizColors.primaryContainer),
          const SizedBox(width: 8),
          SizedBox(
            width: 110,
            child: Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
                color: valueColor ?? ZipBizColors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _payUnpaidBooking(ListingBooking booking) async {
    final user = Provider.of<UserModel>(context, listen: false).user;
    final bId = int.tryParse((booking.id ?? booking.orderId ?? '0').toString()) ?? 0;
    if (user == null || bId <= 0) return;

    try {
      final orderData = await ZipBizApiService().createRazorpayOrder(bId, user);
      final rzpOrderId = (orderData['razorpay_order_id'] ?? '').toString();
      final keyId = (orderData['key_id'] ?? '').toString();
      final isSimulated = orderData['is_simulated'] == true || keyId.startsWith('rzp_test_mock');
      final rzpOptions = {
        'key': keyId,
        'amount': orderData['amount_paise'],
        'name': 'ZipBiz Marketplace',
        'order_id': rzpOrderId,
        'description': 'Booking #$bId Payment',
        'prefill': {'email': user.email ?? '', 'contact': user.phoneNumber ?? ''},
        'theme': {'color': '#FF6B00'},
      };
      if (isSimulated) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (pCtx) => AlertDialog(
            title: const Text('Complete Online Payment'),
            content: Text('Confirm payment for Booking #$bId?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(pCtx, false),
                child: const Text('Cancel', style: TextStyle(color: Color(0xFF5A4136), fontWeight: FontWeight.w600)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: ZipBizColors.primaryContainer,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  minimumSize: Size.zero,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: () => Navigator.pop(pCtx, true),
                child: const Text('Pay Now', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        );
        if (ok == true) {
          await ZipBizApiService().verifyRazorpayPayment(
            user: user,
            bookingId: bId,
            razorpayOrderId: rzpOrderId,
            razorpayPaymentId: 'pay_sim_${DateTime.now().millisecondsSinceEpoch}',
            razorpaySignature: 'sim_mock_sig',
          );
          _loadBookings();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Payment successful!'), backgroundColor: Colors.green),
            );
          }
        }
        return;
      }
      if (kIsWeb) {
        final webResult = await zipbizOpenRazorpayCheckout(rzpOptions);
        if (webResult['success'] == true) {
          final returnedOrder = (webResult['razorpay_order_id'] ?? '').toString().trim();
          final returnedPayId = (webResult['razorpay_payment_id'] ?? '').toString().trim();
          final returnedSig = (webResult['razorpay_signature'] ?? '').toString().trim();
          await ZipBizApiService().verifyRazorpayPayment(
            user: user,
            bookingId: bId,
            razorpayOrderId: returnedOrder.isNotEmpty ? returnedOrder : rzpOrderId,
            razorpayPaymentId: returnedPayId,
            razorpaySignature: returnedSig,
          );
          _loadBookings();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Payment successful!'), backgroundColor: Colors.green),
            );
          }
        } else if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text((webResult['message'] ?? 'Payment cancelled').toString()),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }
      final rzp = Razorpay();
      rzp.on(Razorpay.EVENT_PAYMENT_SUCCESS, (PaymentSuccessResponse res) async {
        try {
          await ZipBizApiService().verifyRazorpayPayment(
            user: user,
            bookingId: bId,
            razorpayOrderId: (res.orderId != null && res.orderId!.isNotEmpty) ? res.orderId! : rzpOrderId,
            razorpayPaymentId: res.paymentId ?? 'pay_app_$bId',
            razorpaySignature: res.signature ?? '',
          );
          _loadBookings();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Payment successful!'), backgroundColor: Colors.green),
            );
          }
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Payment verification failed: $e'), backgroundColor: Colors.red),
            );
          }
        } finally {
          rzp.clear();
        }
      });
      rzp.on(Razorpay.EVENT_PAYMENT_ERROR, (PaymentFailureResponse res) {
        rzp.clear();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(res.message ?? 'Payment cancelled'), backgroundColor: Colors.red),
          );
        }
      });
      rzp.open(rzpOptions);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not initiate payment: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  void _showCancelConfirm(ListingBooking booking) {
    // 1-hour cancellation check
    DateTime? serviceDateTime;
    try {
      if (booking.bookingDate != null && booking.bookingDate!.isNotEmpty) {
        serviceDateTime = DateTime.tryParse(booking.bookingDate!);
      }
    } catch (_) {}

    if (serviceDateTime != null) {
      final difference = serviceDateTime.difference(DateTime.now());
      if (difference.inMinutes < 60) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: Colors.orange),
                SizedBox(width: 8),
                Text('Cannot Cancel', style: TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
            content: const Text(
              'Appointments can only be cancelled at least 1 hour before the scheduled service time. '
              'Since your appointment is scheduled soon, please reach out directly to customer support for emergency assistance.',
            ),
            actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            actions: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: () => Navigator.pop(ctx),
                      child: const Center(child: Text('Close')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: ZipBizColors.primaryContainer,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.headset_mic_outlined, size: 16),
                      label: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Contact Support', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        Tools.launchURL('https://wa.me/917009218289?text=${Uri.encodeComponent("Hello ZipBiz Support, I need assistance cancelling booking ${_formatBookingId(booking)}") }');
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
        return;
      }
    }

    final reasons = [
      'Change of plans',
      'Found another provider',
      'Booked wrong date or time',
      'Pricing issue',
      'Other',
    ];
    String? selectedReason;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('Cancel Appointment?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Please select a reason for cancelling booking ${_formatBookingId(booking)} (allowed within 1 hour of booking):',
                  style: const TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 10),
                ...reasons.map((r) => RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(r, style: const TextStyle(fontSize: 13)),
                      value: r,
                      groupValue: selectedReason,
                      onChanged: (val) => setDialogState(() => selectedReason = val),
                    )),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              style: TextButton.styleFrom(alignment: Alignment.center),
              child: const Text('Keep Booking', textAlign: TextAlign.center),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              ),
              onPressed: selectedReason == null
                  ? null
                  : () async {
                      Navigator.pop(ctx);
                      final user = Provider.of<UserModel>(context, listen: false).user;
                      final bId = booking.id ?? booking.orderId;
                      if (user != null && bId != null) {
                        try {
                          await ZipBizApiService().cancelBooking(
                            int.tryParse(bId) ?? 0,
                            user,
                            reason: selectedReason!,
                          );
                          _loadBookings();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Booking cancelled successfully'), backgroundColor: Colors.orange),
                            );
                          }
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('$e'), backgroundColor: Colors.red),
                            );
                          }
                        }
                      }
                    },
              child: const Center(
                child: Text(
                  'Cancel Confirm',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.cloud_off_rounded, size: 52, color: Colors.orange.shade600),
            const SizedBox(height: 14),
            Text('Could Not Load Bookings', style: ZipBizTypography.headlineSmall),
            const SizedBox(height: 8),
            Text(
              _loadError ?? 'Please check your connection or sign in again.',
              textAlign: TextAlign.center,
              style: ZipBizTypography.bodySmall.copyWith(color: Colors.grey.shade700),
            ),
            const SizedBox(height: 20),
            ZipBizButton(text: 'Retry', onPressed: _loadBookings),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    String message = 'No upcoming bookings';
    if (_activeTab == 'completed') {
      message = 'No completed bookings yet';
    } else if (_activeTab == 'cancelled') {
      message = 'No cancelled bookings';
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: ZipBizColors.surfaceContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.calendar_today_outlined, size: 48, color: Colors.grey.shade400),
            ),
            const SizedBox(height: 16),
            Text(message, style: ZipBizTypography.headlineSmall.copyWith(fontSize: 18, color: Colors.grey.shade800)),
            const SizedBox(height: 8),
            Text(
              'Book trusted home services on ZipBiz with instant confirmation',
              textAlign: TextAlign.center,
              style: ZipBizTypography.bodySmall.copyWith(color: Colors.grey.shade600),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Refresh'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: ZipBizColors.primaryContainer,
                    side: const BorderSide(color: ZipBizColors.primaryContainer),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: _loadBookings,
                ),
                const SizedBox(width: 12),
                ElevatedButton.icon(
                  icon: const Icon(Icons.search, size: 18),
                  label: const Text('Book a Service', style: TextStyle(fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: ZipBizColors.primaryContainer,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () {
                    FluxNavigate.pushNamed(RouteList.category, context: context);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
