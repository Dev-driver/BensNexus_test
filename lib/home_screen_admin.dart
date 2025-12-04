import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:bensnexus/MailAlert.dart';
import 'package:bensnexus/proof_viewer_screen.dart';
import 'package:bensnexus/map_screen.dart';
import 'package:bensnexus/commun/authentification/screen/auth_screen.dart';
import 'package:bensnexus/client/all_operations_screen.dart';
import 'package:bensnexus/client/clients_list_screen.dart';
import 'package:bensnexus/history_screen.dart';
import 'package:flutter/material.dart';

class HomeScreenAdmin extends StatefulWidget {
  const HomeScreenAdmin({super.key});

  @override
  State<HomeScreenAdmin> createState() => _HomeScreenAdminState();
}

class _StatusInfo {
  const _StatusInfo({required this.label, required this.icon, required this.color});
  final String label;
  final IconData icon;
  final Color color;
}

const List<_StatusInfo> _statuses = [
  _StatusInfo(label: 'En Chargement', icon: Icons.unarchive_outlined, color: Colors.red),
  _StatusInfo(label: 'En route', icon: Icons.local_shipping, color: Colors.orange),
  _StatusInfo(label: 'Arrivé sur site', icon: Icons.location_on, color: Colors.blue),
  _StatusInfo(label: 'Déchargement terminé', icon: Icons.archive_outlined, color: Colors.green),
];

const List<_StatusInfo> _returnStatuses = [
  _StatusInfo(label: 'En retour', icon: Icons.u_turn_left, color: Colors.purple),
  _StatusInfo(label: 'Arrivé en restitution', icon: Icons.local_parking, color: Colors.teal),
];

class _HomeScreenAdminState extends State<HomeScreenAdmin> {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Stream<QuerySnapshot>? _ongoingOperationsStream;
  Stream<QuerySnapshot>? _archivableOperationsStream;

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _ongoingOperationsStream = _firestore
        .collection('ops_ligne_transport')
        .where('Statut_Trajet', isEqualTo: 'En cours')
        .snapshots();

    _archivableOperationsStream = _firestore
        .collection('ops_ligne_transport')
        .where('statut_driver', isEqualTo: 'Déchargement terminé')
        .snapshots();

    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    setState(() {
      _searchQuery = _searchController.text;
    });
  }

  Future<void> _archiveOperation(String operationDocId) async {
    final DocumentReference originalDocRef =
        _firestore.collection('ops_ligne_transport').doc(operationDocId);
    Map<String, dynamic>? operationDataForNotification;
    try {
      // Utiliser une transaction pour garantir la cohérence des données.
      await _firestore.runTransaction((transaction) async {
        // 1. Lire le document de la collection originale.
        final DocumentSnapshot docSnapshot = await transaction.get(originalDocRef);

        if (!docSnapshot.exists) {
          throw Exception("Le document à archiver n'existe plus.");
        }

        final operationData = docSnapshot.data() as Map<String, dynamic>;
        operationDataForNotification = operationData; // Sauvegarder les données pour la notification

        // 2. Créer un nouveau document dans la collection 'historique'.
        final Map<String, dynamic> historicData = {
          ...operationData,
          'statut_driver': 'Archivée', // Mettre à jour le statut pour refléter l'archivage
          'date_archivage': FieldValue.serverTimestamp(),
        };

        final DocumentReference historicDocRef = _firestore.collection('historique').doc(operationDocId);
        transaction.set(historicDocRef, historicData);

        // 3. Supprimer le document de la collection originale.
        transaction.delete(originalDocRef);
      });

      // Après la transaction réussie, envoyer la notification
      if (operationDataForNotification != null) {
        final String? idLigne = operationDataForNotification!['ID_Ligne_Transport'] as String?;
        if (idLigne != null) {
          await sendStatusNotification(
            idLigneTransport: idLigne,
            newStatus: 'Validée',
            driverName: operationDataForNotification!['Driver'] as String?,
            clientName: operationDataForNotification!['Client'] as String?, // Assurez-vous que ce champ existe
          );
        }
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Opération archivée et déplacée dans l\'historique.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Erreur lors de l'archivage : $e")),
        );
      }
    }
  }

  Future<void> _showArchiveConfirmationDialog(String operationDocId) async {
    if (!mounted) return;

    return showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Confirmer l\'archivage'),
          content: const Text(
              'Voulez-vous vraiment archiver cette opération ? Elle sera déplacée dans l\'historique.'),
          actions: <Widget>[
            TextButton(
              child: const Text('Annuler'),
              onPressed: () {
                Navigator.of(dialogContext).pop();
              },
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: const Text('Archiver'),
              onPressed: () {
                Navigator.of(dialogContext).pop(); // Fermer le dialogue
                _archiveOperation(operationDocId); // Procéder à l'archivage
              },
            ),
          ],
        );
      },
    );
  }

  Future<void> _showValidationDialog(String operationDocId) async {
    if (!mounted) return;

    return showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text("Valider l'opération terminée"),
          content: const Text(
              "Voulez-vous valider et archiver cette opération, ou la refuser ?"),
          actions: <Widget>[
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: const Text('Refuser'),
              onPressed: () async {
                Navigator.of(dialogContext).pop();
                try {
                  await _firestore
                      .collection('ops_ligne_transport')
                      .doc(operationDocId)
                      .update({'validation_status': 'refused'});
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                          content: Text('Opération marquée comme refusée.')),
                    );
                  }
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Erreur: $e')),
                    );
                  }
                }
              },
            ),
            ElevatedButton(
              child: const Text("Valider l'opération"),
              onPressed: () {
                Navigator.of(dialogContext).pop();
                _archiveOperation(operationDocId);
              },
            ),
          ],
        );
      },
    );
  }

  Future<void> _updateDriverStatus(String docId, String newStatus, String typeTrajet) async {
    try {
      final isReturnStatus = _returnStatuses.any((s) => s.label == newStatus);
      String fieldToUpdate;

      if (typeTrajet == 'Allée_Retour' && isReturnStatus) {
        fieldToUpdate = 'statut_retour';
      } else {
        fieldToUpdate = 'statut_driver';
      }

      await _firestore.collection('ops_ligne_transport').doc(docId).update({
        fieldToUpdate: newStatus,
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Statut mis à jour vers "$newStatus".')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Erreur lors de la mise à jour du statut : $e")),
        );
      }
    }
  }

  Future<void> _showUpdateStatusDialog(String docId, String currentDriverStatus, String currentReturnStatus, String typeTrajet) async {
    String? selectedStatus = typeTrajet == 'Allée_Retour' && currentReturnStatus.isNotEmpty ? currentReturnStatus : currentDriverStatus;
    final allStatuses = [..._statuses.map((s) => s.label)];
    if (typeTrajet == 'Allée_Retour') {
      allStatuses.addAll(_returnStatuses.map((s) => s.label));
    }

    return showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Modifier le statut du chauffeur'),
          content: DropdownButtonFormField<String>(
            value: selectedStatus,
            items: allStatuses.map((String status) {
              return DropdownMenuItem<String>(
                value: status,
                child: Text(status),
              );
            }).toList(),
            onChanged: (newValue) {
              selectedStatus = newValue;
            },
            decoration: const InputDecoration(
              labelText: 'Nouveau statut',
              border: OutlineInputBorder(),
            ),
          ),
          actions: <Widget>[
            TextButton(
              child: const Text('Annuler'),
              onPressed: () => Navigator.of(dialogContext).pop(),
            ),
            ElevatedButton(
              child: const Text('Mettre à jour'),
              onPressed: () {
                if (selectedStatus != null) {
                  Navigator.of(dialogContext).pop();
                  _updateDriverStatus(docId, selectedStatus!, typeTrajet);
                }
              },
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade200,
      appBar: AppBar(
        title: const Text('Tableau de Bord Admin'),
        backgroundColor: const Color.fromARGB(255, 169, 5, 5),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await _auth.signOut();
              if (!mounted) return;
              // Rediriger vers la page de connexion et supprimer l'historique de navigation
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (context) => const AuthScreen()),
                (route) => false,
              );
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(8.0),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 8.0),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                labelText: 'Rechercher (Chauffeur, Tracteur, ID...)',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10.0),
                ),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () => _searchController.clear())
                    : null,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 4.0),
            child: Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(MaterialPageRoute(
                        builder: (context) => const AllOperationsScreen(),
                      ));
                    },
                    icon: const Icon(Icons.list_alt),
                    label: const Text('Opérations'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color.fromARGB(255, 169, 5, 5),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(MaterialPageRoute(
                        builder: (context) => const ClientsListScreen(),
                      ));
                    },
                    icon: const Icon(Icons.people),
                    label: const Text('Clients'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color.fromARGB(255, 169, 5, 5),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(MaterialPageRoute(
                        builder: (context) => const HistoryScreen(),
                      ));
                    },
                    icon: const Icon(Icons.history),
                    label: const Text('Historique'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color.fromARGB(255, 169, 5, 5),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _buildSectionTitle(context, 'Opérations à Archiver'),
          _buildOperationsList(_archivableOperationsStream, showArchiveButton: true),
          const SizedBox(height: 16),
          const Divider(thickness: 1),
          const SizedBox(height: 16),
          _buildSectionTitle(context, 'Opérations en cours'),
          _buildOperationsList(_ongoingOperationsStream, showArchiveButton: false),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 8.0),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold, color: Colors.black87),
      ),
    );
  }

  Widget _buildOperationsList(Stream<QuerySnapshot>? stream, {required bool showArchiveButton}) {
    return StreamBuilder<QuerySnapshot>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: Text('Erreur : ${snapshot.error}'));
        }
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return Center(child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Text(showArchiveButton ? 'Aucune opération à archiver.' : 'Aucune opération en cours.'),
          ));
        }

        List<DocumentSnapshot> operations = snapshot.data!.docs;

        // 1. Grouper les opérations par ID_Ops
        final groupedByOpsId = <String, List<DocumentSnapshot>>{};
        for (final doc in operations) {
          final data = doc.data() as Map<String, dynamic>;
          final idOps = data['ID_Ops'] as String? ?? 'Sans ID_Ops';
          (groupedByOpsId[idOps] ??= []).add(doc);
        }

        // 2. Trier les groupes par clé ID_Ops (ordre alphanumérique)
        final sortedKeys = groupedByOpsId.keys.toList()..sort();

        // 3. Trier à l'intérieur de chaque groupe et aplatir la liste
        final sortedOperations = <DocumentSnapshot>[];
        for (final key in sortedKeys) {
          final group = groupedByOpsId[key]!;
          group.sort((a, b) {
            final dataA = a.data() as Map<String, dynamic>;
            final dataB = b.data() as Map<String, dynamic>;
            final hasStatutA = dataA['Statut_Trajet'] != null;
            final hasStatutB = dataB['Statut_Trajet'] != null;

            if (hasStatutA && !hasStatutB) return -1; // A (avec statut) vient avant B (sans)
            if (!hasStatutA && hasStatutB) return 1;  // B vient avant A
            return 0; // Conserver l'ordre si les deux ont ou n'ont pas de statut
          });
          sortedOperations.addAll(group);
        }

        var displayOperations = sortedOperations;

        if (_searchQuery.isNotEmpty) {
          final query = _searchQuery.toLowerCase();
          displayOperations = displayOperations.where((doc) {
            final data = doc.data() as Map<String, dynamic>;
            final driverName = (data['Driver'] as String? ?? '').toLowerCase();
            final tractorCode = (data['Tracteur'] as String? ?? '').toLowerCase();
            final idLigne = (data['ID_Ligne_Transport'] as String? ?? '').toLowerCase();
            final refLigne = (data['Ref_Ligne_Transport'] as String? ?? '').toLowerCase();
            final idOps = (data['ID_Ops'] as String? ?? '').toLowerCase();

            return driverName.contains(query) ||
                tractorCode.contains(query) ||
                idLigne.contains(query) ||
                refLigne.contains(query) ||
                idOps.contains(query);
          }).toList();
        }

        if (displayOperations.isEmpty) {
          return const Center(child: Padding(padding: EdgeInsets.all(16.0), child: Text('Aucun résultat pour cette recherche.')));
        }

        return Column(
          children: displayOperations.map((doc) {
            final data = doc.data() as Map<String, dynamic>;
            return _buildOperationCard(context, doc.id, data, showArchiveButton: showArchiveButton);
          }).toList(),
        );
      },
    );
  }

  Widget _buildOperationCard(BuildContext context, String docId, Map<String, dynamic> data, {required bool showArchiveButton}) {
    final String driverName = data['Driver'] ?? 'Chauffeur';
    final String? profileImageUrl = data['image_driver'] as String?;
    final String driverTractorCode = data['Tracteur'] ?? 'N/A';
    final String? idLigne = data['ID_Ligne_Transport'] as String?;
    final String lieuChargement = data['Lieu_Chargement'] ?? '?';
    final String lieuDechargement = data['Lieu_Dechargement'] ?? '?';
    final String description = data['description'] ?? 'Pas de description.';
    final String typeTrajet = data['Type_Trajet'] as String? ?? 'Allée';
    final String Ref_Transport = data['Ref_Ligne_Transport'] as String? ?? 'Pas de référence';
    final String statutDriver = data['statut_driver'] as String? ?? '';

    // Logique pour l'archivage conditionnel
    final String statutRetour = data['statut_retour'] as String? ?? '';

    bool canArchive;
    if (typeTrajet == 'Allée_Retour') {
      // Pour un 'Allée_Retour', on archive seulement quand le retour est terminé
      canArchive = (statutRetour == 'Arrivé en restitution');
    } else {
      // Pour les 'Allée' ou 'Retour' simples, on archive dès que le déchargement est terminé
      canArchive = (statutDriver == 'Déchargement terminé');
    }

    // Logique pour l'alerte hors ligne
    final Timestamp? lastLocationUpdate = data['last_location_update'] as Timestamp?;
    bool isDriverOffline = false;
    // L'alerte se déclenche si la mission est active (commencée mais pas encore archivable)
    // et que l'application du chauffeur ne communique plus.
    final bool isMissionActive = statutDriver.isNotEmpty && !canArchive;

    if (isMissionActive) {
      if (lastLocationUpdate != null) {
        // Si la dernière localisation date de plus de 5 minutes.
        if (DateTime.now().difference(lastLocationUpdate.toDate()).inMinutes > 5) {
          isDriverOffline = true;
        }
      } else {
        // Si la mission est active mais qu'aucune localisation n'a jamais été reçue.
        isDriverOffline = true;
      }
    }

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 4.0),
      elevation: 4,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            color: const Color.fromARGB(255, 169, 5, 5),
            padding: const EdgeInsets.all(12.0),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 25,
                  backgroundColor: Colors.white,
                  backgroundImage: (profileImageUrl != null && profileImageUrl.isNotEmpty) ? NetworkImage(profileImageUrl) : null,
                  child: (profileImageUrl == null || profileImageUrl.isEmpty)
                      ? const Icon(Icons.person, size: 30, color: Colors.grey)
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        driverName,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                      Text(
                        'Matricule: $driverTractorCode',
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ],
                  ),
                ),
                if (isDriverOffline)
                  const Tooltip(
                    message: "Alerte : Le chauffeur semble hors ligne (dernière localisation > 5min).",
                    child: Icon(Icons.warning_amber_rounded, color: Colors.red),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  idLigne ?? 'ID non défini',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                    fontSize: 16,
                  ),
                  
                ),
                 Text(
                  Ref_Transport ?? 'Ref non définie',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                    fontSize: 16,
                  ),
                  
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(child: _buildLocationInfo('Chargement', lieuChargement)),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4.0),
                      child: Icon(Icons.arrow_forward, color: Colors.grey, size: 20),
                    ),
                    Expanded(child: _buildLocationInfo('Déchargement', lieuDechargement)),
                  ],
                ),
                // Affiche le statut du retour si c'est un transport de type Allée_Retour
                if (typeTrajet == 'Allée_Retour') ...[
                  const SizedBox(height: 8),
                  const Divider(),
                  const SizedBox(height: 8),
                  _buildReturnStatusInfo(statutRetour),
                ],
                const SizedBox(height: 20),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton.icon(
                          onPressed: idLigne != null
                              ? () {
                                  Navigator.of(context).push(MaterialPageRoute(
                                    builder: (context) => MapScreen(idLigneTransport: idLigne),
                                  ));
                                }
                              : null,
                          icon: const Icon(Icons.map_outlined),
                          label: const Text('Voir Trajet'),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Color.fromARGB(255, 169, 5, 5)),
                            foregroundColor: const Color.fromARGB(255, 169, 5, 5),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                        if (showArchiveButton) ...[
                          const SizedBox(width: 8),
                          ElevatedButton.icon(
                            onPressed: canArchive ? () => _showValidationDialog(docId) : null,
                            icon: const Icon(Icons.check_circle_outline),
                            label: const Text('À Valider'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.green.shade700,
                              foregroundColor: Colors.white,
                              disabledBackgroundColor:
                                  Colors.green.withOpacity(0.4),
                              disabledForegroundColor: Colors.white70,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton.icon(
                          onPressed: () => _showUpdateStatusDialog(docId, statutDriver, statutRetour, typeTrajet),
                          icon: const Icon(Icons.edit),
                          label: const Text('Statut'),
                          style: TextButton.styleFrom(foregroundColor: Colors.orange.shade800),
                        ),
                        const SizedBox(width: 8),
                        TextButton.icon(
                          onPressed: () {
                            Navigator.of(context).push(MaterialPageRoute(
                              builder: (context) => ProofViewerScreen(
                                operationDocId: docId,
                                idLigneTransport: idLigne,
                              ),
                            ));
                          },
                          icon: const Icon(Icons.attach_file),
                          label: const Text('Docs'),
                          style: TextButton.styleFrom(foregroundColor: Colors.blue.shade700),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLocationInfo(String label, String location) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(color: Colors.grey.shade600, fontSize: 12, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(
          location,
          style: const TextStyle(color: Colors.black87, fontSize: 14),
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  /// Construit un widget pour afficher le statut du trajet retour.
  Widget _buildReturnStatusInfo(String status) {
    IconData icon;
    Color color;
    String text = status.isNotEmpty ? status : "En attente du retour";

    switch (status) {
      case 'En retour':
        icon = Icons.undo;
        color = Colors.orange.shade700;
        break;
      case 'Arrivé en restitution':
        icon = Icons.local_parking;
        color = Colors.teal;
        break;
      default:
        icon = Icons.hourglass_empty;
        color = Colors.grey.shade600;
    }

    return Row(
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 8),
        Text(
          "Statut Retour:",
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.grey.shade800),
        ),
        const SizedBox(width: 4),
        Text(text, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 14)),
      ],
    );
  }
}