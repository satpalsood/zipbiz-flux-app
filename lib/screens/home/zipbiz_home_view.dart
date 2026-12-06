import '../../core/state/zipbiz_cart_manager.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flux_ui/flux_ui.dart';
import 'package:provider/provider.dart';

import '../../common/constants.dart';
import '../../common/tools.dart';
import '../../core/api/zipbiz_api_service.dart';
import '../../models/entities/category.dart';
import '../../frameworks/listing/screens/booking/booking.dart';
import '../../menu/maintab_delegate.dart';
import '../../models/entities/back_drop_arguments.dart';
import '../../models/entities/product.dart';
import '../../models/index.dart' show AppModel, UserModel;
import '../../routes/flux_navigate.dart';
import '../../services/services.dart';
import '../../widgets/common/zipbiz_header.dart';
import '../services/zipbiz_services_directory_screen.dart';
import '../users/zipbiz_auth_screen.dart';

class ZipBizHomeView extends StatefulWidget {
  final ScrollController? scrollController;

  const ZipBizHomeView({super.key, this.scrollController});

  @override
  State<ZipBizHomeView> createState() => _ZipBizHomeViewState();
}

class _ZipBizHomeViewState extends State<ZipBizHomeView> {
  // Region Selection (Strictly from Admin /api/v1/locations)
  String _selectedRegion = ZipBizLocationState.selectedLocation.value;
  String? _selectedRegionSlug = ZipBizLocationState.selectedLocationSlug.value;
  List<Map<String, dynamic>> _adminLocations = ZipBizLocationState.adminLocations.value;

  // Search
  final TextEditingController _searchController = TextEditingController();

  // Banner Carousel
  int _currentBannerIndex = 0;
  final PageController _bannerController = PageController();
  Timer? _bannerTimer;

  // Dynamic API Data
  List<Product> _popularServices = [];
  List<Product> _popularProviders = [];
  List<Category> _liveCategories = [];
  List<Map<String, dynamic>> _appSlides = [];
  List<Map<String, dynamic>> _appOffers = [];
  bool _isLoadingServices = true;
  bool _isLoadingProviders = true;

  @override
  void initState() {
    super.initState();
    ZipBizLocationState.selectedLocation.addListener(_onGlobalLocationChanged);
    ZipBizLocationState.adminLocations.addListener(_onAdminLocationsChanged);
    _startBannerAutoPlay();
    _loadApiData();
  }

  @override
  void dispose() {
    ZipBizLocationState.selectedLocation.removeListener(_onGlobalLocationChanged);
    ZipBizLocationState.adminLocations.removeListener(_onAdminLocationsChanged);
    _bannerTimer?.cancel();
    _bannerController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onAdminLocationsChanged() {
    if (!mounted) return;
    setState(() {
      _adminLocations = ZipBizLocationState.adminLocations.value;
      _selectedRegion = ZipBizLocationState.selectedLocation.value;
      _selectedRegionSlug = ZipBizLocationState.selectedLocationSlug.value;
    });
  }

  void _onGlobalLocationChanged() {
    if (!mounted) return;
    final nextName = ZipBizLocationState.selectedLocation.value;
    final nextSlug = ZipBizLocationState.selectedLocationSlug.value;
    if (nextName != _selectedRegion || nextSlug != _selectedRegionSlug) {
      setState(() {
        _selectedRegion = nextName;
        _selectedRegionSlug = nextSlug;
        _isLoadingServices = true;
        _isLoadingProviders = true;
      });
      _loadListingsForSelectedArea();
    }
  }

  void _startBannerAutoPlay() {
    _bannerTimer = Timer.periodic(const Duration(seconds: 4), (timer) {
      if (_bannerController.hasClients) {
        final totalSlides = _appSlides.isNotEmpty ? _appSlides.length : 1;
        final nextPage = (_currentBannerIndex + 1) % totalSlides;
        _bannerController.animateToPage(
          nextPage,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  bool _matchesSelectedLocation(Product p) {
    final targetName = _selectedRegion.trim().toLowerCase();
    final targetSlug = (_selectedRegionSlug ?? '').trim().toLowerCase();
    if (targetName.isEmpty || targetName == 'select area') return true;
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
    final locStr = (p.location ?? '').toLowerCase();
    return locStr.contains(targetName) || (targetSlug.isNotEmpty && locStr.contains(targetSlug));
  }

  Future<void> _loadListingsForSelectedArea() async {
    final locSlug = ZipBizLocationState.selectedLocationSlug.value;
    final locParam = (locSlug != null && locSlug.trim().isNotEmpty)
        ? locSlug.trim()
        : (ZipBizLocationState.selectedLocation.value != 'Select Area'
            ? ZipBizLocationState.selectedLocation.value.trim()
            : null);

    try {
      final rawServices = await ZipBizApiService().fetchListings(
        perPage: 50,
        location: locParam,
      );
      final filteredServices = rawServices.where(_matchesSelectedLocation).toList();
      if (mounted) {
        setState(() {
          _popularServices = filteredServices;
          _isLoadingServices = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingServices = false);
      }
    }

    try {
      var rawProviders = await ZipBizApiService().fetchListings(
        perPage: 25,
        location: locParam,
        featured: true,
      );
      if (rawProviders.isEmpty && _popularServices.isNotEmpty) {
        rawProviders = _popularServices.take(10).toList();
      }
      final filteredProviders = rawProviders.where(_matchesSelectedLocation).toList();
      if (mounted) {
        setState(() {
          _popularProviders = filteredProviders;
          _isLoadingProviders = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingProviders = false);
      }
    }
  }

  Future<void> _loadApiData() async {
    // 0. Fetch Website Categories, Admin Service Areas & Slides/Offers
    try {
      final catsFuture = ZipBizApiService().fetchCategories();
      final homeCfgFuture = ZipBizApiService().getHomeConfig();
      final locsFuture = ZipBizLocationState.loadAdminLocations(force: true);
      final fetchedCats = await catsFuture;
      final cfg = await homeCfgFuture;
      await locsFuture;
      if (mounted) {
        setState(() {
          _adminLocations = ZipBizLocationState.adminLocations.value;
          _selectedRegion = ZipBizLocationState.selectedLocation.value;
          _selectedRegionSlug = ZipBizLocationState.selectedLocationSlug.value;
          if (fetchedCats.isNotEmpty) {
            _liveCategories = fetchedCats
                .where((c) => !['uncategorized', 'landing', 'suggestions', 'business'].contains((c.slug ?? '').toLowerCase()))
                .toList();
          }
          _appSlides = cfg['slides'] ?? [];
          _appOffers = cfg['offers'] ?? [];
        });
      }
    } catch (_) {}

    // 1 & 2. Fetch Popular Services & Providers filtered strictly by selected Admin area
    await _loadListingsForSelectedArea();
  }

  void _navigateToSearch({String? query, String? category}) {
    final q = query ?? _searchController.text.trim();
    if (category != null && category.isNotEmpty) {
      ZipBizServicesDirectoryScreen.selectedCategoryNotifier.value = category;
    } else {
      ZipBizServicesDirectoryScreen.selectedCategoryNotifier.value = null;
    }
    ZipBizServicesDirectoryScreen.selectedSearchNotifier.value = q.isNotEmpty ? q : null;
    MainTabControlDelegate.getInstance().changeTab(RouteList.category);
  }

  void _navigateToCategory(String categoryName) {
    ZipBizServicesDirectoryScreen.selectedCategoryNotifier.value = categoryName;
    ZipBizServicesDirectoryScreen.selectedSearchNotifier.value = null;
    MainTabControlDelegate.getInstance().changeTab(RouteList.category);
  }

  Future<void> _openServiceBySlug(
      String slug, String fallbackTitle, String webUrl) async {
    Product? matched;
    for (final p in [..._popularServices, ..._popularProviders]) {
      if ((p.permalink ?? '').contains(slug) ||
          (p.name ?? '').toLowerCase().contains(fallbackTitle.toLowerCase())) {
        matched = p;
        break;
      }
    }

    if (matched != null) {
      FluxNavigate.pushNamed(
        RouteList.productDetail,
        arguments: matched,
        context: context,
      );
      return;
    }

    try {
      final results = await Services().api.fetchProductsByCategory(
        page: 1,
        search: fallbackTitle,
      );
      if (results != null && results.isNotEmpty) {
        if (mounted) {
          FluxNavigate.pushNamed(
            RouteList.productDetail,
            arguments: results.first,
            context: context,
          );
          return;
        }
      }
    } catch (_) {}

    if (mounted) {
      FluxNavigate.pushNamed(
        RouteList.category,
        arguments: fallbackTitle,
        context: context,
      );
    }
  }

  void _openBooking(Product? product) {
    final user = Provider.of<UserModel>(context, listen: false).user;
    if (user == null) {
      FluxNavigate.pushNamed(RouteList.login, context: context);
      return;
    }
    if (product != null) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => BookingScreen(product: product),
        ),
      );
    } else {
      FluxNavigate.pushNamed(RouteList.search, context: context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return RefreshIndicator(
      color: const Color(0xFFFF6B00),
      onRefresh: _loadApiData,
      child: SingleChildScrollView(
        controller: widget.scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 32.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. TOP APP HEADER
            _buildAppHeader(context, theme),

            // Main Content Area
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 8),

                  // 2. HERO SLIDESHOW / BANNER CAROUSEL
                  _buildHeroCarousel(context),
                  const SizedBox(height: 16),

                  // 3. SEARCH SERVICES CARD (Region dropdown + Search input + Button)
                  _buildSearchCard(context, theme),
                  const SizedBox(height: 24),

                  // 4. POPULAR CATEGORIES GRID (8 Custom Categories)
                  _buildPopularCategoriesGrid(context, theme),
                  const SizedBox(height: 24),

                  // 5. SLIDING SECTION: POPULAR SERVICES + BUTTON
                  _buildPopularServicesSlider(context, theme),
                  const SizedBox(height: 24),

                  // 6. SLIDING SECTION: POPULAR SERVICE PROVIDERS + BUTTON
                  _buildPopularProvidersSlider(context, theme),
                  const SizedBox(height: 24),

                  // 6a. SLIDING SECTION: MAID SERVICES + BUTTON
                  _buildMaidServicesSlider(context, theme),
                  const SizedBox(height: 24),

                  // 6b. SLIDING SECTION: DEEP CLEANING SERVICES + BUTTON
                  _buildDeepCleaningServicesSlider(context, theme),
                  const SizedBox(height: 24),

                  // 7. PROMOTIONAL OFFERS & GUARANTEES
                  _buildPromotionalOffers(context, theme),
                  const SizedBox(height: 24),

                  // 9. SERVICE PROVIDER RECRUITMENT BANNER
                  _buildPartnerRecruitmentBanner(context),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // 1. TOP APP HEADER
  // ==========================================
  Widget _buildAppHeader(BuildContext context, ThemeData theme) {
    return const ZipBizTopHeader();
  }

  // ==========================================
  // 2. HERO SLIDESHOW / BANNER CAROUSEL
  // ==========================================
  Widget _buildHeroCarousel(BuildContext context) {
    final defaultSlides = [
      {
        'badge': 'LIMITED OFFER',
        'badgeBg': const Color(0xFFFF6B00),
        'title': '50% OFF AC Deep Cleaning',
        'subtitle': 'Certified jet pump service & gas recharge',
        'cta': 'Book Now',
        'ctaIcon': Icons.arrow_forward,
        'image': '',
        'gradient': [
          Colors.black.withOpacity(0.85),
          Colors.black.withOpacity(0.4),
          Colors.transparent
        ],
        'action': () => _navigateToCategory('Cleaner'),
      },
      {
        'badge': 'TOP RATED',
        'badgeBg': const Color(0xFF6B4EA4),
        'title': 'Trusted Maids & Cleaners',
        'subtitle': 'Background verified staff with 100% safety',
        'cta': 'Explore Packages',
        'ctaIcon': Icons.arrow_forward,
        'image': '',
        'gradient': [
          const Color(0xFF4F3287).withOpacity(0.9),
          const Color(0xFF4F3287).withOpacity(0.5),
          Colors.transparent
        ],
        'action': () => _navigateToCategory('Maid'),
      },
      {
        'badge': 'QUICK DISPATCH',
        'badgeBg': const Color(0xFF0062A1),
        'title': 'Expert Repairs in 30 Mins',
        'subtitle': 'Electricians & Plumbers right at doorstep',
        'cta': 'Get Help Now',
        'ctaIcon': Icons.bolt,
        'image': '',
        'gradient': [
          const Color(0xFF003357).withOpacity(0.9),
          const Color(0xFF003357).withOpacity(0.55),
          Colors.transparent
        ],
        'action': () => _navigateToCategory('Electrician'),
      },
    ];

    final List<Map<String, dynamic>> slides = _appSlides.isNotEmpty
        ? _appSlides.map((s) {
            final cat = (s['category'] ?? '').toString();
            return <String, dynamic>{
              'badge': (s['badge'] ?? 'FEATURED').toString(),
              'badgeBg': const Color(0xFFFF6B00),
              'title': (s['title'] ?? 'ZipBiz Verified Services').toString(),
              'subtitle': (s['subtitle'] ?? 'Trusted professionals at your doorstep').toString(),
              'cta': (s['cta'] ?? 'Book Now').toString(),
              'ctaIcon': Icons.arrow_forward,
              'image': (s['image_url'] ?? '').toString(),
              'gradient': [
                Colors.black.withOpacity(0.85),
                Colors.black.withOpacity(0.4),
                Colors.transparent
              ],
              'action': () => cat.isNotEmpty
                  ? _navigateToCategory(cat)
                  : MainTabControlDelegate.getInstance().changeTab(RouteList.category),
            };
          }).toList()
        : defaultSlides;

    return Column(
      children: [
        SizedBox(
          height: 180,
          child: PageView.builder(
            controller: _bannerController,
            onPageChanged: (idx) => setState(() => _currentBannerIndex = idx),
            itemCount: slides.length,
            itemBuilder: (context, index) {
              final slide = slides[index];
              return Container(
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  color: Colors.black87,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Background Image (Admin Uploaded Banner)
                      if ((slide['image'] as String).isNotEmpty)
                        Image.network(
                          slide['image'] as String,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(color: const Color(0xFF1B1C1C)),
                        )
                      else
                        Container(color: const Color(0xFF1B1C1C)),
                      // Gradient Overlay
                      Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: slide['gradient'] as List<Color>,
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                          ),
                        ),
                      ),
                      // Content
                      Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            // Badge Tag
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                              decoration: BoxDecoration(
                                color: slide['badgeBg'] as Color,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                slide['badge'] as String,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                            // Text block
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  slide['title'] as String,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    height: 1.2,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  slide['subtitle'] as String,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                            // Action button
                            SizedBox(
                              height: 28,
                              child: ElevatedButton(
                                onPressed: slide['action'] as VoidCallback,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: slide['badgeBg'] == const Color(0xFF6B4EA4)
                                      ? Colors.white
                                      : const Color(0xFFFF6B00),
                                  foregroundColor: slide['badgeBg'] == const Color(0xFF6B4EA4)
                                      ? const Color(0xFF4F3287)
                                      : Colors.white,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(horizontal: 14),
                                  alignment: Alignment.center,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Text(
                                      slide['cta'] as String,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        height: 1.1,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(slide['ctaIcon'] as IconData, size: 13),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        // Indicator Dots
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(
            slides.length,
            (idx) => AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: _currentBannerIndex == idx ? 20 : 6,
              height: 5,
              decoration: BoxDecoration(
                color: _currentBannerIndex == idx
                    ? const Color(0xFFFF6B00)
                    : const Color(0xFFE2BFB0).withOpacity(0.6),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================
  // 3. SEARCH SERVICES SECTION (Region + Search)
  // ==========================================
  Widget _buildSearchCard(BuildContext context, ThemeData theme) {
    return Container(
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
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF5F5F7),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE4E2E1)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.explore, size: 18, color: Color(0xFFFF6B00)),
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
                  const Icon(Icons.unfold_more, size: 16, color: Color(0xFF5A4136)),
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
                    border: Border.all(color: const Color(0xFFE4E2E1)),
                  ),
                  child: TextField(
                    controller: _searchController,
                    onSubmitted: (val) => _navigateToSearch(query: val),
                    style: const TextStyle(fontSize: 12, color: Color(0xFF1B1C1C)),
                    decoration: const InputDecoration(
                      hintText: 'Search Electrician, Plumber, Maid...',
                      hintStyle: TextStyle(fontSize: 11, color: Color(0xFF8E7164)),
                      prefixIcon: Icon(Icons.search, size: 18, color: Color(0xFF5A4136)),
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: const Color(0xFFFF6B00),
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  onTap: () => _navigateToSearch(),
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
    );
  }

  void _showRegionPicker() {
    ZipBizLocationState.loadAdminLocations(force: true);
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

  // ==========================================
  // 4. POPULAR CATEGORIES GRID (8 Custom Categories)
  // ==========================================
  Widget _buildPopularCategoriesGrid(BuildContext context, ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: const [
                Icon(Icons.grid_view, color: Color(0xFFFF6B00), size: 19),
                SizedBox(width: 6),
                Text(
                  'Popular Categories',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1B1C1C),
                  ),
                ),
              ],
            ),
            Text(
              '${_liveCategories.length} Categories',
              style: const TextStyle(fontSize: 11, color: Color(0xFF5A4136), fontWeight: FontWeight.w500),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // 4 Columns Grid (100% Dynamic from Website Admin Categories API - Zero hardcoded icons/images)
        Builder(
          builder: (context) {
            if (_liveCategories.isEmpty) {
              return Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 20),
                decoration: BoxDecoration(
                  color: const Color(0xFFF5F5F7),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Center(
                  child: Text(
                    'Loading categories from website...',
                    style: TextStyle(fontSize: 12, color: Color(0xFF5A4136)),
                  ),
                ),
              );
            }
            final displayCats = _liveCategories.map((c) {
              return {
                'name': c.name ?? 'Service',
                'slug': c.slug ?? '',
                'image': (c.image ?? '').trim(),
                'bg': const Color(0xFFFFF4EC),
                'icon': Icons.category_outlined,
                'iconColor': const Color(0xFFFF6B00),
              };
            }).toList();

            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: displayCats.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.78,
              ),
              itemBuilder: (context, index) {
                final cat = displayCats[index];
                final imgUrl = (cat['image'] ?? '').toString();
                final catSlug = (cat['slug'] ?? '').toString();
                return GestureDetector(
                  onTap: () => _navigateToCategory(catSlug.isNotEmpty ? catSlug : (cat['name'] as String)),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F5F7),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE4E2E1)),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: cat['bg'] as Color,
                            shape: BoxShape.circle,
                          ),
                          child: imgUrl.isNotEmpty
                              ? FluxImage(
                                  imageUrl: imgUrl,
                                  fit: BoxFit.contain,
                                  errorWidget: Icon(
                                    cat['icon'] as IconData,
                                    color: cat['iconColor'] as Color,
                                    size: 28,
                                  ),
                                )
                              : Icon(
                                  cat['icon'] as IconData,
                                  color: cat['iconColor'] as Color,
                                  size: 28,
                                ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          cat['name'] as String,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF1B1C1C),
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
            );
          },
        ),
        const SizedBox(height: 10),

        // All Categories Button
        SizedBox(
          width: double.infinity,
          height: 38,
          child: OutlinedButton(
            onPressed: () {
              ZipBizServicesDirectoryScreen.selectedCategoryNotifier.value = null;
              MainTabControlDelegate.getInstance().changeTab(RouteList.category);
            },
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: const Color(0xFF8E7164).withOpacity(0.3)),
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: const [
                Text(
                  'All Categories',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1B1C1C),
                  ),
                ),
                SizedBox(width: 4),
                Icon(Icons.keyboard_arrow_down, size: 16, color: Color(0xFF1B1C1C)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================
  // 5. SLIDING SECTION: POPULAR SERVICES
  // ==========================================
  List<Map<String, dynamic>> _extractLiveServices({
    String? filterKeyword,
    bool strictCleaningListing = false,
    bool strictMaidListing = false,
  }) {
    final results = <Map<String, dynamic>>[];
    final seen = <String>{};
    final allProducts = [..._popularServices, ..._popularProviders];
    for (final p in allProducts) {
      final pName = (p.name ?? '').toLowerCase();
      final pCat = (p.categoryName ?? '').toLowerCase();
      final pLink = (p.permalink ?? '').toLowerCase();
      final catSlugs = p.categories.map((c) => (c.slug ?? '').toLowerCase()).toList();

      bool listingMatches;
      if (strictCleaningListing) {
        final isSalon = pName.contains('salon') || pName.contains('groom') || pCat.contains('salon');
        listingMatches = !isSalon &&
            (pName.contains('zipbiz cleaning') ||
                pLink.contains('zipbiz-cleaning') ||
                pName.contains('cleaning service') ||
                pCat == 'cleaner' ||
                catSlugs.contains('cleaner'));
      } else if (strictMaidListing) {
        listingMatches = pName.contains('maid') ||
            pLink.contains('maid') ||
            pCat == 'maid' ||
            catSlugs.contains('maid');
      } else {
        listingMatches = filterKeyword == null ||
            pName.contains(filterKeyword) ||
            pCat.contains(filterKeyword);
      }

      if ((strictCleaningListing || strictMaidListing) && !listingMatches) {
        continue;
      }

      final listingImg = (p.imageFeature?.isNotEmpty ?? false)
          ? p.imageFeature!
          : (p.images.isNotEmpty ? p.images.first : '');
      final ratingStr = '${(p.averageRating ?? 5.0).toStringAsFixed(1)} (${p.ratingCount ?? 0})';

      if (p.listingMenu != null && p.listingMenu!.isNotEmpty) {
        for (final menuGroup in p.listingMenu!) {
          final items = (menuGroup as dynamic).menu as List? ?? [];
          for (final item in items) {
            final title = (item.name ?? '').toString().trim();
            if (title.isEmpty) continue;
            final svcMatches = (strictCleaningListing || strictMaidListing)
                ? listingMatches
                : (listingMatches || title.toLowerCase().contains(filterKeyword ?? ''));
            if (!svcMatches) continue;
            if (!seen.add('${p.id}:$title')) continue;
            final rawPrice = double.tryParse((item.price ?? '0').toString()) ?? 0;
            final img = ((item.image ?? '').toString().isNotEmpty)
                ? item.image.toString()
                : (((item.thumb ?? '').toString().isNotEmpty) ? item.thumb.toString() : listingImg);
            results.add({
              'title': title,
              'rating': ratingStr,
              'duration': p.name ?? 'Verified',
              'price': rawPrice > 0 ? '₹${rawPrice.toStringAsFixed(0)}' : 'View',
              'image': img,
              'type': filterKeyword ?? 'service',
              'product': p,
            });
          }
        }
      }
    }
    return results;
  }

  Widget _buildPopularServicesSlider(BuildContext context, ThemeData theme) {
    final liveServices = _extractLiveServices();
    final List<Map<String, dynamic>> popularServices5 = liveServices.take(10).toList();
    if (popularServices5.isEmpty) {
      return _isLoadingServices
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator(color: Color(0xFFFF6B00))),
            )
          : const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text(
                  'Popular Services',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1B1C1C),
                  ),
                ),
                Text(
                  'Most booked services in Tricity',
                  style: TextStyle(fontSize: 11, color: Color(0xFF5A4136)),
                ),
              ],
            ),
            GestureDetector(
              onTap: () {
                ZipBizServicesDirectoryScreen.selectedCategoryNotifier.value = null;
                MainTabControlDelegate.getInstance().changeTab(RouteList.category);
              },
              child: Row(
                children: const [
                  Text(
                    'View All',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFFF6B00),
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 16, color: Color(0xFFFF6B00)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Horizontal Slider (5 services)
        SizedBox(
          height: 200,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: popularServices5.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final item = popularServices5[index];
              final title = (item['title'] ?? '').toString();
              final rating = (item['rating'] ?? '4.8').toString();
              final duration = (item['duration'] ?? '').toString();
              final price = (item['price'] ?? '').toString();
              final img = (item['image'] ?? '').toString();
              final type = (item['type'] ?? 'service').toString();

              void handleServiceTap() {
                if (item['product'] is Product) {
                  FluxNavigate.pushNamed(
                    RouteList.productDetail,
                    arguments: item['product'],
                    context: context,
                  );
                  return;
                }
                if (type == 'maid') {
                  _openServiceBySlug(
                    'zipbiz-maid-service',
                    'Zipbiz Maid Service',
                    'https://zipbiz.in/business/zipbiz-maid-service/',
                  );
                } else {
                  _openServiceBySlug(
                    'zipbiz-cleaning-services',
                    'Zipbiz Cleaning Service',
                    'https://zipbiz.in/business/zipbiz-cleaning-services/',
                  );
                }
              }

              return GestureDetector(
                onTap: handleServiceTap,
                child: Container(
                  width: 170,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE4E2E1)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.03),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Card Image with Rating Overlay
                      Stack(
                        children: [
                          ClipRRect(
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
                            child: img.isNotEmpty
                                ? FluxImage(
                                    imageUrl: img,
                                    height: 100,
                                    width: 170,
                                    fit: BoxFit.cover,
                                    errorWidget: Container(
                                      height: 100,
                                      width: 170,
                                      color: Colors.grey.shade200,
                                      child: const Icon(Icons.home_repair_service, color: Colors.grey),
                                    ),
                                  )
                                : Container(
                                    height: 100,
                                    width: 170,
                                    color: Colors.grey.shade200,
                                    child: const Icon(Icons.home_repair_service, color: Colors.grey),
                                  ),
                          ),
                          Positioned(
                            top: 6,
                            left: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.black.withOpacity(0.7),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.star, color: Colors.amber, size: 10),
                                  const SizedBox(width: 2),
                                  Text(
                                    rating,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),

                      // Content Details
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF1B1C1C),
                                      height: 1.15,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Row(
                                    children: [
                                      const Icon(Icons.schedule, size: 10, color: Color(0xFF5A4136)),
                                      const SizedBox(width: 3),
                                      Expanded(
                                        child: Text(
                                          duration,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            color: Color(0xFF5A4136),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),

                              // Pricing & CTA
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Text(
                                    price,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFFFF6B00),
                                    ),
                                  ),
                                  SizedBox(
                                    height: 22,
                                    child: ElevatedButton(
                                      onPressed: handleServiceTap,
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(0xFFFF6B00),
                                        foregroundColor: Colors.white,
                                        elevation: 0,
                                        minimumSize: const Size(36, 20),
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
                                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                        alignment: Alignment.center,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                      ),
                                      child: const Text(
                                        'Add',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          height: 1.0,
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
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),

        // All Services Button
        SizedBox(
          width: double.infinity,
          height: 38,
          child: OutlinedButton(
            onPressed: () {
              ZipBizServicesDirectoryScreen.selectedCategoryNotifier.value = null;
              MainTabControlDelegate.getInstance().changeTab(RouteList.category);
            },
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: Color(0xFFFF6B00)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              alignment: Alignment.center,
            ),
            child: const Text(
              'All Services',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Color(0xFFFF6B00),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================
  // 6. SLIDING SECTION: POPULAR SERVICE PROVIDERS
  // ==========================================
  Widget _buildPopularProvidersSlider(BuildContext context, ThemeData theme) {
    final hasLive = _popularProviders.isNotEmpty;
    final count = hasLive ? _popularProviders.length : 5;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text(
                  'Popular Service Providers',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1B1C1C),
                  ),
                ),
                Text(
                  'Top-rated background-checked professionals',
                  style: TextStyle(fontSize: 11, color: Color(0xFF5A4136)),
                ),
              ],
            ),
            GestureDetector(
              onTap: () {
                ZipBizServicesDirectoryScreen.selectedCategoryNotifier.value = null;
                MainTabControlDelegate.getInstance().changeTab(RouteList.category);
              },
              child: Row(
                children: const [
                  Text(
                    'View All',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFFF6B00),
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 16, color: Color(0xFFFF6B00)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Horizontal Slider of Providers
        SizedBox(
          height: 126,
          child: _isLoadingProviders
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: count,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (context, index) {
                    Product? liveProvider;
                    String name;
                    String rating;
                    String price;
                    String avatar;
                    bool hasLogo = false;

                    if (hasLive) {
                      liveProvider = _popularProviders[index];
                      name = liveProvider.name ?? 'Verified';
                      rating = '${liveProvider.averageRating ?? 4.9} (${liveProvider.ratingCount ?? 0} reviews)';
                      price = (double.tryParse(liveProvider.price ?? '0') ?? 0) > 0
                          ? 'Starts ₹${liveProvider.price}'
                          : 'View Pricing';
                      final feat = (liveProvider.imageFeature?.isNotEmpty ?? false)
                          ? liveProvider.imageFeature!
                          : (liveProvider.images.isNotEmpty ? liveProvider.images.first : '');
                      final logoOnly = (liveProvider.vendorAdminImageFeature ?? '').trim();
                      hasLogo = logoOnly.isNotEmpty && logoOnly != feat;
                      avatar = hasLogo ? logoOnly : feat;
                    } else {
                      name = 'Professional Partner';
                      rating = '4.9 (100+ reviews)';
                      price = 'Starts ₹199';
                      avatar = '';
                    }

                    void openProvider() {
                      if (liveProvider != null) {
                        FluxNavigate.pushNamed(
                          RouteList.productDetail,
                          arguments: liveProvider,
                          context: context,
                        );
                      } else {
                        FluxNavigate.pushNamed(RouteList.category, context: context);
                      }
                    }

                    return GestureDetector(
                      onTap: openProvider,
                      child: Container(
                        width: 210,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFE4E2E1)),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.03),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: const Color(0xFF2E7D32), width: 1.5),
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8.5),
                                    child: avatar.isNotEmpty
                                        ? (hasLogo
                                            ? Padding(
                                                padding: const EdgeInsets.all(4),
                                                child: FluxImage(
                                                  imageUrl: avatar,
                                                  fit: BoxFit.contain,
                                                  errorWidget: Container(
                                                    color: Colors.grey.shade100,
                                                    child: const Icon(Icons.storefront, color: Colors.grey, size: 22),
                                                  ),
                                                ),
                                              )
                                            : FluxImage(
                                                imageUrl: avatar,
                                                fit: BoxFit.cover,
                                                errorWidget: Container(
                                                  color: Colors.grey.shade100,
                                                  child: const Icon(Icons.storefront, color: Colors.grey, size: 22),
                                                ),
                                              ))
                                        : Container(
                                            color: Colors.grey.shade100,
                                            child: const Icon(Icons.storefront, color: Colors.grey, size: 22),
                                          ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFD1FAE5),
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: const [
                                            Icon(Icons.verified, size: 9, color: Color(0xFF047857)),
                                            SizedBox(width: 2),
                                            Text(
                                              'Verified',
                                              style: TextStyle(
                                                fontSize: 8,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF047857),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        name,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF1B1C1C),
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Row(
                                        children: [
                                          const Icon(Icons.star, size: 10, color: Colors.amber),
                                          const SizedBox(width: 2),
                                          Text(
                                            rating,
                                            style: const TextStyle(fontSize: 9, color: Color(0xFF5A4136)),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  price,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF1B1C1C),
                                  ),
                                ),
                                SizedBox(
                                  height: 24,
                                  child: ElevatedButton(
                                    onPressed: openProvider,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFFFF6B00),
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(horizontal: 10),
                                      alignment: Alignment.center,
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                    ),
                                    child: const Text(
                                      'Book',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        height: 1.1,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        const SizedBox(height: 10),

        // All Service Providers Button
        SizedBox(
          width: double.infinity,
          height: 38,
          child: OutlinedButton(
            onPressed: () {
              ZipBizServicesDirectoryScreen.selectedCategoryNotifier.value = null;
              MainTabControlDelegate.getInstance().changeTab(RouteList.category);
            },
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: Color(0xFF6B4EA4)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              alignment: Alignment.center,
            ),
            child: const Text(
              'All Service Providers',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Color(0xFF6B4EA4),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================
  // 6a. SLIDING SECTION: MAID SERVICES
  // ==========================================
  Widget _buildMaidServicesSlider(BuildContext context, ThemeData theme) {
    final liveMaid = _extractLiveServices(strictMaidListing: true);
    final List<Map<String, dynamic>> maidServices = liveMaid.take(10).toList();
    if (maidServices.isEmpty) {
      return const SizedBox.shrink();
    }

    void redirectToMaidListing() {
      _openServiceBySlug(
        'zipbiz-maid-service',
        'Zipbiz Maid Service',
        'https://zipbiz.in/business/zipbiz-maid-service/',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text(
                  'Maid Services',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1B1C1C),
                  ),
                ),
                Text(
                  'Daily chores, cooking & housekeeping assistants',
                  style: TextStyle(fontSize: 11, color: Color(0xFF5A4136)),
                ),
              ],
            ),
            GestureDetector(
              onTap: redirectToMaidListing,
              child: Row(
                children: const [
                  Text(
                    'View All',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFFF6B00),
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 16, color: Color(0xFFFF6B00)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Horizontal Slider
        SizedBox(
          height: 200,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: maidServices.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final item = maidServices[index];
              final title = (item['title'] ?? '').toString();
              final rating = (item['rating'] ?? '4.8').toString();
              final duration = (item['duration'] ?? '').toString();
              final price = (item['price'] ?? '').toString();
              final img = (item['image'] ?? '').toString();

              return GestureDetector(
                onTap: () {
                  if (item['product'] is Product) {
                    FluxNavigate.pushNamed(RouteList.productDetail, arguments: item['product'], context: context);
                  } else {
                    redirectToMaidListing();
                  }
                },
                child: Container(
                  width: 170,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE4E2E1)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.03),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Stack(
                        children: [
                          ClipRRect(
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
                            child: img.isNotEmpty
                                ? FluxImage(
                                    imageUrl: img,
                                    height: 100,
                                    width: 170,
                                    fit: BoxFit.cover,
                                    errorWidget: Container(
                                      height: 100,
                                      width: 170,
                                      color: Colors.grey.shade200,
                                      child: const Icon(Icons.home_repair_service, color: Colors.grey),
                                    ),
                                  )
                                : Container(
                                    height: 100,
                                    width: 170,
                                    color: Colors.grey.shade200,
                                    child: const Icon(Icons.home_repair_service, color: Colors.grey),
                                  ),
                          ),
                          Positioned(
                            top: 6,
                            left: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.black.withOpacity(0.7),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.star, color: Colors.amber, size: 10),
                                  const SizedBox(width: 2),
                                  Text(
                                    rating,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF1B1C1C),
                                      height: 1.15,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Row(
                                    children: [
                                      const Icon(Icons.schedule, size: 10, color: Color(0xFF5A4136)),
                                      const SizedBox(width: 3),
                                      Expanded(
                                        child: Text(
                                          duration,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            color: Color(0xFF5A4136),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Text(
                                    price,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFFFF6B00),
                                    ),
                                  ),
                                  SizedBox(
                                    height: 24,
                                    child: ElevatedButton(
                                      onPressed: redirectToMaidListing,
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(0xFFFF6B00),
                                        foregroundColor: Colors.white,
                                        elevation: 0,
                                        minimumSize: const Size(44, 22),
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                        alignment: Alignment.center,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                      ),
                                      child: const Center(
                                        child: Text(
                                          'Add',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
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
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),

        // View Services Button (Redirects to Maid Service listing details)
        SizedBox(
          width: double.infinity,
          height: 38,
          child: OutlinedButton(
            onPressed: redirectToMaidListing,
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: Color(0xFFFF6B00)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              alignment: Alignment.center,
            ),
            child: const Text(
              'View Services',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Color(0xFFFF6B00),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================
  // 6b. SLIDING SECTION: DEEP CLEANING SERVICES
  // ==========================================
  Widget _buildDeepCleaningServicesSlider(BuildContext context, ThemeData theme) {
    final liveClean = _extractLiveServices(strictCleaningListing: true);
    final List<Map<String, dynamic>> cleaningServices = liveClean.take(10).toList();
    if (cleaningServices.isEmpty) {
      return const SizedBox.shrink();
    }

    void redirectToCleaningListing() {
      _openServiceBySlug(
        'zipbiz-cleaning-services',
        'Zipbiz Cleaning Service',
        'https://zipbiz.in/business/zipbiz-cleaning-services/',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text(
                  'Deep Cleaning Services',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1B1C1C),
                  ),
                ),
                Text(
                  'Intensive deep cleaning & sanitization packages',
                  style: TextStyle(fontSize: 11, color: Color(0xFF5A4136)),
                ),
              ],
            ),
            GestureDetector(
              onTap: redirectToCleaningListing,
              child: Row(
                children: const [
                  Text(
                    'View All',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0062A1),
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 16, color: Color(0xFF0062A1)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Horizontal Slider
        SizedBox(
          height: 200,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: cleaningServices.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final item = cleaningServices[index];
              final title = (item['title'] ?? '').toString();
              final rating = (item['rating'] ?? '4.8').toString();
              final duration = (item['duration'] ?? '').toString();
              final price = (item['price'] ?? '').toString();
              final img = (item['image'] ?? '').toString();

              return GestureDetector(
                onTap: () {
                  if (item['product'] is Product) {
                    FluxNavigate.pushNamed(RouteList.productDetail, arguments: item['product'], context: context);
                  } else {
                    redirectToCleaningListing();
                  }
                },
                child: Container(
                  width: 170,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE4E2E1)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.03),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Stack(
                        children: [
                          ClipRRect(
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
                            child: img.isNotEmpty
                                ? FluxImage(
                                    imageUrl: img,
                                    height: 100,
                                    width: 170,
                                    fit: BoxFit.cover,
                                    errorWidget: Container(
                                      height: 100,
                                      width: 170,
                                      color: Colors.grey.shade200,
                                      child: const Icon(Icons.home_repair_service, color: Colors.grey),
                                    ),
                                  )
                                : Container(
                                    height: 100,
                                    width: 170,
                                    color: Colors.grey.shade200,
                                    child: const Icon(Icons.home_repair_service, color: Colors.grey),
                                  ),
                          ),
                          Positioned(
                            top: 6,
                            left: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.black.withOpacity(0.7),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.star, color: Colors.amber, size: 10),
                                  const SizedBox(width: 2),
                                  Text(
                                    rating,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF1B1C1C),
                                      height: 1.15,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Row(
                                    children: [
                                      const Icon(Icons.schedule, size: 10, color: Color(0xFF5A4136)),
                                      const SizedBox(width: 3),
                                      Expanded(
                                        child: Text(
                                          duration,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            color: Color(0xFF5A4136),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Text(
                                    price,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFFFF6B00),
                                    ),
                                  ),
                                  SizedBox(
                                    height: 24,
                                    child: ElevatedButton(
                                      onPressed: redirectToCleaningListing,
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(0xFFFF6B00),
                                        foregroundColor: Colors.white,
                                        elevation: 0,
                                        minimumSize: const Size(44, 22),
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                        alignment: Alignment.center,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                      ),
                                      child: const Center(
                                        child: Text(
                                          'Add',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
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
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),

        // View Services Button (Redirects to Cleaning Service listing details)
        SizedBox(
          width: double.infinity,
          height: 38,
          child: OutlinedButton(
            onPressed: redirectToCleaningListing,
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: Color(0xFF0062A1)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              alignment: Alignment.center,
            ),
            child: const Text(
              'View Services',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0062A1),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================
  // 7. PROMOTIONAL OFFERS & GUARANTEES (Cards Only, No Buttons)
  // ==========================================
  Widget _buildPromotionalOffers(BuildContext context, ThemeData theme) {
    final defaultOffers = [
      {
        'badge': 'FESTIVAL SPECIAL',
        'title': 'Flat ₹150 OFF on Cleaning',
        'desc': 'Use code ZIPFEST on checkout',
        'gradient': const [Color(0xFFEA580C), Color(0xFFF59E0B)],
        'icon': Icons.savings,
      },
      {
        'badge': 'LIMITED SLOT',
        'title': 'Free AC Inspection Visit',
        'desc': 'Zero diagnosis charges on first service',
        'gradient': const [Color(0xFF1D4ED8), Color(0xFF06B6D4)],
        'icon': Icons.ac_unit,
      },
      {
        'badge': 'TRUST & QUALITY',
        'title': '100% Satisfaction Guarantee',
        'desc': 'Verified Pros or free rework within 7 days',
        'gradient': const [Color(0xFF047857), Color(0xFF0D9488)],
        'icon': Icons.verified_user,
      },
      {
        'badge': 'REFERRAL PROGRAM',
        'title': 'Earn ₹200 ZipCredits',
        'desc': 'Invite neighbors in Chandigarh & Mohali',
        'gradient': const [Color(0xFF6B4EA4), Color(0xFF4338CA)],
        'icon': Icons.group_add,
      },
    ];

    final palette = [
      const [Color(0xFFEA580C), Color(0xFFF59E0B)],
      const [Color(0xFF1D4ED8), Color(0xFF06B6D4)],
      const [Color(0xFF047857), Color(0xFF0D9488)],
      const [Color(0xFF6B4EA4), Color(0xFF4338CA)],
    ];
    final List<Map<String, dynamic>> offers = _appOffers.isNotEmpty
        ? List.generate(_appOffers.length, (i) {
            final o = _appOffers[i];
            final code = (o['coupon_code'] ?? '').toString();
            return {
              'badge': (o['badge'] ?? (code.isNotEmpty ? 'COUPON: $code' : 'EXCLUSIVE')).toString(),
              'title': (o['title'] ?? 'Special Offer').toString(),
              'desc': (o['subtitle'] ?? (code.isNotEmpty ? 'Use code $code at checkout' : '')).toString(),
              'image': (o['image_url'] ?? '').toString(),
              'gradient': palette[i % palette.length],
              'icon': Icons.local_offer,
            };
          })
        : defaultOffers;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: const [
            Icon(Icons.local_offer, color: Color(0xFFFF6B00), size: 18),
            SizedBox(width: 6),
            Text(
              'Exclusive Offers & Guarantees',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1B1C1C),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        SizedBox(
          height: 110,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: offers.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, idx) {
              final offer = offers[idx];
              return GestureDetector(
                onTap: () => FluxNavigate.pushNamed(RouteList.category, context: context),
                child: Container(
                  width: 240,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: offer['gradient'] as List<Color>,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: (offer['gradient'] as List<Color>).first.withOpacity(0.25),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Stack(
                  children: [
                    if ((offer['image'] ?? '').toString().isNotEmpty)
                      Positioned.fill(
                        child: Opacity(
                          opacity: 0.22,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: FluxImage(imageUrl: offer['image'].toString(), fit: BoxFit.cover),
                          ),
                        ),
                      ),
                    Positioned(
                      right: -10,
                      bottom: -10,
                      child: Icon(
                        offer['icon'] as IconData,
                        size: 70,
                        color: Colors.white.withOpacity(0.18),
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.25),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            offer['badge'] as String,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 8,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          offer['title'] as String,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          offer['desc'] as String,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              );
            },
          ),
        ),
      ],
    );
  }

  // ==========================================
  // 8. SERVICE PROVIDER RECRUITMENT BANNER
  // ==========================================
  Widget _buildPartnerRecruitmentBanner(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1B1C1C), Color(0xFF2D221E), Color(0xFF401802)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.2),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -15,
            bottom: -20,
            child: Icon(
              Icons.handshake_outlined,
              size: 110,
              color: Colors.white.withOpacity(0.08),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: const [
                  Icon(Icons.business_center, color: Color(0xFFFF6B00), size: 14),
                  SizedBox(width: 4),
                  Text(
                    'PARTNER WITH US',
                    style: TextStyle(
                      color: Color(0xFFFF6B00),
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Are you a Service Provider?',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Join ZipBiz to get your services listed on our platform and grow your business in Chandigarh, Mohali & Panchkula.',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 11,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 12),
              Material(
                color: const Color(0xFFFF6B00),
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const ZipBizAuthScreen(
                          initialIsSignUp: true,
                          defaultRole: 'vendor',
                        ),
                      ),
                    );
                  },
                  child: Container(
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    alignment: Alignment.center,
                    child: const Text(
                      'Start Now',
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
    );
  }
}
