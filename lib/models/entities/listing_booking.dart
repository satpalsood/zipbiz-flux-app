import 'dart:convert';

import '../../common/constants.dart';
import '../../services/service_config.dart';

class ListingBooking {
  String? id;
  String? title;
  String? featuredImage;
  String? status;
  String? price;
  String? createdDate;
  String? orderId;
  String? orderRef;
  String? orderStatus;
  String? paymentMethod;
  String? paymentMode;
  Map<String, String?> adults = {};
  List<Map<String, String>> services = [];
  Map<String, dynamic> rawComment = {};
  Map<String, dynamic>? address;
  String? timeSlot;
  String? bookingDate;
  String? hours;
  String? startOtp;
  String? finishOtp;
  String? vendorName;
  String? vendorPhone;
  String? customerPhone;
  String? invoiceUrl;
  String? couponCode;
  String? cancellationReason;
  bool isVendorConfirmed = false;
  bool canCancel = true;
  List<Map<String, dynamic>> adminFees = [];
  List<Map<String, dynamic>> vendorFees = [];
  double servicesSubtotal = 0.0;
  double vendorFee = 0.0;
  double platformFee = 0.0;
  double discountAmount = 0.0;
  double totalPrice = 0.0;
  double advancePaid = 0.0;
  double balanceDue = 0.0;

  ListingBooking(
      this.title,
      this.featuredImage,
      this.status,
      this.price,
      this.createdDate,
      this.adults,
      this.services,
      this.orderId,
      this.orderStatus,
      {this.id,
      this.orderRef,
      this.paymentMethod,
      this.paymentMode,
      this.address,
      this.timeSlot,
      this.bookingDate,
      this.hours,
      this.startOtp,
      this.finishOtp,
      this.vendorName,
      this.vendorPhone,
      this.customerPhone,
      this.invoiceUrl,
      this.couponCode,
      this.cancellationReason,
      this.isVendorConfirmed = false,
      this.canCancel = true,
      this.servicesSubtotal = 0.0,
      this.vendorFee = 0.0,
      this.platformFee = 0.0,
      this.discountAmount = 0.0,
      this.totalPrice = 0.0,
      this.advancePaid = 0.0,
      this.balanceDue = 0.0});

  static String _resolveImg(dynamic raw) {
    final s = (raw ?? '').toString().trim();
    if (s.isEmpty || s == kDefaultImage) return '';
    if (s.startsWith('http://') || s.startsWith('https://')) return s;
    final base = ServerConfig().url.replaceAll(RegExp(r'/$'), '');
    return '$base/${s.replaceFirst(RegExp(r'^/+'), '')}';
  }

  ListingBooking.fromJson(Map json) {
    id = json['id']?.toString() ?? json['booking_id']?.toString() ?? json['order_id']?.toString();
    orderId = json['order_id']?.toString();
    orderRef = json['order_ref']?.toString() ?? (id != null ? 'ZB-${id!.padLeft(5, '0')}' : '');

    final listingMap = json['listing'] is Map ? Map<String, dynamic>.from(json['listing']) : null;
    title = (listingMap?['title'] ?? json['title'] ?? 'Service Booking').toString().replaceAll('&#8217;', "'");

    final rawFeat = listingMap?['featured_image_url'] ?? listingMap?['logo_url'] ?? listingMap?['featured_image'] ?? json['featured_image_url'] ?? json['featured_image'];
    final resolvedImg = _resolveImg(rawFeat);
    featuredImage = resolvedImg.isNotEmpty ? resolvedImg : null;

    status = json['status']?.toString();
    totalPrice = double.tryParse((json['total_price'] ?? json['price'] ?? '0').toString()) ?? 0.0;
    price = (json['total_price'] ?? json['price'] ?? '0').toString();
    createdDate = (json['created_at'] ?? json['created'] ?? '').toString();
    orderStatus = (json['payment_status'] ??
            (json['order'] is Map ? json['order']['payment_status'] : null) ??
            json['order_status'] ??
            'unpaid')
        .toString();
    paymentMethod = json['payment_method']?.toString();
    paymentMode = json['payment_mode']?.toString();
    invoiceUrl = json['invoice_url']?.toString();
    couponCode = json['coupon_code']?.toString();
    cancellationReason = json['cancellation_reason']?.toString();

    vendorFee = double.tryParse((json['vendor_fee'] ?? '0').toString()) ?? 0.0;
    platformFee = double.tryParse((json['platform_fee'] ?? '0').toString()) ?? 0.0;
    discountAmount = double.tryParse((json['discount_amount'] ?? '0').toString()) ?? 0.0;
    advancePaid = double.tryParse((json['advance_paid'] ?? '0').toString()) ?? 0.0;
    balanceDue = double.tryParse((json['balance_due'] ?? '0').toString()) ?? 0.0;
    if (json['services_subtotal'] != null) {
      servicesSubtotal = double.tryParse(json['services_subtotal'].toString()) ?? 0.0;
    }

    final rawAdminFees = json['admin_fees'] ?? json['platform_fee_breakdown'];
    if (rawAdminFees is List) {
      adminFees = rawAdminFees.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    final rawVendorFees = json['vendor_fees'] ?? json['vendor_fee_breakdown'];
    if (rawVendorFees is List) {
      vendorFees = rawVendorFees.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }

    final stLower = (status ?? '').toLowerCase();
    isVendorConfirmed = json['is_vendor_confirmed'] == true ||
        stLower == 'accepted' ||
        stLower == 'approved' ||
        stLower == 'confirmed' ||
        stLower == 'in_progress' ||
        stLower == 'completed';
    canCancel = json['can_cancel'] == true ||
        (json['can_cancel'] == null && !stLower.contains('complete') && !stLower.contains('cancel') && !stLower.contains('reject'));

    final vendorMap = json['vendor'] is Map ? Map<String, dynamic>.from(json['vendor']) : null;
    vendorName = isVendorConfirmed ? (vendorMap?['name']?.toString() ?? json['vendor_name']?.toString()) : null;
    vendorPhone = isVendorConfirmed ? (vendorMap?['phone']?.toString() ?? json['vendor_phone']?.toString()) : null;
    customerPhone = json['customer_phone']?.toString();

    Map commentJson = {};
    if (json['comment'] != null) {
      if (json['comment'] is String && (json['comment'] as String).trim().isNotEmpty) {
        try {
          final parsed = jsonDecode(json['comment']);
          if (parsed is Map) {
            commentJson = parsed;
          }
        } catch (_) {}
      } else if (json['comment'] is Map) {
        commentJson = json['comment'];
      }
    }

    if (commentJson.isNotEmpty) {
      rawComment = Map<String, dynamic>.from(commentJson);
      if (commentJson['address'] is Map) {
        address = Map<String, dynamic>.from(commentJson['address']);
      }
      timeSlot = commentJson['time_slot']?.toString() ?? commentJson['slot']?.toString();
      bookingDate = commentJson['date']?.toString() ?? commentJson['booking_date']?.toString();
      hours = commentJson['hours']?.toString() ?? commentJson['duration']?.toString();
    }

    if (address == null && json['address'] is Map) {
      address = Map<String, dynamic>.from(json['address']);
    }
    if (address == null && (json['customer_address'] ?? '').toString().isNotEmpty) {
      address = {
        'address': json['customer_address'].toString(),
        if ((json['customer_area'] ?? '').toString().isNotEmpty) 'area': json['customer_area'].toString(),
        if ((listingMap?['friendly_address'] ?? '').toString().isNotEmpty) 'city': listingMap!['friendly_address'].toString(),
      };
    }

    timeSlot ??= json['time_slot']?.toString() ?? json['slot']?.toString();
    bookingDate ??= (json['booking_date'] ?? json['date'] ?? json['date_start'])?.toString();
    if (bookingDate != null && bookingDate!.contains('T')) {
      bookingDate = bookingDate!.split('T').first;
    }
    hours ??= json['hours']?.toString() ?? json['duration']?.toString();
    startOtp ??= json['start_otp']?.toString() ?? commentJson['start_otp']?.toString();
    finishOtp ??= json['finish_otp']?.toString() ?? commentJson['finish_otp']?.toString();

    if (paymentMethod == null || paymentMethod!.isEmpty) {
      paymentMethod = commentJson['payment_method']?.toString() ??
          commentJson['billing_details']?['payment_method']?.toString() ??
          json['billing_details']?['payment_method']?.toString();
    }

    if (commentJson['adults'] != null) {
      adults['adults'] = commentJson['adults']?.toString();
    }
    if (commentJson['tickets'] != null) {
      adults['tickets'] = commentJson['tickets']?.toString();
    }

    final laravelSvcList = json['service_items'];
    if (laravelSvcList is List) {
      for (var item in laravelSvcList) {
        if (item is Map) {
          final qty = int.tryParse((item['quantity'] ?? item['guests'] ?? item['countable'] ?? '1').toString()) ?? 1;
          final nested = item['service'] is Map ? Map<String, dynamic>.from(item['service']) : null;
          final unitPrice = double.tryParse((item['price'] ?? nested?['price'] ?? '0').toString()) ?? 0.0;
          final svcName = (item['name'] ?? item['title'] ?? item['service_name'] ?? nested?['name'] ?? nested?['title'] ?? 'Service').toString();
          servicesSubtotal += unitPrice * qty;
          services.add({
            'id': (item['id'] ?? '').toString(),
            'name': svcName,
            'price': unitPrice.toStringAsFixed(0),
            'quantity': qty.toString(),
          });
        }
      }
    }

    final svcList = commentJson['service'];
    if (services.isEmpty && svcList is List) {
      for (var item in svcList) {
        if (item is Map) {
          final sName = item['service'] is Map
              ? item['service']['name']?.toString()
              : item['name']?.toString();
          final sPrice = item['service'] is Map
              ? item['service']['price']?.toString()
              : item['price']?.toString();
          services.add({
            'name': sName ?? '',
            'price': sPrice ?? '',
            'quantity': '1',
          });
        }
      }
    }
  }
}
