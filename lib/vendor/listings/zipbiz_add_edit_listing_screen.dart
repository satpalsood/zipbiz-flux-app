import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../../core/api/zipbiz_api_service.dart';
import '../../core/theme/zipbiz_colors.dart';
import '../../core/theme/zipbiz_typography.dart';
import '../../models/user_model.dart';
import '../../widgets/common/zipbiz_button.dart';
import '../../widgets/common/zipbiz_card.dart';
import '../../widgets/common/zipbiz_header.dart';

class ZipBizAddEditListingScreen extends StatefulWidget {
  final Map<String, dynamic>? initialListing;

  const ZipBizAddEditListingScreen({super.key, this.initialListing});

  @override
  State<ZipBizAddEditListingScreen> createState() =>
      _ZipBizAddEditListingScreenState();
}

class _ZipBizAddEditListingScreenState
    extends State<ZipBizAddEditListingScreen> {
  int _currentStep = 0;
  bool _isSubmitting = false;

  // Step 1: Listing Type
  String _listingType = 'doorstep'; // 'doorstep', 'onsite'

  // Step 2: Basic Info
  final _titleController = TextEditingController();
  String? _selectedCategory;
  final _subCategoryController = TextEditingController();
  final _keywordsController = TextEditingController();
  final _logoUrlController = TextEditingController();

  List<Map<String, dynamic>> _adminCategories = [];
  List<String> _categories = [];
  bool _isLoadingFormFields = true;

  // Step 3: Location
  final _addressController = TextEditingController();
  final _friendlyAddressController = TextEditingController();
  final Set<String> _selectedRegions = {};
  final _serviceAreaController = TextEditingController();

  List<Map<String, dynamic>> _adminRegions = [];
  List<String> _regions = [];

  // Step 4: Gallery
  final List<String> _galleryImages = [];
  final _newImageUrlController = TextEditingController();

  // Step 5: Contact & Description
  final _descriptionController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _websiteController = TextEditingController();

  // Step 6: Opening Hours
  final Map<String, Map<String, dynamic>> _openingHours = {
    'Monday': {'open': true, 'from': '09:00 AM', 'to': '08:00 PM'},
    'Tuesday': {'open': true, 'from': '09:00 AM', 'to': '08:00 PM'},
    'Wednesday': {'open': true, 'from': '09:00 AM', 'to': '08:00 PM'},
    'Thursday': {'open': true, 'from': '09:00 AM', 'to': '08:00 PM'},
    'Friday': {'open': true, 'from': '09:00 AM', 'to': '08:00 PM'},
    'Saturday': {'open': true, 'from': '09:00 AM', 'to': '08:00 PM'},
    'Sunday': {'open': false, 'from': '09:00 AM', 'to': '08:00 PM'},
  };

  // Step 7: Pricing & Bookable Services
  bool _bookingEnabled = true;
  bool _slotsEnabled = true;
  int _slotLimit = 5;
  double _slotInterval = 1.0; // 0.5 (30 mins), 1, 2, 3, 4, 5 hours
  final _visitingFeeController = TextEditingController(text: '0');
  final _inspectionFeeController = TextEditingController(text: '0');
  final _additionalFeeLabelController = TextEditingController();
  final _additionalFeeAmountController = TextEditingController();
  final _minBookingValueController = TextEditingController();
  final List<List<String>> _daySlots = List.generate(7, (_) => []);
  int _activeSlotDayIndex = 0;

  static const List<String> _dayNames = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  String _formatSlotTime(int totalMinutes) {
    int hours = (totalMinutes ~/ 60) % 24;
    final mins = totalMinutes % 60;
    final ampm = hours >= 12 ? 'PM' : 'AM';
    if (hours > 12) hours -= 12;
    if (hours == 0) hours = 12;
    final hStr = hours.toString().padLeft(2, '0');
    final mStr = mins.toString().padLeft(2, '0');
    return '$hStr:$mStr $ampm';
  }

  void _generateDefaultSlotsForDay(int dayIdx) {
    final slots = <String>[];
    final step = (_slotInterval * 60).round();
    if (step <= 0) return;

    // Standard business hours: 09:00 AM (540 mins) to 08:00 PM (1200 mins)
    for (int startMin = 9 * 60; startMin + step <= 20 * 60; startMin += step) {
      final startStr = _formatSlotTime(startMin);
      final endStr = _formatSlotTime(startMin + step);
      slots.add('$startStr - $endStr|$_slotLimit');
    }
    _daySlots[dayIdx] = slots;
  }

  void _generateDefaultSlotsForAllDays() {
    for (int i = 0; i < 7; i++) {
      final dayName = _dayNames[i];
      final isOpen = _openingHours[dayName]?['open'] == true;
      if (isOpen) {
        _generateDefaultSlotsForDay(i);
      } else {
        _daySlots[i] = [];
      }
    }
    if (mounted) setState(() {});
  }
  final List<Map<String, dynamic>> _menuServices = [];

  // Media & Dynamic Config
  bool _isUploadingFeatured = false;
  bool _isUploadingGallery = false;
  int? _featuredImageId;
  final List<int> _galleryImageIds = [];
  List<Map<String, dynamic>> _backendListingTypes = [];

  // Subscription Packages & Sync
  List<Map<String, dynamic>> _packages = [];
  List<Map<String, dynamic>> _userPackages = [];
  bool _canAddListing = true;
  int _currentListingsCount = 0;
  bool _isLoadingPackages = false;
  int? _selectedPackageProductId;
  String? _selectedPackageName;
  bool _isActivatingPackage = false;

  // Step 8: FAQ Section & Coupons
  bool _faqEnabled = true;
  final List<Map<String, String>> _faqs = [];
  bool _showCoupons = true;
  List<dynamic> _availableCoupons = [];
  bool _isLoadingCoupons = false;

  @override
  void initState() {
    super.initState();
    _initDefaults();
    if (widget.initialListing != null) {
      _populateInitialData(widget.initialListing!);
    } else {
      _loadPackages();
    }
    _loadVendorConfig();
    _loadDynamicFields();
    _loadVendorCoupons();
  }

  Future<void> _loadVendorCoupons() async {
    final user = Provider.of<UserModel>(context, listen: false).user;
    if (user == null) return;
    try {
      final coupons = await ZipBizApiService().getVendorCoupons(user);
      if (mounted) {
        setState(() => _availableCoupons = coupons);
      }
    } catch (_) {}
  }

  String _cleanPrice(dynamic priceHtml, dynamic price, bool isFree) {
    if (isFree) return 'Free';
    if (priceHtml != null && priceHtml.toString().isNotEmpty) {
      var s = priceHtml.toString().replaceAll(RegExp(r'<[^>]*>|&[^;]+;'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
      if (s.isNotEmpty) {
        return s.startsWith('₹') ? s : '₹$s';
      }
    }
    return '₹${price ?? 0}';
  }

  String _cleanHtml(dynamic text) {
    if (text == null) return '';
    return text.toString().replaceAll(RegExp(r'<[^>]*>|&[^;]+;'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  Future<void> _loadPackages() async {
    final user = Provider.of<UserModel>(context, listen: false).user;
    if (user == null) return;
    setState(() => _isLoadingPackages = true);
    try {
      final res = await ZipBizApiService().getVendorPackages(user);
      if (res['packages'] is List) {
        _packages = (res['packages'] as List).map((p) => Map<String, dynamic>.from(p)).toList();
      }
      if (res['user_packages'] is List) {
        _userPackages = (res['user_packages'] as List).map((p) => Map<String, dynamic>.from(p)).toList();
      }
      if (res['active_package'] is Map) {
        final act = Map<String, dynamic>.from(res['active_package']);
        if (!_userPackages.any((p) => p['id'] == act['id'] || p['product_id'] == act['product_id'])) {
          _userPackages.insert(0, act);
        }
      }
      _currentListingsCount = int.tryParse('${res['current_listings'] ?? 0}') ?? 0;
      _canAddListing = res['can_add_listing'] == true || res['has_active_package'] == true || _userPackages.isNotEmpty;
      if (_userPackages.isNotEmpty) {
        final active = _userPackages.firstWhere(
          (p) => p['is_active'] == true,
          orElse: () => _userPackages.first,
        );
        _selectedPackageProductId = int.tryParse('${active['product_id'] ?? active['id']}');
        _selectedPackageName = active['name']?.toString();
        final maxLim = int.tryParse('${active['max_listings'] ?? active['listing_limit'] ?? 1}') ?? 1;
        _canAddListing = maxLim == 0 || _currentListingsCount < maxLim;
      } else if (_packages.isNotEmpty) {
        final freePkg = _packages.firstWhere((p) => p['is_free'] == true, orElse: () => _packages.first);
        _selectedPackageProductId = int.tryParse('${freePkg['id']}');
        _selectedPackageName = freePkg['name']?.toString();
      }
    } catch (_) {}
    if (mounted) setState(() => _isLoadingPackages = false);
  }

  Future<void> _loadDynamicFields() async {
    final user = Provider.of<UserModel>(context, listen: false).user;
    if (user == null) {
      if (mounted) setState(() => _isLoadingFormFields = false);
      return;
    }
    try {
      final data = await ZipBizApiService().getListingFormFields(user, type: _listingType);
      final catsRaw = (data['categories'] is List) ? data['categories'] as List : [];
      final regsRaw = (data['regions'] is List)
          ? data['regions'] as List
          : ((data['service_areas'] is List) ? data['service_areas'] as List : []);

      final parsedCats = <Map<String, dynamic>>[];
      final parsedCatNames = <String>[];
      for (final c in catsRaw) {
        if (c is Map) {
          final name = (c['name'] ?? '').toString().trim();
          if (name.isNotEmpty && !parsedCatNames.contains(name)) {
            parsedCats.add(Map<String, dynamic>.from(c));
            parsedCatNames.add(name);
          }
        }
      }

      final parsedRegs = <Map<String, dynamic>>[];
      final parsedRegNames = <String>[];
      for (final r in regsRaw) {
        if (r is Map) {
          final name = (r['name'] ?? '').toString().trim();
          if (name.isNotEmpty && !parsedRegNames.contains(name)) {
            parsedRegs.add(Map<String, dynamic>.from(r));
            parsedRegNames.add(name);
          }
        }
      }

      if (mounted) {
        setState(() {
          _adminCategories = parsedCats;
          _categories = parsedCatNames;
          if (_selectedCategory == null || !_categories.contains(_selectedCategory)) {
            _selectedCategory = _categories.isNotEmpty ? _categories.first : null;
          }
          _adminRegions = parsedRegs;
          _regions = parsedRegNames;
          // Retain only valid admin regions when loaded
          _selectedRegions.removeWhere((sel) => !_regions.contains(sel));
          _isLoadingFormFields = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingFormFields = false);
    }
  }

  Future<void> _loadVendorConfig() async {
    final user = Provider.of<UserModel>(context, listen: false).user;
    if (user == null) return;
    try {
      final config = await ZipBizApiService().getVendorConfig(user);
      if (config['listing_types'] is List) {
        final types = (config['listing_types'] as List).map((t) => Map<String, dynamic>.from(t)).toList();
        if (types.isNotEmpty && mounted) {
          setState(() {
            _backendListingTypes = types;
          });
        }
      }
    } catch (_) {}
  }

  void _initDefaults() {
    _generateDefaultSlotsForAllDays();
    _faqs.add({
      'question': 'What is included in the visiting fee?',
      'answer': 'The visiting fee covers travel and the initial diagnostic assessment at your doorstep.',
    });
  }

  void _populateInitialData(Map<String, dynamic> item) {
    final rawType = (item['listing_type'] ?? 'doorstep').toString().toLowerCase();
    _listingType = (rawType == 'onsite' || rawType == 'on-site' || rawType == 'rent' || rawType == 'others')
        ? 'onsite'
        : 'doorstep';
    _titleController.text = (item['title'] ?? '').toString();

    // Safe category parsing (supports String, Map, or List)
    String? catName;
    if (item['category'] is Map && item['category']['name'] != null) {
      catName = item['category']['name'].toString().trim();
    } else if (item['category'] != null && item['category'] is! Map && item['category'].toString().trim().isNotEmpty) {
      catName = item['category'].toString().trim();
    } else if (item['categories'] is List && (item['categories'] as List).isNotEmpty) {
      final first = (item['categories'] as List).first;
      if (first is Map) {
        catName = (first['name'] ?? first['title'] ?? '').toString().trim();
      } else if (first != null) {
        catName = first.toString().trim();
      }
    }
    if (catName != null && catName.isNotEmpty) {
      _selectedCategory = catName;
    }

    _logoUrlController.text = (item['featured_image_url'] ?? item['featured_image'] ?? item['image'] ?? '').toString();
    _addressController.text = (item['address'] ?? '').toString();
    _friendlyAddressController.text = (item['friendly_address'] ?? '').toString();

    // Safe multi-region parsing
    _selectedRegions.clear();
    for (final listKey in ['locations', 'regions']) {
      if (item[listKey] is List) {
        for (final entry in (item[listKey] as List)) {
          final n = entry is Map ? (entry['name'] ?? entry['title'] ?? '').toString().trim() : (entry?.toString().trim() ?? '');
          if (n.isNotEmpty) _selectedRegions.add(n);
        }
      }
    }
    if (_selectedRegions.isEmpty) {
      if (item['location'] is Map && item['location']['name'] != null) {
        _selectedRegions.add(item['location']['name'].toString().trim());
      } else if (item['region'] != null && item['region'] is! Map && item['region'].toString().trim().isNotEmpty) {
        _selectedRegions.add(item['region'].toString().trim());
      }
    }

    _serviceAreaController.text = item['service_area'] ?? '';
    _subCategoryController.text = item['sub_category'] ?? '';
    _keywordsController.text = item['keywords'] ?? '';
    _descriptionController.text = item['description'] ?? '';
    _phoneController.text = item['phone'] ?? '';
    _emailController.text = item['email'] ?? '';
    _websiteController.text = item['website'] ?? '';
    _visitingFeeController.text = '${item['visiting_fee'] ?? '0'}';
    _inspectionFeeController.text = '${item['inspection_fee'] ?? '0'}';
    if (item['mandatory_fees'] is List) {
      final mfList = (item['mandatory_fees'] as List).whereType<Map>().toList();
      if (mfList.isNotEmpty) {
        _additionalFeeLabelController.text = (mfList.first['title'] ?? mfList.first['label'] ?? '').toString();
        _additionalFeeAmountController.text = '${mfList.first['price'] ?? mfList.first['amount'] ?? ''}';
      }
    } else {
      _additionalFeeLabelController.text = (item['additional_fee_label'] ?? item['vendor_fee_label'] ?? '').toString();
      final vAmt = item['additional_fee_amount'] ?? item['vendor_fee_amount'];
      _additionalFeeAmountController.text = vAmt != null ? '$vAmt' : '';
    }
    _slotInterval = double.tryParse('${item['slot_interval']}') ?? 1.0;
    _minBookingValueController.text = '${item['min_booking_value'] ?? item['_min_booking_value'] ?? ''}';

    final rawSlots = item['slots'] ?? item['_slots'];
    if (rawSlots != null) {
      try {
        dynamic parsed = rawSlots;
        if (rawSlots is String) {
          parsed = jsonDecode(rawSlots);
        }
        if (parsed is List) {
          for (int i = 0; i < parsed.length && i < 7; i++) {
            final dayList = parsed[i];
            if (dayList is List) {
              _daySlots[i] = dayList.map((s) => s.toString()).toList();
            }
          }
        } else if (parsed is Map) {
          for (int i = 0; i < 7; i++) {
            final dayList = parsed[i] ?? parsed['$i'] ?? parsed[_dayNames[i].toLowerCase()];
            if (dayList is List) {
              _daySlots[i] = dayList.map((s) => s.toString()).toList();
            }
          }
        }
      } catch (_) {}
    }
    if (_daySlots.every((day) => day.isEmpty)) {
      _generateDefaultSlotsForAllDays();
    }
    
    // Resilient boolean evaluation
    _bookingEnabled = item['booking_status'] == true || item['booking_status'] == 'on' || item['booking_status'] == '1';
    _slotsEnabled = item['slots_status'] == true || item['slots_status'] == 'on' || item['slots_status'] == '1';
    _slotLimit = int.tryParse('${item['slot_limit']}') ?? 5;

    final rawGallery = item['gallery_urls'] ?? item['gallery'];
    if (rawGallery is List) {
      _galleryImages.clear();
      for (var img in rawGallery) {
        if (img is String && img.isNotEmpty) {
          _galleryImages.add(img);
        } else if (img is Map && img['url'] != null) {
          _galleryImages.add(img['url'].toString());
        }
      }
    }

    if (item['service_items'] is List && (item['service_items'] as List).isNotEmpty) {
      _menuServices.clear();
      for (var elem in (item['service_items'] as List)) {
        if (elem is Map) {
          _menuServices.add({
            'section_title': (elem['section_title'] ?? 'Standard Services').toString(),
            'name': elem['name'] ?? '',
            'price': '${elem['price'] ?? ''}',
            'description': elem['description'] ?? '',
            'image': (elem['image_url'] ?? elem['image'] ?? '').toString(),
            'raw_image': (elem['image'] ?? '').toString(),
            'bookable': true,
          });
        }
      }
    } else if (item['menu'] is List) {
      _menuServices.clear();
      for (var group in (item['menu'] as List)) {
        final secTitle = (group['menu_title'] ?? 'Standard Services').toString();
        final elements = group['menu_elements'] ?? group['menu'];
        if (elements is List) {
          for (var elem in elements) {
            _menuServices.add({
              'section_title': secTitle,
              'name': elem['name'] ?? '',
              'price': '${elem['price'] ?? ''}',
              'description': elem['description'] ?? '',
              'image': (elem['image_url'] ?? elem['image'] ?? '').toString(),
              'raw_image': (elem['image'] ?? '').toString(),
              'bookable': elem['bookable'] == 'on' || elem['bookable'] == true || elem['bookable'] == '1',
            });
          }
        }
      }
    }

    final rawFaqs = item['faqs'] ?? item['faq'];
    if (rawFaqs is List) {
      _faqs.clear();
      for (var f in rawFaqs) {
        if (f is Map) {
          _faqs.add({
            'question': f['question']?.toString() ?? '',
            'answer': f['answer']?.toString() ?? '',
          });
        }
      }
    }
    if (item['show_faq'] != null) {
      _faqEnabled = item['show_faq'] == true || item['show_faq'] == '1';
    }

    final showCouponsVal = item['show_coupons'] ?? item['_show_coupons'];
    if (showCouponsVal != null) {
      _showCoupons = showCouponsVal == true || showCouponsVal == 'on' || showCouponsVal == '1';
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _subCategoryController.dispose();
    _keywordsController.dispose();
    _logoUrlController.dispose();
    _addressController.dispose();
    _friendlyAddressController.dispose();
    _serviceAreaController.dispose();
    _newImageUrlController.dispose();
    _descriptionController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _websiteController.dispose();
    _visitingFeeController.dispose();
    _inspectionFeeController.dispose();
    _additionalFeeLabelController.dispose();
    _additionalFeeAmountController.dispose();
    _minBookingValueController.dispose();
    super.dispose();
  }


  Future<void> _pickAndUploadFeaturedImage() async {
    final user = Provider.of<UserModel>(context, listen: false).user;
    if (user == null) return;

    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.gallery, imageQuality: 85);
      if (picked == null) return;

      setState(() => _isUploadingFeatured = true);
      final bytes = await picked.readAsBytes();
      final base64String = base64Encode(bytes);
      final res = await ZipBizApiService().uploadMedia(
        user: user,
        base64Data: base64String,
        fileName: picked.name,
      );

      final url = res['url'] as String?;
      final id = res['id'] as int?;
      if (url != null && url.isNotEmpty) {
        setState(() {
          _logoUrlController.text = url;
          _featuredImageId = id;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Image uploaded to media library!'), backgroundColor: ZipBizColors.statusOpen),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Upload failed: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _isUploadingFeatured = false);
    }
  }

  Future<void> _pickAndUploadGalleryImage() async {
    final user = Provider.of<UserModel>(context, listen: false).user;
    if (user == null) return;

    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.gallery, imageQuality: 85);
      if (picked == null) return;

      setState(() => _isUploadingGallery = true);
      final bytes = await picked.readAsBytes();
      final base64String = base64Encode(bytes);
      final res = await ZipBizApiService().uploadMedia(
        user: user,
        base64Data: base64String,
        fileName: picked.name,
      );

      final url = res['url'] as String?;
      final id = res['id'] as int?;
      if (url != null && url.isNotEmpty) {
        setState(() {
          _galleryImages.add(url);
          if (id != null) _galleryImageIds.add(id);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Photo added to gallery!'), backgroundColor: ZipBizColors.statusOpen),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Upload failed: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _isUploadingGallery = false);
    }
  }

  List<int> _resolveSelectedRegionIds() {
    final ids = <int>[];
    for (final name in _selectedRegions) {
      final match = _adminRegions.firstWhere(
        (r) => (r['name'] ?? '').toString().trim().toLowerCase() == name.toLowerCase(),
        orElse: () => <String, dynamic>{},
      );
      final id = int.tryParse('${match['id'] ?? ''}');
      if (id != null && id > 0) ids.add(id);
    }
    return ids;
  }

  List<int> _resolveSelectedCategoryIds() {
    final ids = <int>[];
    if (_selectedCategory != null) {
      final match = _adminCategories.firstWhere(
        (c) => (c['name'] ?? '').toString().trim().toLowerCase() == _selectedCategory!.trim().toLowerCase(),
        orElse: () => <String, dynamic>{},
      );
      final id = int.tryParse('${match['id'] ?? ''}');
      if (id != null && id > 0) ids.add(id);
    }
    return ids;
  }

  bool _validateBeforeNextStep(int effectiveStep) {
    final isNew = widget.initialListing == null;
    if (isNew && effectiveStep == 0) {
      if (_selectedPackageProductId == null && _packages.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please select a subscription plan.'), backgroundColor: Colors.orange),
        );
        return false;
      }
      final selPkg = _packages.firstWhere(
        (p) => int.tryParse('${p['id']}') == _selectedPackageProductId,
        orElse: () => _userPackages.isNotEmpty ? _userPackages.first : <String, dynamic>{},
      );
      final isSelFree = selPkg['is_free'] == true || (num.tryParse('${selPkg['price'] ?? 0}') ?? 0) <= 0;
      final hasUserAct = _userPackages.any((p) =>
          (int.tryParse('${p['product_id'] ?? p['id']}') == _selectedPackageProductId) && p['is_active'] == true);
      if (!isSelFree && !hasUserAct) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please activate or subscribe to the selected plan before continuing.'), backgroundColor: Colors.orange),
        );
        return false;
      }
      final maxLim = int.tryParse('${selPkg['max_listings'] ?? selPkg['listing_limit'] ?? 1}') ?? 1;
      if (maxLim > 0 && _currentListingsCount >= maxLim) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Plan limit reached ($maxLim business allowed). Upgrade your plan to add more.'), backgroundColor: Colors.red),
        );
        return false;
      }
    } else if (effectiveStep == 2) {
      if (_titleController.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please enter your business name.'), backgroundColor: Colors.red),
        );
        return false;
      }
      if (_selectedCategory == null || _selectedCategory!.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please select a business category.'), backgroundColor: Colors.red),
        );
        return false;
      }
    } else if (effectiveStep == 3) {
      if (_addressController.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please enter your business physical address.'), backgroundColor: Colors.red),
        );
        return false;
      }
      if (_friendlyAddressController.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please enter Friendly Display Address (Sector/Phase/Area).'), backgroundColor: Colors.red),
        );
        return false;
      }
      if (_selectedRegions.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please select at least 1 service area.'), backgroundColor: Colors.red),
        );
        return false;
      }
    } else if (effectiveStep == 5) {
      if (_phoneController.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please enter a contact phone number.'), backgroundColor: Colors.red),
        );
        return false;
      }
    } else if (effectiveStep == 7) {
      if (_menuServices.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please add at least 1 service package.'), backgroundColor: Colors.red),
        );
        return false;
      }
    }
    return true;
  }

  Future<void> _submitListing() async {
    final user = Provider.of<UserModel>(context, listen: false).user;
    if (user == null) return;

    final isNew = widget.initialListing == null;
    if (isNew && !_validateBeforeNextStep(0)) {
      setState(() => _currentStep = 0);
      return;
    }
    if (_titleController.text.trim().isEmpty || _selectedCategory == null || _selectedCategory!.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fill Business Name and Category.'), backgroundColor: Colors.red),
      );
      setState(() => _currentStep = isNew ? 2 : 1);
      return;
    }
    if (_addressController.text.trim().isEmpty || _friendlyAddressController.text.trim().isEmpty || _selectedRegions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fill Physical Address, Friendly Display Address, and select at least 1 Service Area.'), backgroundColor: Colors.red),
      );
      setState(() => _currentStep = isNew ? 3 : 2);
      return;
    }
    if (_phoneController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid contact phone number.'), backgroundColor: Colors.red),
      );
      setState(() => _currentStep = isNew ? 5 : 4);
      return;
    }
    if (_menuServices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please add at least 1 service package before submitting.'), backgroundColor: Colors.red),
      );
      setState(() => _currentStep = isNew ? 7 : 6);
      return;
    }

    setState(() => _isSubmitting = true);

    final Map<String, List<Map<String, dynamic>>> groupedServices = {};
    for (final s in _menuServices) {
      final sec = (s['section_title'] ?? _selectedCategory ?? 'Standard Services').toString().trim();
      final key = sec.isNotEmpty ? sec : 'Standard Services';
      groupedServices.putIfAbsent(key, () => []).add({
        'name': s['name'],
        'price': s['price'],
        'description': s['description'],
        'image': (s['raw_image'] ?? s['image'] ?? '').toString(),
        'bookable': s['bookable'] == true ? 'on' : 'off',
      });
    }

    final payload = {
      'strict_app_form': true,
      'listing_type': _listingType,
      'title': _titleController.text.trim(),
      if (_selectedPackageProductId != null) 'package_id': _selectedPackageProductId,
      'category': _selectedCategory ?? '',
      if (_resolveSelectedCategoryIds().isNotEmpty) 'category_ids': _resolveSelectedCategoryIds(),
      'sub_category': _subCategoryController.text.trim(),
      'keywords': _keywordsController.text.trim(),
      'featured_image': _logoUrlController.text.trim(),
      'address': _addressController.text.trim(),
      'friendly_address': _friendlyAddressController.text.trim(),
      'region': _selectedRegions.join(', '),
      'service_areas': _selectedRegions.toList(),
      if (_resolveSelectedRegionIds().isNotEmpty) 'location_ids': _resolveSelectedRegionIds(),
      'service_area': _selectedRegions.join(', '),
      'gallery': _galleryImages,
      'description': _descriptionController.text.trim(),
      'phone': _phoneController.text.trim(),
      'email': _emailController.text.trim(),
      'website': _websiteController.text.trim(),
      'opening_hours': _openingHours,
      'booking_status': _bookingEnabled ? 'on' : 'off',
      'slots_status': _slotsEnabled ? 'on' : 'off',
      'slot_limit': _slotLimit,
      'slots': _daySlots,
      '_slots': _daySlots,
      'visiting_fee': _visitingFeeController.text.trim(),
      'inspection_fee': _inspectionFeeController.text.trim(),
      'min_booking_value': _minBookingValueController.text.trim(),
      'slot_interval': _slotInterval,
      'additional_fee_label': _additionalFeeLabelController.text.trim(),
      'additional_fee_amount': _additionalFeeAmountController.text.trim(),
      if (_featuredImageId != null) 'image_id': _featuredImageId,
      if (_galleryImageIds.isNotEmpty) 'gallery_ids': _galleryImageIds,
      'menu': groupedServices.entries.map((e) => {
        'menu_title': e.key,
        'menu_elements': e.value,
      }).toList(),
      'faq': _faqEnabled ? _faqs : [],
      'show_coupons': _showCoupons ? 'on' : 'off',
    };

    try {
      if (widget.initialListing != null) {
        final id = int.tryParse(widget.initialListing!['id']?.toString() ?? '0') ?? 0;
        await ZipBizApiService().updateVendorListing(user: user, id: id, data: payload);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Business updated & submitted for admin approval!'),
            backgroundColor: ZipBizColors.statusOpen,
          ),
        );
      } else {
        await ZipBizApiService().createVendorListing(user: user, data: payload);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Business submitted for admin approval! Once approved, it will go live in the app & website.'),
            backgroundColor: ZipBizColors.statusOpen,
            duration: Duration(seconds: 4),
          ),
        );
      }
      Navigator.pop(context, true);
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to save business: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _addServiceDialog({String? prefilledGroup, int? editIndex}) {
    final editingItem = (editIndex != null && editIndex >= 0 && editIndex < _menuServices.length)
        ? _menuServices[editIndex]
        : null;
    final existingGroups = _menuServices
        .map((s) => (s['section_title'] ?? '').toString().trim())
        .where((g) => g.isNotEmpty)
        .toSet()
        .toList();
    final initialGroup = editingItem != null
        ? (editingItem['section_title'] ?? '').toString().trim()
        : (prefilledGroup?.trim().isNotEmpty == true
            ? prefilledGroup!.trim()
            : (existingGroups.isNotEmpty ? existingGroups.last : ''));
    final groupCtrl = TextEditingController(text: initialGroup);
    final nameCtrl = TextEditingController(text: editingItem?['name']?.toString() ?? '');
    final priceCtrl = TextEditingController(text: editingItem?['price']?.toString() ?? '');
    final descCtrl = TextEditingController(text: editingItem?['description']?.toString() ?? '');
    bool bookable = editingItem != null ? (editingItem['bookable'] == true) : true;
    String? uploadedImageUrl = (editingItem?['image'] ?? '').toString().trim().isNotEmpty
        ? editingItem!['image'].toString().trim()
        : null;
    String? uploadedRawPath = (editingItem?['raw_image'] ?? '').toString().trim().isNotEmpty
        ? editingItem!['raw_image'].toString().trim()
        : uploadedImageUrl;
    bool isUploadingSvcPhoto = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(
            editingItem != null ? 'Edit Service Package' : 'Add Service Package',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: groupCtrl,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Service Group Category *',
                    hintText: 'e.g. Doors & Windows, Split AC, Deep Clean',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                if (existingGroups.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ...existingGroups.map((g) {
                        final isSelected = groupCtrl.text.trim().toLowerCase() == g.toLowerCase();
                        return ChoiceChip(
                          label: Text(g, style: const TextStyle(fontSize: 11)),
                          selected: isSelected,
                          selectedColor: ZipBizColors.primaryContainer.withOpacity(0.18),
                          onSelected: (_) => setDialogState(() => groupCtrl.text = g),
                        );
                      }),
                      ActionChip(
                        label: const Text('+ New Group', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: ZipBizColors.primaryContainer)),
                        onPressed: () => setDialogState(() => groupCtrl.clear()),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Service Name *', hintText: 'e.g. Balcony Window Cleaning'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: priceCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Price (₹) *', prefixText: '₹ '),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Description', hintText: 'What is included in this service'),
                ),
                const SizedBox(height: 12),
                const Text('Service Photo (Optional)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    if (uploadedImageUrl != null && uploadedImageUrl!.isNotEmpty) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(
                          ZipBizApiService().resolveMediaUrl(uploadedImageUrl),
                          width: 48,
                          height: 48,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const Icon(Icons.image, size: 32),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          alignment: Alignment.center,
                          minimumSize: const Size(0, 42),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        ),
                        onPressed: isUploadingSvcPhoto
                            ? null
                            : () async {
                                final user = Provider.of<UserModel>(context, listen: false).user;
                                if (user == null) return;
                                try {
                                  final picker = ImagePicker();
                                  final picked = await picker.pickImage(source: ImageSource.gallery, imageQuality: 85);
                                  if (picked == null) return;
                                  setDialogState(() => isUploadingSvcPhoto = true);
                                  final bytes = await picked.readAsBytes();
                                  final res = await ZipBizApiService().uploadMedia(
                                    user: user,
                                    base64Data: base64Encode(bytes),
                                    fileName: picked.name,
                                  );
                                  setDialogState(() {
                                    uploadedImageUrl = (res['url'] ?? '').toString();
                                    uploadedRawPath = (res['path'] ?? res['url'] ?? '').toString();
                                    isUploadingSvcPhoto = false;
                                  });
                                } catch (e) {
                                  setDialogState(() => isUploadingSvcPhoto = false);
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text('Photo upload failed: $e'), backgroundColor: Colors.red),
                                    );
                                  }
                                }
                              },
                        child: Center(
                          widthFactor: 1,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              isUploadingSvcPhoto
                                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                                  : const Icon(Icons.photo_camera_outlined, size: 16),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  isUploadingSvcPhoto ? 'Uploading...' : (uploadedImageUrl != null ? 'Change Photo' : 'Browse & Upload Photo'),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.0),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (uploadedImageUrl != null)
                      IconButton(
                        icon: const Icon(Icons.close, size: 18, color: Colors.red),
                        onPressed: () => setDialogState(() {
                          uploadedImageUrl = null;
                          uploadedRawPath = null;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Bookable Online'),
                  subtitle: const Text('Allow customers to book this service package'),
                  value: bookable,
                  activeColor: ZipBizColors.primaryContainer,
                  onChanged: (val) => setDialogState(() => bookable = val),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: ZipBizColors.primaryContainer,
                foregroundColor: Colors.white,
                alignment: Alignment.center,
                minimumSize: const Size(0, 40),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () {
                final secTitle = groupCtrl.text.trim();
                if (nameCtrl.text.trim().isEmpty || priceCtrl.text.trim().isEmpty || secTitle.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Please enter Service Group Category, Service Name, and Price.'), backgroundColor: Colors.red),
                  );
                  return;
                }
                final entryData = {
                  'section_title': secTitle,
                  'name': nameCtrl.text.trim(),
                  'price': priceCtrl.text.trim(),
                  'description': descCtrl.text.trim(),
                  'image': uploadedImageUrl ?? '',
                  'raw_image': uploadedRawPath ?? '',
                  'bookable': bookable,
                };
                setState(() {
                  if (editIndex != null && editIndex >= 0 && editIndex < _menuServices.length) {
                    _menuServices[editIndex] = entryData;
                  } else {
                    _menuServices.add(entryData);
                  }
                });
                Navigator.pop(ctx);
              },
              child: Center(
                widthFactor: 1,
                child: Text(
                  editingItem != null ? 'Save Changes' : 'Add Service',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.bold, height: 1.0),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _addCustomSlotDialog(int dayIdx) {
    final startCtrl = TextEditingController(text: '09:00 AM');
    final endCtrl = TextEditingController(text: '10:00 AM');
    final capCtrl = TextEditingController(text: '$_slotLimit');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Add Slot to ${_dayNames[dayIdx]}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: startCtrl,
              decoration: const InputDecoration(labelText: 'Start Time (e.g. 09:00 AM)'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: endCtrl,
              decoration: const InputDecoration(labelText: 'End Time (e.g. 10:00 AM)'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: capCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Max Bookings (Capacity)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: ZipBizColors.primaryContainer, foregroundColor: Colors.white),
            onPressed: () {
              final s = startCtrl.text.trim();
              final e = endCtrl.text.trim();
              final c = int.tryParse(capCtrl.text.trim()) ?? _slotLimit;
              if (s.isNotEmpty && e.isNotEmpty) {
                setState(() {
                  _daySlots[dayIdx].add('$s - $e|$c');
                });
                Navigator.pop(ctx);
              }
            },
            child: const Text('Add Slot'),
          ),
        ],
      ),
    );
  }

  void _addFaqDialog() {
    final qCtrl = TextEditingController();
    final aCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Add FAQ', style: TextStyle(fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: qCtrl,
              decoration: const InputDecoration(labelText: 'Question *', hintText: 'e.g. Do you bring tools?'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: aCtrl,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Answer *', hintText: 'Yes, all verified technicians carry standard kits.'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: ZipBizColors.primaryContainer, foregroundColor: Colors.white),
            onPressed: () {
              if (qCtrl.text.trim().isNotEmpty && aCtrl.text.trim().isNotEmpty) {
                setState(() {
                  _faqs.add({
                    'question': qCtrl.text.trim(),
                    'answer': aCtrl.text.trim(),
                  });
                });
                Navigator.pop(ctx);
              }
            },
            child: const Text('Add FAQ'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.initialListing == null;
    final steps = isNew
        ? [
            'Plan',
            'Type',
            'Basic',
            'Location',
            'Gallery',
            'Contact',
            'Hours',
            'Pricing',
            'FAQs & Coupons',
            'Review',
          ]
        : [
            'Type',
            'Basic',
            'Location',
            'Gallery',
            'Contact',
            'Hours',
            'Pricing',
            'FAQs & Coupons',
            'Review',
          ];

    return Scaffold(
      backgroundColor: ZipBizColors.surface,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: ZipBizColors.onSurface, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          widget.initialListing != null ? 'Edit Business' : 'Add Business',
          style: ZipBizTypography.headlineSmall.copyWith(fontSize: 18),
        ),
      ),
      body: Column(
        children: [
          // Step Progress Bar
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Step ${_currentStep + 1} of ${steps.length}: ${steps[_currentStep]}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: ZipBizColors.primaryContainer)),
                    Text('${((_currentStep + 1) / steps.length * 100).toInt()}% Complete',
                        style: const TextStyle(fontSize: 12, color: Colors.grey)),
                  ],
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: (_currentStep + 1) / steps.length,
                  backgroundColor: ZipBizColors.surfaceContainer,
                  valueColor: const AlwaysStoppedAnimation<Color>(ZipBizColors.primaryContainer),
                  borderRadius: BorderRadius.circular(4),
                ),
              ],
            ),
          ),

          // Step Body
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: _buildStepContent(),
            ),
          ),

          // Bottom Navigation Buttons
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: Color(0xFFF0EDED))),
            ),
            child: SafeArea(
              child: Row(
                children: [
                  if (_currentStep > 0)
                    Expanded(
                      flex: 1,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          side: const BorderSide(color: ZipBizColors.outline),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: () => setState(() => _currentStep--),
                        child: const Text('Back', style: TextStyle(color: ZipBizColors.onSurface)),
                      ),
                    ),
                  if (_currentStep > 0) const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ZipBizButton(
                      text: _currentStep == steps.length - 1
                          ? (widget.initialListing != null ? 'Update Business' : 'Submit Business')
                          : 'Next Step',
                      isLoading: _isSubmitting,
                      onPressed: () {
                        if (_currentStep < steps.length - 1) {
                          final eff = isNew ? _currentStep : _currentStep + 1;
                          if (!_validateBeforeNextStep(eff)) {
                            return;
                          }
                          setState(() => _currentStep++);
                        } else {
                          _submitListing();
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

  Widget _buildStepContent() {
    final isNew = widget.initialListing == null;
    final effectiveStep = isNew ? _currentStep : _currentStep + 1;

    switch (effectiveStep) {
      case 0:
        return _buildStep0Plan();
      case 1:
        return _buildStep1Type();
      case 2:
        return _buildStep2Basic();
      case 3:
        return _buildStep3Location();
      case 4:
        return _buildStep4Gallery();
      case 5:
        return _buildStep5Contact();
      case 6:
        return _buildStep6Hours();
      case 7:
        return _buildStep7Pricing();
      case 8:
        return _buildStep8Faq();
      case 9:
        return _buildStep9Review();
      default:
        return const SizedBox();
    }
  }

  // Step 0: Plan Selection
  Widget _buildStep0Plan() {
    final user = Provider.of<UserModel>(context, listen: false).user;
    final displayPackages = _packages;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Choose Subscription Plan', style: ZipBizTypography.headlineMedium.copyWith(fontSize: 20)),
        const SizedBox(height: 6),
        Text('Plans & commission rates synced directly from ZipBiz Admin.', style: ZipBizTypography.bodySmall),
        const SizedBox(height: 16),

        // Active Package Banner
        if (_userPackages.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.green.shade50,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.green.shade300),
            ),
            child: Row(
              children: [
                const Icon(Icons.verified, color: Colors.green, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Active Plan: ${_userPackages.first['name'] ?? 'Starter Plan'}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.green),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Businesses Used: $_currentListingsCount / ${_userPackages.first['max_listings'] == 0 ? 'Unlimited' : (_userPackages.first['max_listings'] ?? 1)} • Commission: ${_userPackages.first['commission_rate'] ?? 15}%',
                        style: TextStyle(fontSize: 12, color: Colors.green.shade800),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: Colors.green, borderRadius: BorderRadius.circular(20)),
                  child: const Text('ACTIVE', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
        ],

        if (_isLoadingPackages)
          const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
        else if (displayPackages.isEmpty)
          ZipBizCard(
            child: Column(
              children: [
                const Icon(Icons.card_membership_outlined, size: 40, color: Colors.grey),
                const SizedBox(height: 8),
                const Text('Unable to load subscription plans from server.'),
                const SizedBox(height: 10),
                OutlinedButton(onPressed: _loadPackages, child: const Text('Retry')),
              ],
            ),
          )
        else
          ...displayPackages.map((pkg) {
            final id = int.tryParse('${pkg['id']}') ?? 0;
            final priceVal = num.tryParse('${pkg['price'] ?? 0}') ?? 0;
            final isFree = pkg['is_free'] == true || pkg['billing_cycle'] == 'free' || priceVal <= 0;
            final isSelected = _selectedPackageProductId == id;
            final hasActivePackage = _userPackages.any((p) =>
                (int.tryParse('${p['product_id'] ?? p['id']}') == id) && p['is_active'] == true);
            final maxLim = int.tryParse('${pkg['max_listings'] ?? pkg['listing_limit'] ?? 1}') ?? 1;
            final commRate = pkg['commission_rate'] ?? 15;
            final pkgFeatures = (pkg['features'] is List)
                ? (pkg['features'] as List).map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList()
                : <String>[];

            return ZipBizCard(
              margin: const EdgeInsets.only(bottom: 12),
              color: isSelected ? ZipBizColors.primaryFixed.withOpacity(0.15) : Colors.white,
              border: Border.all(
                color: isSelected ? ZipBizColors.primaryContainer : ZipBizColors.surfaceContainer,
                width: isSelected ? 2 : 1,
              ),
              onTap: () {
                setState(() {
                  _selectedPackageProductId = id;
                  _selectedPackageName = pkg['name']?.toString();
                });
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Icon(
                              isFree ? Icons.eco : Icons.workspace_premium,
                              color: isFree ? Colors.teal : ZipBizColors.primaryContainer,
                              size: 24,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(_cleanHtml(pkg['name'] ?? 'Plan'), style: ZipBizTypography.labelLarge.copyWith(fontSize: 16)),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: isFree ? Colors.green.shade100 : ZipBizColors.primaryFixed.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _cleanPrice(pkg['price_html'], pkg['price'], isFree),
                          style: TextStyle(
                            color: isFree ? Colors.green.shade800 : ZipBizColors.primaryContainer,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if ((pkg['description'] ?? '').toString().trim().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(_cleanHtml(pkg['description'] ?? ''), style: ZipBizTypography.bodySmall),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text('• ${maxLim == 0 ? 'Unlimited' : maxLim} Business${maxLim == 1 ? '' : 'es'}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.black87)),
                      Text('• $commRate% Commission', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.black87)),
                      if (pkg['allow_inquiry_form'] == true)
                        const Text('• Lead Inquiry Form', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.teal)),
                      if (pkg['priority_support'] == true)
                        const Text('• Priority Support', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.teal)),
                      if (pkg['is_featured_eligible'] == true)
                        const Text('• Featured Eligible', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.purple)),
                    ],
                  ),
                  if (pkgFeatures.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    ...pkgFeatures.map((f) => Text('✓ $f', style: const TextStyle(fontSize: 11.5, color: Colors.black54))),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (hasActivePackage)
                        const Text('Currently Subscribed', style: TextStyle(color: Colors.green, fontSize: 12, fontWeight: FontWeight.bold))
                      else if (isFree)
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.teal,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            alignment: Alignment.center,
                          ),
                          onPressed: _isActivatingPackage
                              ? null
                              : () async {
                                  if (user == null) return;
                                  setState(() => _isActivatingPackage = true);
                                  try {
                                    await ZipBizApiService().selectFreeVendorPackage(user, id);
                                    await _loadPackages();
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text('${pkg['name']} activated! You can now add your business.'), backgroundColor: Colors.green),
                                    );
                                  } catch (e) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text('Plan activation: $e'), backgroundColor: Colors.orange),
                                    );
                                  } finally {
                                    if (mounted) setState(() => _isActivatingPackage = false);
                                  }
                                },
                          child: _isActivatingPackage
                              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : const Text('Activate Free', textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
                        )
                      else
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            alignment: Alignment.center,
                          ),
                          onPressed: () {
                            setState(() {
                              _selectedPackageProductId = id;
                              _selectedPackageName = pkg['name']?.toString();
                            });
                          },
                          child: Text(isSelected ? 'Selected' : 'Select', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
                        ),
                    ],
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  // Step 1: Listing Type
  Widget _buildStep1Type() {
    final defaultTypes = [
      {'id': 'doorstep', 'title': 'Doorstep Service', 'desc': 'Home services, repairs, cleaning, plumbing, electricians & technicians', 'icon': Icons.home_repair_service},
      {'id': 'onsite', 'title': 'On Site Business', 'desc': 'Customers visit your venue: salon, clinic, studio, workshop & retail', 'icon': Icons.storefront},
    ];

    final types = _backendListingTypes.isNotEmpty
        ? _backendListingTypes.map((b) {
            final rawId = (b['id'] ?? b['slug'] ?? 'doorstep').toString().toLowerCase();
            final id = (rawId == 'onsite' || rawId == 'on-site' || rawId == 'rent') ? 'onsite' : 'doorstep';
            final name = (id == 'onsite' && (b['name'] == null || b['name'].toString().toLowerCase().contains('rent')))
                ? 'On Site Business'
                : (b['name'] ?? b['title'] ?? (id == 'onsite' ? 'On Site Business' : 'Doorstep Service')).toString();
            final isOnsite = id == 'onsite';
            return {
              'id': id,
              'title': name,
              'desc': (b['desc'] ?? (isOnsite
                  ? 'Customers visit your venue: salon, clinic, studio, workshop & retail'
                  : 'Home services, repairs, cleaning, plumbing, electricians & technicians')).toString(),
              'icon': isOnsite ? Icons.storefront : Icons.home_repair_service,
            };
          }).toList()
        : defaultTypes;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Choose Business Type', style: ZipBizTypography.headlineMedium.copyWith(fontSize: 20)),
        const SizedBox(height: 6),
        Text('Select the classification that best matches your business or offering.', style: ZipBizTypography.bodySmall),
        const SizedBox(height: 16),
        ...types.map((t) {
          final isSelected = _listingType == t['id'];
          return ZipBizCard(
            margin: const EdgeInsets.only(bottom: 12),
            color: isSelected ? ZipBizColors.primaryFixed.withOpacity(0.2) : Colors.white,
            border: Border.all(
              color: isSelected ? ZipBizColors.primaryContainer : ZipBizColors.surfaceContainer,
              width: isSelected ? 2 : 1,
            ),
            onTap: () => setState(() => _listingType = t['id'] as String),
            child: Row(
              children: [
                Icon(t['icon'] as IconData, size: 40, color: isSelected ? ZipBizColors.primaryContainer : Colors.grey),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t['title'] as String, style: ZipBizTypography.labelLarge.copyWith(fontSize: 16)),
                      const SizedBox(height: 4),
                      Text(t['desc'] as String, style: ZipBizTypography.bodySmall),
                    ],
                  ),
                ),
                Radio<String>(
                  value: t['id'] as String,
                  groupValue: _listingType,
                  activeColor: ZipBizColors.primaryContainer,
                  onChanged: (val) => setState(() => _listingType = val!),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  // Step 2: Basic Info
  Widget _buildStep2Basic() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Basic Information', style: ZipBizTypography.headlineMedium.copyWith(fontSize: 20)),
        const SizedBox(height: 6),
        Text('Provide essential information about your business.', style: ZipBizTypography.bodySmall),
        const SizedBox(height: 16),
        TextField(
          controller: _titleController,
          decoration: const InputDecoration(
            labelText: 'Business Name *',
            hintText: 'e.g. ZipBiz Expert Plumber Services',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        if (_isLoadingFormFields)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: LinearProgressIndicator(color: ZipBizColors.primaryContainer),
          )
        else if (_categories.isEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.red.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.red.shade200),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Text('No admin categories loaded. Please check your connection and retry.', style: TextStyle(fontSize: 12)),
                ),
                TextButton(onPressed: _loadDynamicFields, child: const Text('Retry')),
              ],
            ),
          )
        else
          DropdownButtonFormField<String>(
            value: _categories.contains(_selectedCategory) ? _selectedCategory : _categories.first,
            decoration: const InputDecoration(
              labelText: 'Category (Admin List) *',
              border: OutlineInputBorder(),
            ),
            items: _categories.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
            onChanged: (val) => setState(() => _selectedCategory = val),
          ),
        const SizedBox(height: 16),
        TextField(
          controller: _subCategoryController,
          decoration: const InputDecoration(
            labelText: 'Sub-Category',
            hintText: 'e.g. Geyser & Pipe Fitting',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _keywordsController,
          decoration: const InputDecoration(
            labelText: 'Keywords / Tags',
            hintText: 'e.g. plumber, pipe, tap repair, instant service',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _logoUrlController,
                decoration: const InputDecoration(
                  labelText: 'Logo / Featured Image URL',
                  hintText: 'https://zipbiz.in/wp-content/uploads/...',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: ZipBizColors.primaryContainer,
                foregroundColor: Colors.white,
                alignment: Alignment.center,
                minimumSize: const Size(0, 48),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: _isUploadingFeatured ? null : _pickAndUploadFeaturedImage,
              child: Center(
                widthFactor: 1,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    _isUploadingFeatured
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.cloud_upload_outlined, size: 16),
                    const SizedBox(width: 6),
                    Text(
                      _isUploadingFeatured ? 'Uploading...' : 'Upload',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.bold, height: 1.0),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (_logoUrlController.text.isNotEmpty) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.network(
              _logoUrlController.text,
              height: 90,
              width: 90,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox(),
            ),
          ),
        ],
      ],
    );
  }

  // Step 3: Location
  Widget _buildStep3Location() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Location & Service Areas', style: ZipBizTypography.headlineMedium.copyWith(fontSize: 20)),
        const SizedBox(height: 6),
        Text('Specify your business address and select at least 1 service area from the admin list.', style: ZipBizTypography.bodySmall),
        const SizedBox(height: 16),
        TextField(
          controller: _addressController,
          decoration: const InputDecoration(
            labelText: 'Physical Address *',
            hintText: 'e.g. SCO 42, Sector 34-C',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _friendlyAddressController,
          decoration: const InputDecoration(
            labelText: 'Friendly Display Address *',
            hintText: 'Sector/Phase/Area',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 18),
        Text('Service Areas (Select 1 or more) *', style: ZipBizTypography.labelLarge.copyWith(fontSize: 14)),
        const SizedBox(height: 4),
        Text(
          'Selected: ${_selectedRegions.isEmpty ? "None" : _selectedRegions.join(", ")}',
          style: TextStyle(fontSize: 12, color: _selectedRegions.isEmpty ? Colors.red : Colors.green.shade700, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        if (_isLoadingFormFields)
          const LinearProgressIndicator(color: ZipBizColors.primaryContainer)
        else if (_regions.isEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.orange.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.orange.shade200),
            ),
            child: Row(
              children: [
                const Expanded(child: Text('No admin service areas loaded.', style: TextStyle(fontSize: 12))),
                TextButton(onPressed: _loadDynamicFields, child: const Text('Retry')),
              ],
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _regions.map((area) {
              final isSel = _selectedRegions.contains(area);
              return FilterChip(
                label: Text(area),
                selected: isSel,
                selectedColor: ZipBizColors.primaryContainer,
                checkmarkColor: Colors.white,
                labelStyle: TextStyle(
                  color: isSel ? Colors.white : ZipBizColors.onSurface,
                  fontWeight: isSel ? FontWeight.bold : FontWeight.w500,
                ),
                onSelected: (checked) {
                  setState(() {
                    if (checked) {
                      _selectedRegions.add(area);
                    } else {
                      _selectedRegions.remove(area);
                    }
                  });
                },
              );
            }).toList(),
          ),
      ],
    );
  }

  // Step 4: Gallery
  Widget _buildStep4Gallery() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Media Gallery', style: ZipBizTypography.headlineMedium.copyWith(fontSize: 20)),
        const SizedBox(height: 6),
        Text('Showcase high-resolution photos of your work, equipment, and facility.', style: ZipBizTypography.bodySmall),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: ZipBizColors.primaryContainer,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
              minimumSize: const Size(0, 44),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              alignment: Alignment.center,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: _isUploadingGallery ? null : _pickAndUploadGalleryImage,
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _isUploadingGallery
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.add_photo_alternate_outlined, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    _isUploadingGallery ? 'Uploading Photo...' : 'Browse and Upload Photos',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.bold, height: 1.0),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _newImageUrlController,
                decoration: const InputDecoration(
                  labelText: 'Or enter Image URL',
                  hintText: 'https://...',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: ZipBizColors.surfaceContainer, foregroundColor: ZipBizColors.onSurface),
              onPressed: () {
                final url = _newImageUrlController.text.trim();
                if (url.isNotEmpty) {
                  setState(() {
                    _galleryImages.add(url);
                    _newImageUrlController.clear();
                  });
                }
              },
              child: const Text('Add URL'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_galleryImages.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: ZipBizColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: ZipBizColors.surfaceContainer),
            ),
            child: Column(
              children: const [
                Icon(Icons.photo_library_outlined, size: 48, color: Colors.grey),
                SizedBox(height: 8),
                Text('No gallery images added yet.'),
              ],
            ),
          )
        else
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: _galleryImages.asMap().entries.map((entry) {
              final idx = entry.key;
              final url = entry.value;
              return Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.network(
                      url,
                      width: 100,
                      height: 100,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        width: 100,
                        height: 100,
                        color: Colors.grey[200],
                        child: const Icon(Icons.broken_image, color: Colors.grey),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 4,
                    right: 4,
                    child: GestureDetector(
                      onTap: () => setState(() => _galleryImages.removeAt(idx)),
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                        child: const Icon(Icons.close, color: Colors.white, size: 14),
                      ),
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
      ],
    );
  }

  // Step 5: Contact & Description
  Widget _buildStep5Contact() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Contact & Description', style: ZipBizTypography.headlineMedium.copyWith(fontSize: 20)),
        const SizedBox(height: 6),
        Text('Tell customers about your expertise and how they can reach you directly.', style: ZipBizTypography.bodySmall),
        const SizedBox(height: 16),
        TextField(
          controller: _descriptionController,
          maxLines: 5,
          decoration: const InputDecoration(
            labelText: 'Business Description',
            hintText: 'Describe your background, guarantees, and service specialities...',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _phoneController,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'Direct Phone Number *',
            hintText: '+91 98765 43210',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _emailController,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Official Email',
            hintText: 'contact@partner.com',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _websiteController,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: 'Website',
            hintText: 'https://zipbiz.in',
            border: OutlineInputBorder(),
          ),
        ),
      ],
    );
  }

  // Step 6: Opening Hours
  Widget _buildStep6Hours() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Opening Hours', style: ZipBizTypography.headlineMedium.copyWith(fontSize: 20)),
        const SizedBox(height: 6),
        Text('Set operating timings for each day of the week.', style: ZipBizTypography.bodySmall),
        const SizedBox(height: 16),
        ..._openingHours.entries.map((entry) {
          final day = entry.key;
          final val = entry.value;
          final isOpen = val['open'] as bool;

          return ZipBizCard(
            margin: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 90,
                  child: Text(day, style: ZipBizTypography.labelMedium.copyWith(fontWeight: FontWeight.bold)),
                ),
                Switch(
                  value: isOpen,
                  activeColor: ZipBizColors.statusOpen,
                  onChanged: (v) => setState(() => val['open'] = v),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: isOpen
                      ? Row(
                          children: [
                            Expanded(
                              child: Text('${val['from']} - ${val['to']}', style: ZipBizTypography.bodySmall),
                            ),
                          ],
                        )
                      : const Text('Closed', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 12)),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  // Step 7: Pricing & Bookable Services
  Widget _buildStep7Pricing() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Pricing & Bookable Services', style: ZipBizTypography.headlineMedium.copyWith(fontSize: 20)),
        const SizedBox(height: 6),
        Text('Configure booking switches, slots, visit fees, and service packages.', style: ZipBizTypography.bodySmall),
        const SizedBox(height: 16),
        ZipBizCard(
          child: Column(
            children: [
              SwitchListTile(
                title: const Text('Enable Online Bookings', style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: const Text('Allows customers to reserve appointments directly through app'),
                value: _bookingEnabled,
                activeColor: ZipBizColors.statusOpen,
                onChanged: (val) => setState(() => _bookingEnabled = val),
              ),
              const Divider(),
              SwitchListTile(
                title: const Text('Time Slot Booking System', style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: const Text('Enables hourly customer slot selection'),
                value: _slotsEnabled,
                activeColor: ZipBizColors.primaryContainer,
                onChanged: (val) => setState(() => _slotsEnabled = val),
              ),
              if (_slotsEnabled) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Text('Max Bookings Per Slot: '),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: () {
                        if (_slotLimit > 1) setState(() => _slotLimit--);
                      },
                    ),
                    Text('$_slotLimit', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline),
                      onPressed: () => setState(() => _slotLimit++),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<double>(
                  value: [0.5, 1.0, 2.0, 3.0, 4.0, 5.0].contains(_slotInterval) ? _slotInterval : 1.0,
                  decoration: const InputDecoration(
                    labelText: 'Slot Duration / Interval',
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                  items: const [
                    DropdownMenuItem(value: 0.5, child: Text('30 Minutes (0.5 hr)')),
                    DropdownMenuItem(value: 1.0, child: Text('1 Hour Interval')),
                    DropdownMenuItem(value: 2.0, child: Text('2 Hours Interval')),
                    DropdownMenuItem(value: 3.0, child: Text('3 Hours Interval')),
                    DropdownMenuItem(value: 4.0, child: Text('4 Hours Interval')),
                    DropdownMenuItem(value: 5.0, child: Text('5 Hours Interval')),
                  ],
                  onChanged: (val) => setState(() => _slotInterval = val ?? 1.0),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Daily Slots Configuration:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    TextButton.icon(
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                      icon: const Icon(Icons.auto_awesome, size: 16),
                      label: const Text('Auto-Generate All', style: TextStyle(fontSize: 12)),
                      onPressed: () {
                        _generateDefaultSlotsForAllDays();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Generated standard slots for open days!'), duration: Duration(seconds: 2)),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: List.generate(7, (idx) {
                      final day = _dayNames[idx];
                      final isSelected = _activeSlotDayIndex == idx;
                      final count = _daySlots[idx].length;
                      final isOpen = _openingHours[day]?['open'] == true;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text('${day.substring(0, 3)} ($count)'),
                          selected: isSelected,
                          selectedColor: ZipBizColors.primaryContainer,
                          labelStyle: TextStyle(
                            color: isSelected ? Colors.white : (isOpen ? Colors.black87 : Colors.grey),
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                            fontSize: 12,
                          ),
                          onSelected: (_) => setState(() => _activeSlotDayIndex = idx),
                        ),
                      );
                    }),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: ZipBizColors.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: ZipBizColors.surfaceContainer),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${_dayNames[_activeSlotDayIndex]} Slots (${_daySlots[_activeSlotDayIndex].length}):',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                          InkWell(
                            onTap: () => _addCustomSlotDialog(_activeSlotDayIndex),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              child: Row(
                                children: [
                                  Icon(Icons.add, size: 16, color: ZipBizColors.primaryContainer),
                                  SizedBox(width: 2),
                                  Text('Add Slot', style: TextStyle(color: ZipBizColors.primaryContainer, fontWeight: FontWeight.bold, fontSize: 12)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (_daySlots[_activeSlotDayIndex].isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text('No slots for this day. Tap "Add Slot" or "Auto-Generate All".', style: TextStyle(color: Colors.grey, fontSize: 12)),
                        )
                      else
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _daySlots[_activeSlotDayIndex].map((s) {
                            final parts = s.split('|');
                            final timeText = parts[0];
                            final cap = parts.length > 1 ? parts[1] : '$_slotLimit';
                            return Chip(
                              label: Text('$timeText (max $cap)', style: const TextStyle(fontSize: 11)),
                              backgroundColor: Colors.white,
                              deleteIcon: const Icon(Icons.close, size: 14),
                              onDeleted: () {
                                setState(() {
                                  _daySlots[_activeSlotDayIndex].remove(s);
                                });
                              },
                            );
                          }).toList(),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              flex: 3,
              child: TextField(
                controller: _additionalFeeLabelController,
                decoration: const InputDecoration(
                  labelText: 'Custom Additional Fee Name (Optional)',
                  hintText: 'e.g. Material / Night Charge',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _additionalFeeAmountController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Amount (₹)',
                  prefixText: '₹ ',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _minBookingValueController,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Minimum Booking Value (₹) (Optional)',
            hintText: 'e.g. 299 - minimum service order total required to book',
            prefixText: '₹ ',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 20),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Service Menu (${_menuServices.length}) *', style: ZipBizTypography.headlineSmall.copyWith(fontSize: 16)),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: ZipBizColors.primaryContainer,
                foregroundColor: Colors.white,
                alignment: Alignment.center,
                minimumSize: const Size(0, 40),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () => _addServiceDialog(),
              child: const Center(
                widthFactor: 1,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(Icons.add, size: 16),
                    SizedBox(width: 6),
                    Text(
                      'Add Category / Service',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, height: 1.0),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_menuServices.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.red.shade50,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.red.shade200),
            ),
            child: const Text(
              'At least 1 service package is required. Group services by category (e.g. Doors & Windows, Split AC) and tap "+ Add Category / Service" above.',
              style: TextStyle(fontSize: 12.5, color: Color(0xFF991B1B), fontWeight: FontWeight.w600),
            ),
          ),
        ...(() {
          final Map<String, List<MapEntry<int, Map<String, dynamic>>>> grouped = {};
          for (int i = 0; i < _menuServices.length; i++) {
            final item = _menuServices[i];
            final sec = (item['section_title'] ?? '').toString().trim();
            final key = sec.isNotEmpty ? sec : 'Standard Services';
            grouped.putIfAbsent(key, () => []).add(MapEntry(i, item));
          }
          return grouped.entries.map((groupEntry) {
            final groupName = groupEntry.key;
            final items = groupEntry.value;
            return Container(
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.orange.shade200),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: ZipBizColors.primaryContainer.withOpacity(0.08),
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '$groupName (${items.length})',
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: ZipBizColors.primaryContainer),
                          ),
                        ),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(Icons.add, size: 15, color: ZipBizColors.primaryContainer),
                          label: const Text('Add to Group', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: ZipBizColors.primaryContainer)),
                          onPressed: () => _addServiceDialog(prefilledGroup: groupName),
                        ),
                      ],
                    ),
                  ),
                  ...items.map((entry) {
                    final idx = entry.key;
                    final s = entry.value;
                    final isBookable = s['bookable'] == true;
                    final svcImg = (s['image'] ?? '').toString().trim();

                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        border: Border(top: BorderSide(color: Colors.grey.shade200)),
                      ),
                      child: Row(
                        children: [
                          if (svcImg.isNotEmpty) ...[
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.network(
                                ZipBizApiService().resolveMediaUrl(svcImg),
                                width: 48,
                                height: 48,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => const SizedBox(),
                              ),
                            ),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(child: Text(s['name'] ?? '', style: ZipBizTypography.labelLarge)),
                                    const SizedBox(width: 6),
                                    if (isBookable)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(color: ZipBizColors.statusOpen.withOpacity(0.15), borderRadius: BorderRadius.circular(4)),
                                        child: const Text('Bookable', style: TextStyle(color: ZipBizColors.statusOpen, fontSize: 10, fontWeight: FontWeight.bold)),
                                      ),
                                  ],
                                ),
                                if ((s['description'] ?? '').toString().isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(s['description'] ?? '', style: ZipBizTypography.bodySmall),
                                ],
                                const SizedBox(height: 4),
                                Text('₹${s['price']}', style: ZipBizTypography.headlineSmall.copyWith(fontSize: 14, color: ZipBizColors.primary)),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.edit_outlined, size: 19, color: ZipBizColors.primaryContainer),
                            onPressed: () => _addServiceDialog(editIndex: idx),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, size: 19, color: Colors.red),
                            onPressed: () => setState(() => _menuServices.removeAt(idx)),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            );
          }).toList();
        })(),
      ],
    );
  }

  // Step 8: FAQ Section & Coupons
  Widget _buildStep8Faq() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('FAQ Section (Optional)', style: ZipBizTypography.headlineMedium.copyWith(fontSize: 20)),
            Switch(
              value: _faqEnabled,
              activeColor: ZipBizColors.primaryContainer,
              onChanged: (val) => setState(() => _faqEnabled = val),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text('Help customers with common questions regarding policies, materials, and warranties.', style: ZipBizTypography.bodySmall),
        const SizedBox(height: 16),
        if (_faqEnabled) ...[
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add Question'),
              onPressed: _addFaqDialog,
            ),
          ),
          ..._faqs.asMap().entries.map((entry) {
            final idx = entry.key;
            final f = entry.value;

            return ZipBizCard(
              margin: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Q: ${f['question']}', style: ZipBizTypography.labelLarge.copyWith(fontSize: 14)),
                        const SizedBox(height: 4),
                        Text('A: ${f['answer']}', style: ZipBizTypography.bodySmall),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    onPressed: () => setState(() => _faqs.removeAt(idx)),
                  ),
                ],
              ),
            );
          }),
        ],
        const SizedBox(height: 24),
        const Divider(height: 1),
        const SizedBox(height: 20),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Show Coupons in Business Profile', style: ZipBizTypography.headlineMedium.copyWith(fontSize: 18)),
                  const SizedBox(height: 4),
                  Text('Display your promotional discount coupons directly on your business detail page for customers.', style: ZipBizTypography.bodySmall),
                ],
              ),
            ),
            Switch(
              value: _showCoupons,
              activeColor: ZipBizColors.primaryContainer,
              onChanged: (val) => setState(() => _showCoupons = val),
            ),
          ],
        ),
        if (_showCoupons) ...[
          const SizedBox(height: 12),
          if (_availableCoupons.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.grey.withOpacity(0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.grey.withOpacity(0.2)),
              ),
              child: Column(
                children: [
                  const Icon(Icons.confirmation_number_outlined, size: 36, color: Colors.grey),
                  const SizedBox(height: 8),
                  Text('No promotional coupons created yet', style: ZipBizTypography.labelLarge),
                  const SizedBox(height: 4),
                  Text('You can create coupons anytime in your Vendor Dashboard Coupons tab to offer discounts to customers.', textAlign: TextAlign.center, style: ZipBizTypography.bodySmall),
                ],
              ),
            )
          else ...[
            Text('Available Coupons (${_availableCoupons.length})', style: ZipBizTypography.labelLarge.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            ..._availableCoupons.map((c) {
              final code = c['code']?.toString() ?? 'COUPON';
              final amount = c['amount']?.toString() ?? c['discount']?.toString() ?? '0';
              final type = c['discount_type']?.toString() ?? c['type']?.toString() ?? 'percent';

              return ZipBizCard(
                margin: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(color: Colors.purple.withOpacity(0.12), borderRadius: BorderRadius.circular(6)),
                      child: Text(code, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.purple)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(type == 'percent' ? '$amount% Off' : '₹$amount Flat Off', style: ZipBizTypography.labelLarge),
                          const Text('Will be displayed on business page', style: TextStyle(fontSize: 11, color: Colors.grey)),
                        ],
                      ),
                    ),
                    const Icon(Icons.visibility, color: ZipBizColors.statusOpen, size: 20),
                  ],
                ),
              );
            }),
          ],
        ],
      ],
    );
  }

  // Step 9: Review & Submit
  Widget _buildStep9Review() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Review Business Details', style: ZipBizTypography.headlineMedium.copyWith(fontSize: 20)),
        const SizedBox(height: 6),
        Text('After submission, your business goes to admin for approval. Once approved, it goes live in the app and website.', style: ZipBizTypography.bodySmall),
        const SizedBox(height: 16),
        ZipBizCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_titleController.text.isNotEmpty ? _titleController.text : 'Untitled Business',
                  style: ZipBizTypography.headlineSmall.copyWith(fontSize: 18)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: ZipBizColors.primaryFixed, borderRadius: BorderRadius.circular(6)),
                    child: Text(_selectedCategory ?? 'N/A', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                  ),
                  Text(_selectedRegions.join(', '), style: ZipBizTypography.bodySmall),
                  Text('• ${_listingType == 'onsite' ? 'ON SITE BUSINESS' : 'DOORSTEP SERVICE'}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                ],
              ),
              const Divider(height: 24),
              if (widget.initialListing == null && _selectedPackageName != null)
                _buildReviewRow('Subscription Plan', _selectedPackageName!),
              _buildReviewRow('Address', _friendlyAddressController.text.isNotEmpty ? _friendlyAddressController.text : _addressController.text),
              if (_additionalFeeLabelController.text.isNotEmpty)
                _buildReviewRow(_additionalFeeLabelController.text, '₹${_additionalFeeAmountController.text}'),
              _buildReviewRow('Services Added', '${_menuServices.length} packages'),
              _buildReviewRow('Slot Interval', _slotInterval == 0.5 ? '30 Mins' : '${_slotInterval.toStringAsFixed(_slotInterval.truncateToDouble() == _slotInterval ? 0 : 1)} Hour${_slotInterval > 1 ? "s" : ""}'),
              _buildReviewRow('Bookings Online', _bookingEnabled ? 'Active' : 'Disabled'),
              _buildReviewRow('Slots Limit', '$_slotLimit / slot'),
              _buildReviewRow('FAQs Included', _faqEnabled ? '${_faqs.length} Q&As' : 'Disabled'),
              _buildReviewRow('Show Coupons', _showCoupons ? 'Enabled (${_availableCoupons.length} coupons)' : 'Disabled'),
              _buildReviewRow('Gallery Photos', '${_galleryImages.length} images'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildReviewRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: ZipBizTypography.bodySmall),
          Text(value.isNotEmpty ? value : 'N/A', style: ZipBizTypography.labelLarge.copyWith(fontSize: 13)),
        ],
      ),
    );
  }
}
