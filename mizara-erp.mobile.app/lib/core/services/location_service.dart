import 'package:geolocator/geolocator.dart';

/// Phone position for the "inside the shop" check when staff start their day.
class DeviceLocation {
  final double lat;
  final double lng;
  final int accuracy; // metres
  const DeviceLocation(this.lat, this.lng, this.accuracy);

  Map<String, dynamic> toJson() => {
        'lat': double.parse(lat.toStringAsFixed(6)),
        'lng': double.parse(lng.toStringAsFixed(6)),
        'accuracy': accuracy,
      };
}

class LocationService {
  /// The current position, or null with a reason (location off, permission refused, timeout).
  static Future<(DeviceLocation?, String?)> current() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return (null, 'Location is turned off on this phone');
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        return (null, 'Location permission was not given to the app');
      }
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
      );
      return (DeviceLocation(p.latitude, p.longitude, p.accuracy.round()), null);
    } catch (_) {
      return (null, 'Could not read your location');
    }
  }
}
