# echolotisko
# Echolotisko

**Genre:** 3D Survival Horror

## Game Concept

*Echolotisko* is a 3D first-person survival horror game built in Godot 4. You explore interconnected multi-floor environments while avoiding a patrolling monster, managing your movement and awareness to survive and find a way out.

## Current Progress

- [x] Godot 4 3D project setup and core scene hierarchy
- [x] First-person player movement and camera look controls
- [x] Interconnected multi-floor level layout (verify which floors/rooms are currently playable)
- [x] Monster AI patrol / chase behavior (partial: update to state exactly what works right now, e.g., navigation works, attack/jumpscare pending)
- [ ] Sound/echolocation mechanic fully integrated with monster hearing
- [ ] Complete puzzle/item-pickup loop and escape condition
- [ ] Main menu, pause menu, and settings (audio/sensitivity)
- [ ] Final lighting, ambient audio, and horror SFX polish
- [ ] Win/loss screens and restart flow

## Prototype Screenshots

![Screenshot 1 — Level Environment](screenshots/screenshot1.png)
*First-person view inside the prototype environment showing the multi-floor layout and lighting.*

![Screenshot 2 — Gameplay / Monster View](screenshots/screenshot2.png)
*Second view showing a different area of the map / active gameplay element (update this caption to match what is on screen).*

## How One Feature Works

**Feature:** First-Person Player Movement *(replace with your best working feature if you prefer, such as monster AI)*  
**File path:** `res://scripts/player.gd` *(replace with your actual path)*  
**Controlling function/node:** `_physics_process(delta)` on the `CharacterBody3D` player node *(replace with your actual function/node)*

* **Trigger:** Runs every physics frame while the player is in the active game scene and holds movement keys (`WASD` / arrow keys) or moves the mouse.
* **How it works:** It reads the input vector, converts it into a direction relative to the player's camera facing angle, applies horizontal velocity and gravity to the `CharacterBody3D`, and calls `move_and_slide()` to resolve collisions with walls and floors.
* **What the player sees:** Smooth first-person walking through the interconnected rooms, stopping against solid geometry and moving up/down ramps or stairs.
* **Predicted effect of one change:** If you increase the movement speed variable by 50%, the player will cross corridors and evade the monster much faster, which would lower tension and could make narrow turns or stairways feel harder to control.

## Semester 2 Roadmap

| Feature | Description | Priority |
| --- | --- | --- |
| Monster AI & Detection | Upgrade enemy patrol, line-of-sight, and sound-reaction states so it reliably hunts and searches the last known player position. | High |
| Escape Objective & Items | Add interactive keys/items, locked doors, and a working win condition to complete the core gameplay loop. | High |
| Atmospheric Audio & Lighting | Layer spatial 3D sound effects (footsteps, ambient creaks, monster cues) and dynamic shadows to heighten horror tension. | Medium |
| UI & Menus | Build a main menu, pause screen, interaction prompts, and game-over/retry screens. | Medium |
| Performance & Bug Polish | Optimize multi-floor scene loading, fix collision edge cases, and add basic graphics/sensitivity settings. | Low |
