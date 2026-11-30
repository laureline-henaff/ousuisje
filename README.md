# ousuisje

> *Où suis-je ?* : une application Android qui répond à cette question en trois étapes.

**ousuisje** est une application Android (Java) qui récupère la position géographique de l'appareil puis la convertit en adresse postale.

## Fonctionnement

L'écran principal guide l'utilisateur en trois étapes :

1. **Choisir la source** : liste les fournisseurs de localisation actifs sur l'appareil (`gps`, `network`, `passive`…) dans une boîte de dialogue. La source choisie s'affiche à l'écran et dans la barre de titre.
2. **Obtenir la position** : interroge le `LocationManager` sur la source choisie et affiche la **latitude**, la **longitude** et l'**altitude** dès qu'une position est reçue. Un indicateur de chargement s'affiche pendant la recherche.
3. **Afficher l'adresse** : utilise le `Geocoder` d'Android pour retrouver la **rue**, le **code postal** et la **ville** à partir des coordonnées obtenues.

Chaque bouton ne s'active qu'une fois l'étape précédente terminée. Des messages (Toast) signalent les changements de position et d'état des sources.

## Stack technique

| Élément | Valeur |
|---|---|
| Langage | Java 8 |
| Build | Gradle (plugin Android) |
| SDK minimum | 21 (Android 5.0) |
| SDK cible / compilation | 32 |
| Bibliothèques | `appcompat-v7`, `constraint-layout` |
| APIs Android | `LocationManager`, `LocationListener`, `Geocoder` |

## Permissions

L'application déclare notamment :

- `ACCESS_FINE_LOCATION` et `ACCESS_COARSE_LOCATION` pour la géolocalisation ;
- `INTERNET` pour le géocodage inverse (coordonnées → adresse).

## Lancer le projet

1. Ouvrir le dossier dans **Android Studio**.
2. Laisser Gradle synchroniser les dépendances.
3. Lancer l'application sur un appareil ou un émulateur avec la localisation activée.

En ligne de commande :

```bash
./gradlew assembleDebug
```

## Structure

```
app/src/main/
├── java/laureline/example/ousuisje/MainActivity.java # toute la logique de l'appli
├── res/layout/activity_main.xml                      # interface (boutons + champs)
├── res/values/strings.xml                            # libellés
└── AndroidManifest.xml                               # permissions et activité
```
