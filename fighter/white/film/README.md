# Transformation (film)

`transformation.mp4` : 33 s, 1920 × 1080, 24 i/s, joué par le modèle 3D du personnage, avec une bande-son originale synthétisée.

| Fichier | Rôle |
| --- | --- |
| `film.js` | Les 16 plans : coupes (`CUT`), poses, cadrages, effets |
| `engine.js` | Le moteur : personnage en cel-shading, tenue avant/après, décor de nuit, vapeur, éclairs, effets plein écran |
| `glb.py` | Assemble le personnage articulé (`perso.glb`) à partir du dossier de travail de `../build/roblox.py` |
| `son.py` | La bande-son, calée sur les coupes |
| `capture.js` | Rend une planche d'essai ou les images du film |

Chaque image ne dépend que de l'instant demandé : on peut retoucher un plan et ne relancer que ses images.

```bash
npm i three@0.170.0 playwright
python ../build/roblox.py mesh <cache> film_rbx film && python ../build/roblox.py bake film_rbx <textures>
python glb.py film_rbx perso.glb && export GLB=$PWD/perso.glb
node capture.js node_modules/three sheet essai 960 9.9,20.2,25.9
node capture.js node_modules/three range images 1920 0 792 1 24
python son.py son.wav
ffmpeg -framerate 24 -i images/%05d.jpg -i son.wav -c:v libx264 -preset medium -crf 17 -pix_fmt yuv420p -c:a aac -b:a 224k -shortest -movflags +faststart transformation.mp4
```
