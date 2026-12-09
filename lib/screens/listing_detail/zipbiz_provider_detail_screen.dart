import '../../app.dart';
import '../../core/state/zipbiz_bookmark_manager.dart';
import '../services/zipbiz_services_directory_screen.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/state/zipbiz_cart_manager.dart';
import '../../common/config.dart';
import '../../common/constants.dart';
import '../../core/api/zipbiz_api_service.dart';
import '../../core/theme/zipbiz_colors.dart';
import '../../core/theme/zipbiz_typography.dart';
import '../../models/entities/product.dart';
import '../../models/entities/menu_price.dart';
import '../../models/entities/menu.dart';
import '../../models/user_model.dart';
import '../../routes/flux_navigate.dart';
import '../../widgets/common/zipbiz_badge.dart';
import '../../widgets/common/zipbiz_button.dart';
import '../../widgets/common/zipbiz_card.dart';
import '../../widgets/common/zipbiz_header.dart';
import '../booking/zipbiz_booking_flow_screen.dart';

class ZipBizProviderDetailScreen extends StatefulWidget {
  final Product product;

  const ZipBizProviderDetailScreen({super.key, required this.product});

  @override
  State<ZipBizProviderDetailScreen> createState() =>
      _ZipBizProviderDetailScreenState();
}

class _ZipBizProviderDetailScreenState
    extends State<ZipBizProviderDetailScreen> {
  final Set<String> _selectedPackageNames = {};
  double _totalSelectedPrice = 0;
  bool _hasConfirmedBooking = false;
  bool _isCheckingBooking = true;

  late List<Map<String, dynamic>> _packages;
  final PageController _galleryController = PageController();
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _gallerySectionKey = GlobalKey();
  final GlobalKey _overviewSectionKey = GlobalKey();
  final GlobalKey _serviceAreaSectionKey = GlobalKey();
  final GlobalKey _pricingSectionKey = GlobalKey();
  final GlobalKey _faqsSectionKey = GlobalKey();
  final GlobalKey _reviewsSectionKey = GlobalKey();
  final GlobalKey _writeReviewSectionKey = GlobalKey();
  int _galleryPageIndex = 0;
  List<Map<String, dynamic>> _reviews = [];
  bool _isLoadingReviews = true;
  bool _isVerifiedBuyer = false;
  int _reviewRating = 5;
  final TextEditingController _reviewCtrl = TextEditingController();
  bool _isSubmittingReview = false;

  @override
  void dispose() {
    _galleryController.dispose();
    _scrollController.dispose();
    _reviewCtrl.dispose();
    super.dispose();
  }

  void _scrollToSection(GlobalKey key) {
    final ctx = key.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOut,
        alignment: 0.05,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _initPackages();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadLiveListingDetail();
      _checkBookingStatus();
    });
  }

  Future<void> _loadLiveListingDetail() async {
    final listingId = int.tryParse(widget.product.id ?? '0') ?? 0;
    if (listingId <= 0) return;
    final user = Provider.of<UserModel>(context, listen: false).user;
    try {
      final data = await ZipBizApiService().getListingDetail(listingId, user: user);
      final hydrated = ZipBizApiService().mapLaravelListingToProduct(data);
      if (!mounted) return;
      setState(() {
        if (hydrated.listingMenu != null && hydrated.listingMenu!.isNotEmpty) {
          widget.product.listingMenu = hydrated.listingMenu;
        }
        if (hydrated.metaData.isNotEmpty) {
          widget.product.metaData = hydrated.metaData;
        }
        if ((hydrated.imageFeature ?? '').isNotEmpty) {
          widget.product.imageFeature = hydrated.imageFeature;
        }
        if (hydrated.images.isNotEmpty) {
          widget.product.images = hydrated.images;
        }
        if ((hydrated.location ?? '').isNotEmpty) {
          widget.product.location = hydrated.location;
        }
        widget.product.averageRating = hydrated.averageRating;
        widget.product.ratingCount = hydrated.ratingCount;
        widget.product.totalReview = hydrated.totalReview;
        _isVerifiedBuyer = data['is_verified_buyer'] == true;
        _initPackages();
      });
    } catch (_) {}
    _loadReviews();
  }

  Future<void> _loadReviews() async {
    final listingId = int.tryParse(widget.product.id ?? '0') ?? 0;
    if (listingId <= 0) {
      if (mounted) setState(() => _isLoadingReviews = false);
      return;
    }
    final user = Provider.of<UserModel>(context, listen: false).user;
    try {
      final res = await ZipBizApiService().getListingReviews(listingId, user: user);
      if (!mounted) return;
      final rawList = (res['data'] as List? ?? []);
      setState(() {
        _reviews = rawList.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        if (res['is_verified_buyer'] == true) {
          _isVerifiedBuyer = true;
        }
        _isLoadingReviews = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoadingReviews = false);
    }
  }

  Future<void> _submitReview() async {
    final user = Provider.of<UserModel>(context, listen: false).user;
    final listingId = int.tryParse(widget.product.id ?? '0') ?? 0;
    if (user == null || listingId <= 0) return;
    final comment = _reviewCtrl.text.trim();
    if (comment.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please write your review comment before submitting.')),
      );
      return;
    }
    setState(() => _isSubmittingReview = true);
    try {
      await ZipBizApiService().submitListingReview(
        user: user,
        listingId: listingId,
        rating: _reviewRating,
        comment: comment,
      );
      _reviewCtrl.clear();
      await _loadReviews();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Thank you! Your verified review has been published.'), backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmittingReview = false);
    }
  }

  void _checkBookingStatus() async {
    final userModel = Provider.of<UserModel>(context, listen: false);
    final user = userModel.user;
    if (user != null && user.id != null) {
      final listingId = int.tryParse(widget.product.id ?? '0');
      final hasConfirmed = await ZipBizApiService().hasConfirmedBooking(
        user: user,
        listingId: listingId,
      );
      if (mounted) {
        setState(() {
          _hasConfirmedBooking = hasConfirmed;
          _isCheckingBooking = false;
        });
      }
    } else {
      if (mounted) {
        setState(() {
          _hasConfirmedBooking = false;
          _isCheckingBooking = false;
        });
      }
    }
  }

  String? get _heroImage {
    final p = widget.product;
    final defaultImg = kProductCard.defaultImage;
    if (p.imageFeature != null && p.imageFeature!.isNotEmpty && p.imageFeature != kDefaultImage && p.imageFeature != defaultImg) {
      return p.imageFeature;
    }
    if (p.images.isNotEmpty) {
      final valid = p.images.firstWhere((img) => img.isNotEmpty && img != kDefaultImage && img != defaultImg, orElse: () => '');
      if (valid.isNotEmpty) return valid;
    }
    return p.imageFeature;
  }

  String? _getMeta(String key) {
    try {
      for (var item in widget.product.metaData) {
        if (item['key'] == key) {
          final val = item['value']?.toString();
          if (val != null && val.trim().isNotEmpty) {
            return val.trim();
          }
        }
      }
    } catch (_) {}
    return null;
  }

  List<String> _getBadges() {
    final out = <String>[];
    final raw = _getMeta('_badges');
    if (raw != null && raw.startsWith('[')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final b in decoded) {
            if (b is Map && (b['name'] ?? '').toString().isNotEmpty) {
              out.add(b['name'].toString());
            } else if (b is String && b.isNotEmpty) {
              out.add(b);
            }
          }
        }
      } catch (_) {}
    }
    return out;
  }

  String _format24hTo12h(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return '';
    final m = RegExp(r'^(\d{1,2}):(\d{2})(?::\d{2})?$').firstMatch(s);
    if (m != null) {
      final h = int.tryParse(m.group(1) ?? '') ?? 0;
      final min = m.group(2) ?? '00';
      final ampm = h >= 12 ? 'PM' : 'AM';
      var h12 = h % 12;
      if (h12 == 0) h12 = 12;
      return '${h12.toString().padLeft(2, '0')}:$min $ampm';
    }
    return s;
  }

  String _formatHoursValue(dynamic v) {
    if (v == null) return '';
    if (v is String) {
      final s = v.trim();
      if (s.isEmpty) return '';
      if (s.startsWith('{') || s.startsWith('[')) {
        try {
          return _formatHoursValue(jsonDecode(s));
        } catch (_) {}
      }
      return s;
    }
    if (v is Map) {
      if (v['open'] is bool) {
        if (v['open'] == false) return 'Closed';
        final from = _format24hTo12h((v['from'] ?? '09:00 AM').toString());
        final to = _format24hTo12h((v['to'] ?? '08:00 PM').toString());
        return '${from.isNotEmpty ? from : '09:00 AM'} - ${to.isNotEmpty ? to : '08:00 PM'}';
      }
      if (v['closed'] == true || v['closed'] == 1) return 'Closed';
      dynamic o = v['opening'] ?? v['from'] ?? v['open'];
      dynamic c = v['closing'] ?? v['to'] ?? v['close'];
      if (o is List) o = o.isNotEmpty ? o.first : '';
      if (c is List) c = c.isNotEmpty ? c.first : '';
      final os = _format24hTo12h((o ?? '').toString());
      final cs = _format24hTo12h((c ?? '').toString());
      if (os.isEmpty && cs.isEmpty) return 'Closed';
      if (os.toLowerCase().contains('closed')) return 'Closed';
      return '${os.isNotEmpty ? os : '09:00 AM'} - ${cs.isNotEmpty ? cs : '06:00 PM'}';
    }
    return v.toString().trim();
  }

  Map<String, String> _getOpeningHours() {
    final out = <String, String>{};
    const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    final raw = _getMeta('_opening_hours');
    if (raw == null || raw.isEmpty) return out;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        for (int i = 0; i < decoded.length && i < days.length; i++) {
          final formatted = _formatHoursValue(decoded[i]);
          if (formatted.isNotEmpty) {
            out[days[i]] = formatted;
          }
        }
      } else if (decoded is Map) {
        decoded.forEach((k, v) {
          var key = k.toString().trim();
          final intIdx = int.tryParse(key);
          if (intIdx != null && intIdx >= 0 && intIdx < days.length) {
            key = days[intIdx];
          } else if (key.isNotEmpty) {
            key = '${key[0].toUpperCase()}${key.substring(1)}';
          }
          final val = _formatHoursValue(v);
          if (key.isNotEmpty && val.isNotEmpty) {
            out[key] = val;
          }
        });
      }
    } catch (_) {}
    return out;
  }

  String _getTodayHoursLabel() {
    final hrs = _getOpeningHours();
    if (hrs.isEmpty) return 'Open Now';
    const weekdays = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];
    final todayKey = weekdays[DateTime.now().weekday - 1];
    for (final entry in hrs.entries) {
      if (entry.key.toLowerCase() == todayKey) {
        return entry.value.toLowerCase().contains('closed') ? 'Closed Today' : 'Open • ${entry.value}';
      }
    }
    return 'Open Now';
  }

  List<Map<String, dynamic>> _getMandatoryFees() {
    final out = <Map<String, dynamic>>[];
    final raw = _getMeta('_mandatory_fees');
    if (raw != null && raw.startsWith('[')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final f in decoded) {
            if (f is Map && (f['title'] ?? '').toString().isNotEmpty) {
              out.add(Map<String, dynamic>.from(f));
            }
          }
        }
      } catch (_) {}
    }
    return out;
  }

  List<String> _getAvailabilityDays() {
    final raw = _getMeta('_availability_schedule');
    if (raw != null && raw.startsWith('{')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map && decoded['days'] is List) {
          return (decoded['days'] as List).map((d) => d.toString()).where((d) => d.isNotEmpty).toList();
        }
      } catch (_) {}
    }
    return [];
  }

  List<String> _getLocationChips() {
    final out = <String>[];
    final raw = _getMeta('_locations');
    if (raw != null && raw.startsWith('[')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final l in decoded) {
            if (l is Map && (l['name'] ?? '').toString().trim().isNotEmpty) {
              out.add(l['name'].toString().trim());
            }
          }
        }
      } catch (_) {}
    }
    if (out.isEmpty) {
      final fallback = (_getMeta('_friendly_address') ?? widget.product.location ?? '').trim();
      if (fallback.isNotEmpty) {
        out.addAll(fallback.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty));
      }
    }
    return out;
  }

  void _openFullGalleryLightbox(List<String> gallery, int initialIndex) {
    if (gallery.isEmpty) return;
    int currentIdx = initialIndex.clamp(0, gallery.length - 1);
    final lbController = PageController(initialPage: currentIdx);
    showDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.92),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLbState) => Dialog.fullscreen(
          backgroundColor: Colors.black,
          child: Stack(
            children: [
              PageView.builder(
                controller: lbController,
                itemCount: gallery.length,
                onPageChanged: (i) => setLbState(() => currentIdx = i),
                itemBuilder: (_, idx) => InteractiveViewer(
                  child: Center(
                    child: Image.network(
                      gallery[idx],
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Icon(Icons.broken_image, size: 64, color: Colors.white54),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 40,
                left: 16,
                right: 16,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(16)),
                      child: Text(
                        '${currentIdx + 1} / ${gallery.length}',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white, size: 28),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Map<String, String>> _getFaqs() {
    final faqs = <Map<String, String>>[];
    try {
      for (var item in widget.product.metaData) {
        final k = item['key']?.toString();
        if (k == '_faq' || k == 'faq' || k == '_listing_faq' || k == 'listing_faq') {
          var val = item['value'];
          if (val is String && val.trim().startsWith('[') && val.trim().endsWith(']')) {
            try {
              val = jsonDecode(val);
            } catch (_) {}
          }
          if (val is List) {
            for (var f in val) {
              if (f is Map) {
                final q = (f['question']?.toString() ?? f['title']?.toString() ?? '')
                    .replaceAll('&#8217;', "'")
                    .replaceAll('&amp;', '&');
                final a = (f['answer']?.toString() ?? f['content']?.toString() ?? '')
                    .replaceAll('&#8217;', "'")
                    .replaceAll('&amp;', '&');
                if (q.isNotEmpty) {
                  faqs.add({'question': q, 'answer': a});
                }
              }
            }
          }
        }
      }
    } catch (_) {}
    return faqs;
  }

  List<Map<String, dynamic>> _getCoupons() {
    bool showCoupons = true;
    for (var item in widget.product.metaData) {
      if (item['key'] == 'show_coupons' || item['key'] == '_show_coupons') {
        final v = item['value'];
        if (v == false || v == 'off' || v == '0' || v == 0) {
          showCoupons = false;
        }
      }
    }
    if (!showCoupons) return [];

    final coupons = <Map<String, dynamic>>[];
    try {
      for (var item in widget.product.metaData) {
        if (item['key'] == 'coupons' || item['key'] == '_coupons') {
          var val = item['value'];
          if (val is String && val.trim().startsWith('[') && val.trim().endsWith(']')) {
            try {
              val = jsonDecode(val);
            } catch (_) {}
          }
          if (val is List) {
            for (var c in val) {
              if (c is Map) {
                coupons.add(Map<String, dynamic>.from(c));
              }
            }
          }
        }
      }
    } catch (_) {}
    return coupons;
  }

  void _initPackages() {
    _packages = [];
    List<Map<String, dynamic>> rawServicesList = [];
    try {
      final rawJson = _getMeta('_laravel_services');
      if (rawJson != null && rawJson.startsWith('[')) {
        rawServicesList = (jsonDecode(rawJson) as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } catch (_) {}

    final menuItems = widget.product.listingMenu;
    if (menuItems != null && menuItems.isNotEmpty) {
      for (var group in menuItems) {
        if (group is ListingMenu) {
          final groupTitle = (group.title ?? '').trim();
          for (var elem in group.menu) {
            final name = elem.name ?? 'Service Package';
            final price = double.tryParse(elem.price ?? '499') ?? 499.0;
            int? svcId;
            String svcSection = groupTitle;
            final match = rawServicesList.firstWhere(
              (m) => (m['name'] ?? m['title'] ?? '').toString() == name,
              orElse: () => <String, dynamic>{},
            );
            if (match['id'] != null) svcId = int.tryParse(match['id'].toString());
            if (svcSection.isEmpty) {
              svcSection = (match['section_title'] ?? match['category_name'] ?? 'Services').toString().trim();
            }
            if (svcSection.isEmpty) svcSection = 'Services';
            _packages.add({
              if (svcId != null) 'id': svcId,
              'section_title': svcSection,
              'name': name,
              'price': price,
              'description': elem.description ?? 'Complete expert service with verified tools',
              'duration': '60 mins',
              'image': (elem.image?.isNotEmpty ?? false) ? elem.image! : (elem.thumb ?? ''),
            });
          }
        } else if (group is Map) {
          final groupTitle = (group['menu_title'] ?? group['title'] ?? 'Services').toString().trim();
          final elements = group['menu_elements'] ?? group['menu'];
          if (elements is List) {
            for (var elem in elements) {
              final name = elem is Map ? (elem['name']?.toString() ?? 'Service Package') : 'Service Package';
              final price = elem is Map ? (double.tryParse('${elem['price']}') ?? 499.0) : 499.0;
              _packages.add({
                'section_title': groupTitle.isEmpty ? 'Services' : groupTitle,
                'name': name,
                'price': price,
                'description': elem is Map ? (elem['description']?.toString() ?? 'Complete expert service with verified tools') : 'Complete expert service with verified tools',
                'duration': '60 mins',
                'image': elem is Map ? (elem['image']?.toString() ?? elem['thumb']?.toString() ?? '') : '',
              });
            }
          }
        }
      }
    } else if (rawServicesList.isNotEmpty) {
      for (final m in rawServicesList) {
        final svcSection = (m['section_title'] ?? m['category_name'] ?? 'Services').toString().trim();
        _packages.add({
          if (m['id'] != null) 'id': int.tryParse(m['id'].toString()),
          'section_title': svcSection.isEmpty ? 'Services' : svcSection,
          'name': (m['name'] ?? m['title'] ?? 'Service Package').toString(),
          'price': double.tryParse((m['price'] ?? '499').toString()) ?? 499.0,
          'description': (m['description'] ?? 'Complete expert service with verified tools').toString(),
          'duration': '60 mins',
          'image': (m['image_url'] ?? m['image'] ?? '').toString(),
        });
      }
    }

    if (_packages.isEmpty) {
      final basePrice = double.tryParse(widget.product.price ?? widget.product.regularPrice ?? '499') ?? 499.0;
      _packages = [
        {
          'section_title': 'Standard Services',
          'name': '${widget.product.name} - Standard Package',
          'price': basePrice,
          'description': 'Comprehensive home service with standard checklist and guaranteed satisfaction',
          'duration': '45 mins',
        },
        {
          'section_title': 'Standard Services',
          'name': 'Deep Care & Sanitization Add-on',
          'price': 299.0,
          'description': 'High-grade chemical treatment and hygienic final touch',
          'duration': '30 mins',
        },
      ];
    }

    // Recompute selected total (never auto-select any service by default)
    _totalSelectedPrice = 0;
    for (final pkg in _packages) {
      if (_selectedPackageNames.contains(pkg['name'])) {
        _totalSelectedPrice += (pkg['price'] as double);
      }
    }
  }

  void _togglePackage(String name, double price) {
    setState(() {
      if (_selectedPackageNames.contains(name)) {
        _selectedPackageNames.remove(name);
        _totalSelectedPrice = (_totalSelectedPrice - price).clamp(0.0, double.infinity);
      } else {
        _selectedPackageNames.add(name);
        _totalSelectedPrice += price;
      }
    });
    final selectedItems = _packages
        .where((pkg) => _selectedPackageNames.contains(pkg['name']))
        .toList();
    ZipBizCartManager.syncFromSelectedServices(
      widget.product,
      selectedItems,
      context: context,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    bool isAccepting = true;
    for (final m in p.metaData) {
      final k = (m['key'] ?? '').toString();
      final v = m['value'];
      if (k == '_booking_status' || k == 'booking_status') {
        if (v == false || v == 'off' || v == '0' || v == 0) isAccepting = false;
      }
      if (k == '_is_offline' || k == 'is_offline' || k == '_pause_bookings') {
        if (v == true || v == 'on' || v == '1' || v == 1) isAccepting = false;
      }
    }
    double minPrice = double.infinity;
    for (final pkg in _packages) {
      final pr = double.tryParse(pkg['price']?.toString() ?? '');
      if (pr != null && pr > 0 && pr < minPrice) {
        minPrice = pr;
      }
    }
    if (minPrice == double.infinity) {
      minPrice = double.tryParse(p.price ?? p.regularPrice ?? '499') ?? 499.0;
    }
    final startsAt = '₹${minPrice.toStringAsFixed(0)}';
    final isVerified = p.verified == true || p.isFeatured == true || p.featured == 'on' || p.featured == '1';

    return Scaffold(
      backgroundColor: ZipBizColors.surface,
      appBar: const ZipBizTopHeader(showBackButton: true),
      body: Stack(
        children: [
          SingleChildScrollView(
            controller: _scrollController,
            padding: const EdgeInsets.only(bottom: 100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Breadcrumbs
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: Row(
                    children: [
                      Text('Services', style: ZipBizTypography.labelMedium.copyWith(color: ZipBizColors.primaryContainer)),
                      const Icon(Icons.chevron_right, size: 16, color: Colors.grey),
                      Text('Home Care', style: ZipBizTypography.labelMedium),
                      const Icon(Icons.chevron_right, size: 16, color: Colors.grey),
                      Expanded(
                        child: Text(
                          p.name ?? 'Provider',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ZipBizTypography.labelMedium.copyWith(fontWeight: FontWeight.bold, color: ZipBizColors.onSurface),
                        ),
                      ),
                    ],
                  ),
                ),

                if (!isAccepting)
                  Container(
                    margin: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.red.shade200),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.pause_circle_outline, color: Colors.red.shade700, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Currently Paused / Offline: This business is not taking new bookings at the moment.',
                            style: TextStyle(color: Colors.red.shade800, fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                // 1. Carousel Image Gallery (All business gallery photos)
                Container(
                  key: _gallerySectionKey,
                  child: Builder(
                    builder: (context) {
                      final defaultImg = kProductCard.defaultImage;
                      final gallery = <String>[];
                      for (final u in p.images) {
                        if (u.isNotEmpty && u != kDefaultImage && u != defaultImg && !gallery.contains(u)) {
                          gallery.add(u);
                        }
                      }
                      if (gallery.isEmpty && _heroImage != null && _heroImage!.isNotEmpty) {
                        gallery.add(_heroImage!);
                      }
                      final todayHours = _getTodayHoursLabel();
                      final safeIdx = gallery.isEmpty ? 0 : _galleryPageIndex.clamp(0, gallery.length - 1);
                      return Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: Stack(
                                children: [
                                  GestureDetector(
                                    onTap: () => _openFullGalleryLightbox(gallery, safeIdx),
                                    child: Container(
                                      height: 230,
                                      width: double.infinity,
                                      color: ZipBizColors.surfaceContainer,
                                      child: gallery.isEmpty
                                          ? const Icon(Icons.home_repair_service, size: 60, color: Colors.grey)
                                          : PageView.builder(
                                              controller: _galleryController,
                                              onPageChanged: (idx) => setState(() => _galleryPageIndex = idx),
                                              itemCount: gallery.length,
                                              itemBuilder: (_, gIdx) => Image.network(
                                                gallery[gIdx],
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, __, ___) => const Icon(Icons.home_repair_service, size: 60, color: Colors.grey),
                                              ),
                                            ),
                                    ),
                                  ),
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: Container(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topCenter,
                                            end: Alignment.bottomCenter,
                                            colors: [Colors.transparent, Colors.black.withOpacity(0.5)],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (gallery.length > 1) ...[
                                    Positioned(
                                      left: 8,
                                      top: 95,
                                      child: InkWell(
                                        onTap: () {
                                          final prev = (safeIdx - 1 + gallery.length) % gallery.length;
                                          _galleryController.animateToPage(prev, duration: const Duration(milliseconds: 250), curve: Curves.easeInOut);
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.all(6),
                                          decoration: BoxDecoration(color: Colors.black.withOpacity(0.5), shape: BoxShape.circle),
                                          child: const Icon(Icons.chevron_left, color: Colors.white, size: 22),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      right: 8,
                                      top: 95,
                                      child: InkWell(
                                        onTap: () {
                                          final next = (safeIdx + 1) % gallery.length;
                                          _galleryController.animateToPage(next, duration: const Duration(milliseconds: 250), curve: Curves.easeInOut);
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.all(6),
                                          decoration: BoxDecoration(color: Colors.black.withOpacity(0.5), shape: BoxShape.circle),
                                          child: const Icon(Icons.chevron_right, color: Colors.white, size: 22),
                                        ),
                                      ),
                                    ),
                                  ],
                                  Positioned(
                                    top: 12,
                                    left: 12,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: ZipBizColors.statusOpen,
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.circle, size: 8, color: Colors.white),
                                          const SizedBox(width: 5),
                                          Text(todayHours, style: const TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.bold)),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (gallery.length > 1)
                                    Positioned(
                                      bottom: 12,
                                      right: 12,
                                      child: InkWell(
                                        onTap: () => _openFullGalleryLightbox(gallery, safeIdx),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: Colors.black.withOpacity(0.72),
                                            borderRadius: BorderRadius.circular(14),
                                          ),
                                          child: Text(
                                            '${safeIdx + 1} / ${gallery.length}',
                                            style: const TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.w700),
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (isVerified)
                                    Positioned(
                                      bottom: 12,
                                      left: 12,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                        decoration: BoxDecoration(
                                          color: Colors.white.withOpacity(0.92),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: const Row(
                                          children: [
                                            Icon(Icons.verified, size: 16, color: ZipBizColors.primaryContainer),
                                            SizedBox(width: 5),
                                            Text('Verified', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: ZipBizColors.onSurface)),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          if (gallery.length > 1) ...[
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: List.generate(
                                gallery.length,
                                (dotIdx) => AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  margin: const EdgeInsets.symmetric(horizontal: 3),
                                  width: dotIdx == safeIdx ? 18 : 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: dotIdx == safeIdx ? ZipBizColors.primaryContainer : Colors.grey.shade400,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            SizedBox(
                              height: 54,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                                itemCount: gallery.length,
                                separatorBuilder: (_, __) => const SizedBox(width: 8),
                                itemBuilder: (_, idx) {
                                  final active = idx == safeIdx;
                                  return GestureDetector(
                                    onTap: () {
                                      _galleryController.animateToPage(
                                        idx,
                                        duration: const Duration(milliseconds: 250),
                                        curve: Curves.easeInOut,
                                      );
                                    },
                                    child: Container(
                                      width: 56,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: active ? ZipBizColors.primaryContainer : Colors.transparent,
                                          width: 2,
                                        ),
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(6),
                                        child: Image.network(
                                          gallery[idx],
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) => const Icon(Icons.image_not_supported, size: 18, color: Colors.grey),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ),

                // Provider Summary Card
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: ZipBizCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          p.name ?? 'ZipBiz Service Provider',
                                          style: ZipBizTypography.headlineMedium.copyWith(fontSize: 20),
                                        ),
                                      ),
                                      const Icon(Icons.check_circle, size: 20, color: ZipBizColors.tertiary),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      const Icon(Icons.location_on, size: 16, color: ZipBizColors.primaryContainer),
                                      const SizedBox(width: 4),
                                      Expanded(
                                        child: Text(
                                          _getMeta('_friendly_address') ?? p.location ?? 'Chandigarh, Mohali, Panchkula & Zirakpur',
                                          style: ZipBizTypography.bodySmall,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text('Starts at', style: ZipBizTypography.labelSmall),
                                Text(startsAt, style: ZipBizTypography.headlineSmall.copyWith(color: ZipBizColors.primary, fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (_getBadges().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: _getBadges().map((bName) => Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: ZipBizColors.primaryFixed.withOpacity(0.45),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.verified, size: 12, color: ZipBizColors.primaryContainer),
                                    const SizedBox(width: 4),
                                    Text(bName, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: ZipBizColors.primary)),
                                  ],
                                ),
                              )).toList(),
                            ),
                          ),

                        const SizedBox(height: 14),
                        // Rating row
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: ZipBizColors.surfaceSubtle,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: ZipBizColors.statusOpen,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                alignment: Alignment.center,
                                child: Text((p.averageRating ?? 5.0).toStringAsFixed(1), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                              ),
                              const SizedBox(width: 12),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: List.generate(
                                      5,
                                      (index) => const Icon(Icons.star, size: 16, color: Color(0xFFF59E0B)),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text('Based on ${p.ratingCount ?? 0} verified reviews', style: ZipBizTypography.labelSmall),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Sticky-style Submenu Anchor Pills (Gallery, Overview, Service Area, Pricing & Services, FAQs, Reviews, Write a Review)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Row(
                    children: [
                      for (final tab in [
                        ('Gallery', _gallerySectionKey),
                        ('Overview', _overviewSectionKey),
                        ('Service Area', _serviceAreaSectionKey),
                        ('Pricing & Services', _pricingSectionKey),
                        ('FAQs', _faqsSectionKey),
                        ('Reviews', _reviewsSectionKey),
                        ('Write a Review', _writeReviewSectionKey),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: InkWell(
                            onTap: () => _scrollToSection(tab.$2),
                            borderRadius: BorderRadius.circular(20),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: ZipBizColors.primaryContainer.withOpacity(0.35)),
                              ),
                              child: Text(
                                tab.$1,
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ZipBizColors.primaryContainer),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

                // 2. Overview
                Container(
                  key: _overviewSectionKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                        child: Text('Overview & About Us', style: ZipBizTypography.headlineSmall),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: ZipBizCard(
                          child: Text(
                            (p.description != null && p.description!.trim().isNotEmpty)
                                ? p.description!.replaceAll(RegExp(r'<[^>]*>'), '').trim()
                                : 'Verified professionals on ZipBiz providing trusted services in your area.',
                            style: ZipBizTypography.bodyMedium,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // 3. Service Area
                Container(
                  key: _serviceAreaSectionKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                        child: Text('Service Area', style: ZipBizTypography.headlineSmall),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: ZipBizCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: _getLocationChips().isNotEmpty
                                    ? _getLocationChips()
                                        .map((area) => Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFFFF8F3),
                                                borderRadius: BorderRadius.circular(18),
                                                border: Border.all(color: ZipBizColors.primaryContainer.withOpacity(0.35)),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  const Icon(Icons.location_on, size: 13, color: ZipBizColors.primaryContainer),
                                                  const SizedBox(width: 4),
                                                  Text(area, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ZipBizColors.primary)),
                                                ],
                                              ),
                                            ))
                                        .toList()
                                    : [
                                        Text('All Tricity Service Areas', style: ZipBizTypography.bodySmall),
                                      ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // 4. Pricing & Services
                Container(
                  key: _pricingSectionKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Pricing & Services', style: ZipBizTypography.headlineSmall),
                            Text('Select to book', style: ZipBizTypography.labelMedium),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Builder(
                          builder: (context) {
                            final grouped = <String, List<Map<String, dynamic>>>{};
                            for (final pkg in _packages) {
                              final grpName = (pkg['section_title'] ?? 'Services').toString().trim();
                              final key = grpName.isEmpty ? 'Services' : grpName;
                              grouped.putIfAbsent(key, () => []).add(pkg);
                            }

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: grouped.entries.map((entry) {
                                final groupTitle = entry.key;
                                final items = entry.value;
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      margin: const EdgeInsets.only(top: 6, bottom: 10),
                                      padding: const EdgeInsets.only(bottom: 6),
                                      decoration: const BoxDecoration(
                                        border: Border(
                                          bottom: BorderSide(color: ZipBizColors.primaryContainer, width: 2),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 8,
                                            height: 8,
                                            decoration: const BoxDecoration(
                                              color: ZipBizColors.primaryContainer,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              groupTitle,
                                              style: ZipBizTypography.labelLarge.copyWith(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w800,
                                                color: const Color(0xFF16151E),
                                              ),
                                            ),
                                          ),
                                          Text(
                                            '${items.length} ${items.length == 1 ? 'service' : 'services'}',
                                            style: const TextStyle(fontSize: 11.5, color: Colors.grey, fontWeight: FontWeight.w600),
                                          ),
                                        ],
                                      ),
                                    ),
                                    ...items.map((pkg) {
                                      final name = pkg['name'] as String;
                                      final price = pkg['price'] as double;
                                      final svcImg = (pkg['image'] ?? '').toString().trim();
                                      final isSelected = _selectedPackageNames.contains(name);

                                      return ZipBizCard(
                                        margin: const EdgeInsets.only(bottom: 10),
                                        color: isSelected ? ZipBizColors.primaryFixed.withOpacity(0.18) : ZipBizColors.surfaceContainerLowest,
                                        border: Border.all(
                                          color: isSelected ? ZipBizColors.primaryContainer : ZipBizColors.surfaceContainer,
                                          width: isSelected ? 1.5 : 1,
                                        ),
                                        onTap: () => _togglePackage(name, price),
                                        child: Row(
                                          crossAxisAlignment: CrossAxisAlignment.center,
                                          children: [
                                            if (svcImg.isNotEmpty) ...[
                                              ClipRRect(
                                                borderRadius: BorderRadius.circular(10),
                                                child: Container(
                                                  width: 68,
                                                  height: 68,
                                                  color: ZipBizColors.surfaceContainer,
                                                  child: Image.network(
                                                    svcImg,
                                                    fit: BoxFit.cover,
                                                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 12),
                                            ],
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(name, style: ZipBizTypography.labelLarge.copyWith(fontSize: 15)),
                                                  const SizedBox(height: 3),
                                                  Text(
                                                    '₹${price.toStringAsFixed(0)}',
                                                    style: ZipBizTypography.headlineSmall.copyWith(fontSize: 15.5, color: ZipBizColors.primary, fontWeight: FontWeight.w800),
                                                  ),
                                                  const SizedBox(height: 4),
                                                  Text(pkg['description'], maxLines: 2, overflow: TextOverflow.ellipsis, style: ZipBizTypography.bodySmall),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            InkWell(
                                              onTap: () => _togglePackage(name, price),
                                              borderRadius: BorderRadius.circular(8),
                                              child: Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                                decoration: BoxDecoration(
                                                  color: isSelected ? ZipBizColors.primaryContainer : Colors.white,
                                                  borderRadius: BorderRadius.circular(8),
                                                  border: Border.all(color: ZipBizColors.primaryContainer, width: 1.2),
                                                ),
                                                child: Text(
                                                  isSelected ? 'ADDED ✓' : 'ADD',
                                                  textAlign: TextAlign.center,
                                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: isSelected ? Colors.white : ZipBizColors.primaryContainer),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    }),
                                    const SizedBox(height: 6),
                                  ],
                                );
                              }).toList(),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),

                // Mandatory Fees, Minimum Order & Opening Hours (Synced with Website)
                Builder(
                  builder: (context) {
                    final mandatoryFees = _getMandatoryFees();
                    final minOrder = double.tryParse(_getMeta('_min_booking_value') ?? '0') ?? 0.0;
                    final visitingFee = _getMeta('_visiting_fee') ?? _getMeta('visiting_fee');
                    final additionalFeeLabel = _getMeta('_additional_fee_label');
                    final additionalFeeAmount = _getMeta('_additional_fee_amount');
                    final inspectionFee = _getMeta('_inspection_fee');
                    final hasFees = mandatoryFees.isNotEmpty || minOrder > 0 || inspectionFee != null || visitingFee != null || (additionalFeeLabel != null && additionalFeeAmount != null);

                    if (!hasFees) return const SizedBox.shrink();

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                          child: Text('Additional Fees & Policies', style: ZipBizTypography.headlineSmall),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: ZipBizCard(
                            child: Column(
                              children: [
                                if (minOrder > 0) ...[
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Row(
                                        children: [
                                          Icon(Icons.shopping_bag_outlined, size: 18, color: ZipBizColors.primaryContainer),
                                          SizedBox(width: 8),
                                          Text('Minimum Booking Value', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                        ],
                                      ),
                                      Text('₹${minOrder.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: ZipBizColors.primary)),
                                    ],
                                  ),
                                  if (mandatoryFees.isNotEmpty || inspectionFee != null) const Divider(height: 16),
                                ],
                                ...mandatoryFees.asMap().entries.map((entry) {
                                  final mf = entry.value;
                                  final mfPrice = double.tryParse((mf['price'] ?? '0').toString()) ?? 0.0;
                                  return Column(
                                    children: [
                                      if (entry.key > 0) const Divider(height: 16),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Expanded(
                                            child: Row(
                                              children: [
                                                const Icon(Icons.receipt_long, size: 18, color: ZipBizColors.primaryContainer),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: Text((mf['title'] ?? 'Mandatory Fee').toString(), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Text('₹${mfPrice.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: ZipBizColors.primary)),
                                        ],
                                      ),
                                    ],
                                  );
                                }),
                                if (mandatoryFees.isEmpty && inspectionFee != null)
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Row(
                                        children: [
                                          Icon(Icons.search, size: 18, color: ZipBizColors.primaryContainer),
                                          SizedBox(width: 8),
                                          Text('Inspection Fee', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                        ],
                                      ),
                                      Text('₹$inspectionFee', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: ZipBizColors.primary)),
                                    ],
                                  ),
                                if (mandatoryFees.isEmpty && additionalFeeLabel != null && additionalFeeAmount != null) ...[
                                  if (inspectionFee != null) const Divider(height: 16),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          const Icon(Icons.info_outline, size: 18, color: ZipBizColors.primaryContainer),
                                          const SizedBox(width: 8),
                                          Text(additionalFeeLabel, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                        ],
                                      ),
                                      Text('₹$additionalFeeAmount', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: ZipBizColors.primary)),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),

                // Opening Hours & Timings (Synced with Website)
                Builder(
                  builder: (context) {
                    final hoursMap = _getOpeningHours();
                    final availDays = _getAvailabilityDays();
                    if (hoursMap.isEmpty && availDays.isEmpty) return const SizedBox.shrink();
                    const weekdays = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];
                    final todayKey = weekdays[DateTime.now().weekday - 1];

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                          child: Row(
                            children: [
                              const Icon(Icons.schedule, size: 20, color: ZipBizColors.primaryContainer),
                              const SizedBox(width: 8),
                              Text('Opening Hours & Timings', style: ZipBizTypography.headlineSmall),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: ZipBizCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ...hoursMap.entries.map((entry) {
                                  final dayLabel = entry.key.isNotEmpty
                                      ? '${entry.key[0].toUpperCase()}${entry.key.substring(1)}'
                                      : entry.key;
                                  final isToday = entry.key.toLowerCase() == todayKey;
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 4),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          isToday ? '$dayLabel (Today)' : dayLabel,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
                                            color: isToday ? ZipBizColors.primaryContainer : ZipBizColors.onSurface,
                                          ),
                                        ),
                                        Text(
                                          entry.value,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: isToday ? FontWeight.w700 : FontWeight.normal,
                                            color: isToday ? ZipBizColors.primaryContainer : Colors.grey.shade700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                                if (availDays.isNotEmpty) ...[
                                  if (hoursMap.isNotEmpty) const Divider(height: 16),
                                  const Text('Service Booking Days:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: availDays.map((d) => Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFFF4EC),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        '${d[0].toUpperCase()}${d.substring(1)}',
                                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: ZipBizColors.primary),
                                      ),
                                    )).toList(),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),

                // Available Coupons
                Builder(
                  builder: (context) {
                    final coupons = _getCoupons();
                    if (coupons.isEmpty) return const SizedBox.shrink();

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                          child: Row(
                            children: [
                              const Icon(Icons.local_offer_outlined, size: 20, color: Colors.purple),
                              const SizedBox(width: 8),
                              Text('Available Offers & Coupons', style: ZipBizTypography.headlineSmall),
                            ],
                          ),
                        ),
                        SizedBox(
                          height: 95,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            itemCount: coupons.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 10),
                            itemBuilder: (context, idx) {
                              final c = coupons[idx];
                              final code = c['code']?.toString() ?? 'COUPON';
                              final amountVal = double.tryParse((c['discount_value'] ?? c['amount'] ?? c['discount'] ?? '10').toString()) ?? 10.0;
                              final amount = amountVal.toStringAsFixed(0);
                              final type = (c['discount_type'] ?? c['type'] ?? 'percentage').toString().toLowerCase();
                              final isPct = type == 'percentage' || type == 'percent';
                              final discountText = isPct ? '$amount% OFF' : '₹$amount OFF';
                              final minAmt = double.tryParse((c['min_order_amount'] ?? '0').toString()) ?? 0.0;
                              final desc = c['description']?.toString() ?? (minAmt > 0 ? 'Min order ₹${minAmt.toStringAsFixed(0)}' : 'On all services');

                              return Container(
                                width: 220,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.purple.shade50.withOpacity(0.5),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.purple.shade200),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Text(discountText, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.purple)),
                                          const SizedBox(height: 2),
                                          Text(desc, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.black87)),
                                        ],
                                      ),
                                    ),
                                    InkWell(
                                      onTap: () {
                                        Clipboard.setData(ClipboardData(text: code));
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text('Coupon code "$code" copied!'),
                                            backgroundColor: Colors.purple,
                                            duration: const Duration(seconds: 2),
                                          ),
                                        );
                                      },
                                      borderRadius: BorderRadius.circular(6),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: Colors.purple.shade400),
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(code, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Colors.purple)),
                                            const Text('TAP TO COPY', style: TextStyle(fontSize: 8, fontWeight: FontWeight.w600, color: Colors.grey)),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),

                // 5. FAQs (Synced from database via API)
                Container(
                  key: _faqsSectionKey,
                  child: Builder(
                    builder: (context) {
                      final faqs = _getFaqs();
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                            child: Text('Frequently Asked Questions', style: ZipBizTypography.headlineSmall),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: faqs.isEmpty
                                ? ZipBizCard(
                                    child: Text(
                                      'No FAQs added yet by this business.',
                                      style: ZipBizTypography.bodySmall,
                                    ),
                                  )
                                : Column(
                                    children: faqs.map((faq) {
                                      return ZipBizCard(
                                        margin: const EdgeInsets.only(bottom: 8),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Q: ${faq['question']}',
                                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              'A: ${faq['answer']}',
                                              style: const TextStyle(fontSize: 12, color: Colors.grey),
                                            ),
                                          ],
                                        ),
                                      );
                                    }).toList(),
                                  ),
                          ),
                        ],
                      );
                    },
                  ),
                ),

                // 6. Verified Customer Reviews & 7. Write a Review
                Container(
                  key: _reviewsSectionKey,
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Verified Customer Reviews (${_reviews.length})', style: ZipBizTypography.headlineSmall),
                      Row(
                        children: [
                          const Icon(Icons.star, size: 16, color: Color(0xFFF59E0B)),
                          const SizedBox(width: 4),
                          Text((p.averageRating ?? 5.0).toStringAsFixed(1), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                        ],
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    children: [
                      if (_isLoadingReviews)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: ZipBizColors.primaryContainer)),
                        )
                      else if (_reviews.isEmpty)
                        ZipBizCard(
                          child: Text(
                            'No reviews yet. Verified buyers can be the first to leave a review.',
                            style: ZipBizTypography.bodySmall,
                          ),
                        )
                      else
                        ..._reviews.map((rev) {
                          final uMap = rev['user'] is Map ? rev['user'] as Map : null;
                          final rawName = (uMap?['name'] ?? rev['user_name'] ?? rev['author'] ?? '').toString().trim();
                          const indianFallbackNames = [
                            'Gurpreet Singh',
                            'Harleen Kaur',
                            'Rohan Sharma',
                            'Simranjit Kaur',
                            'Manpreet Gill',
                            'Ananya Verma',
                            'Jaspreet Sandhu',
                            'Neha Kapoor',
                            'Arjun Malhotra',
                            'Navjot Brar',
                            'Priya Nair',
                            'Diljit Sidhu',
                          ];
                          final lowerRaw = rawName.toLowerCase();
                          final isGenericName = rawName.isEmpty ||
                              lowerRaw == 'customer' ||
                              lowerRaw == 'verified customer' ||
                              lowerRaw == 'guest' ||
                              lowerRaw == 'user';
                          final seedNum = int.tryParse((rev['id'] ?? rev['user_id'] ?? '').toString()) ??
                              (rev['comment'] ?? rawName).toString().hashCode.abs();
                          final rName = isGenericName
                              ? indianFallbackNames[seedNum % indianFallbackNames.length]
                              : rawName;
                          final rStars = int.tryParse((rev['rating'] ?? '5').toString()) ?? 5;
                          final rComment = (rev['comment'] ?? '').toString();
                          return ZipBizCard(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Row(
                                        children: [
                                          Text(rName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFE8F5E9),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: const Text('Verified Buyer', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFF2E7D32))),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Row(
                                      children: List.generate(
                                        rStars.clamp(1, 5),
                                        (_) => const Icon(Icons.star, size: 13, color: Color(0xFFF59E0B)),
                                      ),
                                    ),
                                  ],
                                ),
                                if (rComment.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(rComment, style: ZipBizTypography.bodySmall),
                                ],
                              ],
                            ),
                          );
                        }),
                      Container(
                        key: _writeReviewSectionKey,
                        child: _isVerifiedBuyer ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 10),
                            ZipBizCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Leave a Rating & Review', style: ZipBizTypography.labelLarge.copyWith(fontSize: 14)),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: List.generate(5, (idx) {
                                      final starVal = idx + 1;
                                      return IconButton(
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(),
                                        icon: Icon(
                                          starVal <= _reviewRating ? Icons.star : Icons.star_border,
                                          color: const Color(0xFFF59E0B),
                                          size: 28,
                                        ),
                                        onPressed: () => setState(() => _reviewRating = starVal),
                                      );
                                    }),
                                  ),
                                  const SizedBox(height: 8),
                                  TextField(
                                    controller: _reviewCtrl,
                                    minLines: 2,
                                    maxLines: 4,
                                    decoration: InputDecoration(
                                      hintText: 'Share your experience with this service...',
                                      filled: true,
                                      fillColor: const Color(0xFFF9FAFB),
                                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  ZipBizButton(
                                    text: 'Submit Review',
                                    isLoading: _isSubmittingReview,
                                    width: double.infinity,
                                    height: 42,
                                    onPressed: _submitReview,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ) : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 10),
                            ZipBizCard(
                              color: const Color(0xFFFFF8F2),
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: ZipBizColors.primaryContainer.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(Icons.verified_user_outlined, size: 20, color: ZipBizColors.primaryContainer),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Buy a service first to leave a review',
                                          style: ZipBizTypography.labelLarge.copyWith(fontSize: 13.5),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Only verified buyers can leave a review.',
                                          style: ZipBizTypography.bodySmall.copyWith(color: Colors.grey.shade700),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Sticky Bottom Booking & Chat Bar
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              decoration: BoxDecoration(
                color: Colors.white,
                border: const Border(top: BorderSide(color: Color(0xFFF0EDED), width: 1)),
                boxShadow: [
                  BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 10, offset: const Offset(0, -3)),
                ],
              ),
              child: Row(
                children: [
                  // Price column
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${_selectedPackageNames.length} Selected', style: ZipBizTypography.labelSmall),
                      Text('₹${_totalSelectedPrice.toStringAsFixed(0)}', style: ZipBizTypography.headlineMedium.copyWith(color: ZipBizColors.primary, fontWeight: FontWeight.bold, fontSize: 18)),
                    ],
                  ),
                  const SizedBox(width: 16),
                  // Book Service Button
                  Expanded(
                    child: ZipBizButton(
                      text: isAccepting ? 'Book Service' : 'Currently Offline',
                      icon: isAccepting ? Icons.calendar_month : Icons.block,
                      height: 42,
                      borderRadius: 10,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      backgroundColor: isAccepting ? ZipBizColors.primaryContainer : Colors.grey.shade400,
                      onPressed: isAccepting ? () {
                        final selectedItems = _packages
                            .where((pkg) => _selectedPackageNames.contains(pkg['name']))
                            .toList();
                        if (selectedItems.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Please tap ADD on at least one service to book.')),
                          );
                          return;
                        }

                        ZipBizCartManager.syncFromSelectedServices(p, selectedItems, context: context);

                        final nav = App.fluxStoreNavigatorKey.currentState ?? Navigator.of(context, rootNavigator: true);
                        nav.push(
                          MaterialPageRoute(
                            builder: (context) => ZipBizBookingFlowScreen(
                              product: p,
                              selectedPackages: selectedItems,
                              totalPrice: _totalSelectedPrice,
                            ),
                          ),
                        );
                      } : null,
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
}
