# Gear 5, skin Roblox R6

![Le skin sous tous les angles](renders/planche.jpg)

| Dossier | Contenu |
| --- | --- |
| `roblox/` | Le skin à importer (`Gear5_R6.fbx`), l'installeur et le mode d'emploi |
| `film/` | La transformation : 33 s avec le son (film terminé et scène three.js) |
| `build/` | Scripts Python qui génèrent la géométrie, les textures et les FBX |

Le perso de la planche est le nouveau modèle. C'est lui qui joue dans `film/transformation.mp4`. `roblox/Gear5_R6.fbx` date encore de l'ancien et sera refait avec celui-ci.

Reconstruire le perso et sa planche (`T` = un dossier vide, `M` = le dossier `node_modules/three`) :

```bash
cd build && python3 cheveux.py $T 2048 && python3 paint.py $T && TEX=$T python3 ../film/glb.py $T $T/perso.glb
cd ../film && PAGE=planche.html GLB=$T/perso.glb node capture.js $M sheet $T/vues 1800 0,1,2,3,4,5,6,7,8,9 && python3 planche.py $T/vues ../renders/planche.jpg
```
