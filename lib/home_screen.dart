import 'dart:io';
import 'dart:async';
import 'dart:convert';

import 'package:bensnexus/commun/authentification/screen/auth_screen.dart';
import 'package:bensnexus/core/constants/app_colors.dart';
import 'package:bensnexus/core/constants/firestore_paths.dart';
import 'package:bensnexus/widgets/available_missions_list.dart';
import 'package:bensnexus/widgets/driver_mission_view.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;
  final ImagePicker _picker = ImagePicker();

  final AudioRecorder _audioRecorder = AudioRecorder();
  bool _isRecording = false;
  bool _isUploadingNote = false;
  DateTime? _recordStartTime;

  late final AnimationController _buttonAnimationController;
  late final Animation<double> _buttonGlowAnimation;

  StreamSubscription<Position>? _positionStreamSubscription;
  Position? _notePosition;
  String? _tracteur, _driverName, _refLigneTransport;
  String? _idLigneTransport;

  // BUG CRITIQUE 1 : connectivity_plus v6 émet List<ConnectivityResult>
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  bool _isOnline = true;

  // BUG CRITIQUE 4 : _selectedMissionIndex ne doit pas être final
  List<QueryDocumentSnapshot> _missions = [];
  int _selectedMissionIndex = 0;

  // BUG CRITIQUE 5 : garde pour éviter les re-déclenchements en build()
  String? _lastProcessedDocId;

  // BUG 13 : blocage des soumissions multiples
  bool _isSubmittingMission = false;

  // UX 34 : progression upload photos
  double? _uploadProgress;

  Stream<QuerySnapshot>? _operationStream;
  Stream<QuerySnapshot>? _availableMissionsStream;

  @override
  void initState() {
    super.initState();
    final user = _auth.currentUser;
    if (user != null && user.phoneNumber != null && user.phoneNumber!.isNotEmpty) {
      final String phoneNumber = user.phoneNumber!;
      final List<String> phoneVariants = [phoneNumber];
      if (phoneNumber.startsWith('+221')) {
        phoneVariants.add(phoneNumber.substring(4));
      }
      _operationStream = _firestore
          .collection(FirestorePaths.opsLigneTransport)
          .where('Driver_Phone', whereIn: phoneVariants)
          .snapshots();
      _availableMissionsStream = _firestore
          .collection(FirestorePaths.opsMissionDispo)
          .where('Statut', isEqualTo: 'Open')
          .snapshots();
    }
    _initConnectivity();

    _buttonAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat(reverse: true);
    _buttonGlowAnimation = Tween<double>(begin: 5.0, end: 20.0).animate(
      CurvedAnimation(parent: _buttonAnimationController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _positionStreamSubscription?.cancel();
    _audioRecorder.dispose();
    _connectivitySubscription?.cancel();
    _buttonAnimationController.dispose();
    super.dispose();
  }

  QueryDocumentSnapshot? get _currentMissionDoc =>
      _missions.isNotEmpty ? _missions[_selectedMissionIndex] : null;
  String? get _operationDocId => _currentMissionDoc?.id;

  Future<void> _uploadFileToStorage(Reference ref, XFile file) async {
    if (kIsWeb) {
      await ref.putData(await file.readAsBytes(), SettableMetadata(contentType: file.mimeType));
    } else {
      await ref.putFile(File(file.path));
    }
  }

  // SÉCURITÉ 16 : chemin profile enrichi avec timestamp + extension
  Future<void> _pickAndUploadImage() async {
    final user = _auth.currentUser;
    if (user == null) return;
    if (_operationDocId == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Erreur : Opération en cours introuvable.")),
        );
      }
      return;
    }
    final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
    if (image == null) return;

    final phoneNumber = user.phoneNumber;
    if (phoneNumber == null || phoneNumber.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text("Erreur : Numéro de téléphone utilisateur introuvable.")));
      }
      return;
    }

    try {
      final ext = image.name.contains('.') ? image.name.split('.').last.toLowerCase() : 'jpg';
      final uniqueId = DateTime.now().millisecondsSinceEpoch;
      final ref = _storage.ref('profile/${phoneNumber}_$uniqueId.$ext');
      await _uploadFileToStorage(ref, image);
      final imageUrl = await ref.getDownloadURL();
      await _firestore.collection(FirestorePaths.opsLigneTransport).doc(_operationDocId).set(
        {'image_driver': imageUrl},
        SetOptions(merge: true),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Image de profil mise à jour.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur upload: $e')),
        );
      }
    }
  }

  Future<void> _updateStatusWithOptionalProof({
    required String newStatus,
    required String proofFieldName,
    required String statusFieldName,
  }) async {
    final user = _auth.currentUser;
    if (user == null || _operationDocId == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Erreur : Utilisateur ou opération non identifié.")),
        );
      }
      return;
    }

    final bool? wantsToUpload = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Row(children: [
          Icon(Icons.file_upload_outlined),
          SizedBox(width: 10),
          Text('Justificatif')
        ]),
        content: const Text('Voulez-vous ajouter un ou plusieurs justificatifs ?'),
        actions: <Widget>[
          TextButton.icon(
            icon: const Icon(Icons.close),
            label: const Text('Non'),
            onPressed: () => Navigator.of(context).pop(false),
            style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.check_circle_outline),
            label: const Text('Oui'),
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );

    if (wantsToUpload == null) return;

    if (wantsToUpload == false) {
      await _firestore.collection(FirestorePaths.opsLigneTransport).doc(_operationDocId).set(
        {statusFieldName: newStatus},
        SetOptions(merge: true),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Statut mis à jour vers "$newStatus".')));
      }
      return;
    }

    final List<XFile> images = await _picker.pickMultiImage();
    if (images.isEmpty) {
      await _firestore.collection(FirestorePaths.opsLigneTransport).doc(_operationDocId).set(
        {statusFieldName: newStatus},
        SetOptions(merge: true),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Statut mis à jour vers "$newStatus". Aucun justificatif ajouté.')),
        );
      }
      return;
    }

    // UX 34 : barre de progression upload
    if (mounted) setState(() => _uploadProgress = 0.0);

    try {
      List<String> imageUrls = [];
      for (var i = 0; i < images.length; i++) {
        final image = images[i];
        final timestamp = DateTime.now().millisecondsSinceEpoch;
        final ref = _storage.ref('justificatif/$_operationDocId/${proofFieldName}_${timestamp}_$i.jpg');
        await _uploadFileToStorage(ref, image);
        final imageUrl = await ref.getDownloadURL();
        imageUrls.add(imageUrl);
        if (mounted) setState(() => _uploadProgress = (i + 1) / images.length);
      }

      final operationRef = _firestore.collection(FirestorePaths.opsLigneTransport).doc(_operationDocId);
      await operationRef.set(
        {
          proofFieldName: FieldValue.arrayUnion(imageUrls),
          statusFieldName: newStatus,
        },
        SetOptions(merge: true),
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Statut "$newStatus" + ${images.length} justificatif(s) envoyés.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Erreur lors de l'envoi du justificatif: $e")),
        );
      }
    } finally {
      if (mounted) setState(() => _uploadProgress = null);
    }
  }

  Future<void> _uploadDocumentImages() async {
    if (_idLigneTransport == null || _refLigneTransport == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Impossible de trouver les informations de la ligne de transport.")),
        );
      }
      return;
    }

    final List<XFile> images = await _picker.pickMultiImage();
    if (images.isEmpty) return;

    if (mounted) setState(() => _uploadProgress = 0.0);

    int successCount = 0;
    for (var i = 0; i < images.length; i++) {
      final image = images[i];
      try {
        final timestamp = DateTime.now().millisecondsSinceEpoch;
        final fileName = '${timestamp}_${image.name}';
        final ref = _storage.ref('justificatif/$fileName');
        await _uploadFileToStorage(ref, image);
        final imageUrl = await ref.getDownloadURL();
        await _firestore.collection(FirestorePaths.docsUpload).add({
          'file_url': imageUrl,
          'ID_Ligne_Transport': _idLigneTransport,
          'Ref_Ligne_Transport': _refLigneTransport,
          'timestamp': FieldValue.serverTimestamp(),
        });
        successCount++;
      } catch (e) {
        debugPrint("Erreur lors de l'envoi d'un document: $e");
      } finally {
        if (mounted) setState(() => _uploadProgress = (i + 1) / images.length);
      }
    }

    if (mounted) {
      setState(() => _uploadProgress = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("$successCount sur ${images.length} document(s) envoyé(s).")),
      );
    }
  }

  Future<void> _toggleRecording() async {
    if (await _audioRecorder.isRecording()) {
      final path = await _audioRecorder.stop();
      // UX 35 : calcule la durée de l'enregistrement
      final duration = _recordStartTime != null
          ? DateTime.now().difference(_recordStartTime!)
          : null;
      setState(() => _isRecording = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enregistrement terminé.')),
        );
      }
      if (path != null) {
        _uploadAndSaveNote(path, _notePosition, duration);
      }
      _notePosition = null;
    } else {
      try {
        if (await _audioRecorder.hasPermission()) {
          _notePosition = await Geolocator.getCurrentPosition();
          final path = kIsWeb
              ? ''
              : '${(await getApplicationDocumentsDirectory()).path}/note_vocale_${DateTime.now().millisecondsSinceEpoch}.m4a';
          await _audioRecorder.start(const RecordConfig(), path: path);
          setState(() {
            _isRecording = true;
            _recordStartTime = DateTime.now();
          });
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Enregistrement en cours...')),
            );
          }
        } else {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Permission microphone refusée.')),
            );
          }
        }
      } catch (e) {
        debugPrint("Erreur lors du démarrage de l'enregistrement: $e");
        setState(() => _isRecording = false);
      }
    }
  }

  Future<void> _uploadAndSaveNote(String path, Position? position, Duration? duration) async {
    setState(() => _isUploadingNote = true);
    try {
      if (_idLigneTransport == null || _operationDocId == null || _refLigneTransport == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Impossible d'enregistrer l'incident, informations d'opération manquantes.")),
          );
        }
        return;
      }

      final fileName = kIsWeb ? 'note_${DateTime.now().millisecondsSinceEpoch}.m4a' : path.split('/').last;
      final ref = _storage.ref('audio_incident/$fileName');

      if (kIsWeb) {
        final response = await http.get(Uri.parse(path));
        await ref.putData(response.bodyBytes, SettableMetadata(contentType: 'audio/m4a'));
      } else {
        final file = File(path);
        if (!await file.exists()) return;
        await ref.putFile(file);
      }

      final audioUrl = await ref.getDownloadURL();

      // UX 35 : stocke la durée en secondes
      await _firestore.collection(FirestorePaths.incidentsOps).add({
        'audio': audioUrl,
        'ID_Ligne_Transport': _idLigneTransport,
        'ID_Ops': _operationDocId,
        'Ref_Ligne_Transport': _refLigneTransport,
        'timestamp': FieldValue.serverTimestamp(),
        'is_viewed': false,
        if (duration != null) 'duration_seconds': duration.inSeconds,
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Incident audio envoyé avec succès.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Erreur lors de l'envoi de l'incident: $e")),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploadingNote = false);
    }
  }

  Future<void> _initGeolocation() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      if (mounted) {
        await _showExitDialog('Service de localisation désactivé',
            "Veuillez activer la géolocalisation pour utiliser l'application.");
      }
      return;
    }

    var status = await Permission.locationWhenInUse.request();

    if (status.isGranted) {
      _startLocationStream();
      var alwaysStatus = await Permission.locationAlways.status;
      if (!alwaysStatus.isGranted) {
        await _showExitDialog(
          'Permission de localisation insuffisante',
          "Pour un suivi fiable, l'application nécessite l'autorisation \"Toujours autoriser\". L'application va se fermer.",
        );
        return;
      }
    } else if (status.isPermanentlyDenied) {
      if (mounted) await _showSettingsDialog();
    } else {
      await _showExitDialog('Permission de localisation requise',
          "L'application a besoin d'accéder à votre position. Elle va se fermer.");
    }
  }

  void _startLocationStream() {
    late LocationSettings locationSettings;

    if (kIsWeb) {
      locationSettings = const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 50);
    } else if (Platform.isAndroid) {
      locationSettings = AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 50,
          forceLocationManager: true,
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: "Suivi de la mission en cours",
            notificationText: "BensNexus utilise votre position.",
            notificationIcon: AndroidResource(name: 'ic_notification', defType: 'drawable'),
            enableWakeLock: true,
          ));
    } else if (Platform.isIOS) {
      locationSettings = AppleSettings(
        accuracy: LocationAccuracy.high,
        activityType: ActivityType.automotiveNavigation,
        distanceFilter: 50,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
      );
    } else {
      locationSettings = const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 50);
    }

    _positionStreamSubscription =
        Geolocator.getPositionStream(locationSettings: locationSettings).listen(
      (Position position) => _sendGeolocation(position),
      onError: (e) => debugPrint('Erreur de géolocalisation: $e'),
    );
  }

  // BUG CRITIQUE 1 : connectivity_plus v6 — onConnectivityChanged émet List<ConnectivityResult>
  Future<void> _initConnectivity() async {
    final connectivity = Connectivity();
    final current = await connectivity.checkConnectivity();
    _isOnline = current.any((r) => r != ConnectivityResult.none);
    if (_isOnline) await _flushCachedGeolocations();

    _connectivitySubscription = connectivity.onConnectivityChanged.listen((results) async {
      final wasOnline = _isOnline;
      _isOnline = results.any((r) => r != ConnectivityResult.none);
      if (_isOnline && !wasOnline) await _flushCachedGeolocations();
    });
  }

  Future<void> _cacheGeolocation(Position position) async {
    if (_tracteur == null || _idLigneTransport == null || _refLigneTransport == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final item = {
        'Tracteur': _tracteur,
        'id-ligne-transport': _idLigneTransport,
        'Ref_Ligne_Transport': _refLigneTransport,
        'lat': position.latitude,
        'lng': position.longitude,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      };
      final List<String> cache = prefs.getStringList('gps_cache') ?? [];
      cache.add(jsonEncode(item));
      const maxCache = 1000;
      if (cache.length > maxCache) cache.removeRange(0, cache.length - maxCache);
      await prefs.setStringList('gps_cache', cache);
    } catch (e) {
      debugPrint('Erreur lors de la mise en cache de la géolocalisation: $e');
    }
  }

  // BUG CRITIQUE 2 : split en batches de 500 pour éviter le crash Firestore
  Future<void> _flushCachedGeolocations() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final List<String> cache = prefs.getStringList('gps_cache') ?? [];
      if (cache.isEmpty) return;

      const batchSize = 500;
      final col = _firestore.collection(FirestorePaths.opsLigneGps);

      for (int i = 0; i < cache.length; i += batchSize) {
        final chunk = cache.sublist(i, (i + batchSize).clamp(0, cache.length));
        final batch = _firestore.batch();
        for (final itemStr in chunk) {
          final Map<String, dynamic> item = jsonDecode(itemStr) as Map<String, dynamic>;
          final double lat = (item['lat'] as num).toDouble();
          final double lng = (item['lng'] as num).toDouble();
          final int ts = item['timestamp'] as int;
          batch.set(col.doc(), {
            'Tracteur': item['Tracteur'],
            'id-ligne-transport': item['id-ligne-transport'],
            'Ref_Ligne_Transport': item['Ref_Ligne_Transport'],
            'position': GeoPoint(lat, lng),
            'timestamp': Timestamp.fromMillisecondsSinceEpoch(ts),
          });
        }
        await batch.commit();
      }
      await prefs.remove('gps_cache');
    } catch (e) {
      debugPrint("Erreur lors de l'envoi du cache GPS: $e");
    }
  }

  Future<void> _showSettingsDialog() async {
    if (!mounted) return;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Permission de localisation requise'),
        content: const Text(
            "La permission a été refusée de manière permanente. Activez-la dans les paramètres."),
        actions: <Widget>[
          TextButton(
            child: const Text('Quitter'),
            onPressed: () {
              Navigator.of(context).pop();
              if (!kIsWeb && Platform.isAndroid) SystemNavigator.pop();
            },
          ),
          ElevatedButton(
            child: const Text('Ouvrir les paramètres'),
            onPressed: () {
              openAppSettings();
              Navigator.of(context).pop();
            },
          ),
        ],
      ),
    );
  }

  Future<void> _showExitDialog(String title, String content) async {
    if (!mounted) return;
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text(title),
          content: Text(content),
          actions: <Widget>[
            TextButton(
              child: const Text('Quitter'),
              onPressed: () {
                Navigator.of(context).pop();
                if (!kIsWeb && Platform.isAndroid) SystemNavigator.pop();
              },
            ),
          ],
        );
      },
    );
  }

  Future<void> _sendGeolocation(Position position) async {
    if (_tracteur == null || _idLigneTransport == null || _refLigneTransport == null) return;
    if (!_isWithinAfrica(position.latitude, position.longitude)) return;

    if (!_isOnline) {
      await _cacheGeolocation(position);
      return;
    }

    try {
      // BUG CRITIQUE 7 : FieldValue.serverTimestamp() au lieu de Timestamp.now()
      await _firestore.collection(FirestorePaths.opsLigneGps).add({
        'Tracteur': _tracteur,
        'id-ligne-transport': _idLigneTransport,
        'Ref_Ligne_Transport': _refLigneTransport,
        'position': GeoPoint(position.latitude, position.longitude),
        'timestamp': FieldValue.serverTimestamp(),
      });

      if (_operationDocId != null) {
        await _firestore.collection(FirestorePaths.opsLigneTransport).doc(_operationDocId).set(
          {'last_location_update': FieldValue.serverTimestamp()},
          SetOptions(merge: true),
        );
      }
    } catch (e) {
      debugPrint("Erreur lors de l'envoi de la géolocalisation: $e");
      await _cacheGeolocation(position);
    }
  }

  bool _isWithinAfrica(double latitude, double longitude) {
    const double minLat = -40.0;
    const double maxLat = 40.0;
    const double minLon = -26.0;
    const double maxLon = 64.0;
    return latitude >= minLat && latitude <= maxLat &&
        longitude >= minLon && longitude <= maxLon;
  }

  Future<void> _logout() async {
    final navigator = Navigator.of(context);
    await _positionStreamSubscription?.cancel();
    _positionStreamSubscription = null;
    await _connectivitySubscription?.cancel();
    await _auth.signOut();
    if (!mounted) return;
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (context) => const AuthScreen()),
      (route) => false,
    );
  }

  Future<void> _setDriverStatus(String status) async {
    if (_operationDocId == null) return;
    await _firestore
        .collection(FirestorePaths.opsLigneTransport)
        .doc(_operationDocId)
        .set({'statut_driver': status}, SetOptions(merge: true));
  }

  Future<void> _setReturnStatus(String status) async {
    if (_operationDocId == null) return;
    await _firestore
        .collection(FirestorePaths.opsLigneTransport)
        .doc(_operationDocId)
        .set({'statut_retour': status}, SetOptions(merge: true));
  }

  // BUG CRITIQUE 6 : plus de Scaffold imbriqué — le StreamBuilder est à la racine
  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: _operationStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        if (snapshot.hasError) {
          return Scaffold(body: Center(child: Text('Erreur : ${snapshot.error}')));
        }
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return _buildAvailableMissionsUI();
        }

        _missions = snapshot.data!.docs;

        // Garde le selectedMissionIndex dans les bornes
        if (_selectedMissionIndex >= _missions.length) {
          _selectedMissionIndex = 0;
        }

        final currentDoc = _currentMissionDoc;
        if (currentDoc == null) {
          return const Scaffold(body: Center(child: Text("Aucune mission sélectionnée.")));
        }

        final data = currentDoc.data() as Map<String, dynamic>;

        // BUG CRITIQUE 5 : garde sur docId pour éviter les re-déclenchements en cascade
        if (_lastProcessedDocId != currentDoc.id) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _lastProcessedDocId = currentDoc.id;
            _tracteur = data['Tracteur'] as String?;
            _driverName = data['Driver'] as String?;
            _idLigneTransport = data['ID_Ligne_Transport'] as String?;
            _refLigneTransport = data['Ref_Ligne_Transport'] as String?;
            if (_positionStreamSubscription == null && _tracteur != null && _idLigneTransport != null) {
              _initGeolocation();
            }
          });
        }

        return Scaffold(
          backgroundColor: Colors.grey.shade200,
          body: Column(
            children: [
              if (_uploadProgress != null)
                LinearProgressIndicator(
                  value: _uploadProgress,
                  backgroundColor: Colors.grey.shade300,
                  color: AppColors.primary,
                ),
              Expanded(
                child: DriverMissionView(
                  data: data,
                  missions: _missions,
                  idLigneTransport: _idLigneTransport,
                  refLigneTransport: _refLigneTransport,
                  operationDocId: _operationDocId,
                  buttonGlowAnimation: _buttonGlowAnimation,
                  onPickImage: _pickAndUploadImage,
                  onShowMissions: _showMissionsDialog,
                  onShowAvailableMissions: _showAvailableMissionsDialog,
                  onUploadDocuments: _uploadDocumentImages,
                  onLogout: _logout,
                  onSetDriverStatus: _setDriverStatus,
                  onSetReturnStatus: _setReturnStatus,
                  onUpdateStatusWithProof: _updateStatusWithOptionalProof,
                ),
              ),
            ],
          ),
          floatingActionButton: _buildEmergencyButton(),
          floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
        );
      },
    );
  }

  // BUG CRITIQUE 4 : onTap réactivé pour la sélection multi-mission
  void _showMissionsDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Vos missions en cours"),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: _missions.length,
            itemBuilder: (context, index) {
              final missionData = _missions[index].data() as Map<String, dynamic>;
              final refTransport = missionData['Ref_Ligne_Transport'] ?? 'N/A';
              return ListTile(
                title: Text(refTransport),
                subtitle: Text(missionData['statut_driver'] ?? 'Statut inconnu'),
                selected: index == _selectedMissionIndex,
                selectedColor: AppColors.primary,
                onTap: () {
                  setState(() => _selectedMissionIndex = index);
                  Navigator.of(context).pop();
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text("Fermer"),
          ),
        ],
      ),
    );
  }

  void _showAvailableMissionsDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Missions Disponibles"),
        content: SizedBox(
          width: double.maxFinite,
          child: AvailableMissionsList(
            stream: _availableMissionsStream,
            isSubmitting: _isSubmittingMission,
            onAccept: _acceptMission,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text("Fermer")),
        ],
      ),
    );
  }

  // BUG 9 : annule GPS + connectivity stream avant déconnexion
  Widget _buildAvailableMissionsUI() {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Missions Disponibles"),
        backgroundColor: AppColors.primary,
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await _positionStreamSubscription?.cancel();
              _positionStreamSubscription = null;
              await _connectivitySubscription?.cancel();
              await _auth.signOut();
            },
          ),
        ],
      ),
      body: AvailableMissionsList(
        stream: _availableMissionsStream,
        isSubmitting: _isSubmittingMission,
        onAccept: _acceptMission,
      ),
    );
  }

  Widget _buildEmergencyButton() {
    return FloatingActionButton(
      onPressed: _isUploadingNote ? null : _toggleRecording,
      backgroundColor: Colors.red.shade700,
      shape: const CircleBorder(),
      child: _isUploadingNote
          ? const Padding(
              padding: EdgeInsets.all(12.0),
              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3),
            )
          : Icon(_isRecording ? Icons.stop : Icons.mic, color: Colors.white, size: 30),
    );
  }

  // BUG 8 : dispose TextEditingController
  // BUG 13 : vérification d'unicité avant soumission
  Future<void> _acceptMission(DocumentSnapshot mission) async {
    if (_isSubmittingMission) return;
    final missionId = mission.id;
    final priceController = TextEditingController();

    try {
      final String? enteredPrice = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text("Proposer un prix"),
          content: Form(
            child: TextFormField(
              controller: priceController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: "Votre prix (Fcfa)",
                prefixIcon: Icon(Icons.money),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text("Annuler")),
            ElevatedButton(
              onPressed: () {
                final val = priceController.text.trim();
                if (val.isNotEmpty && int.tryParse(val) != null) {
                  Navigator.of(context).pop(val);
                }
              },
              child: const Text("Confirmer"),
            ),
          ],
        ),
      );

      if (enteredPrice == null) return;

      final user = _auth.currentUser;
      if (user == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Erreur : utilisateur non connecté.")),
          );
        }
        return;
      }

      setState(() => _isSubmittingMission = true);

      // Vérification d'unicité : un chauffeur ne peut soumettre qu'une offre par mission
      final existing = await _firestore
          .collection(FirestorePaths.opsMissionAccept)
          .where('Driver_UID', isEqualTo: user.uid)
          .where('mission_id', isEqualTo: missionId)
          .limit(1)
          .get();

      if (existing.docs.isNotEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Vous avez déjà soumis une offre pour cette mission.")),
          );
        }
        return;
      }

      final missionData = mission.data() as Map<String, dynamic>;
      await _firestore.collection(FirestorePaths.opsMissionAccept).add({
        ...missionData,
        'mission_id': missionId,
        'Prix_Driver': int.tryParse(enteredPrice) ?? 0,
        'Driver_UID': user.uid,
        'Driver': _driverName,
        'Driver_Phone': user.phoneNumber,
        'Timestamp_Acceptation': FieldValue.serverTimestamp(),
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Votre proposition de $enteredPrice Fcfa a été envoyée.")),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Erreur lors de l'envoi : $e")));
      }
    } finally {
      priceController.dispose();
      if (mounted) setState(() => _isSubmittingMission = false);
    }
  }
}
