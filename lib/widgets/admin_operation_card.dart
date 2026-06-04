import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:bensnexus/map_screen.dart';
import 'package:bensnexus/history_screen.dart';
import 'package:bensnexus/core/constants/app_colors.dart';
import 'package:bensnexus/core/constants/status_info.dart';

class AdminOperationCard extends StatelessWidget {
  const AdminOperationCard({
    super.key,
    required this.docId,
    required this.data,
    required this.showArchiveButton,
    required this.unreadIncidents,
    required this.incidentAnimationController,
    required this.onShowValidation,
    required this.onUpdateStatus,
    required this.onShowActuality,
    required this.onMarkIncidentViewed,
  });

  final String docId;
  final Map<String, dynamic> data;
  final bool showArchiveButton;
  final Map<String, String> unreadIncidents;
  final AnimationController incidentAnimationController;
  final VoidCallback onShowValidation;
  final VoidCallback onUpdateStatus;
  final VoidCallback onShowActuality;
  final VoidCallback onMarkIncidentViewed;

  @override
  Widget build(BuildContext context) {
    final String driverName = data['Driver'] ?? 'Chauffeur';
    final String? profileImageUrl = data['image_driver'] as String?;
    final String driverTractorCode = data['Tracteur'] ?? 'N/A';
    final String? idLigne = data['ID_Ligne_Transport'] as String?;
    final String lieuChargement = data['Lieu_Chargement'] ?? '?';
    final String lieuDechargement = data['Lieu_Dechargement'] ?? '?';
    final String description = data['description'] ?? 'Pas de description.';
    final String typeTrajet = data['Type_Trajet'] as String? ?? 'Allée';
    final String refTransport = data['Ref_Ligne_Transport'] as String? ?? 'Pas de référence';
    final String statutDriver = data['statut_driver'] as String? ?? '';
    final String? idOps = data['ID_Ops'] as String?;

    String currentStatusText;
    StatusInfo? currentStatusInfo;

    if (typeTrajet == 'Allée_Retour' && statutDriver == 'Déchargement terminé') {
      final String statutRetour = data['statut_retour'] as String? ?? '';
      currentStatusText = statutRetour.isNotEmpty ? statutRetour : "En attente du retour";
      currentStatusInfo = kReturnStatuses.firstWhere(
        (s) => s.label == statutRetour,
        orElse: () => const StatusInfo(label: "En attente", icon: Icons.hourglass_empty, color: Colors.grey),
      );
    } else {
      currentStatusText = statutDriver.isNotEmpty ? statutDriver : "En attente de démarrage";
      currentStatusInfo = kDriverStatuses.firstWhere(
        (s) => s.label == statutDriver,
        orElse: () => const StatusInfo(label: "En attente", icon: Icons.hourglass_empty, color: Colors.grey),
      );
    }
    final statusIcon = currentStatusInfo.icon;
    final statusColor = currentStatusInfo.color;

    final String statutRetour = data['statut_retour'] as String? ?? '';

    bool canArchive;
    if (typeTrajet == 'Allée_Retour') {
      canArchive = (statutRetour == 'Arrivé en restitution');
    } else {
      canArchive = (statutDriver == 'Déchargement terminé');
    }

    final Timestamp? lastLocationUpdate = data['last_location_update'] as Timestamp?;
    bool isDriverOffline = false;
    final bool isMissionActive = statutDriver.isNotEmpty && !canArchive;

    if (isMissionActive) {
      if (lastLocationUpdate != null) {
        if (DateTime.now().difference(lastLocationUpdate.toDate()).inMinutes > 5) {
          isDriverOffline = true;
        }
      } else {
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
            color: AppColors.primary,
            padding: const EdgeInsets.all(12.0),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 25,
                  backgroundColor: Colors.white,
                  backgroundImage: (profileImageUrl != null && profileImageUrl.isNotEmpty)
                      ? CachedNetworkImageProvider(profileImageUrl)
                      : null,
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
                if (idOps != null && unreadIncidents.containsKey(idOps))
                  AnimatedBuilder(
                    animation: incidentAnimationController,
                    builder: (context, child) => Opacity(
                      opacity: incidentAnimationController.value,
                      child: child,
                    ),
                    child: Tooltip(
                      message: "Nouvel incident signalé !",
                      child: IconButton(
                        icon: const Icon(Icons.crisis_alert, color: Colors.redAccent),
                        onPressed: onMarkIncidentViewed,
                      ),
                    ),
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
                  refTransport,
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
                const SizedBox(height: 16),
                Row(
                  children: [
                    Icon(statusIcon, color: statusColor, size: 20),
                    const SizedBox(width: 8),
                    const Text(
                      "Statut:",
                      style: TextStyle(fontWeight: FontWeight.bold, color: Colors.black87),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        currentStatusText,
                        style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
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
                            foregroundColor: AppColors.primary,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                        if (showArchiveButton) ...[
                          const SizedBox(width: 8),
                          ElevatedButton.icon(
                            onPressed: canArchive ? onShowValidation : null,
                            icon: const Icon(Icons.check_circle_outline),
                            label: const Text('À Valider'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.green.shade700,
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: Colors.green.withValues(alpha: 0.4),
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
                          onPressed: onUpdateStatus,
                          icon: const Icon(Icons.edit),
                          label: const Text('Statut'),
                          style: TextButton.styleFrom(foregroundColor: Colors.orange.shade800),
                        ),
                        const SizedBox(width: 8),
                        TextButton.icon(
                          onPressed: idLigne != null
                              ? () {
                                  Navigator.of(context).push(MaterialPageRoute(
                                    builder: (context) => HistoryScreen(
                                      idLigneTransport: idLigne,
                                      refLigneTransport: refTransport,
                                    ),
                                  ));
                                }
                              : null,
                          icon: const Icon(Icons.history_edu_outlined),
                          label: const Text('Historique'),
                          style: TextButton.styleFrom(foregroundColor: Colors.blue.shade700),
                        ),
                        const SizedBox(width: 8),
                        TextButton.icon(
                          onPressed: onShowActuality,
                          icon: const Icon(Icons.newspaper),
                          label: const Text('Actualité'),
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
}
