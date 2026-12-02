# MGU Dashboard — Guide de démarrage rapide

Data field Connect IQ **non officiel** pour vélo électrique (moteur Pinion MGU) : jauge de puissance en arc, bande Moteur / Cadence / Assistance, bande Batterie / Autonomie, nom du vélo en pied d'écran. Connexion automatique.

> Remarque: ce DF utilise le protocole Sigma pour se connecter à votre eBike. Pour l'activer, l'eBike doit être raccordé au FIT Maintenance Tool dans un magasin spécialisé ou connecté à l'application FIT E-Bike Control au moins une fois.

## Installation

- **Téléphone (recommandé)** : Garmin Connect ▸ **Connect IQ Store** ▸ **MGU Dashboard** ▸ **Installer** ▸ choisir la montre.
- **Ordinateur** : connect.garmin.com ▸ Connect IQ Store ▸ Installer.

## Ajouter à une activité

- **Sur la montre** : activité ▸ bouton central ▸ **Écrans de données** ▸ **Ajouter** ▸ **Connect IQ** ▸ MGU Dashboard.
- **Téléphone** : Garmin Connect ▸ **Plus** ▸ activité ▸ **Écrans de données** ▸ **Ajouter** ▸ Connect IQ ▸ MGU Dashboard.

## Réglages

Activité ▸ **Réglages de l'activité** ▸ **Champs Connect IQ** ▸ **MGU Dashboard**.

- **Mode démo** : données simulées, sans vélo.
- **Pont ANT+** : réémet les données du vélo (puissance, cadence) en signal ANT+ pour que la montre les enregistre dans ses champs standards et les affiche sur ses écrans. **Désactivé par défaut** ; activez-le si vous voulez ces champs dans vos sorties.
- **Libellés** : nom de chaque métrique (activé par défaut).
- **Métriques** : Moteur, Cadence, Assistance, Batterie, Autonomie à afficher ou masquer. Jauge toujours visible.
- **FTP** : **Auto** par défaut, le FTP de votre profil Garmin (sinon 200 W). L'échelle de la jauge vaut **2× le FTP** ; sinon, valeur manuelle de 60 à 400 W.

## Enregistrement

Continu (puissance, cadence, assistance, batterie, autonomie) + résumé et par tour, dans Garmin Connect.

## Dépannage

- « Recherche… » en continu : rapprochez-vous, moteur allumé.
- « En attente… » : relancez l'activité ou redémarrez le moteur.
- Pas d'appairage : vélo déjà appairé, ou oubliez-le dans le Bluetooth.
- Aiguille toujours au maximum : FTP « Auto » trop bas, choisissez une valeur.
- Sans vélo ou écran blanc au simulateur : **Mode démo**, puis à désactiver.