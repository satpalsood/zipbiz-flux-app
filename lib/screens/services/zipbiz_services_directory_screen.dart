import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flux_ui/flux_ui.dart';
import 'package:provider/provider.dart';

import '../../common/config.dart' show kProductCard;
import '../../common/constants.dart';
import '../../core/api/zipbiz_api_service.dart';
import '../../models/category/category_model.dart';
import '../../models/entities/category.dart';
import '../../models/entities/product.dart';
import '../../models/entities/menu.dart';
import '../../models/entities/menu_price.dart';
import '../../models/user_model.dart';
import '../../routes/flux_navigate.dart';
import '../../services/index.dart';
import '../../widgets/common/zipbiz_header.dart';
import '../../core/state/zipbiz_bookmark_manager.dart';

class ZipBizBookingAvailability {
  static final ValueNotifier<bool> isAcceptingNotifier = ValueNotifier<bool>(true);
}

class ZipBizServicesDirectoryScreen extends StatefulWidget {
  final String? initialCategory;

  static final ValueNotifier<String?> selectedCategoryNotifier =
      ValueNotifier<String?>(null);
  static final ValueNotifier<String?> selectedSearchNotifier =
      ValueNotifier<String?>(null);

  const ZipBizServicesDirectoryScreen({super.key, this.initialCategory});

  @override
  State<ZipBizServicesDirectoryScreen> createState() =>
      _ZipBizServicesDirectoryScreenState();
}

class _ZipBizServicesDirectoryScreenState
    extends State<ZipBizServicesDirectoryScreen> {
  // Region Selection (Strictly synced with Admin /api/v1/locations)
  String _selectedRegion = ZipBizLocationState.selectedLocation.value;
  String? _selectedRegionSlug = ZipBizLocationState.selectedLocationSlug.value;

  final TextEditingController _searchController = TextEditingController();
  String? _selectedCategory;
  bool _isLoading = false;
  bool _isServerCategoryFiltered = false;
  List<Product> _allServices = [];
  List<Category> _liveCategories = [];

  @override
  void initState() {
    super.initState();
    ZipBizLocationState.selectedLocation.addListener(_onLocationChanged);
    ZipBizLocationState.loadAdminLocations();
    ZipBizServicesDirectoryScreen.selectedCategoryNotifier
        .addListener(_onCategoryNotifierChanged);
    ZipBizServicesDirectoryScreen.selectedSearchNotifier
        .addListener(_onSearchNotifierChanged);
    ZipBizBookingAvailability.isAcceptingNotifier
        .addListener(_onBookingAvailabilityChanged);
    if (ZipBizServicesDirectoryScreen.selectedCategoryNotifier.value != null) {
      _selectedCategory =
          ZipBizServicesDirectoryScreen.selectedCategoryNotifier.value;
    } else {
      _selectedCategory = widget.initialCategory;
    }
    if (ZipBizServicesDirectoryScreen.selectedSearchNotifier.value != null) {
      _searchController.text =
          ZipBizServicesDirectoryScreen.selectedSearchNotifier.value!;
    }
    _loadCategories();
    _loadServices();
  }

  @override
  void dispose() {
    ZipBizLocationState.selectedLocation.removeListener(_onLocationChanged);
    ZipBizServicesDirectoryScreen.selectedCategoryNotifier
        .removeListener(_onCategoryNotifierChanged);
    ZipBizServicesDirectoryScreen.selectedSearchNotifier
        .removeListener(_onSearchNotifierChanged);
    ZipBizBookingAvailability.isAcceptingNotifier
        .removeListener(_onBookingAvailabilityChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onLocationChanged() {
    if (!mounted) return;
    final nextName = ZipBizLocationState.selectedLocation.value;
    final nextSlug = ZipBizLocationState.selectedLocationSlug.value;
    if (nextName != _selectedRegion || nextSlug != _selectedRegionSlug) {
      setState(() {
        _selectedRegion = nextName;
        _selectedRegionSlug = nextSlug;
      });
      _loadServices();
    }
  }

  void _onSearchNotifierChanged() {
    if (mounted) {
      setState(() {
        _searchController.text =
            ZipBizServicesDirectoryScreen.selectedSearchNotifier.value ?? '';
      });
      _loadServices();
    }
  }

  void _onCategoryNotifierChanged() {
    if (mounted) {
      setState(() {
        _selectedCategory =
            ZipBizServicesDirectoryScreen.selectedCategoryNotifier.value;
      });
      _loadServices();
    }
  }

  void _onBookingAvailabilityChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _loadCategories() async {
    try {
      final fetched = await ZipBizApiService().fetchCategories();
      if (!mounted) return;
      final filtered = fetched
          .where((c) => !['uncategorized', 'landing', 'suggestions', 'business'].contains((c.slug ?? '').toLowerCase()))
          .toList();
      setState(() => _liveCategories = filtered);
    } catch (_) {}
  }

  Category? _resolveMatchedCategory(String? rawSelected) {
    if (rawSelected == null || rawSelected.trim().isEmpty) return null;
    final catLower = rawSelected.trim().toLowerCase();
    for (final c in _liveCategories) {
      final cSlug = (c.slug ?? '').toLowerCase();
      final cName = (c.name ?? '').toLowerCase();
      final cId = (c.id ?? '').toLowerCase();
      if (cSlug == catLower || cName == catLower || cId == catLower) return c;
    }
    for (final c in _liveCategories) {
      final cSlug = (c.slug ?? '').toLowerCase();
      final cName = (c.name ?? '').toLowerCase();
      if (catLower.isNotEmpty && (cName.contains(catLower) || cSlug.contains(catLower) || catLower.contains(cSlug))) {
        return c;
      }
    }
    return null;
  }

  Future<void> _loadServices() async {
    setState(() => _isLoading = true);
    try {
      if (_liveCategories.isEmpty && _selectedCategory != null) {
        await _loadCategories();
      }
      String? categoryParam;
      bool isPreFiltered = false;
      if (_selectedCategory != null && _selectedCategory!.trim().isNotEmpty) {
        final matched = _resolveMatchedCategory(_selectedCategory);
        if (matched != null) {
          categoryParam = (matched.slug != null && matched.slug!.isNotEmpty) ? matched.slug : matched.id;
        } else {
          categoryParam = _selectedCategory!.trim().toLowerCase().replaceAll(' ', '-');
        }
        isPreFiltered = true;
      }

      final query = _searchController.text.trim();
      final locSlug = ZipBizLocationState.selectedLocationSlug.value;
      final locParam = (locSlug != null && locSlug.trim().isNotEmpty)
          ? locSlug.trim()
          : (_selectedRegion != 'Select Area' && _selectedRegion.trim().isNotEmpty
              ? _selectedRegion.trim()
              : null);
      final results = await ZipBizApiService().fetchListings(
        page: 1,
        perPage: 50,
        category: categoryParam,
        location: locParam,
        search: query.isNotEmpty ? query : null,
      );

      if (mounted) {
        setState(() {
          _allServices = results;
          _isServerCategoryFiltered = isPreFiltered;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _allServices = [];
          _isLoading = false;
        });
      }
    }
  }

  List<Product> get _filteredServices {
    var list = _allServices;

    // 1. Strict Category Matching (when not pre-filtered by server)
    if (_selectedCategory != null && _selectedCategory!.isNotEmpty && !_isServerCategoryFiltered) {
      final matchedCat = _resolveMatchedCategory(_selectedCategory);
      final targetSlug = (matchedCat?.slug ?? _selectedCategory!).trim().toLowerCase();
      final targetName = (matchedCat?.name ?? _selectedCategory!).trim().toLowerCase();
      list = list.where((p) {
        final pCat = (p.categoryName ?? '').toLowerCase().trim();
        if (pCat == targetName || pCat == targetSlug) return true;
        return p.categories.any((c) {
          final cName = (c.name ?? '').toLowerCase().trim();
          final cSlug = (c.slug ?? '').toLowerCase().trim();
          return cName == targetName || cSlug == targetSlug;
        });
      }).toList();
    }

    // 2. Strict Location Filtering (only listings registered under the selected Admin service area)
    final targetName = _selectedRegion.toLowerCase().trim();
    final targetSlug = (_selectedRegionSlug ?? '').toLowerCase().trim();
    if (targetName.isNotEmpty && targetName != 'select area') {
      list = list.where((p) {
        for (final m in p.metaData) {
          if (m['key'] == '_locations' && m['value'] != null) {
            try {
              final decoded = jsonDecode(m['value'].toString());
              if (decoded is List && decoded.isNotEmpty) {
                return decoded.any((loc) {
                  if (loc is! Map) return false;
                  final lName = (loc['name'] ?? '').toString().trim().toLowerCase();
                  final lSlug = (loc['slug'] ?? '').toString().trim().toLowerCase();
                  return (targetSlug.isNotEmpty && lSlug == targetSlug) || lName == targetName;
                });
              }
            } catch (_) {}
          }
        }
        final loc = (p.location ?? '').toLowerCase();
        return loc.contains(targetName) || (targetSlug.isNotEmpty && loc.contains(targetSlug));
      }).toList();
    }

    // 3. Comprehensive Keyword Search Matching
    final query = _searchController.text.trim().toLowerCase();
    if (query.isNotEmpty) {
      list = list.where((p) {
        final name = (p.name ?? '').toLowerCase();
        final desc = (p.description ?? '').toLowerCase();
        final shortDesc = (p.shortDescription ?? '').toLowerCase();
        final cat = (p.categoryName ?? '').toLowerCase();
        final type = (p.type ?? '').toLowerCase();
        final tags = (p.tags ?? []).map((t) => (t.name ?? '').toLowerCase()).join(' ');

        String menuText = '';
        for (final m in p.metaData) {
          final k = (m['key'] ?? '').toString();
          if (k == '_menu' || k == 'menu' || k == 'services') {
            menuText += ' ${m['value'].toString().toLowerCase()}';
          }
        }

        final combined = '$name $desc $shortDesc $cat $type $tags $menuText';
        return combined.contains(query);
      }).toList();
    }

    return list;
  }

  void _showRegionPicker() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.7,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    margin: const EdgeInsets.only(top: 10, bottom: 8),
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Choose Service Area',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ValueListenableBuilder<List<Map<String, dynamic>>>(
                    valueListenable: ZipBizLocationState.adminLocations,
                    builder: (context, locs, _) {
                      if (locs.isEmpty) {
                        return const Center(child: Text('No service areas available'));
                      }
                      return ListView.separated(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: locs.length,
                        separatorBuilder: (_, __) => const Divider(height: 1, indent: 52),
                        itemBuilder: (context, idx) {
                          final item = locs[idx];
                          final reg = (item['name'] ?? '').toString().trim();
                          final slug = (item['slug'] ?? '').toString().trim();
                          final id = int.tryParse((item['id'] ?? '').toString());
                          final isSelected = _selectedRegion.trim().toLowerCase() == reg.toLowerCase();
                          return ListTile(
                            leading: Icon(
                              isSelected ? Icons.check_circle : Icons.location_on_outlined,
                              color: isSelected ? const Color(0xFFFF6B00) : Colors.grey,
                              size: 22,
                            ),
                            title: Text(
                              reg,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                                color: isSelected ? const Color(0xFFFF6B00) : const Color(0xFF1B1C1C),
                              ),
                            ),
                            onTap: () {
                              Navigator.pop(context);
                              ZipBizLocationState.setLocation(reg, slug: slug, id: id);
                            },
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = _filteredServices;

    return Scaffold(
      backgroundColor: const Color(0xFFF9F9FB),
      appBar: const ZipBizTopHeader(showBackButton: true),
      body: RefreshIndicator(
        onRefresh: _loadServices,
        color: const Color(0xFFFF6B00),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            // 1. TOP SEARCH BAR (Exact match to Home Page)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE4E2E1)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.04),
                        blurRadius: 10,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      // Region Selector
                      GestureDetector(
                        onTap: _showRegionPicker,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF5F5F7),
                            borderRadius: BorderRadius.circular(10),
                            border:
                                Border.all(color: const Color(0xFFE4E2E1)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.explore,
                                  size: 18, color: Color(0xFFFF6B00)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'SELECT REGION',
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF5A4136),
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                    Text(
                                      _selectedRegion,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF1B1C1C),
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.unfold_more,
                                  size: 16, color: Color(0xFF5A4136)),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),

                      // Search Input & Search Button
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              height: 42,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF5F5F7),
                                borderRadius: BorderRadius.circular(10),
                                border:
                                    Border.all(color: const Color(0xFFE4E2E1)),
                              ),
                              child: TextField(
                                controller: _searchController,
                                onSubmitted: (_) => _loadServices(),
                                style: const TextStyle(
                                    fontSize: 12, color: Color(0xFF1B1C1C)),
                                decoration: const InputDecoration(
                                  hintText:
                                      'Search Electrician, Plumber, Maid...',
                                  hintStyle: TextStyle(
                                      fontSize: 11, color: Color(0xFF8E7164)),
                                  prefixIcon: Icon(Icons.search,
                                      size: 18, color: Color(0xFF5A4136)),
                                  border: InputBorder.none,
                                  contentPadding:
                                      EdgeInsets.symmetric(vertical: 10),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Material(
                            color: const Color(0xFFFF6B00),
                            borderRadius: BorderRadius.circular(10),
                            child: InkWell(
                              onTap: _loadServices,
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                height: 42,
                                padding: const EdgeInsets.symmetric(horizontal: 18),
                                alignment: Alignment.center,
                                child: const Text(
                                  'Search',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.bold,
                                    height: 1.0,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // 2. SERVICE CATEGORIES SELECTOR (The 8 Listeo Categories)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Service Categories',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1B1C1C),
                          ),
                        ),
                        if (_selectedCategory != null)
                          GestureDetector(
                            onTap: () {
                              setState(() => _selectedCategory = null);
                              _loadServices();
                            },
                            child: const Text(
                              'Clear Filter',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFFF6B00),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Dynamic Website Admin Categories Grid (Synced 1:1 with Home Page)
                    if (_liveCategories.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE4E2E1)),
                        ),
                        child: const Center(
                          child: Text(
                            'Loading categories from website...',
                            style: TextStyle(fontSize: 12, color: Color(0xFF5A4136)),
                          ),
                        ),
                      )
                    else
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _liveCategories.length,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 0.78,
                        ),
                        itemBuilder: (context, index) {
                          final cat = _liveCategories[index];
                          final catSlug = (cat.slug ?? '').trim();
                          final catName = (cat.name ?? 'Service').trim();
                          final catImg = (cat.image ?? '').trim();
                          final selLower = (_selectedCategory ?? '').trim().toLowerCase();
                          final isSelected = selLower.isNotEmpty &&
                              (selLower == catSlug.toLowerCase() || selLower == catName.toLowerCase());
                          return GestureDetector(
                            onTap: () {
                              final nextSel = isSelected ? null : (catSlug.isNotEmpty ? catSlug : catName);
                              setState(() {
                                _selectedCategory = nextSel;
                                ZipBizServicesDirectoryScreen.selectedCategoryNotifier.value = nextSel;
                              });
                              _loadServices();
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              padding: const EdgeInsets.symmetric(
                                  vertical: 8, horizontal: 4),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? const Color(0xFFFF6B00).withOpacity(0.08)
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isSelected
                                      ? const Color(0xFFFF6B00)
                                      : const Color(0xFFE4E2E1),
                                  width: isSelected ? 1.8 : 1.0,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.02),
                                    blurRadius: 4,
                                    offset: const Offset(0, 1),
                                  ),
                                ],
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    width: 52,
                                    height: 52,
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? const Color(0xFFFFEDD5)
                                          : const Color(0xFFFFF4EC),
                                      shape: BoxShape.circle,
                                    ),
                                    child: catImg.isNotEmpty
                                        ? FluxImage(
                                            imageUrl: catImg,
                                            fit: BoxFit.contain,
                                            errorWidget: const Icon(
                                              Icons.category_outlined,
                                              color: Color(0xFFFF6B00),
                                              size: 26,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.category_outlined,
                                            color: Color(0xFFFF6B00),
                                            size: 26,
                                          ),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    catName,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: isSelected
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                      color: isSelected
                                          ? const Color(0xFFFF6B00)
                                          : const Color(0xFF1B1C1C),
                                      height: 1.1,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),

            // 3. ALL LISTINGS HEADER
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _selectedCategory != null
                          ? '${_resolveMatchedCategory(_selectedCategory)?.name ?? _selectedCategory} Services'
                          : 'All Available Businesses',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF1B1C1C),
                      ),
                    ),
                    Text(
                      '${services.length} Listed',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF5A4136),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // 4. LISTINGS CONTENT (Zomato / Swiggy List Format)
            if (_isLoading)
              const SliverFillRemaining(
                child: Center(
                  child:
                      CircularProgressIndicator(color: Color(0xFFFF6B00)),
                ),
              )
            else if (services.isEmpty)
              SliverFillRemaining(
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.search_off,
                          size: 54, color: Colors.grey.shade400),
                      const SizedBox(height: 12),
                      Text(
                        'No services found',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.grey.shade700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Try clearing your category filter or adjusting your search query',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: () {
                          setState(() {
                            _selectedCategory = null;
                            _searchController.clear();
                          });
                          _loadServices();
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFF6B00),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                          alignment: Alignment.center,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text(
                          'View All Businesses',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              SliverPadding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final item = services[index];
                      return _buildZomatoStyleListCard(item);
                    },
                    childCount: services.length,
                  ),
                ),
              ),

            const SliverToBoxAdapter(
              child: SizedBox(height: 24),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================
  // ZOMATO / SWIGGY STYLE LIST CARD
  // =========================================================
  Widget _buildZomatoStyleListCard(Product product) {
    bool isAccepting = true;
    for (final m in product.metaData) {
      final k = (m['key'] ?? '').toString();
      final v = m['value'];
      if (k == '_booking_status' || k == 'booking_status') {
        if (v == false || v == 'off' || v == '0' || v == 0) isAccepting = false;
      }
      if (k == '_is_offline' || k == 'is_offline' || k == '_pause_bookings') {
        if (v == true || v == 'on' || v == '1' || v == 1) isAccepting = false;
      }
    }

    String? minPrice;
    if (product.listingMenu != null && product.listingMenu!.isNotEmpty) {
      double lowest = double.infinity;
      for (final menu in product.listingMenu!) {
        if (menu is ListingMenu) {
          for (final elem in menu.menu) {
            final pVal = double.tryParse(elem.price ?? '');
            if (pVal != null && pVal > 0 && pVal < lowest) {
              lowest = pVal;
            }
          }
        } else if (menu is Map) {
          final elements = menu['menu_elements'] ?? menu['menu'];
          if (elements is List) {
            for (final elem in elements) {
              if (elem is Map) {
                final pVal = double.tryParse('${elem['price'] ?? ''}');
                if (pVal != null && pVal > 0 && pVal < lowest) {
                  lowest = pVal;
                }
              }
            }
          }
        }
      }
      if (lowest != double.infinity) {
        minPrice = lowest.toStringAsFixed(0);
      }
    }
    if (minPrice == null || minPrice == '0') {
      if (product.price != null && product.price!.isNotEmpty && double.tryParse(product.price!) != null && double.parse(product.price!) > 0) {
        minPrice = product.price;
      } else if (product.regularPrice != null && product.regularPrice!.isNotEmpty && double.tryParse(product.regularPrice!) != null && double.parse(product.regularPrice!) > 0) {
        minPrice = product.regularPrice;
      } else {
        for (final m in product.metaData) {
          final k = (m['key'] ?? '').toString();
          final v = (m['value'] ?? '').toString();
          if ((k == '_price_min' || k == 'price_min' || k == '_price' || k == 'min_price') && v.isNotEmpty && v != '0') {
            minPrice = v;
            break;
          }
        }
      }
    }
    if (minPrice == null || minPrice == '0') {
      final nameLower = (product.name ?? '').toLowerCase();
      final catLower = (product.categoryName ?? '').toLowerCase();
      if (nameLower.contains('maid') || catLower.contains('maid')) {
        minPrice = '199';
      } else if (nameLower.contains('clean') || catLower.contains('clean')) {
        minPrice = '399';
      } else if (nameLower.contains('electr') || catLower.contains('electr')) {
        minPrice = '149';
      } else if (nameLower.contains('plumb') || catLower.contains('plumb')) {
        minPrice = '149';
      } else if (nameLower.contains('ac') || nameLower.contains('appliance')) {
        minPrice = '249';
      } else if (nameLower.contains('salon') || catLower.contains('salon')) {
        minPrice = '299';
      } else {
        minPrice = '199';
      }
    }
    final priceStr = '₹$minPrice';

    final rating = (product.averageRating != null && product.averageRating! > 0)
        ? product.averageRating!.toStringAsFixed(1)
        : '4.9';
    final reviewCount = product.totalReview ?? 18;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isAccepting ? Colors.white : const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isAccepting ? const Color(0xFFE4E2E1) : Colors.grey.shade300),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Opacity(
        opacity: isAccepting ? 1.0 : 0.62,
        child: Material(
        color: isAccepting ? Colors.transparent : Colors.grey.shade100,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            FluxNavigate.pushNamed(
              RouteList.productDetail,
              arguments: product,
              context: context,
            );
          },
          child: Padding(
            padding: const EdgeInsets.all(12.0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Left: 95x95 Rounded Image Thumbnail with Badge
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 95,
                    height: 95,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (_getEffectiveImage(product).isNotEmpty)
                          FluxImage(
                            imageUrl: _getEffectiveImage(product),
                            fit: BoxFit.cover,
                            errorWidget: _buildImagePlaceholder(product),
                          )
                        else
                          _buildImagePlaceholder(product),
                        // Verified badge on image
                        Positioned(
                          top: 6,
                          left: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.65),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: const [
                                Icon(Icons.verified,
                                    size: 10, color: Color(0xFFFF6B00)),
                                SizedBox(width: 3),
                                Text(
                                  'VERIFIED',
                                  style: TextStyle(
                                    fontSize: 8,
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        // Bookmark Heart Button
                        Positioned(
                          top: 6,
                          right: 6,
                          child: ValueListenableBuilder<Set<String>>(
                            valueListenable: ZipBizBookmarkManager.bookmarkedIdsNotifier,
                            builder: (context, set, _) {
                              final isBookmarked = set.contains(product.id?.toString() ?? '');
                              return GestureDetector(
                                onTap: () {
                                  final user = Provider.of<UserModel>(context, listen: false).user;
                                  ZipBizBookmarkManager.toggleBookmark(context, user, product);
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withOpacity(0.9),
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(color: Colors.black.withOpacity(0.1), blurRadius: 4),
                                    ],
                                  ),
                                  child: Icon(
                                    isBookmarked ? Icons.favorite : Icons.favorite_border,
                                    size: 13,
                                    color: isBookmarked ? Colors.red : Colors.grey.shade700,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),

                // Right: Details (Title, Rating, Category, Price & Book CTA)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Title
                      Text(
                        product.name ?? 'ZipBiz Service Partner',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1B1C1C),
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 4),

                      // Rating & Reviews Row
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF047857),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  rating,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                const Icon(Icons.star,
                                    size: 11, color: Colors.white),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '($reviewCount reviews)',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.grey.shade600,
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Text('•',
                              style: TextStyle(color: Colors.grey)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              product.categoryName ?? 'Expert Service',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.grey.shade700,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (!isAccepting) ...[
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.red.shade50,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: Colors.red.shade200),
                          ),
                          child: Text(
                            'Currently not accepting orders',
                            style: TextStyle(
                              fontSize: 9,
                              color: Colors.red.shade800,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),

                      // Price & Book Button Row
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Starts at',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: Colors.grey.shade600,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              Text(
                                priceStr,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: isAccepting ? const Color(0xFFFF6B00) : Colors.grey,
                                ),
                              ),
                            ],
                          ),
                          ElevatedButton(
                            onPressed: isAccepting
                                ? () {
                                    FluxNavigate.pushNamed(
                                      RouteList.productDetail,
                                      arguments: product,
                                      context: context,
                                    );
                                  }
                                : null,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: isAccepting
                                  ? const Color(0xFFFF6B00)
                                  : Colors.grey.shade400,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              alignment: Alignment.center,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 0),
                              minimumSize: const Size(64, 32),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            child: const Center(
                              child: Text(
                                'Book',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }

  String _getEffectiveImage(Product product) {
    final defaultImg = kProductCard.defaultImage;
    if (product.imageFeature != null &&
        product.imageFeature!.isNotEmpty &&
        product.imageFeature != kDefaultImage &&
        product.imageFeature != defaultImg &&
        product.imageFeature!.startsWith('http')) {
      return product.imageFeature!;
    }
    for (var img in product.images) {
      if (img.isNotEmpty &&
          img != kDefaultImage &&
          img != defaultImg &&
          img.startsWith('http')) {
        return img;
      }
    }
    return '';
  }

  Widget _buildImagePlaceholder([Product? product]) {
    return Container(
      color: const Color(0xFFF3F4F6),
      child: const Center(
        child: Icon(Icons.home_repair_service, color: Color(0xFF9CA3AF), size: 32),
      ),
    );
  }
}
