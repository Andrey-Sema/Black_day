# Pilot common rig: v3, not approved production
Anatomical joints and separate hand/prop geometry remain, with a common
stylized morph profile per role. Reference frame 192×144, logical pivot
(64,121), no shadow or effect baked. The common rig uses shorter stronger
legs, larger head and shoulder mass, weight transfer and wide support
without stretched limb lengths. Morph parameters live in the shared
stylized_pilot.py, not a separately painted final frame. Prop grips
and contact use actual Blender geometry rather than a texture fused to a limb.

The current three model samples are pilot sources only. The old original
source capsules in tools/art/infantry_v2/source and existing working atlases
are kept unchanged. See ../README.md and ../REVIEW.md for limitations.
