import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:background_locator_2/location_dto.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocationCallbackHandler {
  static const String _isolateName = 'LocatorIsolate';

  @pragma('vm:entry-point')
  static Future<void> callback(LocationDto locationDto) async {
    final SendPort? send = IsolateNameServer.lookupPortByName(_isolateName);
    send?.send(locationDto);
    await _saveLocationToFirestore(locationDto);
  }

  @pragma('vm:entry-point')
  static Future<void> initCallback(dynamic _) async {
    // Optionnel: pour la communication avec l'isolate principal
  }

  @pragma('vm:entry-point')
  static Future<void> disposeCallback() async {
    // Nettoyer les ressources si nécessaire
  }

  @pragma('vm:entry-point')
  static Future<void> notificationCallback() async {
    // Gérer les clics sur les notifications
  }

  static Future<void> _saveLocationToFirestore(LocationDto location) async {
    // Les isolates d'arrière-plan doivent réinitialiser les plugins.
    await Firebase.initializeApp();
    final firestore = FirebaseFirestore.instance;

    final prefs = await SharedPreferences.getInstance();
    final tracteur = prefs.getString('tracteur');
    final idLigneTransport = prefs.getString('idLigneTransport');
    final refLigneTransport = prefs.getString('refLigneTransport');

    if (tracteur == null || idLigneTransport == null || refLigneTransport == null) {
      return;
    }

    await firestore.collection('ops_ligne_gps').add({
      'Tracteur': tracteur,
      'id-ligne-transport': idLigneTransport,
      'Ref_Ligne_Transport': refLigneTransport,
      'position': GeoPoint(location.latitude, location.longitude),
      'timestamp': Timestamp.now(),
      'accuracy': location.accuracy,
      'altitude': location.altitude,
      'speed': location.speed,
    });
  }
}
