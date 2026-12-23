# Creer-Utilisateurs.ps1
# Crée des utilisateurs Active Directory à partir d'un fichier CSV.
# À lancer dans PowerShell en administrateur, sur un contrôleur de domaine.

param(
    [string]$CheminCsv = "$PSScriptRoot\utilisateurs.csv",      # Fichier CSV à lire (par défaut, à côté du script)
    [string]$CheminJournal = "$PSScriptRoot\journal.txt",       # Fichier où le script note ce qu'il fait
    [string]$OuRacine = "Employes"                              # OU principale qui contiendra les départements
)

Import-Module ActiveDirectory                                   # Charge les commandes Active Directory
$Domaine = Get-ADDomain                                         # Lit les informations du domaine actuel
$PSDefaultParameterValues = @{ '*-AD*:Server' = $Domaine.PDCEmulator }  # Envoie toutes les commandes AD au même DC (évite les délais de réplication)

function Ecrire-Journal {
    param([string]$Message)                                     # Texte à noter
    $Ligne = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Message"  # Ajoute la date et l'heure devant le texte
    Add-Content -Path $CheminJournal -Value $Ligne -Encoding UTF8   # Écrit la ligne à la fin du journal
    Write-Host $Ligne                                           # Affiche aussi la ligne à l'écran
}

function Creer-OU {
    param([string]$Nom, [string]$Parent)                        # Nom de l'OU et chemin où la créer
    $Existe = Get-ADOrganizationalUnit -Filter "Name -eq '$Nom'" -SearchBase $Parent -SearchScope OneLevel  # Cherche l'OU juste sous le parent
    if (-not $Existe) {                                         # Si l'OU n'existe pas encore
        New-ADOrganizationalUnit -Name $Nom -Path $Parent -ErrorAction Stop  # Crée l'OU
        Ecrire-Journal "OU créée : $Nom"                        # Note la création
    }
}

function Creer-Identifiant {
    param([string]$Prenom, [string]$Nom)                        # Prénom et nom de la personne
    $Texte = ($Prenom.Substring(0, 1) + $Nom).ToLower()         # Première lettre du prénom + nom, en minuscules
    $Texte = $Texte.Normalize('FormD') -replace '\p{Mn}', ''    # Enlève les accents (é devient e)
    $Texte = $Texte -replace '[^a-z0-9]', ''                    # Enlève les espaces, tirets et apostrophes
    return $Texte.Substring(0, [Math]::Min(20, $Texte.Length))  # Coupe à 20 caractères, la limite de SamAccountName
}

if (-not (Test-Path $CheminCsv)) {                              # Vérifie que le fichier CSV existe
    Write-Host "Fichier introuvable : $CheminCsv"               # Affiche l'erreur
    exit 1                                                      # Arrête le script
}

$Personnes = Import-Csv -Path $CheminCsv -Encoding UTF8         # Lit le CSV : une ligne = une personne
$MotDePasse = Read-Host "Mot de passe temporaire" -AsSecureString  # Demande le mot de passe sans l'afficher ni l'écrire dans le script

Ecrire-Journal "Début : $(@($Personnes).Count) personne(s) dans le CSV"  # Note le début du traitement
Creer-OU -Nom $OuRacine -Parent $Domaine.DistinguishedName      # Crée l'OU principale à la racine du domaine
$CheminRacine = "OU=$OuRacine,$($Domaine.DistinguishedName)"    # Construit le chemin LDAP de l'OU principale

foreach ($Personne in $Personnes) {                             # Traite chaque personne, une à la fois
    try {
        $Departement = $Personne.Departement                    # Département lu dans le CSV
        $CheminOU = "OU=$Departement,$CheminRacine"             # Chemin LDAP de l'OU du département
        $Groupe = "GG_$Departement"                             # Nom du groupe global du département
        $Identifiant = Creer-Identifiant $Personne.Prenom $Personne.Nom  # Identifiant de connexion

        Creer-OU -Nom $Departement -Parent $CheminRacine        # Crée l'OU du département si elle manque

        $GroupeAD = Get-ADGroup -Filter "Name -eq '$Groupe'"    # Cherche le groupe dans tout le domaine
        if (-not $GroupeAD) {                                   # Si le groupe n'existe pas encore
            New-ADGroup -Name $Groupe -GroupScope Global -GroupCategory Security -Path $CheminOU -ErrorAction Stop  # Crée un groupe de sécurité global
            Ecrire-Journal "Groupe créé : $Groupe"              # Note la création
        }
        elseif ($GroupeAD.DistinguishedName -ne "CN=$Groupe,$CheminOU") {  # Si le groupe existe, mais dans une autre OU
            Ecrire-Journal "ATTENTION : $Groupe existe déjà ailleurs, vérifier ses accès : $($GroupeAD.DistinguishedName)"  # Avertit l'administrateur
        }

        if (Get-ADUser -Filter "SamAccountName -eq '$Identifiant'") {  # Si l'identifiant est déjà pris
            Ecrire-Journal "IGNORÉ : $Identifiant existe déjà"  # Note que la personne est sautée
            continue                                            # Passe à la personne suivante
        }

        $Parametres = @{                                        # Regroupe les paramètres du compte
            Name                  = "$($Personne.Prenom) $($Personne.Nom)"      # Nom de l'objet dans AD
            DisplayName           = "$($Personne.Prenom) $($Personne.Nom)"      # Nom affiché
            GivenName             = $Personne.Prenom                            # Prénom
            Surname               = $Personne.Nom                               # Nom de famille
            SamAccountName        = $Identifiant                                # Connexion du type BRICE\mtremblay
            UserPrincipalName     = "$Identifiant@$($Domaine.DNSRoot)"          # Connexion du type mtremblay@brice.ca
            Title                 = $Personne.Titre                             # Titre du poste
            Department            = $Departement                                # Département
            Path                  = $CheminOU                                   # OU où placer le compte
            AccountPassword       = $MotDePasse                                 # Mot de passe temporaire
            ChangePasswordAtLogon = $true                                       # Oblige à le changer à la première connexion
            Enabled               = $true                                       # Active le compte
            ErrorAction           = 'Stop'                                      # Envoie toute erreur vers le bloc catch
        }
        New-ADUser @Parametres                                  # Crée le compte avec tous ces paramètres
        Add-ADGroupMember -Identity $Groupe -Members $Identifiant -ErrorAction Stop  # Ajoute le compte au groupe
        Ecrire-Journal "CRÉÉ : $Identifiant dans $Departement, membre de $Groupe"    # Note la réussite
    }
    catch {                                                     # Si une étape échoue pour cette personne
        Ecrire-Journal "ERREUR : $($Personne.Prenom) $($Personne.Nom) - $($_.Exception.Message)"  # Note l'erreur et continue avec la suivante
    }
}

Ecrire-Journal "Fin du traitement"                              # Note la fin
