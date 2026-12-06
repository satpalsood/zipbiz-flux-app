import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../common/constants.dart';
import '../../models/entities/category.dart';
import '../../models/entities/menu_price.dart';
import '../../models/entities/product.dart';
import '../../models/entities/user.dart';
import '../../services/service_config.dart';

class ZipBizApiService {
  static final ZipBizApiService _instance = ZipBizApiService._internal();
  factory ZipBizApiService() => _instance;
  ZipBizApiService._internal();

  String get _baseUrl => '${ServerConfig().url}/api/v1';

  Map<String, String> _getHeaders(User? user) {
    final headers = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (user != null && (user.cookie?.isNotEmpty ?? false)) {
      headers['Authorization'] = 'Bearer ${user.cookie}';
      headers['User-Cookie'] = user.cookie!;
    }
    if (user != null && user.id != null) {
      headers['X-User-ID'] = user.id.toString();
    }
    return headers;
  }

  /// Resolve relative or localhost media URLs against ServerConfig().url
  String resolveMediaUrl(dynamic raw) {
    final s = (raw ?? '').toString().trim();
    if (s.isEmpty) return '';
    final base = ServerConfig().url.replaceAll(RegExp(r'/$'), '');
    if (RegExp(r'^https?://(127\.0\.0\.1|localhost)(:\d+)?', caseSensitive: false).hasMatch(s)) {
      return s.replaceFirst(RegExp(r'^https?://(127\.0\.0\.1|localhost)(:\d+)?', caseSensitive: false), base);
    }
    if (s.startsWith('http://') || s.startsWith('https://')) {
      return s;
    }
    final clean = s.replaceFirst(RegExp(r'^/+'), '');
    return '$base/$clean';
  }

  /// Map Laravel listing JSON to FluxStore Product
  Product mapLaravelListingToProduct(Map<String, dynamic> item) {
    final idStr = (item['id'] ?? '').toString();
    final title = (item['title'] ?? item['name'] ?? '').toString();
    final slug = (item['slug'] ?? '').toString();
    final desc = (item['description'] ?? item['tagline'] ?? '').toString();

    final img = resolveMediaUrl(item['featured_image_url'] ?? item['featured_image']);
    final rawLogo = resolveMediaUrl(item['logo_url'] ?? item['logo']);
    final logoUrl = (rawLogo.isNotEmpty && rawLogo != img) ? rawLogo : '';

    final gallery = <String>[];
    final rawGallery = item['gallery_urls'] ?? item['gallery'];
    if (rawGallery is List) {
      for (final g in rawGallery) {
        final gs = resolveMediaUrl(g);
        if (gs.isNotEmpty && !gallery.contains(gs)) gallery.add(gs);
      }
    }
    if (img.isNotEmpty && !gallery.contains(img)) {
      gallery.insert(0, img);
    }

    dynamic catMap = item['category'];
    if (catMap == null && item['categories'] is List && (item['categories'] as List).isNotEmpty) {
      catMap = (item['categories'] as List).first;
    }
    final cats = <Category>[];
    String catName = '';
    if (catMap is Map) {
      catName = (catMap['name'] ?? '').toString();
      cats.add(Category(
        id: (catMap['id'] ?? '').toString(),
        name: catName,
        slug: (catMap['slug'] ?? '').toString(),
        image: resolveMediaUrl(catMap['image_url'] ?? catMap['image']),
        subCategories: const [],
      ));
    }

    final rawServices = (item['services'] ?? item['service_items'] ?? []) as List? ?? [];
    final Map<String, List<Map<String, dynamic>>> groupedServices = {};
    double minServicePrice = 0.0;
    for (final s in rawServices) {
      if (s is Map) {
        final sPrice = double.tryParse((s['price'] ?? '0').toString()) ?? 0.0;
        if (sPrice > 0 && (minServicePrice == 0.0 || sPrice < minServicePrice)) {
          minServicePrice = sPrice;
        }
        final group = (s['section_title'] ?? s['category_name'] ?? 'Services').toString().trim();
        final key = group.isEmpty ? 'Services' : group;
        final svcImg = resolveMediaUrl(s['image_url'] ?? s['image'] ?? s['thumb']);
        groupedServices.putIfAbsent(key, () => []).add({
          'id': s['id'],
          'name': s['name'] ?? s['title'] ?? 'Service',
          'price': sPrice.toString(),
          'description': s['description'] ?? '',
          'duration_minutes': s['duration_minutes'],
          'bookable': 'on',
          'image': svcImg,
          'thumb': svcImg,
          'allow_quantity': s['allow_quantity'] == true || s['allow_quantity'] == 1,
          'price_type': s['price_type'] ?? 'one_time',
        });
      }
    }

    final listingMenus = groupedServices.entries.map((e) {
      return ListingMenu.fromJson({
        'menu_title': e.key,
        'menu_elements': e.value,
      });
    }).toList();

    final minBookingVal = double.tryParse((item['min_booking_value'] ?? '0').toString()) ?? 0.0;
    final priceMin = double.tryParse((item['price_min'] ?? '0').toString()) ?? 0.0;
    final effectiveMinPrice = minServicePrice > 0
        ? minServicePrice
        : (priceMin > 0 ? priceMin : minBookingVal);
    final displayPrice = effectiveMinPrice > 0 ? effectiveMinPrice.toStringAsFixed(0) : '0';

    final friendlyAddr = (item['friendly_address'] ?? item['address'] ?? '').toString();
    final rawLocationsList = (item['locations'] is List) ? (item['locations'] as List) : [];
    final locationEntries = <Map<String, dynamic>>[];
    for (final loc in rawLocationsList) {
      if (loc is Map) {
        locationEntries.add({
          'id': loc['id'],
          'name': (loc['name'] ?? '').toString(),
          'slug': (loc['slug'] ?? '').toString(),
        });
      }
    }
    if (locationEntries.isEmpty && item['location'] is Map) {
      final loc = item['location'] as Map;
      locationEntries.add({
        'id': loc['id'],
        'name': (loc['name'] ?? '').toString(),
        'slug': (loc['slug'] ?? '').toString(),
      });
    }
    final showFaq = item['show_faq'] != false && item['show_faqs'] != false;
    final isAccepting = item['effective_accepting_orders'] != false && item['is_accepting_orders'] != false;
    final metaData = <Map<String, dynamic>>[
      {'key': '_friendly_address', 'value': friendlyAddr},
      {'key': '_locations', 'value': jsonEncode(locationEntries)},
      {'key': '_logo_url', 'value': logoUrl},
      {'key': '_listing_type', 'value': item['listing_type'] ?? 'doorstep'},
      {'key': '_min_booking_value', 'value': minBookingVal.toString()},
      {'key': '_booking_status', 'value': isAccepting ? 'on' : 'off'},
      if (item['vendor'] is Map && item['vendor']['id'] != null)
        {'key': '_vendor_id', 'value': item['vendor']['id'].toString()},
      if (item['admin_fees'] != null)
        {'key': '_admin_fees', 'value': jsonEncode(item['admin_fees'])},
      if (item['payment_settings'] != null)
        {'key': '_payment_settings', 'value': jsonEncode(item['payment_settings'])},
      if ((item['tagline'] ?? '').toString().isNotEmpty)
        {'key': '_tagline', 'value': item['tagline'].toString()},
      if (item['badges'] != null)
        {'key': '_badges', 'value': jsonEncode(item['badges'])},
      if (item['mandatory_fees'] != null)
        {'key': '_mandatory_fees', 'value': jsonEncode(item['mandatory_fees'])},
      if (item['opening_hours'] != null)
        {'key': '_opening_hours', 'value': jsonEncode(item['opening_hours'])},
      if (item['availability_schedule'] != null)
        {'key': '_availability_schedule', 'value': jsonEncode(item['availability_schedule'])},
      if (item['features'] != null)
        {'key': '_features', 'value': jsonEncode(item['features'])},
      {'key': '_show_coupons', 'value': item['show_coupons'] == false ? '0' : '1'},
      {'key': '_is_verified_buyer', 'value': item['is_verified_buyer'] == true ? '1' : '0'},
      if (item['coupons'] != null)
        {'key': '_coupons', 'value': jsonEncode(item['coupons'])},
      if (showFaq && item['faqs'] != null)
        {'key': '_faq', 'value': jsonEncode(item['faqs'])},
      if (item['faqs'] != null)
        {'key': 'show_faq', 'value': showFaq ? '1' : '0'},
      if (item['allow_inquiry_form'] != null)
        {'key': '_allow_inquiry_form', 'value': item['allow_inquiry_form'] == true ? '1' : '0'},
      if (item['services'] != null || item['service_items'] != null)
        {'key': '_laravel_services', 'value': jsonEncode(rawServices)},
    ];

    final p = Product.empty(idStr);
    p.listingType = true;
    p.name = title;
    p.description = desc;
    p.permalink = '${ServerConfig().url}/listings/${slug.isNotEmpty ? slug : idStr}';
    p.imageFeature = img;
    p.vendorAdminImageFeature = logoUrl;
    p.images = gallery;
    p.price = displayPrice;
    p.regularPrice = displayPrice;
    p.averageRating = double.tryParse((item['average_rating'] ?? '4.8').toString()) ?? 4.8;
    p.ratingCount = int.tryParse((item['reviews_count'] ?? '0').toString()) ?? 0;
    p.totalReview = p.ratingCount;
    p.categoryName = catName;
    p.categories = cats;
    if (cats.isNotEmpty) {
      p.categoryId = cats.first.id;
    }
    p.location = friendlyAddr;
    p.listingMenu = listingMenus;
    p.metaData = metaData;
    return p;
  }

  /// Fetch active listings from Laravel /api/v1/listings
  Future<List<Product>> fetchListings({
    String? search,
    String? category,
    String? location,
    bool? featured,
    int page = 1,
    int perPage = 20,
  }) async {
    final params = <String, String>{
      'page': page.toString(),
      'per_page': perPage.toString(),
    };
    if (search != null && search.trim().isNotEmpty) {
      params['search'] = search.trim();
    }
    if (category != null && category.trim().isNotEmpty) {
      params['category'] = category.trim();
    }
    if (location != null && location.trim().isNotEmpty) {
      params['location'] = location.trim();
    }
    if (featured == true) {
      params['featured'] = '1';
    }

    final uri = Uri.parse('$_baseUrl/listings').replace(queryParameters: params);
    final response = await http.get(uri, headers: {'Accept': 'application/json'});
    if (response.statusCode == 200) {
      final decoded = jsonDecode(response.body);
      final list = decoded is Map ? (decoded['data'] as List? ?? []) : [];
      return list
          .whereType<Map>()
          .map((e) => mapLaravelListingToProduct(Map<String, dynamic>.from(e)))
          .toList();
    }
    return [];
  }

  /// Fetch admin-configured service areas from Laravel /api/v1/locations
  Future<List<Map<String, dynamic>>> fetchLocations() async {
    try {
      final uri = Uri.parse('$_baseUrl/locations');
      final response = await http.get(uri, headers: {'Accept': 'application/json'});
      if (response.statusCode == 200) {
        final decoded = _safeJsonDecode(response);
        final list = decoded['data'] is List ? (decoded['data'] as List) : [];
        return list.whereType<Map>().map((l) => Map<String, dynamic>.from(l)).toList();
      }
    } catch (_) {}
    return [];
  }

  /// Fetch categories from Laravel /api/v1/categories
  Future<List<Category>> fetchCategories() async {
    final uri = Uri.parse('$_baseUrl/categories');
    final response = await http.get(uri, headers: {'Accept': 'application/json'});
    if (response.statusCode == 200) {
      final decoded = jsonDecode(response.body);
      final list = decoded is Map ? (decoded['data'] as List? ?? []) : [];
      return list.whereType<Map>().map<Category>((c) {
        return Category(
          id: (c['id'] ?? '').toString(),
          name: (c['name'] ?? '').toString(),
          slug: (c['slug'] ?? '').toString(),
          totalProduct: int.tryParse((c['listings_count'] ?? '0').toString()) ?? 0,
          image: resolveMediaUrl(c['image_url'] ?? c['image'] ?? ''),
          subCategories: const [],
        );
      }).toList();
    }
    return [];
  }

  /// Fetch Admin-configured Platform Fees & Payment Settings from /api/v1/home-config
  Future<Map<String, dynamic>> getPlatformConfig() async {
    try {
      final uri = Uri.parse('$_baseUrl/home-config');
      final response = await http.get(uri, headers: {'Accept': 'application/json'});
      if (response.statusCode == 200) {
        final decoded = _safeJsonDecode(response);
        final data = decoded['data'] is Map ? Map<String, dynamic>.from(decoded['data']) : <String, dynamic>{};
        return data;
      }
    } catch (_) {}
    return {};
  }

  /// Fetch Admin-configured Home Slideshow Banners & Exclusive Offers
  Future<Map<String, List<Map<String, dynamic>>>> getHomeConfig() async {
    try {
      final uri = Uri.parse('$_baseUrl/home-config');
      final response = await http.get(uri, headers: {'Accept': 'application/json'});
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        final data = decoded is Map ? (decoded['data'] ?? {}) : {};
        final rawSlides = (data['slides'] as List? ?? []);
        final rawOffers = (data['offers'] as List? ?? []);
        return {
          'slides': rawSlides.whereType<Map>().map((s) {
            final m = Map<String, dynamic>.from(s);
            m['image_url'] = resolveMediaUrl(m['image_url'] ?? m['image']);
            return m;
          }).toList(),
          'offers': rawOffers.whereType<Map>().map((o) {
            final m = Map<String, dynamic>.from(o);
            m['image_url'] = resolveMediaUrl(m['image_url'] ?? m['image']);
            return m;
          }).toList(),
        };
      }
    } catch (_) {}
    return {'slides': [], 'offers': []};
  }

  Map<String, dynamic> _safeJsonDecode(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    } catch (_) {}
    return {
      'success': false,
      'message': 'Server returned HTTP ${response.statusCode}',
    };
  }

  User _mapLaravelUser(Map<String, dynamic> u, String token) {
    final role = (u['role'] ?? 'customer').toString().toLowerCase();
    final fullName = (u['name'] ?? 'User').toString();
    final parts = fullName.split(' ');
    final user = User.init(
      id: (u['id'] ?? '').toString(),
      loggedIn: true,
      name: fullName,
      firstName: parts.isNotEmpty ? parts.first : fullName,
      lastName: parts.length > 1 ? parts.sublist(1).join(' ') : '',
      username: (u['username'] ?? u['email'] ?? '').toString(),
      email: (u['email'] ?? '').toString(),
      phoneNumber: (u['phone'] ?? '').toString(),
      cookie: token,
      picture: (u['avatar'] ?? '').toString(),
    );
    user.role = role;
    user.isVender = role == 'vendor' || role == 'admin' || role == 'owner';
    return user;
  }

  /// Login via Laravel /api/v1/auth/login
  Future<User?> loginUser({required String username, required String password}) async {
    final url = Uri.parse('$_baseUrl/auth/login');
    final response = await http.post(
      url,
      headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
      body: jsonEncode({
        'email': username.trim(),
        'login': username.trim(),
        'password': password,
      }),
    );
    final decoded = jsonDecode(response.body);
    if (response.statusCode == 200 && decoded['success'] == true) {
      final data = decoded['data'] ?? decoded;
      final token = (data['token'] ?? decoded['token'] ?? '').toString();
      final userMap = Map<String, dynamic>.from(data['user'] ?? data);
      return _mapLaravelUser(userMap, token);
    }
    throw Exception(decoded['message'] ?? 'Invalid email or password');
  }

  /// Register via Laravel /api/v1/auth/register
  Future<User?> registerUser({
    required String name,
    required String email,
    required String password,
    String? phone,
    bool isVendor = false,
  }) async {
    final url = Uri.parse('$_baseUrl/auth/register');
    final response = await http.post(
      url,
      headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
      body: jsonEncode({
        'name': name.trim(),
        'email': email.trim(),
        'password': password,
        'password_confirmation': password,
        if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
        'role': isVendor ? 'vendor' : 'customer',
      }),
    );
    final decoded = jsonDecode(response.body);
    if ((response.statusCode == 200 || response.statusCode == 201) && decoded['success'] == true) {
      final data = decoded['data'] ?? decoded;
      final token = (data['token'] ?? decoded['token'] ?? '').toString();
      final userMap = Map<String, dynamic>.from(data['user'] ?? data);
      return _mapLaravelUser(userMap, token);
    }
    throw Exception(decoded['message'] ?? 'Registration failed');
  }

  /// Fetch current user profile by Sanctum Bearer token
  Future<User?> getUserByToken(String token) async {
    final url = Uri.parse('$_baseUrl/auth/profile');
    final response = await http.get(
      url,
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );
    if (response.statusCode == 200) {
      final decoded = jsonDecode(response.body);
      if (decoded['success'] == true) {
        final raw = decoded['data'] ?? decoded['user'];
        if (raw is Map) {
          return _mapLaravelUser(Map<String, dynamic>.from(raw), token);
        }
      }
    }
    return null;
  }

  /// Fetch listing details (with date-aware slots, mandatory fees, FAQs, reviews, coupons, verified buyer flag)
  Future<Map<String, dynamic>> getListingDetail(dynamic idOrSlug, {String? date, User? user}) async {
    final dateQuery = (date != null && date.isNotEmpty) ? '?date=$date' : '';
    final url = Uri.parse('$_baseUrl/listings/$idOrSlug$dateQuery');
    final response = await http.get(
      url,
      headers: user != null ? _getHeaders(user) : {'Accept': 'application/json'},
    );
    final data = _safeJsonDecode(response);
    if (response.statusCode == 200 && data['success'] == true) {
      return Map<String, dynamic>.from(data['data'] ?? {});
    }
    throw Exception(data['message'] ?? 'Failed to load listing details');
  }

  /// Fetch reviews for a listing (plus is_verified_buyer flag when signed in)
  Future<Map<String, dynamic>> getListingReviews(int listingId, {User? user}) async {
    final url = Uri.parse('$_baseUrl/listings/$listingId/reviews');
    final response = await http.get(
      url,
      headers: user != null ? _getHeaders(user) : {'Accept': 'application/json'},
    );
    final data = _safeJsonDecode(response);
    if (response.statusCode == 200 && data['success'] == true) {
      return data;
    }
    return {'success': false, 'data': [], 'is_verified_buyer': false, 'reviews_count': 0};
  }

  /// Submit a verified buyer review for a listing
  Future<Map<String, dynamic>> submitListingReview({
    required User user,
    required int listingId,
    required int rating,
    required String comment,
  }) async {
    final url = Uri.parse('$_baseUrl/listings/$listingId/reviews');
    final response = await http.post(
      url,
      headers: _getHeaders(user),
      body: jsonEncode({
        'rating': rating,
        'comment': comment.trim(),
      }),
    );
    final data = _safeJsonDecode(response);
    if ((response.statusCode == 200 || response.statusCode == 201) && data['success'] == true) {
      return Map<String, dynamic>.from(data['data'] ?? {});
    }
    throw Exception(data['message'] ?? 'Only verified buyers can submit a review.');
  }

  /// Validate a coupon code for a listing and subtotal
  Future<Map<String, dynamic>> validateCoupon({
    required String code,
    required int listingId,
    required double subtotal,
  }) async {
    final url = Uri.parse('$_baseUrl/coupons/validate');
    final response = await http.post(
      url,
      headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
      body: jsonEncode({
        'code': code,
        'listing_id': listingId,
        'subtotal': subtotal,
      }),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 200 && data['success'] == true) {
      return Map<String, dynamic>.from(data);
    }
    throw Exception(data['message'] ?? 'Invalid coupon code');
  }

  /// Get saved customer addresses
  Future<List<Map<String, dynamic>>> getSavedAddresses(User user) async {
    final url = Uri.parse('$_baseUrl/addresses');
    final response = await http.get(url, headers: _getHeaders(user));
    final data = jsonDecode(response.body);
    if (response.statusCode == 200 && data['success'] == true) {
      final list = data['data'] as List? ?? [];
      return list.map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return [];
  }

  /// Save a new customer address
  Future<Map<String, dynamic>> saveAddress({
    required User user,
    required String addressLine,
    String? label,
    String? city,
    String? phone,
    bool isDefault = false,
  }) async {
    final url = Uri.parse('$_baseUrl/addresses');
    final response = await http.post(
      url,
      headers: _getHeaders(user),
      body: jsonEncode({
        'label': label,
        'address_line': addressLine,
        'city': city,
        'phone': phone,
        'is_default': isDefault,
      }),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode >= 200 && response.statusCode < 300 && data['success'] == true) {
      return Map<String, dynamic>.from(data['data'] ?? {});
    }
    throw Exception(data['message'] ?? 'Failed to save address');
  }

  List<Map<String, dynamic>> _serializeSelectedServices(List<dynamic> services) {
    return services.map<Map<String, dynamic>>((s) {
      if (s is Map) {
        return {
          if (s['id'] != null) 'id': int.tryParse(s['id'].toString()) ?? s['id'],
          'name': (s['name'] ?? s['title'] ?? 'Service').toString(),
          'price': double.tryParse((s['price'] ?? '0').toString()) ?? 0.0,
          'quantity': int.tryParse((s['quantity'] ?? s['qty'] ?? '1').toString()) ?? 1,
        };
      }
      return {'id': s, 'quantity': 1};
    }).toList();
  }

  /// Create booking with server-side pricing, fees, coupons, and slot capacity validation
  Future<Map<String, dynamic>> createBooking({
    required User user,
    required int listingId,
    required String date,
    required String timeSlot,
    required List<dynamic> services,
    required Map<String, dynamic> address,
    String notes = '',
    String paymentMethod = 'cod',
    String paymentMode = 'pay_after_service',
    String? couponCode,
    bool saveNewAddress = false,
    String? newAddressLabel,
    String? razorpayOrderId,
    String? razorpayPaymentId,
    String? razorpaySignature,
    bool requireVerifiedPayment = false,
  }) async {
    final url = Uri.parse('$_baseUrl/bookings');
    final selectedServices = _serializeSelectedServices(services);

    final rawStreet = (address['street'] ?? address['address_line'] ?? address['address'] ?? '').toString().trim();
    final rawHouse = (address['house'] ?? '').toString().trim();
    final rawArea = (address['area'] ?? address['friendly_address'] ?? '').toString().trim();
    final fullAddress = [rawHouse, rawStreet, rawArea].where((e) => e.isNotEmpty).join(', ');
    final safeEmail = ((address['email'] ?? user.email ?? '').toString().trim().isNotEmpty)
        ? (address['email'] ?? user.email).toString().trim()
        : 'customer@zipbiz.in';
    final safePhone = ((address['phone'] ?? user.phoneNumber ?? '').toString().trim().isNotEmpty)
        ? (address['phone'] ?? user.phoneNumber).toString().trim()
        : '9999999999';

    final body = jsonEncode({
      'listing_id': listingId,
      'booking_date': date,
      'start_time': timeSlot,
      'time_slot': timeSlot,
      'selected_services': selectedServices,
      'customer_name': address['name'] ?? user.name ?? 'Customer',
      'customer_email': safeEmail,
      'customer_phone': safePhone,
      'customer_area': rawArea,
      'customer_address': fullAddress.isNotEmpty ? fullAddress : 'Customer Address',
      'customer_city': address['city'] ?? '',
      'notes': notes,
      'payment_method': paymentMethod,
      'payment_mode': paymentMode,
      if (couponCode != null && couponCode.isNotEmpty) 'coupon_code': couponCode,
      'save_new_address': saveNewAddress,
      if (newAddressLabel != null && newAddressLabel.isNotEmpty) 'new_address_label': newAddressLabel,
      if (razorpayOrderId != null && razorpayOrderId.isNotEmpty) 'razorpay_order_id': razorpayOrderId,
      if (razorpayPaymentId != null && razorpayPaymentId.isNotEmpty) 'razorpay_payment_id': razorpayPaymentId,
      if (razorpaySignature != null && razorpaySignature.isNotEmpty) 'razorpay_signature': razorpaySignature,
      if (requireVerifiedPayment) 'require_verified_payment': true,
    });

    final response = await http.post(url, headers: _getHeaders(user), body: body);
    final data = _safeJsonDecode(response);

    if (response.statusCode >= 200 && response.statusCode < 300 && data['success'] == true) {
      return data['data'] ?? {};
    } else {
      throw Exception(data['message'] ?? 'Failed to create booking (HTTP ${response.statusCode})');
    }
  }

  /// Get single booking details
  Future<Map<String, dynamic>> getBookingDetail(int bookingId, User user) async {
    final url = Uri.parse('$_baseUrl/bookings/$bookingId');
    final response = await http.get(url, headers: _getHeaders(user));
    final data = jsonDecode(response.body);

    if (response.statusCode == 200 && data['success'] == true) {
      return data['data'] ?? {};
    } else {
      throw Exception(data['message'] ?? 'Failed to load booking');
    }
  }

  /// Get slot availability for a listing on a specific date
  Future<List<Map<String, dynamic>>> getSlotAvailability(int listingId, String date, {int? interval}) async {
    final url = Uri.parse('$_baseUrl/listings/$listingId/slots?date=$date');
    final response = await http.get(url, headers: {'Accept': 'application/json'});
    final data = jsonDecode(response.body);

    if (response.statusCode == 200 && data['success'] == true) {
      final raw = data['data'];
      final slots = raw is List ? raw : (raw?['slots'] as List? ?? []);
      return slots.map((s) => Map<String, dynamic>.from(s)).toList();
    }
    return [];
  }

  /// Cancel customer booking (requires reason within 1 hour of booking time)
  Future<bool> cancelBooking(int bookingId, User user, {String reason = 'Cancelled by customer'}) async {
    final url = Uri.parse('$_baseUrl/bookings/$bookingId/cancel');
    final body = jsonEncode({'reason': reason});
    final response = await http.post(url, headers: _getHeaders(user), body: body);
    final data = jsonDecode(response.body);
    if (response.statusCode == 200 && data['success'] == true) {
      return true;
    } else {
      throw Exception(data['message'] ?? 'Failed to cancel booking');
    }
  }

  /// Cancel vendor booking
  Future<bool> cancelVendorBooking(int bookingId, User user) async {
    final url = Uri.parse('$_baseUrl/vendor/bookings/$bookingId/cancel');
    final body = jsonEncode({'user_id': user.id, 'cookie': user.cookie});
    final response = await http.post(url, headers: _getHeaders(user), body: body);
    final data = jsonDecode(response.body);
    if (response.statusCode == 200 && data['success'] == true) {
      return true;
    } else {
      throw Exception(data['message'] ?? 'Failed to cancel booking');
    }
  }

  /// Create Razorpay order server-side before creating booking (online checkout)
  Future<Map<String, dynamic>> createRazorpayCheckoutOrder({
    required User user,
    required int listingId,
    required String date,
    required String timeSlot,
    required List<dynamic> services,
    required String paymentMode,
    String? couponCode,
  }) async {
    final url = Uri.parse('$_baseUrl/payment/create-order');
    final body = jsonEncode({
      'listing_id': listingId,
      'booking_date': date,
      'time_slot': timeSlot,
      'selected_services': _serializeSelectedServices(services),
      'payment_mode': paymentMode,
      if (couponCode != null && couponCode.isNotEmpty) 'coupon_code': couponCode,
      'user_id': user.id,
      'cookie': user.cookie,
    });

    final response = await http.post(url, headers: _getHeaders(user), body: body);
    final data = _safeJsonDecode(response);

    if (response.statusCode == 200 && data['success'] == true) {
      return Map<String, dynamic>.from(data['data'] ?? {});
    } else {
      throw Exception(data['message'] ?? 'Failed to initialize payment');
    }
  }

  /// Create Razorpay order server-side for an existing unpaid booking
  Future<Map<String, dynamic>> createRazorpayOrder(int bookingId, User user) async {
    final url = Uri.parse('$_baseUrl/payment/create-order');
    final body = jsonEncode({
      'booking_id': bookingId,
      'user_id': user.id,
      'cookie': user.cookie,
    });

    final response = await http.post(url, headers: _getHeaders(user), body: body);
    final data = _safeJsonDecode(response);

    if (response.statusCode == 200 && data['success'] == true) {
      return Map<String, dynamic>.from(data['data'] ?? {});
    } else {
      throw Exception(data['message'] ?? 'Failed to initialize payment');
    }
  }

  /// Cryptographic Razorpay signature verification
  Future<Map<String, dynamic>> verifyRazorpayPayment({
    required User user,
    required int bookingId,
    required String razorpayOrderId,
    required String razorpayPaymentId,
    required String razorpaySignature,
  }) async {
    final url = Uri.parse('$_baseUrl/payment/verify');
    final body = jsonEncode({
      'booking_id': bookingId,
      'razorpay_order_id': razorpayOrderId,
      'razorpay_payment_id': razorpayPaymentId,
      'razorpay_signature': razorpaySignature,
      'user_id': user.id,
      'cookie': user.cookie,
    });

    final response = await http.post(url, headers: _getHeaders(user), body: body);
    final data = _safeJsonDecode(response);

    if (response.statusCode == 200 && data['success'] == true) {
      return Map<String, dynamic>.from(data['data'] ?? {});
    } else {
      throw Exception(data['message'] ?? 'Payment verification failed');
    }
  }

  /// Vendor: Get KPI stats
  Future<Map<String, dynamic>> getVendorDashboard(User user) async {
    final url = Uri.parse('$_baseUrl/vendor/dashboard');
    final response = await http.get(url, headers: _getHeaders(user));
    final data = _safeJsonDecode(response);

    if (response.statusCode == 200 && data['success'] == true) {
      return Map<String, dynamic>.from(data['data'] ?? {});
    } else {
      throw Exception(data['message'] ?? 'Failed to load vendor dashboard');
    }
  }

  /// Vendor: Get bookings list
  Future<Map<String, dynamic>> getVendorBookings({
    required User user,
    String status = 'all',
    int page = 1,
    int perPage = 20,
  }) async {
    final url = Uri.parse('$_baseUrl/vendor/bookings?status=$status&page=$page&per_page=$perPage');
    final response = await http.get(url, headers: _getHeaders(user));
    final data = _safeJsonDecode(response);

    if (response.statusCode == 200 && data['success'] == true) {
      final raw = data['data'];
      if (raw is List) {
        return {'items': raw, 'total': raw.length};
      }
      return raw ?? {'items': [], 'total': 0};
    } else {
      throw Exception(data['message'] ?? 'Failed to load vendor bookings');
    }
  }

  /// Vendor: Action on booking (accept, reject, start, complete)
  Future<bool> updateVendorBookingStatus({
    required User user,
    required int bookingId,
    int? orderId,
    required String action, // 'accept', 'reject', 'start', 'complete'
    String? otp,
    bool? paymentConfirmed,
    String? reason,
    String collectionMethod = 'cash',
  }) async {
    final effectiveId = bookingId > 0 ? bookingId : (orderId ?? 0);
    final url = Uri.parse('$_baseUrl/vendor/bookings/$effectiveId/$action');
    final Map<String, dynamic> bodyMap = {
      if (bookingId > 0) 'booking_id': bookingId,
      if (orderId != null && orderId > 0) 'order_id': orderId,
    };
    if (otp != null && otp.isNotEmpty) {
      bodyMap['otp'] = otp;
    }
    if (reason != null && reason.isNotEmpty) {
      bodyMap['reason'] = reason;
    }
    if (paymentConfirmed != null) {
      bodyMap['payment_confirmed'] = paymentConfirmed;
      bodyMap['confirm_collection'] = paymentConfirmed;
      bodyMap['payment_method'] = collectionMethod;
    }
    final body = bodyMap.isNotEmpty ? jsonEncode(bodyMap) : null;
    final response = await http.post(url, headers: _getHeaders(user), body: body);
    Map<String, dynamic>? data;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        data = decoded;
      }
    } catch (_) {}

    if ((response.statusCode == 200 || response.statusCode == 201) && (data?['success'] == true || data?['code'] == 'OK')) {
      return true;
    } else {
      throw Exception(data?['message'] ?? 'Failed to update booking status (HTTP ${response.statusCode})');
    }
  }

  /// Vendor: Complete booking with doorstep cash/UPI collection check
  Future<Map<String, dynamic>> completeVendorBooking({
    required User user,
    required int bookingId,
    required String otp,
    bool confirmCollection = false,
    String paymentMethod = 'cash',
  }) async {
    final url = Uri.parse('$_baseUrl/vendor/bookings/$bookingId/complete');
    final response = await http.post(
      url,
      headers: _getHeaders(user),
      body: jsonEncode({
        'otp': otp,
        'confirm_collection': confirmCollection,
        'payment_method': paymentMethod,
      }),
    );
    final data = jsonDecode(response.body);
    if ((response.statusCode == 200 || response.statusCode == 201) && data['success'] == true) {
      return Map<String, dynamic>.from(data);
    }
    throw Exception(data['message'] ?? 'Failed to complete booking');
  }

  /// Vendor: Get earnings report
  Future<Map<String, dynamic>> getVendorEarnings(User user) async {
    final url = Uri.parse('$_baseUrl/vendor/earnings');
    final response = await http.get(url, headers: _getHeaders(user));
    final data = jsonDecode(response.body);

    if (response.statusCode == 200 && data['success'] == true) {
      return data['data'] ?? {};
    } else {
      throw Exception(data['message'] ?? 'Failed to load earnings');
    }
  }

  /// Register device token for FCM
  Future<bool> registerDeviceToken(String token, User user, {String platform = 'android'}) async {
    final url = Uri.parse('$_baseUrl/device-token');
    final body = jsonEncode({
      'token': token,
      'platform': platform,
      'app_version': '1.0.0',
    });
    final response = await http.post(url, headers: _getHeaders(user), body: body);
    final data = jsonDecode(response.body);
    return response.statusCode == 200 && data['success'] == true;
  }

  /// Customer: Get customer orders (with itemized totals & invoice download link)
  Future<List<Map<String, dynamic>>> getCustomerOrders({
    required User user,
  }) async {
    final url = Uri.parse('$_baseUrl/customer/orders');
    final response = await http.get(url, headers: _getHeaders(user));
    final data = _safeJsonDecode(response);

    if (response.statusCode == 200 && data['success'] == true) {
      final list = (data['data'] as List?) ?? [];
      return list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } else {
      throw Exception(data['message'] ?? 'Failed to load orders');
    }
  }

  /// Customer: Get customer bookings (bookings made by user as a customer)
  Future<List<dynamic>> getCustomerBookings({
    required User user,
    String status = 'all',
  }) async {
    final url = Uri.parse('$_baseUrl/customer/bookings?status=$status');
    final response = await http.get(url, headers: _getHeaders(user));
    final data = _safeJsonDecode(response);

    if (response.statusCode == 200 && data['success'] == true) {
      return (data['data'] as List?) ?? [];
    } else {
      throw Exception(data['message'] ?? 'Failed to load bookings');
    }
  }

  /// Vendor: Toggle master availability across all businesses
  Future<bool> toggleVendorAvailability({
    required User user,
    bool? isAccepting,
  }) async {
    final url = Uri.parse('$_baseUrl/vendor/toggle-availability');
    final response = await http.post(
      url,
      headers: _getHeaders(user),
      body: jsonEncode({
        if (isAccepting != null) 'is_accepting_orders': isAccepting,
      }),
    );
    final data = _safeJsonDecode(response);
    if (response.statusCode == 200 && data['success'] == true) {
      return data['is_accepting_orders'] == true;
    }
    throw Exception(data['message'] ?? 'Failed to update availability');
  }

  /// Vendor: Toggle individual business listing availability
  Future<bool> toggleListingAvailability({
    required User user,
    required int listingId,
    bool? isAccepting,
  }) async {
    final url = Uri.parse('$_baseUrl/vendor/listings/$listingId/toggle-availability');
    final response = await http.post(
      url,
      headers: _getHeaders(user),
      body: jsonEncode({
        if (isAccepting != null) 'is_accepting_orders': isAccepting,
      }),
    );
    final data = _safeJsonDecode(response);
    if (response.statusCode == 200 && data['success'] == true) {
      return data['is_accepting_orders'] == true;
    }
    throw Exception(data['message'] ?? 'Failed to update listing availability');
  }

  /// Vendor: Get all listings created by vendor
  Future<List<dynamic>> getVendorListings({
    required User user,
    int page = 1,
    int perPage = 20,
    String status = 'any',
  }) async {
    final url = Uri.parse('$_baseUrl/vendor/listings?page=$page&per_page=$perPage&status=$status');
    final response = await http.get(url, headers: _getHeaders(user));
    final data = _safeJsonDecode(response);

    if (response.statusCode == 200 && data['success'] == true) {
      final rawData = data['data'];
      if (rawData is List) return rawData;
      if (rawData is Map && rawData['listings'] is List) {
        return rawData['listings'] as List;
      }
      return [];
    } else {
      throw Exception(data['message'] ?? 'Failed to load vendor listings');
    }
  }

  /// Vendor: Create new listing
  Future<Map<String, dynamic>> createVendorListing({
    required User user,
    required Map<String, dynamic> data,
  }) async {
    final url = Uri.parse('$_baseUrl/vendor/listing/create');
    final response = await http.post(url, headers: _getHeaders(user), body: jsonEncode(data));
    final res = jsonDecode(response.body);

    if (response.statusCode >= 200 && response.statusCode < 300 && res['success'] == true) {
      return (res['data'] as Map<String, dynamic>?) ?? {};
    } else {
      throw Exception(res['message'] ?? 'Failed to create listing');
    }
  }

  /// Vendor: Update listing
  Future<Map<String, dynamic>> updateVendorListing({
    required User user,
    required int id,
    required Map<String, dynamic> data,
  }) async {
    final url = Uri.parse('$_baseUrl/vendor/listing/$id/update');
    final response = await http.post(url, headers: _getHeaders(user), body: jsonEncode(data));
    final res = jsonDecode(response.body);

    if (response.statusCode >= 200 && response.statusCode < 300 && res['success'] == true) {
      return (res['data'] as Map<String, dynamic>?) ?? {};
    } else {
      throw Exception(res['message'] ?? 'Failed to update listing');
    }
  }

  /// Vendor: Delete listing
  Future<bool> deleteVendorListing({
    required User user,
    required int id,
  }) async {
    final url = Uri.parse('$_baseUrl/vendor/listing/$id/delete');
    final response = await http.post(url, headers: _getHeaders(user));
    final res = jsonDecode(response.body);
    return response.statusCode == 200 && res['success'] == true;
  }

  /// Vendor: Get Wallet stats and payout history
  Future<Map<String, dynamic>> getVendorWallet(User user) async {
    final url = Uri.parse('$_baseUrl/vendor/wallet');
    final response = await http.get(url, headers: _getHeaders(user));
    final data = _safeJsonDecode(response);

    if (response.statusCode == 200 && data['success'] == true) {
      return (data['data'] as Map<String, dynamic>?) ?? {};
    } else {
      throw Exception(data['message'] ?? 'Failed to load wallet');
    }
  }

  /// Vendor: Request withdrawal
  Future<Map<String, dynamic>> requestVendorWithdrawal({
    required User user,
    required double amount,
    required String method,
    required Map<String, dynamic> details,
  }) async {
    final url = Uri.parse('$_baseUrl/vendor/withdrawals');
    final body = jsonEncode({
      'amount': amount,
      'payout_method': method,
      'payout_details': jsonEncode(details),
    });
    final response = await http.post(url, headers: _getHeaders(user), body: body);
    final data = jsonDecode(response.body);

    if ((response.statusCode == 200 || response.statusCode == 201) && data['success'] == true) {
      return (data['data'] as Map<String, dynamic>?) ?? {};
    } else {
      throw Exception(data['message'] ?? 'Failed to submit withdrawal request');
    }
  }

  /// Vendor: Submit negative balance clearance (UPI/QR Done)
  Future<Map<String, dynamic>> submitVendorWalletSettlement({
    required User user,
    String? referenceNumber,
    String? notes,
  }) async {
    final url = Uri.parse('$_baseUrl/vendor/wallet/settle-balance');
    final body = jsonEncode({
      if (referenceNumber != null && referenceNumber.isNotEmpty) 'reference_number': referenceNumber,
      if (notes != null && notes.isNotEmpty) 'notes': notes,
      'payment_method': 'upi_qr',
    });
    final response = await http.post(url, headers: _getHeaders(user), body: body);
    final data = _safeJsonDecode(response);

    if ((response.statusCode == 200 || response.statusCode == 201) && data['success'] == true) {
      return Map<String, dynamic>.from(data);
    } else {
      throw Exception(data['message'] ?? 'Failed to submit balance clearance');
    }
  }

  /// Vendor: Reviews
  Future<List<dynamic>> getVendorReviews(User user) async {
    final url = Uri.parse('$_baseUrl/vendor/reviews');
    final response = await http.get(url, headers: _getHeaders(user));
    final data = _safeJsonDecode(response);

    if (response.statusCode == 200 && data['success'] == true) {
      return (data['data'] as List?) ?? [];
    } else {
      throw Exception(data['message'] ?? 'Failed to load reviews');
    }
  }

  /// Vendor: Bookmarks
  Future<Map<String, dynamic>> getVendorBookmarks(User user) async {
    final url = Uri.parse('$_baseUrl/vendor/bookmarks');
    final response = await http.get(url, headers: _getHeaders(user));
    final data = _safeJsonDecode(response);

    if (response.statusCode == 200 && data['success'] == true) {
      return (data['data'] as Map<String, dynamic>?) ?? {};
    } else {
      throw Exception(data['message'] ?? 'Failed to load bookmarks');
    }
  }

  /// Vendor: Coupons
  Future<List<dynamic>> getVendorCoupons(User user) async {
    final url = Uri.parse('$_baseUrl/vendor/coupons');
    final response = await http.get(url, headers: _getHeaders(user));
    final data = _safeJsonDecode(response);

    if (response.statusCode == 200 && data['success'] == true) {
      return (data['data'] as List?) ?? [];
    } else {
      throw Exception(data['message'] ?? 'Failed to load coupons');
    }
  }

  /// Vendor: Create Coupon
  Future<Map<String, dynamic>> createVendorCoupon({
    required User user,
    required Map<String, dynamic> data,
  }) async {
    final url = Uri.parse('$_baseUrl/vendor/coupons/create');
    final response = await http.post(url, headers: _getHeaders(user), body: jsonEncode(data));
    final res = jsonDecode(response.body);

    if ((response.statusCode == 200 || response.statusCode == 201) && res['success'] == true) {
      return (res['data'] as Map<String, dynamic>?) ?? {};
    } else {
      throw Exception(res['message'] ?? 'Failed to create coupon');
    }
  }

  /// User: Get Bookmarks
  Future<Map<String, dynamic>> getUserBookmarks(User user) async {
    final url = Uri.parse('$_baseUrl/user/bookmarks');
    final response = await http.get(url, headers: _getHeaders(user));
    final data = jsonDecode(response.body);

    if (response.statusCode == 200 && data['success'] == true) {
      return (data['data'] as Map<String, dynamic>?) ?? {};
    } else {
      throw Exception(data['message'] ?? 'Failed to load bookmarks');
    }
  }

  /// User: Toggle Bookmark
  Future<Map<String, dynamic>> toggleUserBookmark({
    required User user,
    required int listingId,
  }) async {
    final url = Uri.parse('$_baseUrl/user/bookmarks/toggle');
    final response = await http.post(
      url,
      headers: _getHeaders(user),
      body: jsonEncode({'listing_id': listingId}),
    );
    final data = jsonDecode(response.body);

    if ((response.statusCode == 200 || response.statusCode == 201) && data['success'] == true) {
      return (data['data'] as Map<String, dynamic>?) ?? {};
    } else {
      throw Exception(data['message'] ?? 'Failed to toggle bookmark');
    }
  }

  /// User: Get Profile
  Future<Map<String, dynamic>> getUserProfile(User user) async {
    final url = Uri.parse('$_baseUrl/user/profile');
    final response = await http.get(url, headers: _getHeaders(user));
    final data = jsonDecode(response.body);

    if (response.statusCode == 200 && data['success'] == true) {
      return (data['data'] as Map<String, dynamic>?) ?? {};
    } else {
      throw Exception(data['message'] ?? 'Failed to load profile');
    }
  }

  /// User: Update Profile & Password
  Future<Map<String, dynamic>> updateUserProfile({
    required User user,
    required Map<String, dynamic> data,
  }) async {
    final url = Uri.parse('$_baseUrl/user/profile');
    final response = await http.post(
      url,
      headers: _getHeaders(user),
      body: jsonEncode(data),
    );
    final res = jsonDecode(response.body);

    if ((response.statusCode == 200 || response.statusCode == 201) && res['success'] == true) {
      return (res['data'] as Map<String, dynamic>?) ?? {};
    } else {
      throw Exception(res['message'] ?? 'Failed to update profile');
    }
  }

  /// Messages: Get conversations list
  Future<List<dynamic>> getConversations(User user) async {
    final url = Uri.parse('$_baseUrl/messages/conversations');
    final response = await http.get(url, headers: _getHeaders(user));
    final data = jsonDecode(response.body);

    if (response.statusCode == 200 && data['success'] == true) {
      return (data['data'] as List?) ?? [];
    } else {
      throw Exception(data['message'] ?? 'Failed to load conversations');
    }
  }

  /// Messages: Get message thread with partner
  Future<Map<String, dynamic>> getMessageThread({
    required User user,
    required int recipientId,
  }) async {
    final url = Uri.parse('$_baseUrl/messages/$recipientId');
    final response = await http.get(url, headers: _getHeaders(user));
    final data = jsonDecode(response.body);

    if (response.statusCode == 200 && data['success'] == true) {
      return (data['data'] as Map<String, dynamic>?) ?? {};
    } else {
      throw Exception(data['message'] ?? 'Failed to load message thread');
    }
  }

  /// Messages: Send message
  Future<Map<String, dynamic>> sendMessage({
    required User user,
    required int recipientId,
    required String message,
    int listingId = 0,
  }) async {
    final url = Uri.parse('$_baseUrl/messages/send');
    final body = jsonEncode({
      'recipient_id': recipientId,
      'message': message,
      'listing_id': listingId,
    });
    final response = await http.post(url, headers: _getHeaders(user), body: body);
    final data = jsonDecode(response.body);

    if (response.statusCode == 200 && data['success'] == true) {
      return (data['data'] as Map<String, dynamic>?) ?? {};
    } else {
      throw Exception(data['message'] ?? 'Failed to send message');
    }
  }

  /// Check if customer has an approved/confirmed booking with vendor or for a listing
  Future<bool> hasConfirmedBooking({
    required User user,
    int? vendorId,
    int? listingId,
  }) async {
    try {
      final queryParams = <String, String>{};
      if (vendorId != null && vendorId > 0) {
        queryParams['vendor_id'] = vendorId.toString();
      }
      if (listingId != null && listingId > 0) {
        queryParams['listing_id'] = listingId.toString();
      }
      final uri = Uri.parse('$_baseUrl/customer/has-confirmed-booking')
          .replace(queryParameters: queryParams);
      final response = await http.get(uri, headers: _getHeaders(user));
      final data = jsonDecode(response.body);
      if (response.statusCode == 200 && data['success'] == true) {
        return data['data']?['has_confirmed'] == true;
      }
    } catch (_) {}
    return false;
  }

  /// Get vendor configuration (listing types, commission, moderation)
  Future<Map<String, dynamic>> getVendorConfig(User user) async {
    try {
      final url = Uri.parse('$_baseUrl/vendor/config');
      final response = await http.get(url, headers: _getHeaders(user));
      final data = jsonDecode(response.body);

      if (response.statusCode == 200 && data['success'] == true) {
        return (data['data'] as Map<String, dynamic>?) ?? {};
      }
    } catch (_) {}
    return {
      'listing_types': [
        {'id': 'doorstep', 'name': 'Doorstep Service'},
        {'id': 'onsite', 'name': 'On Site Business'},
      ],
      'commission_rate': 15.0,
      'approval_status': 'pending',
    };
  }

  /// Upload media to WordPress Media Library
  Future<Map<String, dynamic>> uploadMedia({
    required User user,
    String? base64Data,
    String? fileName,
  }) async {
    final url = Uri.parse('$_baseUrl/media/upload');
    final body = jsonEncode({
      if (base64Data != null) 'base64_data': base64Data,
      if (fileName != null) 'file_name': fileName,
    });
    final response = await http.post(url, headers: _getHeaders(user), body: body);
    final data = jsonDecode(response.body);

    if (response.statusCode >= 200 && response.statusCode < 300 && data['success'] == true) {
      return (data['data'] as Map<String, dynamic>?) ?? {};
    } else {
      throw Exception(data['message'] ?? 'Failed to upload media');
    }
  }

  /// Get vendor packages & status
  Future<Map<String, dynamic>> getVendorPackages(User user) async {
    try {
      final url = Uri.parse('$_baseUrl/vendor/packages');
      final response = await http.get(url, headers: _getHeaders(user));
      final data = jsonDecode(response.body);

      if (response.statusCode == 200 && data['success'] == true) {
        return (data['data'] as Map<String, dynamic>?) ?? {};
      }
    } catch (_) {}
    return {
      'packages': [],
      'user_packages': [],
      'can_add_listing': true,
      'current_listings': 0,
    };
  }

  /// Select free Silver package
  Future<Map<String, dynamic>> selectFreeVendorPackage(User user, int productId) async {
    final url = Uri.parse('$_baseUrl/vendor/packages/select-free');
    final body = jsonEncode({'product_id': productId});
    final response = await http.post(url, headers: _getHeaders(user), body: body);
    final data = jsonDecode(response.body);

    if (response.statusCode >= 200 && response.statusCode < 300 && data['success'] == true) {
      return (data['data'] as Map<String, dynamic>?) ?? {};
    } else {
      throw Exception(data['message'] ?? 'Failed to activate free package');
    }
  }

  /// Get dynamic listing form fields and taxonomies
  Future<Map<String, dynamic>> getListingFormFields(User user, {String type = 'service'}) async {
    try {
      final url = Uri.parse('$_baseUrl/vendor/listing-form-fields?type=$type');
      final response = await http.get(url, headers: _getHeaders(user));
      final data = jsonDecode(response.body);

      if (response.statusCode == 200 && data['success'] == true) {
        return (data['data'] as Map<String, dynamic>?) ?? {};
      }
    } catch (_) {}
    return {'fields': {}, 'categories': [], 'regions': []};
  }
}
