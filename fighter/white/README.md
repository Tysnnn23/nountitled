# Personnage blanc, style MAPPA

Personnage original au style animé, modélisé d'après la planche de référence : traits d'encre d'épaisseur variable, ombres nettes en deux tons, lumière contrastée.

| Dossier | Contenu |
| --- | --- |
| `roblox/` | Version Roblox : FBX riggé R15, script d'installation, mode d'emploi |
| `model/Perso.blend` | Modèle complet : matériaux cel, contours, 10 clés de visage, 2 clés par main |
| `model/Perso.glb` | Le même pour moteur ou visionneuse, contours en géométrie |
| `renders/` | Planche et vues |
| `build/` | Scripts Python qui génèrent tout |

## Clés de forme

- **Bouche** (tête, lèvres, dents, langue) : `Mouth_Laugh`, `Mouth_Shout_O`, `Mouth_Snarl`, `Mouth_Smirk`. Sans clé : le grand sourire.
- **Yeux** (tête, paupières) : `Eyes_Wide`, `Eyes_Closed_Happy`, `Eyes_Focused`, `Eyes_Wink_Squint_R`.
- **Sourcils** : `Brows_Focused`, `Brows_Raised`.
- **Mains** : poing par défaut, `Hand_Relaxed`, `Hand_Open`.

Le chapeau (`hat`, `band`) est un objet à part, il suffit de le masquer pour l'enlever.
