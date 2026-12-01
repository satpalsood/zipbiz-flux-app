/// Stub implementation for mobile/desktop where Razorpay native SDK handles checkout.
Future<Map<String, dynamic>> zipbizOpenRazorpayCheckout(
    Map<String, dynamic> options) async {
  return <String, dynamic>{
    'success': false,
    'message': 'Web Razorpay Checkout is only available on web builds.',
  };
}
