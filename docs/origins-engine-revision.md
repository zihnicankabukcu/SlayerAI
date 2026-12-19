# Origins engine revision — first stage

Implements fixed D100 world distribution, skill thresholds and skill XP progression; persistent enemy HP, independent pre-rolled hostile attacks, abstract damage/intensity/energy calculation, half-minute combat clock accumulation, a direct opening exit choice, and a less repetitive director prompt. Existing saves use optional fields and remain readable. Does not migrate or overwrite SAVE1.

Not complete: full enemy/equipment catalog and per-instance ammunition, armour/shields and medical conditions; autonomous NPC schedules, knowledge isolation, full queue interrupt/resume, exact archive chaining, and full world simulation. No claim of V12.6 acceptance. The current game still uses model proposals for locations, loot and contacts.

Manual checks: load an old save; choose the exit from the lab; verify it changes location; verify the same target retains partial HP after a successful hit; verify independent enemy dice and unchanged dice on retry; verify two rounds advance one minute, skill XP crosses the original threshold, and world categories have the correct boundaries.
