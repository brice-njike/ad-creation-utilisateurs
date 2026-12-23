# ad-creation-utilisateurs

Script PowerShell qui crée des utilisateurs Active Directory à partir d'un fichier CSV. Il crée aussi les unités d'organisation (OU) et les groupes qui manquent, et note chaque action dans un journal.

Projet personnel, testé sur un domaine de laboratoire (`brice.ca`, niveau fonctionnel Windows Server 2016).

## Ce que fait le script

Pour chaque ligne du CSV :

1. Il crée l'OU du département sous `Employes`, si elle n'existe pas.
2. Il crée le groupe global `GG_<Département>`, s'il n'existe pas.
3. Il construit l'identifiant : première lettre du prénom + nom, sans accents ni tirets, 20 caractères au maximum. Sophie Lavoie-Roy devient `slavoieroy`.
4. Il crée le compte et l'ajoute au groupe. L'utilisateur doit changer son mot de passe à la première connexion.

## Utilisation

Il faut un contrôleur de domaine (ou un poste avec le module ActiveDirectory) et un compte qui a le droit de créer des objets dans le domaine.

```powershell
.\Creer-Utilisateurs.ps1
```

Avec un autre fichier CSV ou une autre OU principale :

```powershell
.\Creer-Utilisateurs.ps1 -CheminCsv C:\rh\nouveaux.csv -OuRacine Personnel
```

Le script demande le mot de passe temporaire au lancement. Ce mot de passe n'est écrit ni dans le code ni dans le journal.

## Format du CSV

Les personnes du fichier d'exemple sont inventées.

```csv
Prenom,Nom,Departement,Titre
Mélanie,Tremblay,Comptabilite,Commis comptable
Karim,Benali,Comptabilite,Analyste financier
```

## Tests

**Premier lancement :** six comptes créés.

![Six comptes créés](test-creation.png)

**Deuxième lancement, avec la version corrigée :** les comptes existants sont ignorés, donc aucun doublon.

![Comptes ignorés et avertissement sur GG_Informatique](test-avertissement.png)

## Problème trouvé pendant les tests

Au premier essai, `GG_Informatique` existait déjà dans une autre OU et avait déjà deux membres. Le script y a ajouté les nouveaux comptes sans rien signaler. Ils recevaient donc les accès de ce groupe sans que personne ne le sache.

Le script compare maintenant l'emplacement du groupe avec l'OU prévue et écrit une ligne `ATTENTION` dans le journal si les deux sont différents.

## Limites

- Deux personnes avec le même identifiant (Marie Tremblay et Mélanie Tremblay) : la deuxième est ignorée et notée dans le journal. Il faut créer son compte à la main.
- Après une ligne `ATTENTION`, le compte est quand même ajouté au groupe. L'administrateur doit vérifier les accès.
- Tous les comptes d'un même lancement reçoivent le même mot de passe temporaire.
