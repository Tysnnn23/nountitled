# Transformation

Animation de la transformation du Fighter (74,27 s, 1920 × 1080, 30 i/s), jouée par le modèle 3D du dépôt et calée sur la bande-son montée par l'auteur.

| Fichier | Rôle |
|---|---|
| `transformation.mp4` | Le film terminé, avec la bande-son d'origine copiée sans réencodage |
| `main.js` | Les 27 plans : cadrages, poses, instants des coupes et accents sur le son |
| `engine.js` | Le moteur : squelette, proportions avant/après, décor, vapeur, feu, encres, lumière |
| `capture.js` | Rend le film image par image, ou une planche d'images à des instants choisis |
| `assets/` | Modèle articulé allégé, visage d'avant la transformation, tracé des marques |

Chaque image ne dépend que de l'instant demandé : on peut retoucher un plan et ne relancer que ses images.

```bash
npm i three@0.170.0 playwright
node capture.js node_modules/three sheet essai 960 9.9,30.3,48,66.4
node capture.js node_modules/three range images 1920 0 2228 1 30
ffmpeg -framerate 30 -i images/%05d.jpg -i <video avec le son> -map 0:v -map 1:a -c:v libx264 -preset fast -crf 20 -maxrate 14M -bufsize 28M -pix_fmt yuv420p -c:a copy transformation.mp4
```

Le modèle articulé vient de `build/anim_glb.py` (squelette dans `build/rig.py`) et le tracé des marques de `build/marks_sdf.py`.
