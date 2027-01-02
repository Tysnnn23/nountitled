# Transformation Gear 5 (film)

`transformation.mp4` : 33 s, 1280 × 638, 29 i/s. Reprend la vidéo de référence plan par plan (956 images, mêmes coupes, mêmes cadrages, même bande-son), avec le nouveau perso en tenue Gear 5 du début à la fin. L'interface du jeu, la légende et le second joueur à l'arrière-plan ne sont pas repris.

| Images | Plan |
| --- | --- |
| 1 – 27 | Plan large, immobile |
| 28 – 176 | Il se tient la poitrine, se tord ; la lumière éclate, il tombe, la caméra plonge dans sa poitrine |
| 177 – 353 | Le cœur |
| 354 – 398 | Flash, il roule en arrière jusqu'à l'équilibre sur les mains, premiers éclairs |
| 399 – 470 | Plan large : il tourne, devient une silhouette noire, « GEAR 5 » |
| 471 – 631 | Il retombe, se relève lentement, se retourne, croise les bras devant le visage |
| 632 – 770 | L'explosion blanche ; 657 – 691 : gros plan sur le rire |
| 771 – 867 | La fumée se dissipe, il est debout dans les éclairs |
| 868 – 956 | Il court sur place, se retourne, s'arrête |

| Fichier | Rôle |
| --- | --- |
| `film.js` | Une ligne de `mouvement.json` par image, mèches et tissus en retard sur le corps, décor montré par plan |
| `foret.js` | La forêt, la lumière, le contour et la pose du perso (articulations R6) |
| `effets.js` | Lumière de la poitrine, éclairs, feu, titre, explosion, vapeur |
| `mouvement.json` | Le mouvement : caméra (place, rotation), torse (place, rotation), tête et membres (rotations), épaules. Base du futur fichier d'animation Roblox |
| `mouvement.py` | Écrit `mouvement.json` (relevés de la référence et poses retouchées à la main) |
| `decor.py`, `decor_formes.py` | Écrivent `decor.json` et `ciel.png` |
| `roto.py`, `eclairs.py` | Relèvent les effets image par image : `coeur.bin`, `feu.bin`, `souffle.bin`, `souffle.webp`, `eclairs.json` |
| `glb.py` | Assemble le personnage articulé (`perso.glb`) |
| `capture.js` | Rend une planche d'essai ou les images du film |
| `planche.*` | Planche du modèle sous tous les angles |

Chaque image ne dépend que de l'instant demandé : on peut retoucher un plan et ne relancer que ses images.

```bash
npm i three@0.170.0 playwright
python3 ../build/cheveux.py T 2048 && python3 ../build/paint.py T && TEX=T python3 glb.py T T/perso.glb && export GLB=$PWD/T/perso.glb
node capture.js node_modules/three sheet essai 720 2.6,13.1,21.5,30
node capture.js node_modules/three range images 1280 0 956 1 29
ffmpeg -framerate 29 -i images/%05d.jpg -i <video de reference> -map 0:v -map 1:a -c:v libx264 -preset slow -crf 17 -pix_fmt yuv420p -c:a copy -movflags +faststart transformation.mp4
```
