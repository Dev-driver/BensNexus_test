import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:bensnexus/MailAlert.dart';
import 'package:bensnexus/available_missions_admin_screen.dart';
import 'package:bensnexus/commun/authentification/screen/auth_screen.dart';
import 'package:bensnexus/client/all_operations_screen.dart';
import 'package:bensnexus/incidents_screen.dart';
import 'package:bensnexus/history_screen.dart';
import 'package:bensnexus/core/constants/app_colors.dart';
import 'package:bensnexus/core/constants/status_info.dart';
import 'package:bensnexus/widgets/admin_operation_card.dart';

class HomeScreenAdmin extends StatefulWidget {
  const HomeScreenAdmin({super.key});

  @override
  State<HomeScreenAdmin> createState() => _HomeScreenAdminState();
}

class _HomeScreenAdminState extends State<HomeScreenAdmin> with SingleTickerProviderStateMixin {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Stream<QuerySnapshot>? _ongoingOperationsStream;
  Stream<QuerySnapshot>? _archivableOperationsStream;
  late final Stream<Map<String, String>> _unreadIncidentStream;

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  Timer? _debounce;

  late final AnimationController _incidentAnimationController;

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

    _unreadIncidentStream = _firestore
        .collection('incidents_ops')
        .where('is_viewed', isEqualTo: false)
        .snapshots()
        .map((snapshot) {
          final result = <String, String>{};
          for (final doc in snapshot.docs) {
            final opsId = doc.data()['ID_Ops'] as String? ?? '';
            if (opsId.isNotEmpty) result[opsId] = doc.id;
          }
          return result;
        });

    _searchController.addListener(_onSearchChanged);

    _incidentAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _incidentAnimationController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _searchQuery = _searchController.text);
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
      final isReturnStatus = kReturnStatuses.any((s) => s.label == newStatus);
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
    final allStatuses = [...kDriverStatuses.map((s) => s.label)];
    if (typeTrajet == 'Allée_Retour') {
      allStatuses.addAll(kReturnStatuses.map((s) => s.label));
    }

    return showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Modifier le statut du chauffeur'),
          content: DropdownButtonFormField<String>(
            initialValue: selectedStatus,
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

  Future<void> _addActualityUpdate(String operationDocId, String actuality) async {
    try {
      // Met à jour directement le document de l'opération avec le nouveau champ 'actualite'
      await _firestore.collection('ops_ligne_transport').doc(operationDocId).update({
        'actualite': actuality,
        'timestamp_actualite': FieldValue.serverTimestamp(),
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text("Actualité de l'opération mise à jour : '$actuality'.")),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Erreur lors de l'enregistrement de l'actualité : $e")),
        );
      }
    }
  }

  Future<void> _removeActualityUpdate(String operationDocId) async {
    try {
      // Supprime les champs 'actualite' et 'timestamp_actualite' du document
      await _firestore.collection('ops_ligne_transport').doc(operationDocId).update({
        'actualite': FieldValue.delete(),
        'timestamp_actualite': FieldValue.delete(),
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("L'actualité de l'opération a été effacée.")),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Erreur lors de la suppression de l'actualité : $e")),
        );
      }
    }
  }

  void _showActualityDialog(String operationDocId) {
    final actualityController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text("Quelle est l'actualité ?"),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.build_circle_outlined, color: Colors.orange),
                title: const Text('En panne'),
                onTap: () {
                  Navigator.of(context).pop();
                  _addActualityUpdate(operationDocId, 'En panne');
                },
              ),
              ListTile(
                leading: const Icon(Icons.hotel_outlined, color: Colors.blue),
                title: const Text('En repos'),
                onTap: () {
                  Navigator.of(context).pop();
                  _addActualityUpdate(operationDocId, 'En repos');
                },
              ),
              const Divider(),
              TextField(
                controller: actualityController,
                decoration: const InputDecoration(
                  labelText: 'Autre actualité',
                  hintText: 'Saisir une actualité personnalisée...',
                ),
                autofocus: true,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                _removeActualityUpdate(operationDocId);
              },
              child: const Text("Effacer", style: TextStyle(color: Colors.red)),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Annuler'),
            ),
            ElevatedButton(
              onPressed: () {
                if (actualityController.text.trim().isNotEmpty) {
                  Navigator.of(context).pop();
                  _addActualityUpdate(operationDocId, actualityController.text.trim());
                }
              },
              child: const Text('Valider'),
            ),
          ],
        );
      },
    ).whenComplete(actualityController.dispose);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade200,
      appBar: AppBar(
        title: const Text('Tableau de Bord Admin'),
        backgroundColor: AppColors.primary,
        actions: [
          IconButton(
            icon: const Icon(Icons.crisis_alert),
            tooltip: 'Voir tous les incidents',
            onPressed: () {
              Navigator.of(context).push(MaterialPageRoute(
                builder: (context) => const IncidentsScreen(),
              ));
            },
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async {
              final navigator = Navigator.of(context);
              await _auth.signOut();
              if (!mounted) return;
              navigator.pushAndRemoveUntil(
                MaterialPageRoute(builder: (context) => const AuthScreen()),
                (route) => false,
              );
            },
          ),
        ],
      ),
      body: StreamBuilder<Map<String, String>>(
        stream: _unreadIncidentStream,
        builder: (context, incidentSnapshot) {
          final unreadIncidents = incidentSnapshot.data ?? {};
          return ListView(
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
                    label: const Text('Ops en cours'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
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
                        builder: (context) => const AvailableMissionsAdminScreen(),
                      ));
                    },
                    icon: const Icon(Icons.assignment_turned_in_outlined),
                    label: const Text('Ops dispo'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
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
                      backgroundColor: AppColors.primary,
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
          _buildOperationsList(_archivableOperationsStream,
              showArchiveButton: true, unreadIncidents: unreadIncidents),
          const SizedBox(height: 16),
          const Divider(thickness: 1),
          const SizedBox(height: 16),
          _buildSectionTitle(context, 'Opérations en cours'),
          _buildOperationsList(_ongoingOperationsStream,
              showArchiveButton: false, unreadIncidents: unreadIncidents),
        ],
          );
        },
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

  Widget _buildOperationsList(Stream<QuerySnapshot>? stream, {required bool showArchiveButton, required Map<String, String> unreadIncidents}) {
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
            final String statutDriver = data['statut_driver'] as String? ?? '';
            final String statutRetour = data['statut_retour'] as String? ?? '';
            final String typeTrajet = data['Type_Trajet'] as String? ?? 'Allée';
            final String? idOps = data['ID_Ops'] as String?;
            final String? incidentDocId = idOps != null ? unreadIncidents[idOps] : null;
            return AdminOperationCard(
              docId: doc.id,
              data: data,
              showArchiveButton: showArchiveButton,
              unreadIncidents: unreadIncidents,
              incidentAnimationController: _incidentAnimationController,
              onShowValidation: () => _showValidationDialog(doc.id),
              onUpdateStatus: () => _showUpdateStatusDialog(doc.id, statutDriver, statutRetour, typeTrajet),
              onShowActuality: () => _showActualityDialog(doc.id),
              onMarkIncidentViewed: () {
                if (incidentDocId != null) {
                  _firestore.collection('incidents_ops').doc(incidentDocId).update({'is_viewed': true});
                }
              },
            );
          }).toList(),
        );
      },
    );
  }

}