# Character assets

## CHR_Player_Base.glb

- Source pack: Quaternius Ultimate Animated Character Pack (Casual_Male)
- Upstream: https://quaternius.com/packs/ultimatedanimatedcharacter
- License: CC0 1.0 Universal (public domain)
- Mirror used for GLB conversion: github.com/Yametech12/ghostname-3d-assets (models/Casual_Male.glb)
- Scale target in-game: 1 Godot unit = 1 metre; model scaled so standing height ≈ 1.90 m

### Clips used (GFX-M1 / GFX-M2)

| Clip | Use |
|------|-----|
| Idle | Standing / force-idle |
| Walk / Walk_Carry | Jog band (carry when holding) |
| Run / Run_Carry | Run band + sprint (higher `speed_scale`) |
| Jump | Airborne + landing seek/recovery |
| SitDown | Bench / exclusion |
| Shoot_OneHanded | Optional visual-only throw overlay (ANM-007 — sim owns success) |

Unused pack clips (Death, Defeat, Punch, PickUp, Roll, SwordSlash, Victory, RecieveHit, StandUp) remain in the GLB but are not driven by gameplay.
