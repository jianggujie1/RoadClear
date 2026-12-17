# RoadClear - Project Instructions

- Engine: Godot 4.7 (Standard GDScript), 3D First-Person.
- Core concept: Nighttime traffic accident scene cleanup (pick up debris, sweep glass/oil, restore traffic).
- Asset workflow: Start with Godot primitive shapes for MVP blockout; later use Sculta to generate low-poly hard-surface GLB props (cones, tires, crates, barriers, vehicles). No complex rigged characters.
- Current milestone: MVP v0.1 — one 50m nighttime road segment, amber flashing light, player WASD + flashlight + RayCast pickup/throw, 8 debris items, Area3D truck bed collector, simple progress UI.
- Constraints: Keep scripts minimal and decoupled. Always use `.agents/skills/router/SKILL.md` to load relevant skills on demand. Do NOT add main menus, save systems, shops, or multi-level managers yet.
- Hardware constraint (current dev machine): Ubuntu 20.04 ARM64 laptop without dedicated GPU. Always use the `Compatibility` renderer in project.godot. Do NOT enable Volumetric Fog, SDFGI, SSIL, or heavy post-processing; use simple distance/exponential Fog and basic OmniLight3D/SpotLight3D.