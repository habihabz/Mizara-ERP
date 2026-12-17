import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'core/api.dart';
import 'core/config.dart';
import 'core/theme.dart';
import 'providers/account_provider.dart';
import 'providers/cart_provider.dart';
import 'providers/shop_provider.dart';
import 'screens/shell.dart';

/// Mizara Fancy — customer app for the online shop (browse, cart, checkout, orders).
/// Staff use the separate Mizara ERP app (mizara-erp.mobile.app).
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
  ));
  await Api.init();

  final cart = CartProvider();
  final account = AccountProvider();
  await cart.init();
  account.init(); // checks the saved session in the background

  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => ShopProvider()),
      ChangeNotifierProvider.value(value: cart),
      ChangeNotifierProvider.value(value: account),
    ],
    child: const MizaraShopApp(),
  ));
}

class MizaraShopApp extends StatelessWidget {
  const MizaraShopApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: AppConfig.shopName,
        debugShowCheckedModeBanner: false,
        theme: Brand.theme,
        home: const Shell(),
      );
}
