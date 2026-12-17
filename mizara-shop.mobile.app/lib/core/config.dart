/// App-wide settings for the Mizara Fancy customer app.
///
/// The app talks only to the public shop domain, which exposes just the anonymous
/// `/api/Store/*` and `/api/Public/*` endpoints (see deploy/nginx-shop-routes.conf).
/// It never carries the staff mobile key or reaches any other ERP API.
class AppConfig {
  static const String shopName = 'Mizara Fancy';
  static const String defaultBaseUrl = 'https://shop.mizarafancy.com';

  /// Debug builds can point at a local API (Account › App settings).
  static const String localBaseUrl = 'https://10.0.2.2:7299';

  static const int maxQty = 10;

  static const List<String> indianStates = [
    'Andaman and Nicobar Islands', 'Andhra Pradesh', 'Arunachal Pradesh', 'Assam', 'Bihar', 'Chandigarh',
    'Chhattisgarh', 'Dadra and Nagar Haveli and Daman and Diu', 'Delhi', 'Goa', 'Gujarat', 'Haryana',
    'Himachal Pradesh', 'Jammu and Kashmir', 'Jharkhand', 'Karnataka', 'Kerala', 'Ladakh', 'Lakshadweep',
    'Madhya Pradesh', 'Maharashtra', 'Manipur', 'Meghalaya', 'Mizoram', 'Nagaland', 'Odisha', 'Puducherry',
    'Punjab', 'Rajasthan', 'Sikkim', 'Tamil Nadu', 'Telangana', 'Tripura', 'Uttar Pradesh', 'Uttarakhand',
    'West Bengal',
  ];
}
