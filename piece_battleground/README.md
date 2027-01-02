# Transformation et Kong Gun pour Piece Battleground

- `PieceBattleground_Ile_Transformation.rbxl` : ton jeu avec les nouveaux scripts. L'île n'est pas modifiée.
- `docs/INSTALLATION.md` : la notice, à suivre dans l'ordre. Elle explique aussi où est chaque script.
- `apercus/film_9_secondes.mp4` : la scène complète, calculée hors de Roblox à partir des vrais scripts.
- `apercus/film_attente_deplacements_coups.mp4` : l'attente, les déplacements et les coups du clic gauche.
- `apercus/film_kong_gun.mp4` : Kong Gun vu par le joueur, de côté, au ralenti, après une série de coups et contre un mur.
- `assets/` : effets à importer, images et sons. Le combattant est dans `../fighter/roblox/fighter_rig.fbx`.
- `src/` : les scripts. Tous les réglages sont dans `src/ReplicatedStorage/Transformation/Config.luau`.

Pour travailler dessus :

| Commande | Rôle |
|---|---|
| `tools/check.sh` | vérifie les types de tous les scripts avec l'API de Roblox |
| `lune run tests/server` (et `client_life`, `client_curves`, `client_input`, `sounds`, `strikes`, `kong_gun`, `fx`, `rig.spec`) | les essais automatiques |
| `python3 tools/build_place.py` | refait le `.rbxl` à partir de l'original, puis vérifie que rien d'autre n'a changé |
| `tools/preview_film/film.sh transformation film.mp4` (ou `demo`, `kong`) | refait un film |
| `python3 tools/cut_audio.py` | refait le fichier son à partir des deux vidéos |
