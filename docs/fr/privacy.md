# Politique de confidentialité de Trajectoire

[Premiers pas](index.md) · [Assistance](support.md) · [English](../privacy.md)

**Mise à jour le 18 décembre 2026** · Chatelain Fabrice

Cette politique couvre Trajectoire sur iPhone et iPad, son widget et son app pour Apple Watch.

**Trajectoire analyse l’historique du véhicule sur ton appareil.** L’app n’envoie pas tes relevés au développeur. Tu peux importer un ZIP depuis Fichiers sans créer de compte ni te connecter. L’app ne contient ni publicité, ni outil de suivi, ni module tiers de mesure d’audience.

## Données traitées et finalités

- **Relevés du véhicule.** L’app lit dans tes exports XPENG les dates et heures, le kilométrage, la vitesse, le rapport engagé, les commandes de conduite, les mesures de batterie, l’autonomie estimée, la puissance de recharge et la pression des pneus. Lorsque ces données sont disponibles, elle lit aussi les mesures de direction et d’accélération ainsi que le régime, le couple et la température des moteurs. Elle s’en sert pour reconstituer les trajets et les recharges et calculer tes statistiques.
- **Identification et imports.** À l’import, l’app lit le numéro de châssis (VIN). Elle utilise une empreinte SHA-256 comme identifiant du véhicule. Elle conserve également les quatre derniers caractères du VIN pour les afficher dans Mon garage. Un même VIN produit la même empreinte, ce qui permet de rapprocher les relevés de plusieurs exports. Le journal conserve aussi les empreintes des fichiers, les dates, les périodes et le nombre de relevés pour repérer les doublons.
- **Données que tu saisis.** Le nom et le modèle du véhicule, les tarifs, le type de lieu de recharge (domicile ou travail, par exemple), les montants facturés, le contrat de leasing, les dépenses, les notes, la capacité de la batterie et les échéances d’entretien en date ou en kilomètres servent à personnaliser les bilans et les rappels. L’app mémorise aussi tes graphiques favoris, la disposition des fiches et tes préférences sur l’appareil.

## Stockage et protection

Trajectoire enregistre le garage et l’historique des véhicules dans l’espace protégé de l’app. Elle utilise la protection des fichiers d’iOS et demande au système d’exclure leur dossier des sauvegardes. Conserve une sauvegarde distincte pour pouvoir restaurer un véhicule.

Les préférences de l’appareil, la disposition des écrans et les identifiants des rappels sont enregistrés séparément et peuvent figurer dans les sauvegardes de l’appareil. Le résumé du widget dispose aussi de son propre espace de stockage.

L’option **Verrouillage de l’app** utilise Face ID, Touch ID ou le code de l’appareil. Le système vérifie ton identité. Trajectoire reçoit le résultat et n’a pas accès à tes données biométriques. Le verrouillage ne couvre ni les exports, ni les résumés du widget et de la montre, ni les aperçus des notifications.

## Services et autorisations facultatifs

### Portail XPENG

**Ouvrir le portail XPENG** ouvre le site de XPENG en dehors de Trajectoire, dans Safari ou ton navigateur par défaut. Le navigateur gère ta session et les cookies. XPENG et ses prestataires peuvent traiter tes identifiants, des informations réseau, des cookies et tes demandes d’export selon la [politique de confidentialité de XPENG](https://www.xpeng.com/policy). Trajectoire n’a accès ni à ton mot de passe ni à ta session.

Enregistre ton ZIP dans Fichiers et sélectionne-le dans Trajectoire. Après un import réussi, l’app ne supprime les originaux sélectionnés que si tu choisis **Supprimer de Fichiers**. Ton fournisseur de stockage peut répercuter cette suppression sur tes autres appareils. Ton historique reste dans l’app. En cas d’échec, vérifie les fichiers indiqués dans Fichiers. Au démarrage, Trajectoire continue de nettoyer les téléchargements temporaires privés laissés par les anciennes versions.

### Fichiers, sauvegardes et synchronisation

Tu choisis les fichiers à importer et la destination des exports. Une sauvegarde contient les relevés du véhicule, les empreintes, les quatre derniers caractères du VIN si disponibles, le journal des imports, les réglages, les factures, le carnet et les graphiques favoris.

Le CSV contient des statistiques quotidiennes. Les noms de fichiers proposés pour les CSV et les sauvegardes manuelles peuvent inclure les huit premiers caractères hexadécimaux de l’empreinte du VIN. Les PDF affichent le nom du véhicule ou, par défaut, le modèle ou la mention XPENG avec l’empreinte abrégée si elle est disponible. Ils peuvent aussi afficher des dépenses et des estimations de leasing. **Trajectoire ne chiffre pas ces exports.** Conserve-les dans un emplacement privé.

Si tu actives la synchronisation, l’app mémorise une référence au dossier choisi sur ton appareil pour pouvoir y accéder à nouveau. Elle peut y enregistrer automatiquement des sauvegardes non chiffrées du véhicule, fusionner les relevés et compléter un VIN masqué manquant à partir des autres copies. Le nom de chaque sauvegarde automatique contient un horodatage et un identifiant aléatoire propre à la connexion au dossier.

Si ton garage est vide, l’app peut aussi restaurer les réglages et les notes du véhicule à partir d’une sauvegarde du dossier. Si tu choisis un dossier en ligne, son fournisseur gère le stockage et le transfert. Pour iCloud Drive, consulte la [politique de confidentialité d’Apple](https://www.apple.com/legal/privacy/en-ww/). Toute personne ayant accès au dossier pourrait lire son contenu.

### Widget, Apple Watch et notifications

Le partage avec le widget et l’Apple Watch est désactivé par défaut. Tu peux activer chaque option séparément dans **Réglages**. Les deux résumés incluent l’unité de distance. Les deux affichent un résumé du véhicule actif, qui peut changer quand tu sélectionnes un autre véhicule.

- **Widget.** L’app écrit dans un dossier partagé sur l’appareil la date du dernier relevé, la distance et la consommation du mois, les distances quotidiennes récentes et le solde du leasing lorsqu’il est disponible.
- **Apple Watch.** L’app envoie à ta montre jumelée la date du dernier relevé, la distance du mois et le solde du leasing lorsqu’il est disponible.
- **Rappels locaux.** Si tu actives les rappels et autorises les notifications, l’app peut programmer sur ton appareil des rappels d’import, d’entretien et de leasing pour chaque véhicule disposant d’un rapport. Ils peuvent apparaître sur l’écran verrouillé.

## Conservation, suppression et choix

Trajectoire conserve l’historique du véhicule sur ton appareil jusqu’à ce que tu l’effaces, le remplaces ou retires le véhicule. Tu peux effacer l’historique dans **Mes données** ou retirer le véhicule dans **Mon garage**.

- **Effacer l’historique** supprime les relevés, le journal des imports et les factures de recharge. Cette action déconnecte le dossier de synchronisation. L’empreinte du VIN, ses quatre derniers caractères, le profil du véhicule, les tarifs, le contrat, le carnet et les favoris restent enregistrés.
- **Retirer ce véhicule** retire le véhicule avec l’empreinte et les quatre derniers caractères de son VIN depuis Mon garage. L’app tente de supprimer les anciens fichiers locaux. Si la suppression échoue, un fichier peut rester sur l’appareil. Trajectoire affiche un avertissement dans **Mes données**, où tu peux réessayer de le supprimer. L’app réessaie aussi au démarrage. Les autres véhicules, les copies externes et ton compte XPENG restent intacts.
- **Déconnecter le dossier** arrête les prochaines synchronisations de ce véhicule. Restaurer une sauvegarde déconnecte également son dossier. Chaque connexion conserve normalement ses trois dernières copies automatiques. Les anciennes copies modifiées, les exports manuels et les copies d’autres connexions peuvent subsister. Supprime les fichiers externes séparément sur tes appareils et chez ton fournisseur de stockage. Reconnecter un dossier peut réintroduire des relevés.
- **Désactive le partage ou les rappels** pour arrêter les mises à jour. Le widget ou la montre peut conserver le dernier résumé jusqu’à l’actualisation ou la reconnexion. Les notifications déjà reçues peuvent rester visibles. Tu peux aussi retirer l’autorisation de notification dans les réglages du système.

## Assistance et questions de confidentialité

Chatelain Fabrice assure l’assistance via les [Issues GitHub](https://github.com/ZeFabcha/trajectoire/issues). Le développeur peut lire les informations que tu y publies. GitHub héberge ces échanges et traite l’activité sur ses services selon sa [déclaration de confidentialité](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).

**Considère les échanges comme publics.** Ne publie aucune donnée personnelle, aucun identifiant, numéro de châssis, export, fichier de sauvegarde ou facture. Pour une question générale de confidentialité, décris la fonctionnalité concernée. Le développeur ne peut ni consulter ni effacer à distance ton historique local. Pour les données détenues par XPENG, GitHub ou un fournisseur de stockage, utilise les réglages de confidentialité du service ou contacte son fournisseur.
