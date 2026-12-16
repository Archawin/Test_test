# Prospect (proof of concept)

A petroleum-geology puzzle game for people in the field. Read a synthetic
seismic section and the basin history, decide where to drill, and run a small
exploration company until the money runs out.

Throwaway spike: no tests, no saved progress, no purchases yet.

## Run it
Open this folder in Godot 4.7 and press Play (portrait, 480x960 base).

## How a prospect is made (`scripts/basin.gd`)
1. Stratigraphy: overburden, regional seal, 2-3 reservoir sands (one may pinch
   out), a carrier sand on a source rock, basement.
2. Structure: regional dip, one anticline, one normal fault.
3. History: fold age, fault age, peak-charge age, present oil-window depth.
4. Traps: a priority flood from the outlets (surface, section edges) gives every
   sand cell its spill level; cells above it are inside a closure.
5. Timing: the section is rebuilt with the fold and/or fault removed to see
   which structures each trap needs; traps that only closed after peak charge
   stay dry.
6. Migration: invasion percolation from mature source rock (fill-and-spill).

## Web build
`GODOT=/path/to/godot tools/build_web.sh` exports to `../build/web`, splits the
engine binary in two and embeds the .pck as JS so the page can be hosted as an
artifact.

Fonts: Barlow, SIL Open Font License (`fonts/OFL.txt`).
