import 'dart:async';

class PayTmServices {
  PayTmServices({required this.amount, required this.orderId, this.email});

  final String amount;
  final String orderId;
  final String? email;

  Future openPayment() async {
    throw Exception('Paytm SDK is disabled; please use Razorpay to pay online.');
  }
}
