import 'dart:async';

import 'package:background_locator_2/background_locator.dart';
import 'package:background_locator_2/location_dto.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocationCallbackHandler {
  // Define keys for SharedPreferences to avoid typos and for consistency.
  static const String _kTracteurKey = 'Tracteur';
  static const String _kIdLigneTransportKey = 'id-ligne-transport';
  static const String _kRefLigneTransportKey = 'Ref_Ligne_Transport';

  @pragma('vm:entry-point')
  static Future<void> callback(LocationDto locationDto) async {
    await Firebase.initializeApp(); // Ensure Firebase is initialized
    final prefs = await SharedPreferences.getInstance();

    final String? tracteur = prefs.getString(_kTracteurKey);
    final String? idLigneTransport = prefs.getString(_kIdLigneTransportKey);
    final String? refLigneTransport = prefs.getString(_kRefLigneTransportKey);

    if (tracteur == null || idLigneTransport == null || refLigneTransport == null) {
      return;
    }

    if (!_isWithinAfrica(locationDto.latitude, locationDto.longitude)) {
      // Optional: log that coordinates were ignored.
      // print('Coordinates outside Africa ignored: Lat ${locationDto.latitude}, Lon ${locationDto.longitude}');
      return;
    }

    try {
      await FirebaseFirestore.instance.collection('ops_ligne_gps').add({
        'Tracteur': tracteur,
        'id-ligne-transport': idLigneTransport,
        'Ref_Ligne_Transport': refLigneTransport,
        'position': GeoPoint(locationDto.latitude, locationDto.longitude),
        'timestamp': Timestamp.now(),
      });
    } catch (e) {
      // It's crucial to handle errors in the background isolate.
      // For production, you might want to use a more robust logging mechanism.
      print('Error in background location callback: $e');
    }
  }

  @pragma('vm:entry-point')
  static Future<void> init(Map<String, dynamic> params) async {
    // This is called when the service is started.
    // The data passed to registerLocationUpdate is available here.
    await Firebase.initializeApp();
    // Store data to be used in the callback using SharedPreferences.
    final prefs = await SharedPreferences.getInstance();
    final tracteur = params[_kTracteurKey] as String?;
    final idLigneTransport = params[_kIdLigneTransportKey] as String?;
    final refLigneTransport = params[_kRefLigneTransportKey] as String?;

    if (tracteur != null) {
      await prefs.setString(_kTracteurKey, tracteur);
    } else {
      await prefs.remove(_kTracteurKey);
    }

    if (idLigneTransport != null) {
      await prefs.setString(_kIdLigneTransportKey, idLigneTransport);
    } else {
      await prefs.remove(_kIdLigneTransportKey);
    }

    if (refLigneTransport != null) {
      await prefs.setString(_kRefLigneTransportKey, refLigneTransport);
    } else {
      await prefs.remove(_kRefLigneTransportKey);
    }
  }

  @pragma('vm:entry-point')
  static Future<void> dispose() async {
    // This is called when the service is stopped.
    // We clean up the stored data.
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kTracteurKey);
    await prefs.remove(_kIdLigneTransportKey);
    await prefs.remove(_kRefLigneTransportKey);
  }

  /// Checks if a GPS coordinate is within the geographical bounds of Africa.
  static bool _isWithinAfrica(double latitude, double longitude) {
    // Approximate Bounding Box for Africa, including surrounding islands for flexibility.
    const double minLat = -40.0; // South (beyond South Africa)
    const double maxLat = 40.0;  // North (beyond Tunisia)
    const double minLon = -26.0; // West (includes Cape Verde)
    const double maxLon = 64.0;  // East (includes Mauritius)

    return latitude >= minLat && latitude <= maxLat && longitude >= minLon && longitude <= maxLon;
  }
}
