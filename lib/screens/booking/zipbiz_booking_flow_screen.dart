import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import '../../common/config.dart';
import '../../common/constants.dart';
import '../../core/api/zipbiz_api_service.dart';
import '../../core/payment/zipbiz_razorpay_web.dart';
import '../../core/state/zipbiz_cart_manager.dart';
import '../../core/theme/zipbiz_colors.dart';
import '../../core/theme/zipbiz_typography.dart';
import '../../models/entities/listing_slots.dart';
import '../../models/entities/product.dart';
import '../../models/entities/user.dart';
import '../../models/user_model.dart';
import '../../routes/flux_navigate.dart';
import '../../widgets/common/zipbiz_badge.dart';
import '../../widgets/common/zipbiz_button.dart';
import '../../widgets/common/zipbiz_card.dart';
import '../../widgets/common/zipbiz_header.dart';

class ZipBizBookingFlowScreen extends StatefulWidget {
  final Product product;
  final List<Map<String, dynamic>> selectedPackages;
  final double totalPrice;

  const ZipBizBookingFlowScreen({
    super.key,
    required this.product,
    required this.selectedPackages,
    required this.totalPrice,
  });

  @override
  State<ZipBizBookingFlowScreen> createState() => _ZipBizBookingFlowScreenState();
}

class _ZipBizBookingFlowScreenState extends State<ZipBizBookingFlowScreen> {
  int _currentStep = 2; // Step 2: Schedule, Step 3: Confirm & Pay
  late DateTime _selectedDate;
  String? _selectedTimeSlot;
  bool _isLoadingSlots = false;
  bool _isProcessingBooking = false;
  String _paymentMethod = 'razorpay'; // 'razorpay' or 'cod'
  String _onlinePaymentMode = 'full_payment'; // 'full_payment' or 'partial_payment'
  bool _enableCod = true;
  bool _enableFull = true;
  bool _enablePartial = true;
  double _partialPercentage = 25.0;
  List<Map<String, dynamic>> _adminFeesConfig = [];

  // Address Controllers
  final TextEditingController _houseController = TextEditingController();
  final TextEditingController _streetController = TextEditingController();
  final TextEditingController _landmarkController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();
  final TextEditingController _couponController = TextEditingController();

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  Razorpay? _razorpay;
  int? _pendingBookingId;
  String? _lastRzpOrderId;

  List<Map<dynamic, dynamic>> get _safeMetaData {
    try {
      return widget.product.metaData.whereType<Map>().toList();
    } catch (_) {
      return const [];
    }
  }

  List<Map<String, dynamic>> get _mandatoryFeesList {
    final out = <Map<String, dynamic>>[];
    for (final m in _safeMetaData) {
      if (m['key'] == '_mandatory_fees') {
        final raw = m['value'];
        dynamic decoded = raw;
        if (raw is String && raw.trim().startsWith('[')) {
          try {
            decoded = jsonDecode(raw);
          } catch (_) {}
        }
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map && (double.tryParse('${item['price'] ?? 0}') ?? 0) > 0) {
              out.add(Map<String, dynamic>.from(item));
            }
          }
        }
      }
    }
    return out;
  }

  double get _mandatoryFeesTotal {
    if (_mandatoryFeesList.isNotEmpty) {
      return _mandatoryFeesList.fold(0.0, (sum, f) => sum + (double.tryParse('${f['price'] ?? 0}') ?? 0.0));
    }
    final customFeeMeta = _safeMetaData.firstWhere(
      (m) => m['key'] == '_additional_fee_amount' || m['key'] == 'additional_fee_amount' || m['key'] == '_visiting_fee',
      orElse: () => {},
    );
    return double.tryParse(customFeeMeta['value']?.toString() ?? '0') ?? 0.0;
  }

  double get _minBookingValue {
    for (final m in _safeMetaData) {
      if (m['key'] == '_min_booking_value') {
        return double.tryParse((m['value'] ?? '0').toString()) ?? 0.0;
      }
    }
    return 0.0;
  }

  List<Map<String, dynamic>> get _computedAdminFees {
    final out = <Map<String, dynamic>>[];
    for (final fee in _adminFeesConfig) {
      final label = (fee['label'] ?? fee['title'] ?? 'Platform Fee').toString().trim();
      final val = double.tryParse('${fee['value'] ?? fee['amount'] ?? 0}') ?? 0.0;
      final type = (fee['type'] ?? 'fixed').toString().toLowerCase();
      final amount = (fee.containsKey('amount') && fee['value'] == null)
          ? val
          : (type == 'percentage' ? (widget.totalPrice * (val / 100.0)) : val);
      if (label.isNotEmpty && amount > 0) {
        out.add({'label': label, 'amount': amount});
      }
    }
    return out;
  }

  double get _adminFeesTotal =>
      _computedAdminFees.fold(0.0, (sum, f) => sum + (double.tryParse('${f['amount'] ?? 0}') ?? 0.0));

  double get _grandTotal =>
      (widget.totalPrice + _mandatoryFeesTotal + _adminFeesTotal - _couponDiscount).clamp(0.0, double.infinity);

  double get _payableNow {
    if (_paymentMethod == 'cod') return 0.0;
    if (_onlinePaymentMode == 'partial_payment') {
      return _grandTotal * (_partialPercentage / 100.0);
    }
    return _grandTotal;
  }
  List<Map<String, dynamic>> _availableSlots = [];
  List<Map<String, dynamic>> _savedAddresses = [];
  String? _selectedSavedAddressId;
  bool _saveNewAddress = true;
  String? _appliedCouponCode;
  double _couponDiscount = 0.0;
  bool _isValidatingCoupon = false;
  String? _couponError;

  List<Map<String, dynamic>> get _availableCoupons {
    final out = <Map<String, dynamic>>[];
    for (final m in _safeMetaData) {
      if (m['key'] == '_coupons') {
        try {
          final decoded = m['value'] is String ? jsonDecode(m['value']) : m['value'];
          if (decoded is List) {
            for (final c in decoded) {
              if (c is Map) out.add(Map<String, dynamic>.from(c));
            }
          }
        } catch (_) {}
      }
    }
    return out;
  }

  Future<void> _applyCouponCode([String? overrideCode]) async {
    final code = (overrideCode ?? _couponController.text).trim().toUpperCase();
    if (code.isEmpty) {
      setState(() => _couponError = 'Please enter a coupon code.');
      return;
    }
    if (overrideCode != null) {
      _couponController.text = code;
    }
    final listingId = int.tryParse(widget.product.id ?? '0') ?? 0;
    setState(() {
      _isValidatingCoupon = true;
      _couponError = null;
    });
    try {
      final res = await ZipBizApiService().validateCoupon(
        code: code,
        listingId: listingId,
        subtotal: widget.totalPrice,
      );
      final disc = double.tryParse('${res['discount'] ?? 0}') ?? 0.0;
      if (mounted) {
        setState(() {
          _appliedCouponCode = code;
          _couponDiscount = disc;
          _isValidatingCoupon = false;
          _couponError = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Coupon $code applied! You save ₹${disc.toStringAsFixed(0)}'),
            backgroundColor: ZipBizColors.statusOpen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _appliedCouponCode = null;
          _couponDiscount = 0.0;
          _isValidatingCoupon = false;
          _couponError = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  void _removeCoupon() {
    setState(() {
      _couponController.clear();
      _appliedCouponCode = null;
      _couponDiscount = 0.0;
      _couponError = null;
    });
  }

  int get _slotInterval {
    try {
      for (var item in _safeMetaData) {
        if (item['key'] == '_slot_interval') {
          return int.tryParse(item['value']?.toString() ?? '3') ?? 3;
        }
      }
    } catch (_) {}
    return 3;
  }

  List<String> get _computedSlots {
    if (_availableSlots.isNotEmpty) {
      return _availableSlots
          .map((s) => (s['label'] ?? s['time'])?.toString() ?? '')
          .where((s) => s.isNotEmpty)
          .toList();
    }

    // Try parsing vendor's configured slots from listing metadata or listingSlots
    try {
      final weekdayIdx = _selectedDate.weekday % 7; // 0 for Sun or Listeo 0..6
      if (widget.product.slots != null && widget.product.slots!.timeSlots.isNotEmpty) {
        final allDays = widget.product.slots!.timeSlots;
        if (weekdayIdx < allDays.length && allDays[weekdayIdx].isNotEmpty) {
          final daySlots = allDays[weekdayIdx].map((s) => s.toString().split('|')[0].trim()).toList();
          if (daySlots.isNotEmpty) return daySlots;
        } else if (allDays.isNotEmpty && allDays.first.isNotEmpty) {
          return allDays.first.map((s) => s.toString().split('|')[0].trim()).toList();
        }
      }

      for (var item in _safeMetaData) {
        final k = item['key']?.toString();
        if (k == '_slots' || k == 'slots') {
          final raw = item['value'];
          final parsed = ListingSlots.fromJson(raw);
          if (parsed.timeSlots.isNotEmpty) {
            if (weekdayIdx < parsed.timeSlots.length && parsed.timeSlots[weekdayIdx].isNotEmpty) {
              return parsed.timeSlots[weekdayIdx].map((s) => s.toString().split('|')[0].trim()).toList();
            } else if (parsed.timeSlots.first.isNotEmpty) {
              return parsed.timeSlots.first.map((s) => s.toString().split('|')[0].trim()).toList();
            }
          }
        }
      }
    } catch (_) {}

    if (_slotInterval == 1) {
      return [
        '08:00 AM - 09:00 AM',
        '09:00 AM - 10:00 AM',
        '10:00 AM - 11:00 AM',
        '11:00 AM - 12:00 PM',
        '12:00 PM - 01:00 PM',
        '01:00 PM - 02:00 PM',
        '02:00 PM - 03:00 PM',
        '03:00 PM - 04:00 PM',
        '04:00 PM - 05:00 PM',
        '05:00 PM - 06:00 PM',
        '06:00 PM - 07:00 PM',
        '07:00 PM - 08:00 PM',
        '08:00 PM - 09:00 PM',
        '09:00 PM - 10:00 PM',
        '10:00 PM - 11:00 PM',
      ];
    }
    if (_slotInterval == 2) {
      return [
        '08:00 AM - 10:00 AM',
        '10:00 AM - 12:00 PM',
        '12:00 PM - 02:00 PM',
        '02:00 PM - 04:00 PM',
        '04:00 PM - 06:00 PM',
        '06:00 PM - 08:00 PM',
        '08:00 PM - 10:00 PM',
      ];
    }
    return [
      '08:00 AM - 11:00 AM',
      '11:00 AM - 02:00 PM',
      '02:00 PM - 05:00 PM',
      '05:00 PM - 08:00 PM',
      '08:00 PM - 11:00 PM',
    ];
  }

  bool _isSlotAvailable(String slot) {
    if (_availableSlots.isEmpty) return true;
    final match = _availableSlots.firstWhere(
      (s) => (s['label'] ?? s['time']) == slot,
      orElse: () => {'available': true, 'is_full': false},
    );
    if (match.containsKey('is_full')) {
      return match['is_full'] != true;
    }
    return match['available'] == true;
  }

  void _loadAvailability() async {
    final listingId = int.tryParse(widget.product.id ?? '0');
    if (listingId == null || listingId == 0) return;

    setState(() => _isLoadingSlots = true);
    final dateStr = DateFormat('yyyy-MM-dd').format(_selectedDate);
    try {
      final slots = await ZipBizApiService().getSlotAvailability(listingId, dateStr, interval: _slotInterval);
      if (mounted) {
        setState(() {
          _availableSlots = slots;
          _isLoadingSlots = false;
          if (_computedSlots.isNotEmpty) {
            final firstAvail = _computedSlots.firstWhere(
              (s) => _isSlotAvailable(s),
              orElse: () => _computedSlots.first,
            );
            _selectedTimeSlot = firstAvail;
          }
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingSlots = false);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _selectedDate = DateTime.now();
    final initialSlots = _computedSlots;
    _selectedTimeSlot = initialSlots.isNotEmpty ? initialSlots.first : '10:00 AM - 12:00 PM';
    _initRazorpay();
    _loadFeesAndPaymentSettings();
    _prefillUser();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadAvailability();
    });
  }

  void _applyPaymentSettingsMap(Map<String, dynamic> ps) {
    if (ps.containsKey('enable_cod')) _enableCod = ps['enable_cod'] == true;
    if (ps.containsKey('enable_full')) _enableFull = ps['enable_full'] == true;
    if (ps.containsKey('enable_partial')) _enablePartial = ps['enable_partial'] == true;
    if (ps.containsKey('partial_percentage')) {
      final p = double.tryParse('${ps['partial_percentage']}');
      if (p != null && p > 0) _partialPercentage = p;
    }
    if (!_enableFull && _enablePartial) {
      _onlinePaymentMode = 'partial_payment';
    } else if (_enableFull && !_enablePartial) {
      _onlinePaymentMode = 'full_payment';
    }
    if (!_enableFull && !_enablePartial && _enableCod) {
      _paymentMethod = 'cod';
    } else if (!_enableCod && (_enableFull || _enablePartial)) {
      _paymentMethod = 'razorpay';
    }
  }

  Future<void> _loadFeesAndPaymentSettings() async {
    for (final m in _safeMetaData) {
      if (m['key'] == '_admin_fees') {
        try {
          final parsed = m['value'] is String ? jsonDecode(m['value']) : m['value'];
          if (parsed is List) {
            _adminFeesConfig = parsed.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
          }
        } catch (_) {}
      }
      if (m['key'] == '_payment_settings') {
        try {
          final parsed = m['value'] is String ? jsonDecode(m['value']) : m['value'];
          if (parsed is Map) {
            _applyPaymentSettingsMap(Map<String, dynamic>.from(parsed));
          }
        } catch (_) {}
      }
    }
    try {
      final cfg = await ZipBizApiService().getPlatformConfig();
      if (!mounted || cfg.isEmpty) return;
      setState(() {
        if (cfg['platform_fees'] is List) {
          _adminFeesConfig = (cfg['platform_fees'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
        if (cfg['payment_settings'] is Map) {
          _applyPaymentSettingsMap(Map<String, dynamic>.from(cfg['payment_settings']));
        }
      });
    } catch (_) {}
  }

  void _prefillUser() async {
    final user = Provider.of<UserModel>(context, listen: false).user;
    if (user != null) {
      _phoneController.text = user.phoneNumber ?? user.billing?.phone ?? '';
      _houseController.text = user.billing?.address1 ?? '';
      _streetController.text = user.billing?.city ?? 'Mohali';
      try {
        final addrs = await ZipBizApiService().getSavedAddresses(user);
        if (mounted && addrs.isNotEmpty) {
          final normalizedAddrs = <Map<String, dynamic>>[];
          for (var i = 0; i < addrs.length; i++) {
            final row = Map<String, dynamic>.from(addrs[i]);
            row['__uid'] = 'addr_${i}_${row['id'] ?? i}';
            normalizedAddrs.add(row);
          }
          setState(() {
            _savedAddresses = normalizedAddrs;
            final first = normalizedAddrs.first;
            _selectedSavedAddressId = first['__uid'].toString();
            _houseController.text = first['address_line']?.toString() ?? _houseController.text;
            if ((first['city'] ?? '').toString().isNotEmpty) {
              _streetController.text = first['city'].toString();
            }
            _saveNewAddress = false;
          });
        }
      } catch (_) {}
    }
  }

  void _initRazorpay() {
    if (kIsWeb) return;
    _razorpay = Razorpay();
    _razorpay!.on(Razorpay.EVENT_PAYMENT_SUCCESS, _handlePaymentSuccess);
    _razorpay!.on(Razorpay.EVENT_PAYMENT_ERROR, _handlePaymentError);
    _razorpay!.on(Razorpay.EVENT_EXTERNAL_WALLET, _handleExternalWallet);
  }

  @override
  void dispose() {
    _razorpay?.clear();
    _houseController.dispose();
    _streetController.dispose();
    _landmarkController.dispose();
    _phoneController.dispose();
    _notesController.dispose();
    _couponController.dispose();
    super.dispose();
  }

  Map<String, dynamic> _buildBookingAddressPayload() {
    return {
      'house': _houseController.text.trim(),
      'street': _houseController.text.trim(),
      'area': _streetController.text.trim(),
      'landmark': _landmarkController.text.trim(),
      'phone': _phoneController.text.trim(),
      'city': 'Mohali / Chandigarh',
    };
  }

  Future<void> _finalizeVerifiedOnlineBooking(
    User user, {
    required String razorpayOrderId,
    required String razorpayPaymentId,
    required String razorpaySignature,
  }) async {
    final formattedDate = DateFormat('yyyy-MM-dd').format(_selectedDate);
    final listingId = int.tryParse(widget.product.id ?? '0') ?? 0;
    final bookingResult = await ZipBizApiService().createBooking(
      user: user,
      listingId: listingId,
      date: formattedDate,
      timeSlot: _selectedTimeSlot ?? _computedSlots.first,
      services: widget.selectedPackages,
      address: _buildBookingAddressPayload(),
      notes: _notesController.text.trim(),
      paymentMethod: 'razorpay',
      paymentMode: _onlinePaymentMode,
      couponCode: _appliedCouponCode,
      saveNewAddress: _saveNewAddress &&
          (_selectedSavedAddressId == null || _selectedSavedAddressId == '__new__'),
      razorpayOrderId: razorpayOrderId,
      razorpayPaymentId: razorpayPaymentId,
      razorpaySignature: razorpaySignature,
      requireVerifiedPayment: true,
    );
    _pendingBookingId = bookingResult['booking_id'] as int? ?? 0;
    ZipBizCartManager.clearCart();
    if (mounted) {
      _showSuccessDialog();
    }
  }

  void _handlePaymentSuccess(PaymentSuccessResponse response) async {
    final user = Provider.of<UserModel>(context, listen: false).user;
    if (user == null) return;

    setState(() => _isProcessingBooking = true);
    try {
      final resOrderId = (response.orderId ?? '').trim();
      final effectiveOrderId =
          resOrderId.isNotEmpty ? resOrderId : (_lastRzpOrderId ?? '');
      await _finalizeVerifiedOnlineBooking(
        user,
        razorpayOrderId: effectiveOrderId,
        razorpayPaymentId: (response.paymentId ?? '').trim(),
        razorpaySignature: (response.signature ?? '').trim(),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Payment verification failed: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessingBooking = false);
    }
  }

  void _handlePaymentError(PaymentFailureResponse response) {
    setState(() => _isProcessingBooking = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Payment Cancelled or Failed: ${response.message}')),
    );
  }

  void _handleExternalWallet(ExternalWalletResponse response) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('External Wallet Selected: ${response.walletName}')),
    );
  }

  Future<void> _proceedToBooking() async {
    final user = Provider.of<UserModel>(context, listen: false).user;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please sign in to complete your booking.')),
      );
      FluxNavigate.pushNamed(RouteList.login, context: context);
      return;
    }

    if (!(_formKey.currentState?.validate() ?? false)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fill all required address and contact fields.')),
      );
      return;
    }
    if (_selectedTimeSlot == null || _selectedTimeSlot!.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select an available arrival time slot.')),
      );
      return;
    }
    if (_minBookingValue > 0 && widget.totalPrice < _minBookingValue) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Minimum booking value is ₹${_minBookingValue.toStringAsFixed(0)}. Please add more services.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() => _isProcessingBooking = true);
    var launchedNativeRzp = false;

    try {
      final formattedDate = DateFormat('yyyy-MM-dd').format(_selectedDate);
      final listingId = int.tryParse(widget.product.id ?? '0') ?? 0;
      final selectedSlot = _selectedTimeSlot ?? _computedSlots.first;

      if (_paymentMethod == 'razorpay') {
        // 1. Initialize Razorpay Order BEFORE creating any booking in the database
        final orderData = await ZipBizApiService().createRazorpayCheckoutOrder(
          user: user,
          listingId: listingId,
          date: formattedDate,
          timeSlot: selectedSlot,
          services: widget.selectedPackages,
          paymentMode: _onlinePaymentMode,
          couponCode: _appliedCouponCode,
        );
        final rzpOrderId = (orderData['razorpay_order_id'] ?? '').toString().trim();
        final amountPaise = int.tryParse((orderData['amount_paise'] ?? '0').toString()) ?? 0;
        final keyId = (orderData['key_id'] ?? '').toString().trim();
        final isSimulated = orderData['is_simulated'] == true || keyId.startsWith('rzp_test_mock');
        _lastRzpOrderId = rzpOrderId;

        final options = {
          'key': keyId,
          'amount': amountPaise,
          'name': 'ZipBiz Marketplace',
          'order_id': rzpOrderId,
          'description': widget.product.name ?? 'Home Service Booking',
          'prefill': {
            'contact': _phoneController.text,
            'email': user.email ?? '',
          },
          'theme': {
            'color': '#FF6B00',
          },
        };

        if (isSimulated) {
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (pCtx) => AlertDialog(
              title: const Text('Complete Online Payment'),
              content: Text('Confirm online payment of ₹${(amountPaise / 100).toStringAsFixed(0)}?'),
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
                  child: const Text('Pay & Confirm', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          );
          if (confirmed == true) {
            await _finalizeVerifiedOnlineBooking(
              user,
              razorpayOrderId: rzpOrderId,
              razorpayPaymentId: 'pay_sim_${DateTime.now().millisecondsSinceEpoch}',
              razorpaySignature: 'sim_verified_sig',
            );
          }
        } else if (kIsWeb) {
          final webResult = await zipbizOpenRazorpayCheckout(options);
          if (webResult['success'] == true) {
            final returnedOrder = (webResult['razorpay_order_id'] ?? '').toString().trim();
            final returnedPayId = (webResult['razorpay_payment_id'] ?? '').toString().trim();
            final returnedSig = (webResult['razorpay_signature'] ?? '').toString().trim();
            await _finalizeVerifiedOnlineBooking(
              user,
              razorpayOrderId: returnedOrder.isNotEmpty ? returnedOrder : rzpOrderId,
              razorpayPaymentId: returnedPayId,
              razorpaySignature: returnedSig,
            );
          } else {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text((webResult['message'] ?? 'Payment was cancelled or failed.').toString()),
                  backgroundColor: Colors.red,
                ),
              );
            }
          }
        } else if (_razorpay != null) {
          if (keyId.isEmpty || amountPaise <= 0 || rzpOrderId.isEmpty) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Online payment order could not be initialized. Please try again or pay on service.'),
                  backgroundColor: Colors.red,
                ),
              );
            }
          } else {
            launchedNativeRzp = true;
            _razorpay!.open(options);
          }
        } else {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Online payment gateway is unavailable on this device.'),
                backgroundColor: Colors.red,
              ),
            );
          }
        }
      } else {
        // Pay After Service (COD / Doorstep UPI): create booking immediately
        final bookingResult = await ZipBizApiService().createBooking(
          user: user,
          listingId: listingId,
          date: formattedDate,
          timeSlot: selectedSlot,
          services: widget.selectedPackages,
          address: _buildBookingAddressPayload(),
          notes: _notesController.text.trim(),
          paymentMethod: 'cod',
          paymentMode: 'pay_after_service',
          couponCode: _appliedCouponCode,
          saveNewAddress: _saveNewAddress &&
              (_selectedSavedAddressId == null || _selectedSavedAddressId == '__new__'),
        );
        _pendingBookingId = bookingResult['booking_id'] as int? ?? 0;
        ZipBizCartManager.clearCart();
        _showSuccessDialog();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Booking error: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted && !launchedNativeRzp) {
        setState(() => _isProcessingBooking = false);
      }
    }
  }

  void _showSuccessDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.check_circle, color: ZipBizColors.statusOpen, size: 64),
            const SizedBox(height: 16),
            Text('Request Sent!', style: ZipBizTypography.headlineMedium.copyWith(fontSize: 20)),
            const SizedBox(height: 12),
            Text(
              'Booking request sent to vendor, wait for the confirmation.',
              textAlign: TextAlign.center,
              style: ZipBizTypography.bodyMedium.copyWith(
                fontWeight: FontWeight.w600,
                color: ZipBizColors.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Scheduled for ${DateFormat('dd MMM yyyy').format(_selectedDate)} at $_selectedTimeSlot with ${widget.product.name}.',
              textAlign: TextAlign.center,
              style: ZipBizTypography.bodySmall.copyWith(color: ZipBizColors.outline),
            ),
            const SizedBox(height: 24),
            ZipBizButton(
              text: 'View My Bookings',
              width: double.infinity,
              onPressed: () {
                Navigator.pop(ctx); // pop dialog
                Navigator.pop(context); // pop booking screen
                FluxNavigate.pushNamed(RouteList.bookingHistory, context: context);
              },
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.pop(context);
              },
              child: const Text('Back to Business', style: TextStyle(color: ZipBizColors.secondary)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final customFeeMeta = _safeMetaData.firstWhere(
      (m) =>
          m['key'] == '_additional_fee_amount' ||
          m['key'] == 'additional_fee_amount' ||
          m['key'] == '_visiting_fee',
      orElse: () => {},
    );
    final customFeeLabelMeta = _safeMetaData.firstWhere(
      (m) =>
          m['key'] == '_additional_fee_label' ||
          m['key'] == 'additional_fee_label',
      orElse: () => {},
    );
    final customFee = _mandatoryFeesTotal;
    final mandatoryList = _mandatoryFeesList;
    final customFeeLabel = mandatoryList.isNotEmpty
        ? (mandatoryList.length == 1 ? (mandatoryList.first['title'] ?? 'Mandatory Fee').toString() : 'Mandatory Service Fees')
        : (customFeeLabelMeta['value']?.toString().isNotEmpty == true
            ? customFeeLabelMeta['value'].toString()
            : 'Service & Handling Fee');
    final adminFees = _computedAdminFees;
    final grandTotal = _grandTotal;
    final payableNow = _payableNow;
    final balanceLater = (grandTotal - payableNow).clamp(0.0, double.infinity);

    return Scaffold(
      backgroundColor: ZipBizColors.surface,
      appBar: const ZipBizTopHeader(showBackButton: true),
      body: Stack(
        children: [
          Positioned.fill(
            child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Stepper Header
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  color: ZipBizColors.surface,
                  child: Row(
                    children: [
                      // Step 1
                      _buildStepItem(1, 'Services', isDone: true, isActive: false),
                      Expanded(child: Container(height: 2, color: ZipBizColors.primaryContainer)),
                      // Step 2
                      _buildStepItem(2, 'Schedule', isDone: false, isActive: (_currentStep == 2)),
                      Expanded(child: Container(height: 2, color: (_currentStep == 3) ? ZipBizColors.primaryContainer : Colors.grey.shade300)),
                      // Step 3
                      _buildStepItem(3, 'Confirm', isDone: false, isActive: (_currentStep == 3)),
                    ],
                  ),
                ),

                // Service Summary Card
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: ZipBizCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                width: 50,
                                height: 50,
                                color: ZipBizColors.surfaceContainer,
                                child: (widget.product.imageFeature != null && widget.product.imageFeature!.isNotEmpty)
                                    ? Image.network(
                                        widget.product.imageFeature!,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) => const Icon(Icons.cleaning_services, color: ZipBizColors.primaryContainer),
                                      )
                                    : const Icon(Icons.cleaning_services, color: ZipBizColors.primaryContainer),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(widget.product.name ?? 'Service', style: ZipBizTypography.labelLarge),
                                  const SizedBox(height: 2),
                                  Text(widget.product.location ?? 'Mohali / Chandigarh', style: ZipBizTypography.bodySmall.copyWith(fontSize: 12)),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 20),
                        ...widget.selectedPackages.map((pkg) {
                          final pkgPrice = double.tryParse('${pkg['price'] ?? 0}') ?? 0.0;
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Row(
                                    children: [
                                      const Icon(Icons.check_circle, size: 14, color: ZipBizColors.primaryContainer),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          (pkg['name'] ?? 'Package').toString(),
                                          style: ZipBizTypography.bodySmall,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text('₹${pkgPrice.toStringAsFixed(0)}', style: ZipBizTypography.labelMedium.copyWith(fontWeight: FontWeight.bold)),
                              ],
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ),

                if (_currentStep == 2) ...[
                  // Date Picker Section
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Select Service Date', style: ZipBizTypography.headlineSmall),
                        Text('Available daily', style: ZipBizTypography.labelSmall.copyWith(color: ZipBizColors.statusOpen)),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 80,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: 14,
                      itemBuilder: (context, idx) {
                        final date = DateTime.now().add(Duration(days: idx));
                        final isSelected = (_selectedDate.year == date.year &&
                            _selectedDate.month == date.month &&
                            _selectedDate.day == date.day);

                        String dayLabel;
                        if (idx == 0) {
                          dayLabel = 'Today';
                        } else if (idx == 1) {
                          dayLabel = 'Tomorrow';
                        } else {
                          dayLabel = DateFormat('EEE').format(date);
                        }

                        return GestureDetector(
                          onTap: () {
                            setState(() => _selectedDate = date);
                            _loadAvailability();
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            width: 68,
                            margin: const EdgeInsets.only(right: 8),
                            decoration: BoxDecoration(
                              color: isSelected ? ZipBizColors.primaryContainer : ZipBizColors.surfaceContainerLowest,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isSelected ? ZipBizColors.primaryContainer : ZipBizColors.surfaceContainer,
                              ),
                              boxShadow: isSelected
                                  ? [BoxShadow(color: ZipBizColors.primaryContainer.withOpacity(0.3), blurRadius: 6, offset: const Offset(0, 3))]
                                  : null,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  dayLabel,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: isSelected ? Colors.white : ZipBizColors.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${date.day}',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: isSelected ? Colors.white : ZipBizColors.onSurface,
                                  ),
                                ),
                                Text(
                                  DateFormat('MMM').format(date),
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: isSelected ? Colors.white : Colors.grey,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),

                  // Time Slots Section
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Select Time Slot', style: ZipBizTypography.headlineSmall),
                        if (_isLoadingSlots)
                          const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: ZipBizColors.primaryContainer),
                          )
                        else
                          Text('${_slotInterval}h intervals', style: ZipBizTypography.labelSmall),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      children: _computedSlots.map((slot) {
                        final isSelected = (_selectedTimeSlot == slot);
                        final isAvailable = _isSlotAvailable(slot);
                        return ZipBizCard(
                          margin: const EdgeInsets.only(bottom: 8),
                          color: isSelected
                              ? ZipBizColors.primaryFixed.withOpacity(0.2)
                              : (isAvailable ? ZipBizColors.surfaceContainerLowest : Colors.grey.shade100),
                          border: Border.all(
                            color: isSelected ? ZipBizColors.primaryContainer : ZipBizColors.surfaceContainer,
                            width: isSelected ? 1.5 : 1,
                          ),
                          onTap: isAvailable ? () => setState(() => _selectedTimeSlot = slot) : null,
                          child: Row(
                            children: [
                              Icon(
                                isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
                                color: isSelected
                                    ? ZipBizColors.primaryContainer
                                    : (isAvailable ? Colors.grey : Colors.grey.shade300),
                                size: 20,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  slot,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: ZipBizTypography.labelLarge.copyWith(
                                    fontSize: 14,
                                    color: isAvailable ? null : Colors.grey,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: isAvailable
                                      ? ZipBizColors.statusOpen.withOpacity(0.1)
                                      : Colors.grey.shade200,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  isAvailable ? 'Available' : 'Booked',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: isAvailable ? ZipBizColors.statusOpen : Colors.grey,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],

                if (_currentStep == 3) ...[
                  // Service Delivery Address Section
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Text('Service Delivery Address', style: ZipBizTypography.headlineSmall),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: ZipBizCard(
                      child: Form(
                        key: _formKey,
                        child: Column(
                        children: [
                          if (_savedAddresses.isNotEmpty) ...[
                            Builder(builder: (context) {
                              final dropdownItems = <DropdownMenuItem<String>>[
                                ..._savedAddresses.asMap().entries.map((entry) {
                                  final addr = entry.value;
                                  final idStr = (addr['__uid'] ?? 'addr_${entry.key}_${addr['id'] ?? entry.key}').toString();
                                  final label = (addr['label'] ?? '').toString();
                                  final line = (addr['address_line'] ?? '').toString();
                                  final city = (addr['city'] ?? '').toString();
                                  final display = '${label.isNotEmpty ? '$label: ' : ''}$line${city.isNotEmpty ? ' ($city)' : ''}';
                                  return DropdownMenuItem<String>(
                                    value: idStr,
                                    child: Text(display, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                                  );
                                }),
                                const DropdownMenuItem<String>(
                                  value: '__new__',
                                  child: Text('+ Add a new address', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFFFF6B00))),
                                ),
                              ];
                              final safeVal = dropdownItems.any((it) => it.value == _selectedSavedAddressId)
                                  ? _selectedSavedAddressId
                                  : '__new__';
                              return DropdownButtonFormField<String>(
                                value: safeVal,
                                isExpanded: true,
                                decoration: InputDecoration(
                                  labelText: 'Saved Addresses',
                                  labelStyle: const TextStyle(fontSize: 13),
                                  filled: true,
                                  fillColor: const Color(0xFFF9FAFB),
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                                  ),
                                ),
                                items: dropdownItems,
                                onChanged: (val) {
                                  setState(() {
                                    _selectedSavedAddressId = val;
                                    if (val == '__new__') {
                                      _houseController.clear();
                                      _saveNewAddress = true;
                                    } else {
                                      final match = _savedAddresses.firstWhere(
                                        (a) => a['__uid']?.toString() == val || a['id']?.toString() == val,
                                        orElse: () => <String, dynamic>{},
                                      );
                                      if (match.isNotEmpty) {
                                        _houseController.text = (match['address_line'] ?? '').toString();
                                        if ((match['city'] ?? '').toString().isNotEmpty) {
                                          _streetController.text = match['city'].toString();
                                        }
                                      }
                                      _saveNewAddress = false;
                                    }
                                  });
                                },
                              );
                            }),
                            const SizedBox(height: 12),
                          ],
                          TextFormField(
                            controller: _houseController,
                            minLines: 1,
                            maxLines: 2,
                            validator: (v) => (v == null || v.trim().isEmpty) ? 'House/Flat address is required' : null,
                            decoration: InputDecoration(
                              labelText: 'Flat / House No. / Building Name *',
                              labelStyle: const TextStyle(fontSize: 13),
                              filled: true,
                              fillColor: const Color(0xFFF9FAFB),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _streetController,
                            minLines: 1,
                            maxLines: 2,
                            validator: (v) => (v == null || v.trim().isEmpty) ? 'Street / Area is required' : null,
                            decoration: InputDecoration(
                              labelText: 'Street / Area / Sector (e.g. Phase 7, Mohali) *',
                              labelStyle: const TextStyle(fontSize: 13),
                              filled: true,
                              fillColor: const Color(0xFFF9FAFB),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _landmarkController,
                            minLines: 1,
                            maxLines: 2,
                            decoration: InputDecoration(
                              labelText: 'Landmark (Optional)',
                              labelStyle: const TextStyle(fontSize: 13),
                              filled: true,
                              fillColor: const Color(0xFFF9FAFB),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _phoneController,
                            keyboardType: TextInputType.phone,
                            validator: (v) {
                              final digits = (v ?? '').replaceAll(RegExp(r'\D'), '');
                              return digits.length < 10 ? 'Enter a valid 10-digit phone number' : null;
                            },
                            decoration: InputDecoration(
                              labelText: 'Contact Phone Number *',
                              labelStyle: const TextStyle(fontSize: 13),
                              filled: true,
                              fillColor: const Color(0xFFF9FAFB),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _notesController,
                            minLines: 2,
                            maxLines: 4,
                            decoration: InputDecoration(
                              labelText: 'Special instructions for technician',
                              labelStyle: const TextStyle(fontSize: 13),
                              filled: true,
                              fillColor: const Color(0xFFF9FAFB),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                              ),
                            ),
                          ),
                        ],
                        ),
                      ),
                    ),
                  ),

                  // Apply Coupon Section
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Text('Offers & Coupons', style: ZipBizTypography.headlineSmall),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: ZipBizCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _couponController,
                                  textCapitalization: TextCapitalization.characters,
                                  enabled: _appliedCouponCode == null,
                                  decoration: InputDecoration(
                                    hintText: 'Enter coupon code',
                                    isDense: true,
                                    filled: true,
                                    fillColor: const Color(0xFFF9FAFB),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              SizedBox(
                                height: 42,
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: _appliedCouponCode != null ? Colors.red.shade600 : ZipBizColors.primaryContainer,
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                  onPressed: _isValidatingCoupon
                                      ? null
                                      : (_appliedCouponCode != null ? _removeCoupon : () => _applyCouponCode()),
                                  child: _isValidatingCoupon
                                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                      : Text(_appliedCouponCode != null ? 'Remove' : 'Apply', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                ),
                              ),
                            ],
                          ),
                          if (_couponError != null) ...[
                            const SizedBox(height: 6),
                            Text(_couponError!, style: const TextStyle(color: Colors.red, fontSize: 12, fontWeight: FontWeight.w600)),
                          ] else if (_appliedCouponCode != null && _couponDiscount > 0) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Coupon "$_appliedCouponCode" applied — saved ₹${_couponDiscount.toStringAsFixed(0)}!',
                              style: TextStyle(color: Colors.green.shade700, fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                          ],
                          if (_availableCoupons.isNotEmpty && _appliedCouponCode == null) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: _availableCoupons.map((c) {
                                final code = (c['code'] ?? '').toString().trim();
                                if (code.isEmpty) return const SizedBox.shrink();
                                final val = (c['discount_value'] ?? c['amount'] ?? 0).toString();
                                final type = (c['discount_type'] ?? 'percentage').toString().toLowerCase();
                                final badge = type.contains('percent') ? '$val% OFF' : '₹$val OFF';
                                return ActionChip(
                                  backgroundColor: Colors.purple.shade50,
                                  side: BorderSide(color: Colors.purple.shade200),
                                  label: Text('$code ($badge)', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.purple)),
                                  onPressed: _isValidatingCoupon ? null : () => _applyCouponCode(code),
                                );
                              }).toList(),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  // Payment Mode Selection
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Text('Payment Method', style: ZipBizTypography.headlineSmall),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      children: [
                        if (_enableFull || _enablePartial)
                          ZipBizCard(
                            margin: const EdgeInsets.only(bottom: 8),
                            color: (_paymentMethod == 'razorpay') ? ZipBizColors.primaryFixed.withOpacity(0.2) : Colors.white,
                            border: Border.all(
                              color: (_paymentMethod == 'razorpay') ? ZipBizColors.primaryContainer : ZipBizColors.surfaceContainer,
                            ),
                            onTap: () => setState(() => _paymentMethod = 'razorpay'),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    Radio<String>(
                                      value: 'razorpay',
                                      groupValue: _paymentMethod,
                                      activeColor: ZipBizColors.primaryContainer,
                                      onChanged: (val) => setState(() => _paymentMethod = val!),
                                    ),
                                    const Icon(Icons.credit_card, color: ZipBizColors.primaryContainer),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text('Pay Online', style: ZipBizTypography.labelLarge),
                                          Text('UPI, Cards, Netbanking (100% Secure)', style: ZipBizTypography.bodySmall),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                if (_paymentMethod == 'razorpay' && (_enableFull || _enablePartial)) ...[
                                  const Divider(height: 14),
                                  if (_enableFull)
                                    InkWell(
                                      onTap: () => setState(() => _onlinePaymentMode = 'full_payment'),
                                      child: Row(
                                        children: [
                                          Radio<String>(
                                            value: 'full_payment',
                                            groupValue: _onlinePaymentMode,
                                            activeColor: ZipBizColors.primaryContainer,
                                            onChanged: (val) => setState(() => _onlinePaymentMode = val!),
                                          ),
                                          Expanded(
                                            child: Text(
                                              'Full Payment (₹${grandTotal.toStringAsFixed(0)} now)',
                                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  if (_enablePartial)
                                    InkWell(
                                      onTap: () => setState(() => _onlinePaymentMode = 'partial_payment'),
                                      child: Row(
                                        children: [
                                          Radio<String>(
                                            value: 'partial_payment',
                                            groupValue: _onlinePaymentMode,
                                            activeColor: ZipBizColors.primaryContainer,
                                            onChanged: (val) => setState(() => _onlinePaymentMode = val!),
                                          ),
                                          Expanded(
                                            child: Text(
                                              'Partial Advance (${_partialPercentage.toStringAsFixed(0)}% now: ₹${(grandTotal * (_partialPercentage / 100.0)).toStringAsFixed(0)}, rest on service)',
                                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ],
                            ),
                          ),
                        if (_enableCod)
                          ZipBizCard(
                            margin: const EdgeInsets.only(bottom: 8),
                            color: (_paymentMethod == 'cod') ? ZipBizColors.primaryFixed.withOpacity(0.2) : Colors.white,
                            border: Border.all(
                              color: (_paymentMethod == 'cod') ? ZipBizColors.primaryContainer : ZipBizColors.surfaceContainer,
                            ),
                            onTap: () => setState(() => _paymentMethod = 'cod'),
                            child: Row(
                              children: [
                                Radio<String>(
                                  value: 'cod',
                                  groupValue: _paymentMethod,
                                  activeColor: ZipBizColors.primaryContainer,
                                  onChanged: (val) => setState(() => _paymentMethod = val!),
                                ),
                                const Icon(Icons.payments_outlined, color: ZipBizColors.secondary),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('Cash on Service', style: ZipBizTypography.labelLarge),
                                      Text('Pay after technician completes the job', style: ZipBizTypography.bodySmall),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),

                  // Bill Breakdown
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Text('Payment Summary', style: ZipBizTypography.headlineSmall),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: ZipBizCard(
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Items Total', style: ZipBizTypography.bodySmall),
                              Text('₹${widget.totalPrice.toStringAsFixed(0)}', style: ZipBizTypography.labelLarge),
                            ],
                          ),
                          if (mandatoryList.isNotEmpty)
                            ...mandatoryList.map((mf) => Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(child: Text((mf['title'] ?? 'Mandatory Fee').toString(), style: ZipBizTypography.bodySmall)),
                                  const SizedBox(width: 8),
                                  Text('₹${(double.tryParse('${mf['price'] ?? 0}') ?? 0.0).toStringAsFixed(0)}', style: ZipBizTypography.labelLarge),
                                ],
                              ),
                            ))
                          else if (customFee > 0) ...[
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(child: Text(customFeeLabel, style: ZipBizTypography.bodySmall)),
                                const SizedBox(width: 8),
                                Text('₹${customFee.toStringAsFixed(0)}', style: ZipBizTypography.labelLarge),
                              ],
                            ),
                          ],
                          ...adminFees.map((af) => Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(child: Text((af['label'] ?? 'Platform Fee').toString(), style: ZipBizTypography.bodySmall)),
                                const SizedBox(width: 8),
                                Text('₹${(double.tryParse('${af['amount'] ?? 0}') ?? 0.0).toStringAsFixed(0)}', style: ZipBizTypography.labelLarge),
                              ],
                            ),
                          )),
                          if (_couponDiscount > 0)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text('Coupon Discount', style: ZipBizTypography.bodySmall.copyWith(color: Colors.green.shade700)),
                                  Text('-₹${_couponDiscount.toStringAsFixed(0)}', style: ZipBizTypography.labelLarge.copyWith(color: Colors.green.shade700)),
                                ],
                              ),
                            ),
                          const Divider(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Grand Total', style: ZipBizTypography.headlineSmall.copyWith(fontSize: 16)),
                              Text('₹${grandTotal.toStringAsFixed(0)}', style: ZipBizTypography.headlineSmall.copyWith(color: ZipBizColors.primary, fontWeight: FontWeight.bold)),
                            ],
                          ),
                          if (_paymentMethod == 'razorpay' && _onlinePaymentMode == 'partial_payment') ...[
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text('Payable Online Now (${_partialPercentage.toStringAsFixed(0)}%)', style: ZipBizTypography.bodySmall.copyWith(color: ZipBizColors.primaryContainer, fontWeight: FontWeight.w700)),
                                Text('₹${payableNow.toStringAsFixed(0)}', style: ZipBizTypography.labelLarge.copyWith(color: ZipBizColors.primaryContainer)),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text('Balance Due on Service', style: ZipBizTypography.bodySmall),
                                Text('₹${balanceLater.toStringAsFixed(0)}', style: ZipBizTypography.labelLarge),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
            ),
          ),

          // Bottom Action Button
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              decoration: BoxDecoration(
                color: Colors.white,
                border: const Border(top: BorderSide(color: Color(0xFFF0EDED), width: 1)),
                boxShadow: [
                  BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 10, offset: const Offset(0, -3)),
                ],
              ),
              child: Row(
                children: [
                  if (_currentStep == 3) ...[
                    IconButton(
                      icon: const Icon(Icons.arrow_back),
                      onPressed: () => setState(() => _currentStep = 2),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: ZipBizButton(
                      height: 50,
                      text: (_currentStep == 2)
                          ? 'Continue to Address & Payment'
                          : (_paymentMethod == 'razorpay')
                              ? 'Pay ₹${payableNow.toStringAsFixed(0)} Online'
                              : 'Confirm Booking (Pay on Service)',
                      isLoading: _isProcessingBooking,
                      onPressed: () {
                        if (_currentStep == 2) {
                          setState(() => _currentStep = 3);
                        } else {
                          _proceedToBooking();
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepItem(int stepNum, String title, {required bool isDone, required bool isActive}) {
    Color circleBg = Colors.grey.shade300;
    Color circleFg = Colors.grey.shade700;
    if (isDone) {
      circleBg = ZipBizColors.statusOpen;
      circleFg = Colors.white;
    } else if (isActive) {
      circleBg = ZipBizColors.primaryContainer;
      circleFg = Colors.white;
    }

    return Row(
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(color: circleBg, shape: BoxShape.circle),
          alignment: Alignment.center,
          child: isDone
              ? const Icon(Icons.check, size: 14, color: Colors.white)
              : Text('$stepNum', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: circleFg)),
        ),
        const SizedBox(width: 6),
        Text(
          title,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
            color: isActive ? ZipBizColors.primary : Colors.grey.shade700,
          ),
        ),
      ],
    );
  }
}
