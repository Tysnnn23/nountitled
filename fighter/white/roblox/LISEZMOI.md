# Personnage blanc : version Roblox R15

| Fichier | À quoi il sert |
| --- | --- |
| **`Perso_R15.fbx`** | **Le fichier à importer.** 15 pièces R15 + chapeau, écharpe et fumée séparés. Environ 48 000 triangles, contours à l'encre compris |
| `Perso_R15_leger.fbx` | Secours et mobile : 15 pièces seulement, chapeau et écharpe soudés au corps, sans fumée. Environ 22 700 triangles |
| `Perso_Expressions.fbx` | Facultatif : 5 autres visages (Rire, Rage, Surprise, RireYeuxFermes, Malice) |
| `Installer.lua` | À coller dans la barre de commandes après l'import |
| `Perso_R15.blend` | Le même rig dans Blender, pour animer ou retoucher |

## Importer

1. Studio : menu **File > Import** (Fichier > Importer), puis `Perso_R15.fbx`.
2. Vérifie : **Rig Type = R15**, **Scale Unit = Stud**, **Rig Scale = Default**. Le personnage doit mesurer environ 5,9 studs de haut, cheveux compris.
3. **Import**. Les textures sont dans le fichier.
4. Pour les expressions, importe aussi `Perso_Expressions.fbx` (Rig Type = No Rig).
5. Sélectionne le ou les deux modèles, colle `Installer.lua` dans la barre de commandes, Entrée.

L'import a été vérifié hors de Studio (structure, échelle, poids, textures). Si le chapeau, l'écharpe ou la fumée arrivent mal placés, lance `Installer.lua`, ou importe `Perso_R15_leger.fbx`.

Pour que ce soit le personnage de tous les joueurs, mets `JOUEUR = true` en haut du script. S'il ne bouge pas en jeu, copie le script `Animate` d'un personnage normal (Play > ton avatar) dans `StarterCharacter`.

## Changer d'expression

```lua
perso:SetAttribute("Expression", "Rage") -- Sourire, Rire, Rage, Surprise, RireYeuxFermes, Malice
```

## Ce qui est réglé

- Squelette R15 standard, articulations alignées : les animations R15 de Roblox et les tiennes s'appliquent directement.
- 4 influences par sommet au maximum, un matériau et une texture par pièce, moins de 20 000 triangles par pièce.
- Les faces cachées sous les vêtements sont supprimées.
- Ombres et traits d'encre sont peints dans les textures : rien à régler dans l'éclairage. Un éclairage doux rend mieux.
- Chapeau, écharpe et fumée ne touchent ni les collisions ni les hitbox (après `Installer.lua`).

## Refaire les fichiers

```bash
cd fighter/white/build
python geometry.py ../../cache/white
python paint.py ../../cache/white ../../cache/white_tex
python roblox.py mesh ../../cache/white ../../cache/white_rbx
python roblox.py bake ../../cache/white_rbx ../../cache/white_tex
python roblox.py fbx ../../cache/white_rbx ../roblox
python roblox_check.py ../roblox
```
