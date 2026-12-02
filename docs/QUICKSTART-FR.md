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

## Utiliser deux appareils (avec le pont ANT+)

Le pont ANT+ permet à un premier appareil connecté au MGU de réémettre les données comme capteurs sans fil vers un second appareil (par ex. un compteur), qui les enregistre dans ses champs natifs.

1. **Deux appareils pris en charge** : les deux doivent être des appareils Garmin figurant dans la liste des appareils compatibles avec MGU Dashboard.
2. **Installez MGU Dashboard sur un seul des deux.** Observé : installés sur les deux, les appareils tentent de se connecter au vélo en Bluetooth en même temps et la communication devient instable. Laissez un seul appareil connecté au vélo ; c'est le pont ANT+ qui transmet au second.
3. **Configurez le champ de données et démarrez-le** : ajoutez-le aux écrans d'une activité, activez le **Pont ANT+** (désactivé par défaut) dans **Réglages ▸ Champs Connect IQ ▸ MGU Dashboard**, puis démarrez l'activité.
4. **Sur le second appareil, connectez les deux capteurs** que le premier réémet : un capteur de **puissance** (type « bike power ») et un capteur **LEV** (type « light electric vehicle »).
   - À savoir : les capteurs de puissance ne sont pas pris en charge par certains appareils Garmin d'entrée de gamme (ex. Edge Explore en profil vélo électrique : l'appairage du capteur de puissance est refusé). Dans ce cas seul le capteur LEV peut être connecté : batterie et autonomie sont enregistrées, pas la puissance ni la cadence.
5. **Sur le second appareil, démarrez une activité et configurez les champs natifs Garmin** que vous souhaitez afficher (puissance, cadence, batterie…) : ce sont ces deux « capteurs » qui les alimentent.

## Dépannage

- « Recherche… » en continu : rapprochez-vous, moteur allumé.
- « En attente… » : relancez l'activité ou redémarrez le moteur.
- Pas d'appairage : vélo déjà appairé, ou oubliez-le dans le Bluetooth.
- Données qui sautent, connexions instables : un second appareil a MGU Dashboard ? Le vélo ne gère pas deux connexions Bluetooth à la fois — retirez le champ du second appareil (voir « Utiliser deux appareils »).
- Aiguille toujours au maximum : FTP « Auto » trop bas, choisissez une valeur.
- Sans vélo ou écran blanc au simulateur : **Mode démo**, puis à désactiver.