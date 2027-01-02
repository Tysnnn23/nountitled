# Skin Gear 5 : Roblox R6

Le skin remplace tout ce que porte le joueur : corps, vêtements, cheveux, accessoires et visage. Il suit les animations R6 normales.

| Fichier | À quoi il sert |
| --- | --- |
| **`Gear5_R6.fbx`** | **Le fichier à importer.** 11 pièces 3D riggées + 2 visages de rechange, environ 76 000 triangles, contours à l'encre compris |
| `Gear5_R6_leger.fbx` | Le même sans les contours, environ 39 000 triangles : mobile, ou beaucoup de joueurs à l'écran |
| `Installer.lua` | À coller dans la barre de commandes après l'import |
| `Gear5_R6.blend` | Le même rig dans Blender, pour retoucher |

## Importer

1. Studio : **File > Import** (Fichier > Importer), puis `Gear5_R6.fbx`.
2. Règle **Rig Type = Custom** et **Scale Unit = Stud**, puis **Import**. Les textures sont dans le fichier.
3. Sélectionne le modèle importé dans l'Explorateur.
4. Affichage > Barre de commandes : colle tout `Installer.lua`, puis Entrée.

Ton jeu doit être réglé en **R6** dans les réglages d'avatar de Studio : sur un R15, le script prévient et ne fait rien.

Pour que tous les joueurs le portent dès l'apparition, mets `POUR_TOUS = true` en haut du script avant de le coller.

## S'en servir

Depuis un script serveur, par exemple à la fin de la transformation :

```lua
local Gear5 = require(game.ReplicatedStorage.Gear5)
Gear5.Mettre(personnage)          -- le joueur devient Gear 5
Gear5.Visage(personnage, "Rire")  -- "Sourire", "Rire" ou "Choc"
Gear5.Enlever(personnage)         -- il redevient comme avant
```

## Comment c'est fait

- Chaque pièce est soudée au membre R6 qui la porte et a ses propres os. Même sans les os, le skin reste en place.
- Le script `Gear5Souple` (créé par l'installeur) fait onduler nuage, cheveux, écharpe et veste, et plie un peu les bras et les jambes comme du caoutchouc. Il s'arrête au-delà de 120 studs.
- Aucune pièce ne touche aux collisions ni aux hitbox : ce sont toujours celles du joueur.
- Moins de 20 000 triangles, un matériau et une texture de 1024 par pièce, 4 os au maximum par point.
- Ombres et traits sont peints dans les textures. Un éclairage doux rend mieux.

Vérifié hors de Studio : structure du FBX relue, et installeur lancé dans un faux Studio (import droit, retourné, mauvaise échelle). L'import dans le vrai Studio reste à essayer.

## Refaire les fichiers

```bash
cd fighter/gear5/build
python paint.py textures
python roblox.py textures ../roblox
python check.py ../roblox check.json
npm i luau-web && node test_studio.mjs . ../roblox/Installer.lua check.json
```
