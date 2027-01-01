# Fighter – personnage 3D

Personnage original au style animé, modélisé d'après la planche de référence (face, profil, dos, trois-quarts), dans sa forme Boundman : torse gonflé, jambes courtes, poings géants fermés, bras et jambes noirs et cramoisis, contour des yeux noir épais, écharpe de vapeur.

| Fichier | Contenu |
| --- | --- |
| `model/Fighter.blend` | Scène Blender complète : textures intégrées, éclairage studio, caméra |
| `model/Fighter.glb` | Même modèle pour moteur de jeu, web ou visionneuse |
| `renders/` | Quatre vues principales, gros plans et planche complète |
| `build/` | Scripts Python qui génèrent tout le modèle |

## Pièces séparées

Corps, tête (oreilles, yeux, dents), cheveux, bras gauche et droit, jambe gauche et droite, veste, chapeau de paille et son ruban, collier de corde, ceinture, short, revers en fourrure, fumée, marques du torse, sandales. Chaque pièce a son propre matériau.

## Réglages utiles

- **Forme Boundman :** `build/boundman.py` déforme tout le modèle d'un seul bloc (corps, vêtements, squelette). Les réglages sont en tête de fichier : `HAND` pour la taille des poings, `SX`, `SF`, `SB` pour le volume du torse, `STANCE` pour la pose des bras.
- **Expression :** la tête (`02_Head`) est fermée et sévère comme sur la planche. La clé de forme `Snarl_ClenchedTeeth` (0 à 1) donne la grimace dents serrées.
- **Fumée en plus :** la collection `Optional_ExtraSmoke` contient des volutes autour des membres. Elle est masquée par défaut.
- **Lissage :** les pièces organiques ont un modificateur de subdivision (0 dans la vue, 1 au rendu).

## Tout régénérer

Il faut Python 3.13 avec `bpy` 5.x, `numpy`, `scipy`, `pillow` et `scikit-image`.

```bash
cd fighter/build
python geometry.py ../cache/geo
python textures.py ../cache/geo ../cache/tex
python export.py ../cache/geo ../cache/tex ../model
python validate.py ../model/Fighter.blend ../model/Fighter.glb
python render.py ../cache/geo ../cache/tex ../renders 64
```

## Transformation animée

Le dossier `transformation/` contient l'animation de la transformation, synchronisée sur la bande-son, et tout ce qu'il faut pour la refaire.
