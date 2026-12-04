import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../common/constants.dart';
import '../../core/api/zipbiz_api_service.dart';
import '../../core/state/zipbiz_cart_manager.dart';
import '../../core/theme/zipbiz_colors.dart';
import '../../models/user_model.dart';
import '../../routes/flux_navigate.dart';
import '../../screens/profile/zipbiz_bookmarks_screen.dart';

class ZipBizLocationState {
  static final ValueNotifier<String> selectedLocation =
      ValueNotifier<String>('Select Area');
  static final ValueNotifier<String?> selectedLocationSlug =
      ValueNotifier<String?>(null);
  static final ValueNotifier<int?> selectedLocationId =
      ValueNotifier<int?>(null);
  static final ValueNotifier<List<Map<String, dynamic>>> adminLocations =
      ValueNotifier<List<Map<String, dynamic>>>([]);
  static bool _isLoading = false;

  static void setLocation(String loc, {String? slug, int? id}) {
    String? resolvedSlug = slug;
    int? resolvedId = id;
    for (final item in adminLocations.value) {
      final name = (item['name'] ?? '').toString().trim();
      final itemSlug = (item['slug'] ?? '').toString().trim();
      if (name.toLowerCase() == loc.trim().toLowerCase() ||
          (resolvedSlug != null && itemSlug.toLowerCase() == resolvedSlug.trim().toLowerCase())) {
        resolvedSlug ??= itemSlug;
        resolvedId ??= int.tryParse((item['id'] ?? '').toString());
        break;
      }
    }
    selectedLocationSlug.value = resolvedSlug;
    selectedLocationId.value = resolvedId;
    selectedLocation.value = loc;
  }

  static Future<void> loadAdminLocations({bool force = false}) async {
    if (_isLoading) return;
    if (!force && adminLocations.value.isNotEmpty) return;
    _isLoading = true;
    try {
      final locs = await ZipBizApiService().fetchLocations();
      if (locs.isNotEmpty) {
        adminLocations.value = locs;
        final currentName = selectedLocation.value.trim().toLowerCase();
        final matched = locs.where((l) =>
            (l['name'] ?? '').toString().trim().toLowerCase() == currentName ||
            (l['slug'] ?? '').toString().trim().toLowerCase() ==
                (selectedLocationSlug.value ?? '').trim().toLowerCase());
        if (matched.isNotEmpty) {
          final m = matched.first;
          selectedLocationSlug.value = (m['slug'] ?? '').toString();
          selectedLocationId.value = int.tryParse((m['id'] ?? '').toString());
          selectedLocation.value = (m['name'] ?? '').toString();
        } else {
          final first = locs.first;
          selectedLocationSlug.value = (first['slug'] ?? '').toString();
          selectedLocationId.value = int.tryParse((first['id'] ?? '').toString());
          selectedLocation.value = (first['name'] ?? 'Mohali').toString();
        }
      }
    } catch (_) {
    } finally {
      _isLoading = false;
    }
  }

  static Future<void> loadForUser(dynamic user) async {
    await loadAdminLocations();
  }
}

class ZipBizTopHeader extends StatelessWidget implements PreferredSizeWidget {
  final bool showBackButton;
  final VoidCallback? onBack;
  final bool showLocation;
  final bool showNotification;
  final Color? backgroundColor;

  const ZipBizTopHeader({
    super.key,
    this.showBackButton = false,
    this.onBack,
    this.showLocation = true,
    this.showNotification = true,
    this.backgroundColor,
  });

  @override
  Size get preferredSize => const Size.fromHeight(56.0);

  bool _isMainRootScreen(BuildContext context) {
    final route = ModalRoute.of(context);
    if (route == null || route.isFirst) {
      return true;
    }
    final routeName = route.settings.name;
    if (routeName == null) {
      return false;
    }
    if (routeName == RouteList.home ||
        routeName == RouteList.category ||
        routeName == RouteList.bookingHistory ||
        routeName == RouteList.profile ||
        routeName == '/' ||
        routeName == '/home' ||
        routeName == '/category' ||
        routeName == '/booking-history' ||
        routeName == '/profile') {
      return route.isFirst;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bgColor =
        backgroundColor ?? (isDark ? theme.colorScheme.surface : Colors.white);
    final textColor = isDark ? Colors.white : const Color(0xFF1B1C1E);
    final borderColor = isDark ? Colors.white12 : const Color(0xFFE4E2E1);
    final canShowBack = showBackButton && !_isMainRootScreen(context) && Navigator.canPop(context);

    final userModel = Provider.of<UserModel>(context, listen: false);
    final user = userModel.user;
    if (user != null) {
      ZipBizLocationState.loadForUser(user);
    }

    return Container(
      color: bgColor,
      child: SafeArea(
        bottom: false,
        child: Container(
          height: 56.0,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: bgColor,
            border: Border(
              bottom: BorderSide(
                color: borderColor,
                width: 0.5,
              ),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Left: Back button (if enabled) + Swiggy/Zomato-style Selected Location
              Expanded(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (canShowBack)
                      Padding(
                        padding: const EdgeInsets.only(right: 4.0),
                        child: InkWell(
                          onTap: onBack ?? () => Navigator.of(context).maybePop(),
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            child: Icon(Icons.arrow_back_ios_new,
                                size: 16, color: textColor),
                          ),
                        ),
                      ),
                    if (showLocation)
                      Flexible(
                        child: InkWell(
                          onTap: () => showZipBizLocationPicker(context),
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: EdgeInsets.only(
                                left: canShowBack ? 2.0 : 8.0,
                                right: 6.0,
                                top: 4.0,
                                bottom: 4.0),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.location_on,
                                    size: 20, color: Color(0xFFFF672D)),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: ValueListenableBuilder<String>(
                                    valueListenable:
                                        ZipBizLocationState.selectedLocation,
                                    builder: (context, location, _) {
                                      return Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  location,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.w800,
                                                    color: textColor,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 2),
                                              Icon(Icons.keyboard_arrow_down,
                                                  size: 18, color: textColor),
                                            ],
                                          ),
                                          Text(
                                            'Tricity Service Area',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              color: isDark
                                                  ? Colors.white60
                                                  : const Color(0xFF7A7B7F),
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              // Right: Wishlist (Heart) & Cart (with badge) only
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 1. Heart (Wishlist)
                  IconButton(
                    icon: Icon(Icons.favorite_border,
                        size: 22, color: textColor),
                    constraints: const BoxConstraints(),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const ZipBizBookmarksScreen(),
                        ),
                      );
                    },
                  ),

                  // 2. Cart Icon with Item Badge
                  ValueListenableBuilder<int>(
                    valueListenable: ZipBizCartManager.cartCountNotifier,
                    builder: (context, count, _) {
                      return Stack(
                        clipBehavior: Clip.none,
                        children: [
                          IconButton(
                            icon: Icon(Icons.shopping_cart_outlined,
                                size: 22, color: textColor),
                            constraints: const BoxConstraints(),
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                            onPressed: () {
                              ZipBizCartManager.showCartModal(context);
                            },
                          ),
                          if (count > 0)
                            Positioned(
                              top: 4,
                              right: 2,
                              child: Container(
                                padding: const EdgeInsets.all(3.5),
                                decoration: const BoxDecoration(
                                  color: Color(0xFFFF672D),
                                  shape: BoxShape.circle,
                                ),
                                constraints: const BoxConstraints(
                                  minWidth: 16,
                                  minHeight: 16,
                                ),
                                child: Center(
                                  child: Text(
                                    '$count',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 8.5,
                                      fontWeight: FontWeight.bold,
                                      height: 1.0,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void showZipBizLocationPicker(BuildContext context) {
  ZipBizLocationState.loadAdminLocations(force: true);

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final bgColor = isDark ? const Color(0xFF1E1E1E) : Colors.white;
      final textColor = isDark ? Colors.white : const Color(0xFF1B1C1E);

      return Container(
        padding: const EdgeInsets.only(top: 16, bottom: 24),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.withOpacity(0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            // Header
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Select Service Area',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                  InkWell(
                    onTap: () => Navigator.pop(ctx),
                    child: Icon(Icons.close, size: 20, color: Colors.grey[600]),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Divider(height: 1),
            // Admin Service Areas List Only
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.5,
              ),
              child: ValueListenableBuilder<List<Map<String, dynamic>>>(
                valueListenable: ZipBizLocationState.adminLocations,
                builder: (context, locs, _) {
                  if (locs.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: Text(
                          'Loading service areas...',
                          style: TextStyle(fontSize: 13, color: Colors.grey),
                        ),
                      ),
                    );
                  }
                  return ValueListenableBuilder<String>(
                    valueListenable: ZipBizLocationState.selectedLocation,
                    builder: (context, currentLoc, _) {
                      return ListView.separated(
                        shrinkWrap: true,
                        itemCount: locs.length,
                        separatorBuilder: (_, __) =>
                            const Divider(height: 1, indent: 48),
                        itemBuilder: (context, index) {
                          final item = locs[index];
                          final name = (item['name'] ?? '').toString().trim();
                          final slug = (item['slug'] ?? '').toString().trim();
                          final id = int.tryParse((item['id'] ?? '').toString());
                          final isSelected = name.toLowerCase() == currentLoc.trim().toLowerCase();
                          return ListTile(
                            leading: Icon(
                              Icons.location_on_outlined,
                              size: 20,
                              color: isSelected
                                  ? const Color(0xFFFF672D)
                                  : Colors.grey,
                            ),
                            title: Text(
                              name,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight:
                                    isSelected ? FontWeight.bold : FontWeight.w500,
                                color: isSelected
                                    ? const Color(0xFFFF672D)
                                    : textColor,
                              ),
                            ),
                            trailing: isSelected
                                ? const Icon(Icons.check_circle,
                                    size: 18, color: Color(0xFFFF672D))
                                : null,
                            dense: true,
                            onTap: () {
                              ZipBizLocationState.setLocation(name, slug: slug, id: id);
                              Navigator.pop(ctx);
                            },
                          );
                        },
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );
}
