# Flip A Coin — GOAL-003 Collection & Growth Asset Manifest (`assets/ui_v3/`)

All final 256×256 transparent PNGs and the original 3×3 generated sprite sheet (`sheet_goal3_icons_master.jpg`) are preserved in `assets/ui_v3/`, verified against a dark-checkerboard QA sheet (`qa_goal3_icons_checkerboard.png`) with zero green fringe or missed cutouts, and uploaded to the target Roblox Place (`Flip A Coin`, `placeId: 132442104506631`, `universeId: 10039340550`) under Owner Phase 0 authorization (2026-12-15).

## Uploaded 2D Thumbnails & UI Icons (256×256 Transparent PNG)

| File | Registry Path | Uploaded Asset ID |
|---|---|---|
| `coin_ember.png` | `Textures.FlipACoinItems.coin.coin_ember.icon` | `rbxassetid://102007799567617` |
| `coin_twin_crest.png` | `Textures.FlipACoinItems.coin.coin_twin_crest.icon` | `rbxassetid://95397565409554` |
| `icon_profile.png` | `Textures.UI.profile` | `rbxassetid://81731952056247` |
| `icon_daily.png` | `Textures.UI.daily` | `rbxassetid://115314783407432` |
| `icon_trophy.png` | `Textures.UI.trophy` | `rbxassetid://102458050740960` |
| `icon_title_seal.png` | `Textures.UI.titleSeal` | `rbxassetid://115451697124065` |
| `icon_track_pin.png` | `Textures.UI.trackPin` | `rbxassetid://129955144674868` |
| `icon_hidden_clue.png` | `Textures.UI.hiddenClue` | `rbxassetid://116580877467328` |
| `icon_auto_summary.png` | `Textures.UI.autoSummary` | `rbxassetid://117862033934475` |

## Studio 3D Coin Models (`ReplicatedStorage.Systems.CoinFlipSystem.Assets.Coins`)

| Studio Path | Extents (studs) | PrimaryPart | Polarity (`FlatThicknessLocalSign = -1`) | AI Marker |
|---|---|---|---|---|
| `...Assets.Coins.coin_ember` | `0.791 × 0.190 × 0.786` | `coin` (cloned beveled disc from `coin1.coin`) | Heads (`-Y`): amber core + 3-tongue golden flame crest; Tails (`+Y`): dark charred slate disc + muted bronze X | `Temporary Build By AI` |
| `...Assets.Coins.coin_twin_crest` | `0.791 × 0.189 × 0.786` | `coin` (cloned beveled disc from `coin1.coin`) | Heads (`-Y`): royal sapphire face + twin gold/cyan shields + star bridge; Tails (`+Y`): dark slate-navy face + twin silver bars | `Temporary Build By AI` |

## Rollback

Remove `coin_ember` / `coin_twin_crest` from `ReplicatedStorage.Systems.CoinFlipSystem.Assets.Coins` and revert `Textures.lua` entries if rolling back Subtask A.
