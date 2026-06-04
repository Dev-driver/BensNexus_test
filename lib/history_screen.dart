import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:async/async.dart';

class HistoryScreen extends StatefulWidget {
  final String? idLigneTransport;
  final String? refLigneTransport;

  const HistoryScreen({
    super.key,
    this.idLigneTransport,
    this.refLigneTransport,
  });

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final AudioPlayer _audioPlayer = AudioPlayer();
  String? _currentlyPlayingUrl;
  PlayerState _playerState = PlayerState.stopped;
  Duration? _audioDuration;

  @override
  void initState() {
    super.initState();
    _audioPlayer.onPlayerStateChanged.listen((state) {
      if (mounted) {
        setState(() => _playerState = state);
        if (state == PlayerState.completed || state == PlayerState.stopped) {
          _currentlyPlayingUrl = null;
          _audioDuration = null;
        }
      }
    });
    _audioPlayer.onDurationChanged.listen((duration) {
      if (mounted) setState(() => _audioDuration = duration);
    });
  }

  @override
  void dispose() {
    _audioPlayer.dispose();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final mm = d.inMinutes.toString().padLeft(2, '0');
    final ss = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  Widget? _buildAudioSubtitle(Map<String, dynamic> item) {
    final url = item['url'] as String;
    if (_currentlyPlayingUrl == url && _audioDuration != null) {
      return Text(_formatDuration(_audioDuration!), style: const TextStyle(fontSize: 12));
    }
    final durationSeconds = item['duration_seconds'] as int?;
    if (durationSeconds != null) {
      return Text(
        'Durée : ${_formatDuration(Duration(seconds: durationSeconds))}',
        style: const TextStyle(fontSize: 12, color: Colors.blueGrey),
      );
    }
    return null;
  }

  Future<void> _play(String url) async {
    if (_currentlyPlayingUrl == url && _playerState == PlayerState.playing) {
      await _audioPlayer.pause();
    } else {
      setState(() {
        _currentlyPlayingUrl = url;
        _audioDuration = null;
      });
      await _audioPlayer.play(UrlSource(url));
    }
  }

  Stream<List<Map<String, dynamic>>> _fetchHistory() {
    if (widget.idLigneTransport == null) {
      return const Stream.empty(); // Should not be called if idLigneTransport is null
    }

    final Stream<QuerySnapshot> voiceNotesStream = _firestore
        .collection('incidents_ops')
        .where('ID_Ligne_Transport', isEqualTo: widget.idLigneTransport)
        .orderBy('timestamp', descending: true)
        .snapshots();

    final Stream<QuerySnapshot> uploadedDocsStream = _firestore
        .collection('docs_upload')
        .where('ID_Ligne_Transport', isEqualTo: widget.idLigneTransport)
        .orderBy('timestamp', descending: true)
        .snapshots();

    // Stream pour récupérer les images de la ligne de transport elle-même
    final Stream<QuerySnapshot> transportLineStream = _firestore
        .collection('ops_ligne_transport')
        .where('ID_Ligne_Transport', isEqualTo: widget.idLigneTransport)
        .snapshots();

    // Utiliser StreamZip pour combiner les deux streams de manière réactive.
    return StreamZip([voiceNotesStream, uploadedDocsStream, transportLineStream]).map((snapshots) {
      final voiceSnapshot = snapshots[0];
      final docsSnapshot = snapshots[1];
      final transportLineSnapshot = snapshots[2];
      
      List<Map<String, dynamic>> historyItems = [];

      for (var doc in voiceSnapshot.docs) {
        final data = doc.data() as Map<String, dynamic>;
        if (data['audio'] == null) continue; // Sécurité
        historyItems.add({
          'type': 'audio',
          'url': data['audio'],
          'timestamp': data['timestamp'] as Timestamp?,
          'duration_seconds': data['duration_seconds'] as int?,
        });
      }

      for (var doc in docsSnapshot.docs) {
        final data = doc.data() as Map<String, dynamic>;
        if (data['file_url'] == null) continue; // Sécurité
        historyItems.add({
          'type': 'image',
          'url': data['file_url'],
          'timestamp': data['timestamp'] as Timestamp?,
        });
      }

      // Ajouter les images depuis le document de la ligne de transport
      if (transportLineSnapshot.docs.isNotEmpty) {
        final transportData = transportLineSnapshot.docs.first.data() as Map<String, dynamic>;
        final lastUpdate = transportData['last_location_update'] as Timestamp?;

        // Fonction pour ajouter les images d'un champ spécifique
        void addImagesFromField(String fieldName, String typeLabel) {
          if (transportData.containsKey(fieldName) && transportData[fieldName] is List) {
            for (var url in transportData[fieldName]) {
              historyItems.add({
                'type': 'image',
                'url': url,
                // On utilise la date de dernière mise à jour comme fallback
                'timestamp': lastUpdate, 
                'label': typeLabel,
              });
            }
          }
        }

        addImagesFromField('Upload_Chargement', 'Justificatif Chargement');
        addImagesFromField('Upload_Dechargement', 'Justificatif Déchargement');
        addImagesFromField('Upload_Restitution', 'Justificatif Restitution');
      }

      // Trier tous les éléments par date
      historyItems.sort((a, b) {
        final tsA = a['timestamp'] as Timestamp?;
        final tsB = b['timestamp'] as Timestamp?;
        if (tsA == null) return 1;
        if (tsB == null) return -1;
        return tsB.compareTo(tsA); // Plus récent en premier
      });

      return historyItems;
    });
  }

  @override
  Widget build(BuildContext context) {
    // If no specific transport line is provided, show the list of all archived operations.
    if (widget.idLigneTransport == null) {
      return _buildArchivedOperationsList();
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Historique des envois'),
        backgroundColor: const Color(0xFFA90505),
        foregroundColor: Colors.white,
      ),
      body: StreamBuilder<List<Map<String, dynamic>>>(
        stream: _fetchHistory(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('Erreur: ${snapshot.error}'));
          }
          if (!snapshot.hasData || snapshot.data!.isEmpty) {
            return const Center(child: Text('Aucun historique trouvé pour cette mission.'));
          }

          final items = snapshot.data!;

          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              final isAudio = item['type'] == 'audio';
              final timestamp = item['timestamp'] as Timestamp?;
              final dateString = timestamp != null
                  // ignore: prefer_interpolation_to_compose_strings
                  ? DateFormat('dd/MM/yyyy à HH:mm', 'fr_FR').format(timestamp.toDate())
                  : 'Date inconnue';

              return Card(
                elevation: 2,
                margin: const EdgeInsets.symmetric(vertical: 8),
                child: Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          if (item['label'] != null)
                            Text(item['label'], style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFA90505))),
                          Text(dateString, style: const TextStyle(color: Colors.grey, fontSize: 12)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (isAudio)
                        ListTile(
                          leading: const Icon(Icons.mic, color: Colors.redAccent),
                          title: const Text('Note vocale'),
                          subtitle: _buildAudioSubtitle(item),
                          trailing: IconButton(
                            icon: Icon(
                              _currentlyPlayingUrl == item['url'] && _playerState == PlayerState.playing
                                  ? Icons.pause_circle_filled
                                  : Icons.play_circle_filled,
                              color: Theme.of(context).primaryColor,
                              size: 30,
                            ),
                            onPressed: () => _play(item['url']),
                          ),
                        )
                      else
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: CachedNetworkImage(
                            imageUrl: item['url'],
                            fit: BoxFit.cover,
                            placeholder: (context, url) =>
                                const Center(child: CircularProgressIndicator()),
                            errorWidget: (context, url, error) =>
                                const Icon(Icons.broken_image, size: 40, color: Colors.grey),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildArchivedOperationsList() {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Historique des Opérations'),
        backgroundColor: const Color(0xFFA90505),
        foregroundColor: Colors.white,
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: _firestore.collection('historique').orderBy('date_archivage', descending: true).snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('Erreur: ${snapshot.error}'));
          }
          if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
            return const Center(child: Text('Aucun historique d\'opération trouvé.'));
          }

          final operations = snapshot.data!.docs;

          return ListView.builder(
            itemCount: operations.length,
            itemBuilder: (context, index) {
              final doc = operations[index];
              final data = doc.data() as Map<String, dynamic>;
              final ref = data['Ref_Ligne_Transport'] ?? 'N/A';
              final id = data['ID_Ligne_Transport'] ?? 'N/A';
              final driver = data['Driver'] ?? 'N/A';
              final timestamp = data['date_archivage'] as Timestamp?;
              final dateString = timestamp != null
                  ? DateFormat('dd/MM/yyyy HH:mm', 'fr_FR').format(timestamp.toDate())
                  : 'Date inconnue';

              return Card(
                margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: ListTile(
                  title: Text(ref),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Chauffeur: $driver'),
                      Text('Archivée le: $dateString'),
                    ],
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios),
                  onTap: () {
                    Navigator.of(context).push(MaterialPageRoute(
                      builder: (context) => HistoryScreen(
                        idLigneTransport: id,
                        refLigneTransport: ref,
                      ),
                    ));
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}