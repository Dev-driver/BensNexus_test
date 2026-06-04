# BensNexus

Application Flutter de suivi logistique en temps réel pour **Bens Groupe**.  
Elle permet aux chauffeurs de gérer leurs missions et aux administrateurs de piloter l'ensemble des opérations depuis un tableau de bord dédié.

---

## Fonctionnalités principales

| Rôle | Fonctionnalités |
|---|---|
| **Chauffeur** | Réception et prise en charge des missions, mise à jour du statut (En route, Livraison, Retour…), suivi GPS en continu, enregistrement de preuves photos/audio, incidents |
| **Administrateur** | Tableau de bord opérationnel, carte temps réel (positions chauffeurs), historique complet, gestion des clients et des opérations |

---

## Stack technique

- **Flutter** ≥ 3.7 / Dart ≥ 3.7
- **Firebase** : Auth (OTP SMS), Firestore, Storage, App Check
- **Google Maps Flutter** ^2.12
- **Geolocator** ^12 — GPS en batches de 500 points
- **Record / Audioplayers** — notes vocales
- **Connectivity Plus** ^6 — gestion hors-ligne

---

## Prérequis

- Flutter SDK ≥ 3.7 (`flutter --version`)
- Compte Firebase avec un projet configuré
- Clé API Google Maps (Android + iOS)
- Java 11+ pour le build Android

---

## Installation

### 1. Cloner le dépôt

```bash
git clone <url-du-dépôt>
cd bensnexus
flutter pub get
```

### 2. Configurer Firebase

```bash
dart pub global activate flutterfire_cli
flutterfire configure
```

Cette commande génère `lib/firebase_options.dart` et place les fichiers natifs (`google-services.json`, `GoogleService-Info.plist`).

> **Ne pas committer** ces fichiers — ils contiennent des secrets de projet.

### 3. Clé Google Maps

Ajouter la clé dans `android/app/src/main/AndroidManifest.xml` :

```xml
<meta-data
    android:name="com.google.android.geo.API_KEY"
    android:value="VOTRE_CLE_GOOGLE_MAPS"/>
```

### 4. Firebase App Check

En développement, le mode `debug` est activé automatiquement (`kDebugMode`).  
En production, enregistrer l'empreinte SHA-256 de la clé de signature dans la console Firebase (Play Integrity).

---

## Build de production (Android)

### Keystore

Créer `android/keystore.properties` (non suivi par git) :

```properties
storeFile=../app/bensnexus.jks
storePassword=<mot_de_passe_store>
keyAlias=<alias>
keyPassword=<mot_de_passe_clé>
```

### Notifications (token API)

Le token d'appel à `https://bens-groupe.com/api/notification/statut` est injecté au moment du build via `--dart-define` :

```bash
flutter build apk --release \
  --dart-define=NOTIFICATION_API_TOKEN=<secret>
```

Sans cette variable, les notifications sont envoyées sans en-tête `Authorization` (dégradé silencieux).

---

## Lancer en développement

```bash
flutter run --dart-define=NOTIFICATION_API_TOKEN=<secret>
```

---

## Structure du projet

```
lib/
├── main.dart                     # Point d'entrée, init Firebase + App Check
├── home_screen.dart              # Écran principal chauffeur
├── home_screen_admin.dart        # Tableau de bord administrateur
├── map_screen.dart               # Carte temps réel
├── history_screen.dart           # Historique des opérations
├── incidents_screen.dart         # Gestion des incidents
├── MailAlert.dart                # Envoi de notifications HTTP
├── commun/
│   ├── authentification/         # Auth Gate, OTP, Onboarding
│   └── services/user_service.dart
├── client/                       # Écrans module client
├── core/constants/
│   ├── app_colors.dart           # Palette (rouge BGA #D32F2F)
│   ├── firestore_paths.dart      # Chemins Firestore centralisés
│   └── status_info.dart          # Statuts missions (labels + couleurs)
└── models/
    └── voice_note.dart
```

---

## Règles de sécurité

Les fichiers `firestore.rules` et `storage.rules` définissent :
- Lecture/écriture réservée aux utilisateurs authentifiés
- Accès admin limité au rôle `admin` en Firestore
- Upload Storage : MIME vérifiés, taille max 10 Mo

Déployer avec :

```bash
firebase deploy --only firestore:rules,storage
firebase deploy --only firestore:indexes
```

---

## Variables d'environnement / secrets

| Secret | Où | Commité ? |
|---|---|---|
| `google-services.json` | `android/app/` | Non |
| `GoogleService-Info.plist` | `ios/Runner/` | Non |
| `lib/firebase_options.dart` | généré par flutterfire | Non |
| `android/keystore.properties` | `android/` | Non |
| `android/app/*.jks` | `android/app/` | Non |
| `NOTIFICATION_API_TOKEN` | `--dart-define` au build | Non |

---

## Informations application

- **Package ID** : `com.bensgroupe.bensnexus`
- **Version** : 1.0.0+1
- **minSdk** : 24 (Android 7.0)
- **targetSdk** : 34 / compileSdk : 35
