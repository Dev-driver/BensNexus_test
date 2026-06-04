import 'package:bensnexus/core/constants/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class MapScreen extends StatefulWidget {
  final String idLigneTransport;

  const MapScreen({super.key, required this.idLigneTransport});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  GoogleMapController? _mapController;

  // BUG 11 : position par défaut sur Dakar (au lieu de Paris)
  static const LatLng _dakar = LatLng(14.6937, -17.4441);

  @override
  void initState() {
    super.initState();
  }

  void _moveCameraToFitRoute(List<LatLng> coordinates) {
    if (coordinates.isEmpty || _mapController == null) return;

    if (coordinates.length == 1) {
      _mapController!.animateCamera(CameraUpdate.newLatLngZoom(coordinates.first, 15));
      return;
    }

    double minLat = coordinates.first.latitude;
    double maxLat = coordinates.first.latitude;
    double minLng = coordinates.first.longitude;
    double maxLng = coordinates.first.longitude;

    for (final point in coordinates) {
      if (point.latitude < minLat) minLat = point.latitude;
      if (point.latitude > maxLat) maxLat = point.latitude;
      if (point.longitude < minLng) minLng = point.longitude;
      if (point.longitude > maxLng) maxLng = point.longitude;
    }

    _mapController!.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat, minLng),
          northeast: LatLng(maxLat, maxLng),
        ),
        60.0,
      ),
    );
  }

  // BUG 12 : temps réel via snapshots() + StreamBuilder
  // PERFORMANCE 24 : limite à 500 points les plus récents (orderBy desc + limit)
  Stream<QuerySnapshot> get _gpsStream => FirebaseFirestore.instance
      .collection('ops_ligne_gps')
      .where('id-ligne-transport', isEqualTo: widget.idLigneTransport)
      .orderBy('timestamp', descending: true)
      .limit(500)
      .snapshots();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Visualisation du Trajet'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: _gpsStream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(
              child: Container(
                margin: const EdgeInsets.all(20),
                padding: const EdgeInsets.all(16.0),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.7),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text(
                  "Erreur de chargement du trajet.\nCause possible : Index Firestore manquant.",
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 16),
                ),
              ),
            );
          }

          final docs = snapshot.data?.docs ?? [];

          // Les points arrivent desc (plus récent en premier) → on inverse pour l'ordre chronologique
          final List<LatLng> routeCoordinates = [];
          for (var doc in docs.reversed) {
            final data = doc.data() as Map<String, dynamic>;
            final position = data['position'] as GeoPoint?;
            if (position != null) {
              routeCoordinates.add(LatLng(position.latitude, position.longitude));
            }
          }

          Set<Polyline> polylines = {};
          Set<Marker> markers = {};

          if (routeCoordinates.isNotEmpty) {
            polylines.add(Polyline(
              polylineId: const PolylineId('route'),
              points: routeCoordinates,
              color: AppColors.primary,
              width: 5,
            ));
            markers.add(Marker(
              markerId: const MarkerId('start_point'),
              position: routeCoordinates.first,
              infoWindow: const InfoWindow(title: 'Début du trajet'),
              icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
            ));
            markers.add(Marker(
              markerId: const MarkerId('end_point'),
              position: routeCoordinates.last,
              infoWindow: const InfoWindow(title: 'Dernière position'),
              icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
            ));

            WidgetsBinding.instance.addPostFrameCallback((_) {
              _moveCameraToFitRoute(routeCoordinates);
            });
          }

          final initialTarget = routeCoordinates.isNotEmpty ? routeCoordinates.first : _dakar;

          return Stack(
            children: [
              GoogleMap(
                onMapCreated: (controller) {
                  _mapController = controller;
                  if (routeCoordinates.length >= 2) {
                    _moveCameraToFitRoute(routeCoordinates);
                  }
                },
                initialCameraPosition: CameraPosition(target: initialTarget, zoom: 7),
                polylines: polylines,
                markers: markers,
                myLocationEnabled: true,
                myLocationButtonEnabled: false,
              ),
              if (docs.isEmpty)
                const Center(
                  child: Text('Aucune donnée de trajet disponible.',
                      style: TextStyle(fontSize: 16)),
                ),
            ],
          );
        },
      ),
    );
  }
}
