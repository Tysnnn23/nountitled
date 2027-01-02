# Combattant transformé : fichier Roblox

C'est le modèle validé sur l'aperçu : même pose, mêmes volumes, mêmes dessins, même contour. Seuls changements : il est allégé et il a un squelette. Le décor et la fumée n'y sont pas ; la fumée sera faite avec des particules dans le jeu.

| Fichier | Contenu |
|---|---|
| `fighter_rig.fbx` | le fichier à importer dans Studio (textures incluses) |
| `reglages_studio.lua` | réglages d'affichage, à coller dans la barre de commande après l'import |
| `textures/` | les mêmes textures en PNG, plus `Flat_Light_Mask.png` pour les couleurs à plat |
| `fighter_rig.blend` | la source Blender |
| `apercus/` | comparaison avec le modèle validé, tous les côtés, test du squelette |
| `report.json` | triangles par pièce, liste des os |

## Importer

1. Dans Studio : **Import 3D**, puis `fighter_rig.fbx`. Taille attendue : environ 8 × 9,5 × 6 studs (largeur × hauteur × profondeur).
2. S'il regarde vers l'arrière, change **World Forward** dans la fenêtre d'import.
3. Sélectionne le modèle, puis colle `reglages_studio.lua` dans la barre de commande. Le contour noir ne doit ni projeter d'ombre ni être visible des deux côtés, sinon il assombrit tout le corps.
4. Pour des couleurs à plat comme sur l'aperçu : importe `textures/Flat_Light_Mask.png` comme image, mets son identifiant dans `MASK_ID` et relance le script.

L'import et le script n'ont pas encore été essayés dans Studio.

## Chiffres

- 86 739 triangles en tout, dont 42 100 pour le contour. Aucune pièce ne dépasse 20 000, la limite de Roblox.
- 20 maillages, 38 os, 4 os au maximum par sommet.

## Les os

- **Corps** : `LowerTorso`, `UpperTorso`, `Head`, puis `…UpperArm`, `…LowerArm`, `…Hand`, `…UpperLeg`, `…LowerLeg`, `…Foot` (`Left` / `Right`), avec les noms R15.
- **Accessoires** : `Hat`, `JacketBack`, `SashTail1` à `SashTail3`.
- **Volume** : les os Roblox ne peuvent pas changer d'échelle. Ceux-ci gonflent une partie quand on les *éloigne* de son centre :
  - `LeftFist1-4` / `RightFist1-4` : le poing (centre : `…Hand`).
  - `LeftArmVolume1-3` / `RightArmVolume1-3` : le haut du bras (centre : `…UpperArm`).
  - `TorsoVolume1-3` : le torse et le ventre, en largeur (centre : `UpperTorso`).

La pose de départ est celle de l'aperçu. Les autres poses (debout, attaques) s'obtiennent en tournant les os. Le bras gauche est replié au départ : il est fait de deux volumes séparés pour pouvoir se déplier.

## Refaire le fichier

```bash
PYTHON=python3 fighter/video_figure/build/make_rig.sh /tmp/travail fighter/roblox
```
