# MGU Dashboard — Guide de démarrage rapide

Data field Connect IQ **non officiel** pour vélos électriques (moteur Pinion MGU) : jauge de puissance en arc, bande Moteur / Cadence / Assistance, bande Batterie / Autonomie, nom du vélo en pied d'écran. Connexion automatique.

> Remarque : ce DF utilise le protocole Sigma pour se connecter à votre eBike. Pour l'activer, l'eBike doit avoir été raccordé au moins une fois au FIT Maintenance Tool dans un magasin spécialisé ou à l'application FIT E-Bike Control.

## Installation

- **Téléphone (recommandé)** : Garmin Connect ▸ **Connect IQ Store** ▸ **MGU Dashboard** ▸ **Installer** ▸ choisir la montre.
- **Ordinateur** : connect.garmin.com ▸ Connect IQ Store ▸ Installer.

## Ajouter à une activité

- **Sur la montre** : activité ▸ bouton central ▸ **Écrans de données** ▸ **Ajouter** ▸ **Connect IQ** ▸ MGU Dashboard.
- **Téléphone** : Garmin Connect ▸ **Plus** ▸ activité ▸ **Écrans de données** ▸ **Ajouter** ▸ Connect IQ ▸ MGU Dashboard.

## Réglages

Activité ▸ **Réglages de l'activité** ▸ **Champs Connect IQ** ▸ **MGU Dashboard**.

- **Mode démo** : données simulées, sans vélo.
- **Pont ANT+** : réémet les données du vélo (puissance, cadence) en signal ANT+ pour que l'appareil les enregistre dans ses champs standards. **Désactivé par défaut** ; activez-le pour obtenir ces champs dans vos sorties.
- **Libellés** : nom de chaque métrique (activé par défaut).
- **Métriques** : Moteur, Cadence, Assistance, Batterie, Autonomie — afficher ou masquer. La jauge reste toujours visible.
- **FTP** : **Auto** par défaut, le FTP de votre profil Garmin (sinon 200 W). L'échelle de la jauge vaut **2× le FTP** ; sinon une valeur manuelle de 60 à 400 W.

## Enregistrement

Continu (puissance, cadence, assistance, batterie, autonomie) + résumé et par tour, dans Garmin Connect.

## Le pont BLE vers ANT+ (deux appareils requis)

Le pont ANT+ réémet les données lues sur le vélo Pinion MGU à la fois comme un capteur LEV (Light Electric Vehicle) standard et comme un capteur de puissance. Un écosystème comme Garmin Connect peut ainsi calculer votre FTP et d'autres indicateurs de performance.

1. **Deux appareils** : un appareil Garmin figurant sur la liste de compatibilité MGU Dashboard, et un second appareil (montre ou compteur, toute marque) capable de se connecter à un capteur de puissance ANT+ standard.

2. **Installez MGU Dashboard sur un seul des deux.** Installés sur 2 appareils Garmin en parallèle, chacun tentera d'accéder à votre vélo Pinion MGU et créera des conflits.

3. **Configurez le champ de données et démarrez-le** : ajoutez-le aux écrans d'une activité, activez le **Pont ANT+** (désactivé par défaut) dans **Réglages ▸ Champs Connect IQ ▸ MGU Dashboard**, puis démarrez l'activité.

4. **Sur le second appareil, connectez les deux capteurs** réémis par le premier : un capteur de **puissance** e-bike (type « bike power ») et un capteur **LEV** (type « light electric vehicle »).

5. **Sur le second appareil, démarrez une activité et configurez les champs natifs Garmin** que vous souhaitez voir (puissance, cadence, batterie…) : ces deux « capteurs » les alimentent.

## Dépannage

- « Recherche… » en continu : rapprochez-vous, moteur allumé.
- « En attente… » : relancez l'activité ou redémarrez le moteur.
- Pas d'appairage : vélo déjà appairé, ou oubliez-le dans le Bluetooth.
- Données qui sautent, connexions instables : un second appareil a MGU Dashboard ? Le vélo ne gère pas deux connexions Bluetooth à la fois — retirez le champ du second appareil (voir « Le pont BLE vers ANT+ »).
- Aiguille toujours au maximum : FTP « Auto » trop bas, choisissez une valeur.
- Sans vélo ou écran blanc au simulateur : activer le **Mode démo**, puis à désactiver.
