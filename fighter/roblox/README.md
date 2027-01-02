# Combattant transformé : fichier Roblox

C'est le modèle validé sur l'aperçu : même pose, mêmes volumes, mêmes dessins, même contour. Seuls changements : il est allégé et il a un squelette. Le décor et la fumée n'y sont pas ; la fumée sera faite avec des particules dans le jeu.

| Fichier | Contenu |
|---|---|
| `fighter_rig.fbx` | le fichier à importer dans Studio (textures incluses) |
| `reglages_studio.lua` | réglages d'affichage, à coller dans la barre de commande après l'import |
| `textures/` | les mêmes textures en PNG, plus `Flat_Light_Mask.png` pour les couleurs à plat |
| `fighter_rig.blend` | la source Blender |
| `apercus/` | comparaison avec le modèle validé, tous les côtés, test du squelette, corps avant la transformation |
| `report.json` | triangles par pièce, liste des os |

## La peau avant la transformation

Cinq pièces en plus : `Arm_R_Bare`, `Arm_L_Bare`, `Leg_R_Bare`, `Leg_L_Bare` et `Torso_Bare`. Ce sont les bras, les jambes et le torse en peau nue, sans noir, sans rouge et sans marques (la cicatrice reste). Chacune est posée 0,01 stud sous la pièce peinte et bouge exactement avec elle.

- **Au début** : pièces peintes (`…_Transformed`, `Body_Torso`) invisibles, pièces `…_Bare` visibles, volumes réduits.
- **Pendant le revêtement** : la `Transparency` des pièces peintes passe de 1 à 0.
- **À la fin** : pièces `…_Bare` cachées. On retrouve le modèle validé.

Volumes réduits vérifiés sur les aperçus (1 = taille finale) : torse 0,72, bras 0,72, poings 0,58, cuisses 0,68. Évite de réduire les bras plus que les poings : le coude garde toujours sa taille et paraîtrait gonflé. L'aperçu est `apercus/4_avant_transformation.png`.

## Importer

1. Dans Studio : **Import 3D**, puis `fighter_rig.fbx`. Taille attendue : environ 8 × 9,5 × 6 studs (largeur × hauteur × profondeur).
2. S'il regarde vers l'arrière, change **World Forward** dans la fenêtre d'import.
3. Sélectionne le modèle, puis colle `reglages_studio.lua` dans la barre de commande. Le contour noir ne doit ni projeter d'ombre ni être visible des deux côtés, sinon il assombrit tout le corps.
4. Pour des couleurs à plat comme sur l'aperçu : importe `textures/Flat_Light_Mask.png` comme image, mets son identifiant dans `MASK_ID` et relance le script.

L'import et le script n'ont pas encore été essayés dans Studio.

## Chiffres

- 106 939 triangles en tout, dont 42 100 pour le contour et 20 200 pour la peau nue (jamais affichée en même temps que les pièces peintes, sauf pendant le revêtement). Aucune pièce ne dépasse 20 000, la limite de Roblox.
- 25 maillages, 44 os, 4 os au maximum par sommet.

## Les os

- **Corps** : `LowerTorso`, `UpperTorso`, `Head`, puis `…UpperArm`, `…LowerArm`, `…Hand`, `…UpperLeg`, `…LowerLeg`, `…Foot` (`Left` / `Right`), avec les noms R15.
- **Accessoires** : `Hat`, `JacketBack`, `SashTail1` à `SashTail3`.
- **Volume** : les os Roblox ne peuvent pas changer d'échelle. Ceux-ci gonflent une partie quand on les *éloigne* de son centre :
  - `LeftFist1-4` / `RightFist1-4` : le poing (centre : `…Hand`).
  - `LeftArmVolume1-3` / `RightArmVolume1-3` : le haut du bras (centre : `…UpperArm`).
  - `LeftLegVolume1-3` / `RightLegVolume1-3` : la cuisse, donc le short (centre : `…UpperLeg`).
  - `TorsoVolume1-3` : le torse et le ventre, en largeur (centre : `UpperTorso`).

La pose de départ est celle de l'aperçu. Les autres poses (debout, attaques) s'obtiennent en tournant les os. Tous les os déforment au moins un peu le maillage, sauf `Root`, pour que l'import les garde. Le bras gauche est replié au départ : il est fait de deux volumes séparés pour pouvoir se déplier.

## Refaire le fichier

```bash
PYTHON=python3 fighter/video_figure/build/make_rig.sh /tmp/travail fighter/roblox
```
