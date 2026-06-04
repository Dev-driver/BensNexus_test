import 'package:bensnexus/core/constants/app_colors.dart';
import 'package:bensnexus/core/constants/status_info.dart';
import 'package:bensnexus/history_screen.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

class DriverMissionView extends StatelessWidget {
  const DriverMissionView({
    super.key,
    required this.data,
    required this.missions,
    required this.idLigneTransport,
    required this.refLigneTransport,
    required this.operationDocId,
    required this.buttonGlowAnimation,
    required this.onPickImage,
    required this.onShowMissions,
    required this.onShowAvailableMissions,
    required this.onUploadDocuments,
    required this.onLogout,
    required this.onSetDriverStatus,
    required this.onSetReturnStatus,
    required this.onUpdateStatusWithProof,
  });

  final Map<String, dynamic> data;
  final List<QueryDocumentSnapshot> missions;
  final String? idLigneTransport;
  final String? refLigneTransport;
  final String? operationDocId;
  final Animation<double> buttonGlowAnimation;
  final VoidCallback onPickImage;
  final VoidCallback onShowMissions;
  final VoidCallback onShowAvailableMissions;
  final VoidCallback onUploadDocuments;
  final VoidCallback onLogout;
  final void Function(String status) onSetDriverStatus;
  final void Function(String status) onSetReturnStatus;
  final void Function({
    required String newStatus,
    required String proofFieldName,
    required String statusFieldName,
  }) onUpdateStatusWithProof;

  @override
  Widget build(BuildContext context) {
    final String driverName = data['Driver'] ?? 'Chauffeur';
    final String? profileImageUrl = data['image_driver'] as String?;
    final String driverTractorCode = data['Tracteur'] ?? 'N/A';
    final String currentStatus = data['statut_driver'] ?? '';
    final String lieuChargement = data['Lieu_Chargement'] ?? '?';
    final String lieuDechargement = data['Lieu_Dechargement'] ?? '?';
    final String typeTrajet = data['Type_Trajet'] as String? ?? 'Allée';
    final String refLigneTransport = data['Ref_Ligne_Transport'] ?? 'Référence non définie';
    // ignore: non_constant_identifier_names
    final String IDLigneTransport = data['ID_Ligne_Transport'] ?? 'Id non définie';

    String displayRef = refLigneTransport.length > 10
        ? refLigneTransport.substring(0, 10)
        : refLigneTransport;
    if (idLigneTransport != null) displayRef += '_$idLigneTransport';

    final bool isDechargementTermine = currentStatus == 'Déchargement terminé';

    return Column(
      children: [
        _buildHeader(context, driverName, driverTractorCode, profileImageUrl),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12.0),
            child: Column(
              children: [
                _buildTaskCard(
                  refLigneTransport: '$displayRef - $IDLigneTransport',
                  lieuChargement: lieuChargement,
                  lieuDechargement: lieuDechargement,
                  typeTrajet: typeTrajet,
                ),
                _buildProgressLine(currentStatus),
                const SizedBox(height: 12),
                _buildStatusButtons(currentStatus),
                if (typeTrajet == 'Allée_Retour' && isDechargementTermine)
                  AnimatedSize(
                    duration: const Duration(milliseconds: 500),
                    curve: Curves.easeInOut,
                    child: _buildReturnTripUI(context, data),
                  ),
                const SizedBox(height: 24),
                _buildSecondaryActions(context),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeader(
    BuildContext context,
    String driverName,
    String driverTractorCode,
    String? imageUrl,
  ) {
    return Container(
      padding: const EdgeInsets.only(bottom: 20),
      decoration: const BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(30)),
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        driverName,
                        style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        'Matricule: $driverTractorCode',
                        style: const TextStyle(color: Colors.white70, fontSize: 14),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      if (missions.length > 1)
                        Stack(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.notifications, color: Colors.white, size: 30),
                              onPressed: onShowMissions,
                            ),
                            Positioned(
                              right: 8,
                              top: 8,
                              child: Container(
                                padding: const EdgeInsets.all(2),
                                decoration: BoxDecoration(
                                  color: Colors.blue,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                                child: Text(
                                  '${missions.length}',
                                  style: const TextStyle(color: Colors.white, fontSize: 12),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                          ],
                        ),
                      if (missions.length > 1) const SizedBox(width: 10),
                      IconButton(
                        icon: const Icon(Icons.logout, color: Colors.white),
                        onPressed: onLogout,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            GestureDetector(
              onTap: onPickImage,
              child: CircleAvatar(
                radius: 45,
                backgroundColor: Colors.white,
                child: CircleAvatar(
                  radius: 42,
                  backgroundImage: (imageUrl != null && imageUrl.isNotEmpty)
                      ? CachedNetworkImageProvider(imageUrl)
                      : null,
                  child: (imageUrl == null || imageUrl.isEmpty)
                      ? const Icon(Icons.camera_alt, size: 36, color: Colors.grey)
                      : null,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20.0),
              child: AnimatedBuilder(
                animation: buttonGlowAnimation,
                builder: (context, child) {
                  return Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.white.withValues(alpha: 0.9),
                          blurRadius: buttonGlowAnimation.value,
                          spreadRadius: buttonGlowAnimation.value / 3,
                        ),
                      ],
                    ),
                    child: child!,
                  );
                },
                child: ElevatedButton.icon(
                  onPressed: onShowAvailableMissions,
                  icon: const Icon(Icons.list_alt_outlined),
                  label: const Text('Missions Disponibles'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.primary,
                    minimumSize: const Size(double.infinity, 48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTaskCard({
    required String refLigneTransport,
    required String lieuChargement,
    required String lieuDechargement,
    required String typeTrajet,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                refLigneTransport,
                style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 16),
              ),
              const Icon(Icons.check_circle_outline, color: Colors.white, size: 24),
            ],
          ),
          const SizedBox(height: 4),
          Text(typeTrajet, style: const TextStyle(color: Colors.white70, fontSize: 13)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    const Icon(Icons.arrow_circle_up_outlined, color: Colors.white, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text("Chargement", style: TextStyle(color: Colors.white70, fontSize: 12)),
                          Text(
                            lieuChargement,
                            style: const TextStyle(color: Colors.white, fontSize: 14),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          const Text("Déchargement", style: TextStyle(color: Colors.white70, fontSize: 12)),
                          Text(
                            lieuDechargement,
                            textAlign: TextAlign.end,
                            style: const TextStyle(color: Colors.white, fontSize: 14),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Icon(Icons.arrow_circle_down_outlined, color: Colors.white, size: 22),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildProgressLine(String currentStatus) {
    final int index = kDriverStatuses.indexWhere((s) => s.label == currentStatus);
    final double progress = ((index + 1) / kDriverStatuses.length).clamp(0.0, 1.0);

    return Container(
      height: 8,
      margin: const EdgeInsets.symmetric(vertical: 16),
      child: LayoutBuilder(
        builder: (context, constraints) => ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Stack(
            children: [
              Container(color: Colors.grey.shade300),
              AnimatedContainer(
                duration: const Duration(milliseconds: 400),
                curve: Curves.easeInOut,
                width: constraints.maxWidth * progress,
                color: AppColors.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusButtons(String currentStatus) {
    final int currentIndex = kDriverStatuses.indexWhere((s) => s.label == currentStatus);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: List.generate(kDriverStatuses.length, (index) {
        final statusInfo = kDriverStatuses[index];
        final bool isDone = index <= currentIndex;
        final bool isEnabled = index == currentIndex + 1;
        VoidCallback? onPressedAction;

        if (isEnabled) {
          if (statusInfo.label == 'En Chargement') {
            onPressedAction = () => onUpdateStatusWithProof(
                  newStatus: 'En Chargement',
                  proofFieldName: 'Upload_Chargement',
                  statusFieldName: 'statut_driver',
                );
          } else if (statusInfo.label == 'Déchargement terminé') {
            onPressedAction = () => onUpdateStatusWithProof(
                  newStatus: 'Déchargement terminé',
                  proofFieldName: 'Upload_Dechargement',
                  statusFieldName: 'statut_driver',
                );
          } else {
            onPressedAction = () => onSetDriverStatus(statusInfo.label);
          }
        }

        final buttonColor = isDone || isEnabled
            ? statusInfo.color
            : statusInfo.color.withValues(alpha: 0.4);

        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4.0),
            child: ElevatedButton(
              onPressed: onPressedAction,
              style: ElevatedButton.styleFrom(
                backgroundColor: buttonColor,
                disabledBackgroundColor: buttonColor,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 4),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(statusInfo.icon, size: 30),
                  const SizedBox(height: 8),
                  Text(
                    statusInfo.label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildSecondaryActions(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: ElevatedButton.icon(
            onPressed: onUploadDocuments,
            icon: const Icon(Icons.folder_copy_outlined),
            label: const Text('Documents'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: ElevatedButton.icon(
            onPressed: (idLigneTransport != null && refLigneTransport != null)
                ? () {
                    Navigator.of(context).push(MaterialPageRoute(
                      builder: (context) => HistoryScreen(
                        idLigneTransport: idLigneTransport!,
                        refLigneTransport: refLigneTransport!,
                      ),
                    ));
                  }
                : null,
            icon: const Icon(Icons.history),
            label: const Text('Historique'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.blueGrey,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildReturnTripUI(BuildContext context, Map<String, dynamic> data) {
    final String returnStatus = data['statut_retour'] as String? ?? '';
    return Column(
      children: [
        const SizedBox(height: 20),
        const Divider(),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8.0),
          child: Text(
            "Trajet Retour",
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87),
          ),
        ),
        _buildReturnProgressLine(returnStatus),
        const SizedBox(height: 12),
        _buildReturnStatusButtons(returnStatus),
      ],
    );
  }

  Widget _buildReturnProgressLine(String currentStatus) {
    final int index = kReturnStatuses.indexWhere((s) => s.label == currentStatus);
    final double progress = ((index + 1) / kReturnStatuses.length).clamp(0.0, 1.0);

    return Container(
      height: 8,
      margin: const EdgeInsets.symmetric(vertical: 16),
      child: LayoutBuilder(
        builder: (context, constraints) => ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Stack(
            children: [
              Container(color: Colors.grey.shade300),
              AnimatedContainer(
                duration: const Duration(milliseconds: 400),
                curve: Curves.easeInOut,
                width: constraints.maxWidth * progress,
                color: Colors.deepPurple,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildReturnStatusButtons(String currentStatus) {
    final int currentIndex = kReturnStatuses.indexWhere((s) => s.label == currentStatus);
    final retourStatus = kReturnStatuses[0];
    final arriveStatus = kReturnStatuses[1];
    final bool isRetourEnabled = currentIndex < 0;
    final bool isArriveEnabled = currentIndex == 0;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8.0),
            child: ElevatedButton(
              onPressed: isRetourEnabled ? () => onSetReturnStatus(retourStatus.label) : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: retourStatus.color,
                disabledBackgroundColor: retourStatus.color.withValues(alpha: 0.5),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              child: Column(children: [
                Icon(retourStatus.icon, size: 30),
                const SizedBox(height: 8),
                const Text('En Retour'),
              ]),
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8.0),
            child: ElevatedButton(
              onPressed: isArriveEnabled
                  ? () => onUpdateStatusWithProof(
                        newStatus: arriveStatus.label,
                        proofFieldName: 'Upload_Restitution',
                        statusFieldName: 'statut_retour',
                      )
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: arriveStatus.color,
                disabledBackgroundColor: arriveStatus.color.withValues(alpha: 0.5),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              child: Column(children: [
                Icon(arriveStatus.icon, size: 30),
                const SizedBox(height: 8),
                const Text('Arrivé'),
              ]),
            ),
          ),
        ),
      ],
    );
  }
}
