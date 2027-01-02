# Combattant transformé : modèle prêt pour Roblox

Le même personnage que dans la vidéo, debout, avec un squelette. Le décor et la fumée n'y sont pas : la fumée sera faite avec des particules dans le jeu.

| Fichier | Contenu |
|---|---|
| `fighter_rig.fbx` | le fichier à importer dans Studio (textures incluses) |
| `textures/` | les mêmes textures en PNG, au cas où |
| `fighter_rig.blend` | la source Blender |
| `apercus/` | vues de tous les côtés et poses de test |
| `report.json` | triangles par pièce, liste des os |

## Importer

1. Dans Studio : **Import 3D** (onglet Avatar ou Home), puis `fighter_rig.fbx`.
2. Vérifie que la taille affichée est d'environ 10 × 9 × 3 studs (largeur × hauteur × profondeur).
3. Si le personnage regarde vers l'arrière, change **World Forward** dans la fenêtre d'import.
4. Laisse `DoubleSided` désactivé sur `Ink_Outline`, sinon le contour noir recouvre tout le corps.

## Chiffres

- 59 135 triangles en tout, dont 18 798 pour le contour. Aucun maillage ne dépasse 20 000, la limite de Roblox.
- 18 maillages, 38 os, 4 os au maximum par sommet.
- Hauteur : 9 studs des pieds aux cheveux.

## Les os

- **Corps** : `LowerTorso`, `UpperTorso`, `Head`, puis `…UpperArm`, `…LowerArm`, `…Hand`, `…UpperLeg`, `…LowerLeg`, `…Foot` (`Left` / `Right`), avec les noms R15.
- **Accessoires** : `Hat`, `JacketBack`, `SashTail1` à `SashTail3`.
- **Volume** : les os Roblox ne peuvent pas changer d'échelle. Ceux-ci gonflent une partie quand on les *éloigne* de son centre :
  - `LeftFist1-4` / `RightFist1-4` : le poing. Pour un poing ×2,6, on éloigne chaque os de `…Hand` de 2,6 fois sa distance de départ.
  - `LeftArmVolume1-3` / `RightArmVolume1-3` : le haut du bras (centre : `…UpperArm`).
  - `TorsoVolume1-3` : le torse et le ventre, en largeur (centre : `UpperTorso`).

Au repos, tous les os ont les axes du monde, ce qui simplifie les animations par script.

## Refaire le modèle

```bash
PYTHON=python3 fighter/video_figure/build/make_rig.sh /tmp/travail fighter/roblox
```
