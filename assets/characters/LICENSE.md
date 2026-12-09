# Character assets

## CHR_Player_Base.glb

- Source pack: Quaternius Ultimate Animated Character Pack (Casual_Male)
- Upstream: https://quaternius.com/packs/ultimatedanimatedcharacter
- License: CC0 1.0 Universal (public domain)
- Mirror used for GLB conversion: github.com/Yametech12/ghostname-3d-assets (models/Casual_Male.glb)
- Scale target in-game: 1 Godot unit = 1 metre; model scaled so standing height ≈ 1.90 m

### Clips used (GFX-M1 / GFX-M2 / GFX-M3)

| Clip | Use |
|------|-----|
| Idle | Standing / force-idle |
| Walk / Walk_Carry | Jog band (carry when holding without dribble) |
| Run / Run_Carry | Run band + sprint (higher `speed_scale`) |
| Jump | Airborne + landing seek/recovery |
| SitDown | Bench / exclusion |
| Shoot_OneHanded | Pass / shoot throw overlay; seek synced to ThrowMotion phases (ANM-007 — sim owns success) |
| PickUp | Catch / gather settle overlay |

### Gaps (intentional)

| Need | Status |
|------|--------|
| Dedicated Sprint / Land clips | Synthesized (Run speed_scale / Jump seek) |
| Dedicated dribble clip | Free-hand Walk/Run while `dribbling` (not Carry) |
| GK dive / ready / save clips | **Not in pack** — modular GK pose proxies remain |
| Defensive block / lateral specialty clips | Locomotion Walk/Run only; RecieveHit unused |
| Authored kit textures / multi-mesh clothing | GFX-M5 lite uses Shirt/Pants/Belt surface tint + Label3D numbers |

### GFX-M5 kit notes

Body ArrayMesh surfaces: Skin, Shirt, Pants, Belt, Face, Hair (no albedo textures). Team kits tint Shirt/Pants/Belt only; jersey numbers are Label3D on the Torso bone (chest + back).

Unused pack clips (Death, Defeat, Punch, Roll, SwordSlash, Victory, RecieveHit, StandUp) remain in the GLB but are not driven by gameplay.
