import 'package:flutter/material.dart';
import '../../app.dart';
import '../../models/entities/product.dart';
import '../../core/theme/zipbiz_colors.dart';
import '../../core/theme/zipbiz_typography.dart';
import '../../screens/booking/zipbiz_booking_flow_screen.dart';

class ZipBizCartItem {
  final String id;
  final int? serviceId;
  final String title;
  final double price;
  final String duration;
  final String? category;
  final String? providerName;
  final int? listingId;
  final Product? product;
  final String? businessTitle;
  final String? businessSlug;

  ZipBizCartItem({
    String? id,
    this.serviceId,
    String? title,
    String? serviceName,
    required this.price,
    this.duration = '60 mins',
    this.category,
    this.providerName,
    this.listingId,
    this.product,
    this.businessTitle,
    this.businessSlug,
  })  : id = id ?? title ?? serviceName ?? 'item_${DateTime.now().millisecondsSinceEpoch}',
        title = title ?? serviceName ?? 'Service';
}

class ZipBizCartManager {
  static final ValueNotifier<int> cartCountNotifier = ValueNotifier<int>(0);
  static final List<ZipBizCartItem> _items = [];

  static List<ZipBizCartItem> get items => List.unmodifiable(_items);

  static void addToCart(ZipBizCartItem item, BuildContext context) => addItem(item, context);

  static bool _clearIfDifferentVendor(int? newListingId, String? newProductId) {
    if (_items.isEmpty) return false;
    final first = _items.first;
    final existingListingId = first.listingId ?? int.tryParse(first.product?.id ?? '');
    final incomingId = newListingId ?? int.tryParse(newProductId ?? '');
    if (existingListingId != null && incomingId != null && existingListingId != incomingId) {
      _items.clear();
      return true;
    }
    if (first.product?.id != null && newProductId != null && first.product!.id != newProductId) {
      _items.clear();
      return true;
    }
    return false;
  }

  static void syncFromSelectedServices(
    Product product,
    List<Map<String, dynamic>> services, {
    BuildContext? context,
  }) {
    final incomingId = int.tryParse(product.id ?? '');
    final clearedOther = _clearIfDifferentVendor(incomingId, product.id);
    _items.removeWhere((item) => item.product?.id == product.id || (incomingId != null && item.listingId == incomingId));
    for (final s in services) {
      final name = s['name']?.toString() ?? 'Service';
      final price = (s['price'] is num) ? (s['price'] as num).toDouble() : (double.tryParse(s['price']?.toString() ?? '0') ?? 0.0);
      final svcId = int.tryParse((s['id'] ?? '').toString());
      _items.add(ZipBizCartItem(
        id: '${product.id}_$name',
        serviceId: svcId,
        title: name,
        price: price,
        duration: s['duration']?.toString() ?? '60 mins',
        providerName: product.name,
        product: product,
        listingId: incomingId,
        businessTitle: product.name,
      ));
    }
    cartCountNotifier.value = _items.length;
    if (clearedOther && context != null && services.isNotEmpty) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Previous vendor cart cleared. Added service from ${product.name ?? "provider"}.'),
          backgroundColor: ZipBizColors.primaryContainer,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  static void addItem(ZipBizCartItem item, BuildContext context) {
    final clearedOther = _clearIfDifferentVendor(item.listingId, item.product?.id);
    // Avoid duplicate service additions of same item
    final exists = _items.any((i) => i.id == item.id);
    if (!exists) {
      _items.add(item);
      cartCountNotifier.value = _items.length;
    }

    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.check_circle, color: Colors.white, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                clearedOther
                    ? 'Cleared other provider cart & added ${item.title}!'
                    : '${item.title} added to cart!',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        backgroundColor: ZipBizColors.statusOpen,
        duration: const Duration(seconds: 3),
        action: SnackBarAction(
          label: 'VIEW CART',
          textColor: Colors.white,
          onPressed: () {
            final safeCtx = App.fluxStoreNavigatorKey.currentContext ?? (context.mounted ? context : null);
            if (safeCtx != null) {
              showCartModal(safeCtx);
            }
          },
        ),
      ),
    );
  }

  static void removeItem(String id) {
    _items.removeWhere((i) => i.id == id);
    cartCountNotifier.value = _items.length;
  }

  static void clearCart() {
    _items.clear();
    cartCountNotifier.value = 0;
  }

  static double get totalPrice {
    return _items.fold(0.0, (sum, i) => sum + i.price);
  }

  static void showCartModal(BuildContext context) {
    final hostContext = App.fluxStoreNavigatorKey.currentContext ?? context;
    showModalBottomSheet(
      context: hostContext,
      useRootNavigator: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setMState) {
            return SafeArea(
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.75,
                ),
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.shopping_bag_outlined, color: ZipBizColors.primaryContainer, size: 22),
                            const SizedBox(width: 8),
                            Text(
                              'Selected Services (${_items.length})',
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, size: 20),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const Divider(),
                    if (_items.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 40),
                        child: Center(
                          child: Column(
                            children: [
                              Icon(Icons.remove_shopping_cart_outlined, size: 48, color: Colors.grey.shade400),
                              const SizedBox(height: 12),
                              Text('Your cart is empty', style: ZipBizTypography.bodyMedium),
                              const SizedBox(height: 4),
                              const Text('Choose any home service from the listings to book.', style: TextStyle(fontSize: 12, color: Colors.grey)),
                            ],
                          ),
                        ),
                      )
                    else ...[
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: _items.length,
                          separatorBuilder: (_, __) => const Divider(height: 12),
                          itemBuilder: (context, idx) {
                            final item = _items[idx];
                            return Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFEDD5),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Icon(Icons.home_repair_service, color: Color(0xFFFF6B00), size: 22),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.title,
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        '${item.providerName ?? "ZipBiz Pro"} • ${item.duration}',
                                        style: const TextStyle(fontSize: 11, color: Colors.grey),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  '₹${item.price.toInt()}',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFFFF6B00)),
                                ),
                                const SizedBox(width: 4),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                                  onPressed: () {
                                    removeItem(item.id);
                                    setMState(() {});
                                  },
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF9FAFB),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE5E7EB)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Estimated Total', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                            Text(
                              '₹${totalPrice.toInt()}',
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFFFF6B00)),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFFF6B00),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onPressed: () {
                            final first = _items.isNotEmpty ? _items.first : null;
                            final selectedPackages = _items
                                .map((i) => <String, dynamic>{
                                      if (i.serviceId != null) 'id': i.serviceId,
                                      'name': i.title,
                                      'price': i.price.toDouble(),
                                      'duration': i.duration,
                                    })
                                .toList();
                            final computedTotal = totalPrice;
                            final sheetNav = Navigator.of(ctx, rootNavigator: true);
                            final targetNav = App.fluxStoreNavigatorKey.currentState ?? sheetNav;
                            sheetNav.pop();
                            if (first?.product != null) {
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                targetNav.push(
                                  MaterialPageRoute(
                                    builder: (_) => ZipBizBookingFlowScreen(
                                      product: first!.product!,
                                      totalPrice: computedTotal,
                                      selectedPackages: selectedPackages,
                                    ),
                                  ),
                                );
                              });
                            } else {
                              final fbCtx = App.fluxStoreNavigatorKey.currentContext;
                              if (fbCtx != null && fbCtx.mounted) {
                                ScaffoldMessenger.of(fbCtx).showSnackBar(
                                  const SnackBar(content: Text('Please select a business to finalize booking.')),
                                );
                              }
                            }
                          },
                          child: const Center(
                            child: Text(
                              'Proceed to Book Appointment',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
