# Transformation (film)

`transformation.mp4` : 16,3 s, 1920 × 1080, 30 i/s. Un perso Roblox R6 gris basique, sur une carte Roblox de jour, devient le personnage blanc. Le film suit plan par plan la vidéo de référence et reprend sa bande-son telle quelle.

| Temps | Plan |
| --- | --- |
| 0 – 1,25 | Le R6, yeux fermés |
| 1,25 – 5,3 | Battements : barres dorées qui suivent le son, et l'œil qui s'ouvre (2,43 – 3,3) |
| 5,3 – 6,9 | Le R6 se tord dans l'herbe, ondes de choc depuis la poitrine |
| 6,9 – 8,1 | L'onde vue du ciel |
| 8,1 – 10,75 | Cheveux en flammes : noir, gris, blanc, puis le sourire |
| 10,75 – 11,5 | Le nuage blanc couvre l'écran |
| 11,5 – 13,9 | Le personnage blanc rit, main sur le visage, puis images d'impact |
| 13,9 – 16,3 | Titre en deux coups, puis pose debout |

| Fichier | Rôle |
| --- | --- |
| `film.js` | Les plans : coupes (`CUT`), poses, cadrages, titre (`TITLE`), sous-titres (`SUB`) |
| `engine.js` | Le moteur : carte, R6 et ses visages, cheveux en flammes, personnage, effets |
| `son.js` | Volume de la bande-son image par image, pour les barres dorées |
| `mains.py` | Ajoute les mains ouvertes au dossier de travail de `../build/roblox.py` |
| `glb.py` | Assemble le personnage articulé (`perso.glb`) |
| `capture.js` | Rend une planche d'essai ou les images du film |
| `titre.woff2` | Police Anton (licence libre OFL, `titre-LICENSE.txt`) |

Chaque image ne dépend que de l'instant demandé : on peut retoucher un plan et ne relancer que ses images.

```bash
npm i three@0.170.0 playwright
python ../build/roblox.py mesh <cache> film_rbx film && python ../build/roblox.py bake film_rbx <textures>
python mains.py <cache> <textures> film_rbx
python glb.py film_rbx perso.glb && export GLB=$PWD/perso.glb
node capture.js node_modules/three sheet essai 960 2.6,6.2,10.4,12.3
node capture.js node_modules/three range images 1920 0 490 1 30
ffmpeg -framerate 30 -i images/%05d.jpg -i <video de reference> -map 0:v -map 1:a -c:v libx264 -preset medium -crf 17 -pix_fmt yuv420p -c:a copy -movflags +faststart transformation.mp4
```
