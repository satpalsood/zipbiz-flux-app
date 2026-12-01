// @dart=3.3

@JS()
library;

import 'dart:convert';
import 'dart:js_interop';

@JS('zipbizOpenRazorpay')
external JSPromise<JSString> _zipbizOpenRazorpayJs(JSString optionsJson);

/// Launches the official Razorpay Checkout modal on Flutter Web via `checkout.js`
/// and resolves with `{success, razorpay_order_id, razorpay_payment_id, razorpay_signature, message}`.
Future<Map<String, dynamic>> zipbizOpenRazorpayCheckout(
    Map<String, dynamic> options) async {
  try {
    final resultJs = await _zipbizOpenRazorpayJs(jsonEncode(options).toJS).toDart;
    final decoded = jsonDecode(resultJs.toDart);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
    return <String, dynamic>{
      'success': false,
      'message': 'Unexpected response from Razorpay Checkout.',
    };
  } catch (e) {
    return <String, dynamic>{
      'success': false,
      'message': e.toString(),
    };
  }
}
