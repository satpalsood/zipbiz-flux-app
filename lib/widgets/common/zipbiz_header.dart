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
      ValueNotifier<String>('Mohali');
  static final ValueNotifier<List<String>> savedAddressLabels =
      ValueNotifier<List<String>>([]);
  static String? _loadedUserId;

  static void setLocation(String loc) {
    selectedLocation.value = loc;
  }

  static Future<void> loadForUser(dynamic user) async {
    if (user == null || user.id == null) return;
    final uid = user.id.toString();
    if (_loadedUserId == uid) return;
    _loadedUserId = uid;

    final billingAddr = (user.billing?.address1 ?? '').toString().trim();
    if (billingAddr.isNotEmpty) {
      selectedLocation.value = billingAddr;
    }

    try {
      final addrs = await ZipBizApiService().getSavedAddresses(user);
      if (addrs.isNotEmpty) {
        final formatted = addrs
            .map((a) {
              final line = (a['address_line'] ?? '').toString().trim();
              final lbl = (a['label'] ?? '').toString().trim();
              if (line.isEmpty) return '';
              return lbl.isNotEmpty ? '$lbl - $line' : line;
            })
            .where((s) => s.isNotEmpty)
            .toList();
        if (formatted.isNotEmpty) {
          savedAddressLabels.value = formatted;
          selectedLocation.value = formatted.first;
        }
      }
    } catch (_) {}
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
  final locations = [
    'Mohali',
    'Chandigarh',
    'Panchkula',
    'Zirakpur',
    'Kharar',
    'New Chandigarh',
    'Pinjore',
    'Kalka',
    'Dera Bassi',
    'All Locations',
  ];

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
                    'Select Your Location',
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
            // Current GPS Location Button
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: InkWell(
                onTap: () {
                  ZipBizLocationState.setLocation('Mohali');
                  Navigator.pop(ctx);
                },
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFF672D).withOpacity(0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: const Color(0xFFFF672D).withOpacity(0.2)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.my_location,
                          size: 18, color: Color(0xFFFF672D)),
                      SizedBox(width: 10),
                      Text(
                        'Use Current Location (GPS)',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFFF672D),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Divider(height: 1),
            // Location List
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.45,
              ),
              child: ValueListenableBuilder<String>(
                valueListenable: ZipBizLocationState.selectedLocation,
                builder: (context, currentLoc, _) {
                  final saved = ZipBizLocationState.savedAddressLabels.value;
                  final combined = <String>[
                    ...saved,
                    ...locations.where((l) => !saved.contains(l)),
                  ];
                  return ListView.separated(
                    shrinkWrap: true,
                    itemCount: combined.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, indent: 48),
                    itemBuilder: (context, index) {
                      final loc = combined[index];
                      final isSaved = index < saved.length;
                      final isSelected = loc == currentLoc;
                      return ListTile(
                        leading: Icon(
                          isSaved ? Icons.home_outlined : Icons.location_on_outlined,
                          size: 20,
                          color: isSelected
                              ? const Color(0xFFFF672D)
                              : Colors.grey,
                        ),
                        title: Text(
                          loc,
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
                          ZipBizLocationState.setLocation(loc);
                          Navigator.pop(ctx);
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
