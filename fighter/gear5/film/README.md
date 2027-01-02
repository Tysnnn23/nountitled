# Transformation Gear 5 (film)

`transformation.mp4` : 16,3 s, 1920 × 1080, 30 i/s. Un perso Roblox R6 gris basique, sur une carte Roblox de jour, devient le skin Gear 5 R6 de `../roblox`. Le rythme suit la vidéo de référence et reprend sa bande-son telle quelle.

| Temps | Plan |
| --- | --- |
| 0 – 1,25 | Le R6, yeux fermés |
| 1,25 – 5,3 | Battements : barres dorées qui suivent le son, et l'œil qui s'ouvre (2,43 – 3,3) |
| 5,3 – 6,9 | Le R6 se tord dans l'herbe, ondes de choc depuis la poitrine |
| 6,9 – 8,1 | L'onde vue du ciel |
| 8,1 – 10,75 | Cheveux en flammes : noir, gris, blanc, puis ils bouclent ; la coque grise se fissure |
| 10,75 – 11,5 | La coque gonfle, éclate, Gear 5 en jaillit ; son nuage couvre l'écran |
| 11,5 – 13,9 | Il rit, bouche ouverte, en rebondissant ; puis images d'impact |
| 13,9 – 15,25 | Il saute sur « GEAR », s'écrase et rebondit sur « 5 », le sol ondule |
| 15,25 – 16,3 | Il danse, bras en caoutchouc, le décor danse avec lui |

| Fichier | Rôle |
| --- | --- |
| `film.js` | Les plans : coupes (`CUT`), poses, cadrages, titre (`TITLE`), sous-titres (`SUB`) |
| `engine.js` | Le moteur : carte, R6 et ses visages, cheveux en flammes, Gear 5, membres en caoutchouc (`hose`), effets |
| `son.js` | Volume de la bande-son image par image, pour les barres dorées |
| `glb.py` | Assemble le personnage articulé (`perso.glb`) |
| `capture.js` | Rend une planche d'essai ou les images du film |
| `vue.html`, `vue.js` | Planche du modèle sous tous les angles |
| `titre.woff2` | Police Anton (licence libre OFL, `titre-LICENSE.txt`) |

Chaque image ne dépend que de l'instant demandé : on peut retoucher un plan et ne relancer que ses images.

```bash
npm i three@0.170.0 playwright
python ../build/paint.py textures
python glb.py textures perso.glb && export GLB=$PWD/perso.glb
node capture.js node_modules/three sheet essai 960 2.6,6.2,10.4,12.3
PAGE=vue.html node capture.js node_modules/three sheet modele 1400 0,1,2,4,5
node capture.js node_modules/three range images 1920 0 490 1 30
ffmpeg -framerate 30 -i images/%05d.jpg -i <video de reference> -map 0:v -map 1:a -c:v libx264 -preset medium -crf 17 -pix_fmt yuv420p -c:a copy -movflags +faststart transformation.mp4
```
