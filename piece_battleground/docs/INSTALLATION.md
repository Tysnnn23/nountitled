# Installer la transformation dans ton jeu

Compte 15 minutes. Tu n'as rien à coder : tu ouvres un fichier, tu importes deux modèles, tu colles une ligne.

| Fichier | À quoi il sert |
|---|---|
| `PieceBattleground_Ile_Transformation.rbxl` | ton jeu complet, avec les nouveaux scripts déjà rangés |
| `fighter/roblox/fighter_rig.fbx` (à côté de ce dossier) | le combattant. Prends bien celui-ci, pas un ancien : il a été refait pour ce jeu |
| `assets/transformation_fx.fbx` | la fumée, les ondes et les images des effets |
| `assets/audio/fighter_sounds.ogg` | tous les sons dans un seul fichier : les 9 secondes, le bruit d'acier des rebonds, les coups |

Garde ton ancien fichier `.rbxl` de côté. Le nouveau est une copie : l'île n'a pas été modifiée.

## 1. Ouvrir le jeu

1. Ouvre Roblox Studio et connecte-toi.
2. **File > Open from File**, puis choisis `PieceBattleground_Ile_Transformation.rbxl`.

## 2. Importer les deux modèles

À faire deux fois : d'abord avec `fighter_rig.fbx`, puis avec `transformation_fx.fbx`.

1. Menu **File > Import** (ou bouton **Import 3D** selon ta version). Choisis le fichier.
2. Dans la fenêtre qui s'ouvre, vérifie :
   - **Upload to Roblox** : coché. Sinon les images disparaissent quand tu fermes Studio.
   - **Add to Workspace** : coché.
   - **Merge Meshes** : décoché.
   - Pour `fighter_rig.fbx` seulement :
     - **Rig Type** : **Custom** (ni **R15**, ni **No Rig**).
     - **Keep Zero Influence Bones** : coché.
   - **Scale Unit** : laisse **Studs**, même si la taille affichée te paraît fausse. L'étape 3 donne la bonne taille au combattant toute seule.
3. Clique sur **Import** et attends la fin.

Le modèle apparaît dans **Workspace**. Ne le déplace pas et ne le renomme pas.

## 3. Coller une ligne

1. Affiche la barre de commande : menu **Window > Script > Command Bar**, ou **Ctrl+9**.
2. Colle cette ligne et appuie sur **Entrée** :

```lua
require(game.ServerStorage.TransformationSetup)()
```

Si rien ne se passe, ta barre est en mode « plusieurs lignes » : clique sur **Run**, à droite de la barre, ou fais **Ctrl+Entrée** (**Cmd+Entrée** sur Mac).

3. Regarde la fenêtre **Output** (menu **Window**). Elle doit finir par `=== Terminé`.
   - Une ligne `ATTENTION` : ça marche, mais quelque chose peut être mieux.
   - Une ligne `ERREUR` : elle dit quoi refaire. Corrige, puis relance la même ligne. Tu peux la relancer autant de fois que tu veux.
4. Enregistre : **Ctrl+S**.

Cette ligne règle la taille, le contour et les couleurs, puis range les deux modèles dans `ReplicatedStorage > Transformation`, sous les noms `Fighter` et `FxAssets`.

## 4. Mettre le son

1. Dans Studio, ouvre **Asset Manager**, clique sur **Import** et choisis `fighter_sounds.ogg`. Tu peux aussi passer par le site create.roblox.com. Utilise le compte (ou le groupe) qui possède le jeu, sinon le son restera muet.
2. Roblox vérifie le fichier. Ça prend souvent quelques minutes.
3. Copie le numéro du son : clic droit dessus, **Copy Asset ID**.
4. Dans Studio, ouvre `ReplicatedStorage > Transformation > Config`. Cherche cette ligne et remplace le 0 par ton numéro :

```lua
FileId = 0,
```

Par exemple : `FileId = 123456789,`. Garde la virgule. Avec 0, tout marche, mais sans son.

Ne coupe pas et ne raccourcis pas le fichier : le jeu va chercher chaque bruit à un endroit précis. Pour écouter chaque bruit seul, ouvre les fichiers du dossier `assets/audio/parts` (ceux-là ne s'importent pas). Pour monter ou baisser un bruit, change `Volumes` dans `Config`, à la partie `Sound` : `Steel` est le bruit d'acier.

## 5. Tester

1. Dans la liste à côté du bouton **Play**, choisis **Test**, puis clique sur **Play** (ou touche **F5**).
2. Écris `!dummy` dans le chat : un mannequin d'entraînement apparaît devant toi (dans Studio seulement).
3. Écris `!trans` : la barre de transformation se remplit.
4. Appuie sur **G**. Ça marche aussi en cliquant avec l'outil **Transformation** de l'inventaire, avec le bouton rond sur téléphone, ou avec la flèche du haut de la croix d'une manette.

À vérifier :

- la scène dure 9 secondes et l'onde de choc part à 8 secondes ;
- le mannequin est bloqué, puis projeté à la fin ;
- la barre descend pendant que tu es transformé. Pleine, elle dure 5 minutes et demie. Chaque coup en rend un peu ;
- immobile, le combattant flotte : ses orteils touchent le sol un instant, avec un bruit d'acier, puis il remonte ;
- il avance par petits bonds, penché en avant ;
- **clic gauche** : il frappe. Quatre coups s'enchaînent si tu continues à cliquer ou si tu restes appuyé, et le dernier projette l'ennemi. Sur téléphone, touche l'écran ou le bouton avec le poing ; à la manette, **R2**. Ne garde pas l'outil **Transformation** en main : avec lui, le clic sert à arrêter la transformation ;
- une fois transformé, appuie sur **G** : un message te prévient. Appuie une deuxième fois dans les 3 secondes : la transformation s'arrête et ton avatar revient.

Pour tester à deux : dans la liste à côté du bouton **Play**, choisis **Server & Clients** avec 2 joueurs, puis lance. **End Session** arrête tout.

Dans le jeu publié, `!trans` marche seulement pour le propriétaire du jeu. Pour l'autoriser à quelqu'un d'autre, ajoute son numéro de compte dans `Config`, à la ligne `AllowedUserIds`.

## 6. Publier

1. Menu **File > Publish As** (certaines versions écrivent **Publish to Roblox As…**). Ne prends pas **Publish** tout court la première fois : il créerait un nouveau jeu au lieu de mettre le tien à jour.
2. Clique sur l'image de ton jeu, choisis son lieu de départ, puis clique sur **Overwrite** (remplacer). L'ancienne version n'est pas perdue : dans **Asset Manager**, clic droit sur le lieu, puis **View History**.
3. Rejoins ton jeu depuis le site pour vérifier. S'il tournait déjà, ferme les anciens serveurs pour que tout le monde ait la nouvelle version.

## En cas de problème

| Ce que tu vois | Ce qu'il faut faire |
|---|---|
| `TransformationSetup is not a valid member` | Tu n'as pas ouvert le bon fichier : reprends à l'étape 1. |
| Rien ne s'affiche dans l'Output après avoir collé la ligne | Elle n'a pas été lancée. Clique sur **Run** à droite de la barre, ou fais **Ctrl+Entrée**. |
| Le combattant est tout gris | Les images n'ont pas été importées. Refais l'étape 2 avec **Upload to Roblox** coché, puis l'étape 3. |
| Le combattant devient sombre la nuit ou à l'ombre | Les couleurs à plat ne sont pas réglées. Importe `transformation_fx.fbx` s'il manquait, puis relance la ligne de l'étape 3. |
| Le combattant est trop sombre ou trop clair partout | Dans `Config`, change `PaintTint` : plus grand, il est plus clair ; plus petit, il est plus foncé (essaie entre 0.2 et 0.8). |
| Un bras ou une jambe clignote quand le noir apparaît | Dans `Config`, mets `CoatSteps = 1` : le noir arrive d'un seul coup. |
| Ton avatar reste visible et la fumée est très simple | Les modèles ne sont pas installés. Refais les étapes 2 et 3. |
| `os manquants` dans l'Output | C'est un ancien `fighter_rig.fbx`, ou Studio a enlevé des os à l'import. Refais l'étape 2 avec le fichier livré ici, **Rig Type** sur **Custom** et **Keep Zero Influence Bones** coché, puis l'étape 3 : l'ancien combattant est remplacé tout seul. |
| Pas de son | Vérifie le numéro dans `Config` (ligne `FileId`), et que le son appartient au même compte que le jeu. |
| Le clic gauche ne frappe pas | Il faut être transformé, la scène de 9 secondes terminée, et ne rien tenir en main. |

## Où sont les choses

```
ReplicatedStorage
  Transformation
    Config                 tous les réglages : durées, dégâts, rayon, touches, son
    Timeline               ce qui se passe à chaque instant des 9 secondes
    GaugeMath              les calculs de la barre
    Poses                  les positions du corps : tension, garde, attente, course, saut...
    Strikes                les positions des quatre coups du clic gauche
    Rig                    applique ces positions aux os du combattant et gonfle les muscles
    AvatarPose             la pose de ton avatar pendant la première seconde
    Remotes                les trois messages entre les joueurs et le serveur
    Fighter, FxAssets      les deux modèles, rangés là par l'étape 3
ServerScriptService
  Transformation           tout ce qui compte vraiment se décide ici
    Main                   démarre le reste
    TransformationService  début, fin et annulation de la transformation, effet sur les ennemis
    GaugeService           la barre de chaque joueur : elle descend, elle remonte avec les coups
    StrikeService          les coups du clic gauche : qui est touché, les dégâts, l'enchaînement
    CombatState            bloquer, faire tomber et relever un personnage
    DamageService          le seul endroit qui enlève de la vie
    Commands               !trans et !dummy
ServerStorage
  TransformationSetup      la ligne de l'étape 3
StarterPack
  Transformation           l'outil dans la barre d'inventaire
StarterPlayer > StarterPlayerScripts
  TransformationClient     ce que chaque joueur voit et entend
    Controller, View       choisissent qui est affiché transformé, et montrent le tout
    CameraRig              la caméra des 9 secondes
    Hud                    la barre de transformation et le bouton pour téléphone
    NameTag                ton nom et ta vie au-dessus du combattant
    Input                  clavier, souris, manette, boutons, outil
    Series, Lunge          l'enchaînement des coups chez toi, et le petit élan vers l'avant
    Sounds                 les sons
    AvatarVisibility       cache ton avatar, puis le rend
    Motion, World          vitesse du personnage, sol et murs autour de lui
    Fx, FxKit              la fumée, le vent, les ondes, les particules
```

Tes anciens scripts (`SeaReturn`, `Ambience`, `MapTools`, `Kit`) sont toujours là et n'ont pas changé.
