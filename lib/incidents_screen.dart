import 'package:bensnexus/core/constants/app_colors.dart';
import 'package:bensnexus/core/constants/firestore_paths.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:audioplayers/audioplayers.dart';

class IncidentsScreen extends StatefulWidget {
  const IncidentsScreen({super.key});

  @override
  State<IncidentsScreen> createState() => _IncidentsScreenState();
}

class _IncidentsScreenState extends State<IncidentsScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final AudioPlayer _audioPlayer = AudioPlayer();
  String? _currentlyPlayingUrl;
  PlayerState _playerState = PlayerState.stopped;

  @override
  void initState() {
    super.initState();
    _audioPlayer.onPlayerStateChanged.listen((state) {
      if (mounted) {
        setState(() => _playerState = state);
        if (state == PlayerState.completed || state == PlayerState.stopped) {
          _currentlyPlayingUrl = null;
        }
      }
    });
    // UX 36 : marque tous les incidents non vus comme vus à l'ouverture
    _markAllAsViewed();
  }

  // UX 36 : batch update is_viewed = true sur tous les incidents non vus
  Future<void> _markAllAsViewed() async {
    try {
      final snapshot = await _firestore
          .collection(FirestorePaths.incidentsOps)
          .where('is_viewed', isEqualTo: false)
          .get();

      if (snapshot.docs.isEmpty) return;

      const batchSize = 500;
      final docs = snapshot.docs;
      for (int i = 0; i < docs.length; i += batchSize) {
        final chunk = docs.sublist(i, (i + batchSize).clamp(0, docs.length));
        final batch = _firestore.batch();
        for (final doc in chunk) {
          batch.update(doc.reference, {'is_viewed': true});
        }
        await batch.commit();
      }
    } catch (e) {
      debugPrint('Erreur markAllAsViewed: $e');
    }
  }

  @override
  void dispose() {
    _audioPlayer.dispose();
    super.dispose();
  }

  Future<void> _play(String url) async {
    if (_currentlyPlayingUrl == url && _playerState == PlayerState.playing) {
      await _audioPlayer.pause();
    } else {
      await _audioPlayer.play(UrlSource(url));
      setState(() => _currentlyPlayingUrl = url);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tous les Incidents'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: _firestore
            .collection(FirestorePaths.incidentsOps)
            .orderBy('timestamp', descending: true)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('Erreur: ${snapshot.error}'));
          }
          if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
            return const Center(child: Text('Aucun incident signalé.'));
          }

          final incidents = snapshot.data!.docs;

          return ListView.builder(
            padding: const EdgeInsets.all(8),
            itemCount: incidents.length,
            itemBuilder: (context, index) {
              final doc = incidents[index];
              final data = doc.data() as Map<String, dynamic>;
              final audioUrl = data['audio'] as String?;
              final ref = data['Ref_Ligne_Transport'] ?? 'Référence inconnue';
              final timestamp = data['timestamp'] as Timestamp?;
              final dateString = timestamp != null
                  ? DateFormat('dd/MM/yyyy à HH:mm', 'fr_FR').format(timestamp.toDate())
                  : 'Date inconnue';
              // UX 35 : durée de la note vocale stockée en secondes
              final durationSeconds = data['duration_seconds'] as int?;
              final durationLabel = durationSeconds != null
                  ? '${durationSeconds ~/ 60}:${(durationSeconds % 60).toString().padLeft(2, '0')}'
                  : null;

              if (audioUrl == null) return const SizedBox.shrink();

              return Card(
                elevation: 2,
                margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                child: ListTile(
                  leading: const Icon(Icons.mic, color: Colors.redAccent, size: 30),
                  title: Text(ref, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(dateString, style: const TextStyle(color: Colors.grey)),
                      if (durationLabel != null)
                        Text('Durée : $durationLabel',
                            style: const TextStyle(fontSize: 12, color: Colors.blueGrey)),
                    ],
                  ),
                  isThreeLine: durationLabel != null,
                  trailing: IconButton(
                    icon: Icon(
                      _currentlyPlayingUrl == audioUrl && _playerState == PlayerState.playing
                          ? Icons.pause_circle_filled
                          : Icons.play_circle_filled,
                      color: Theme.of(context).primaryColor,
                      size: 35,
                    ),
                    onPressed: () => _play(audioUrl),
                  ),
                  onTap: () => _play(audioUrl),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
