# Prospect (proof of concept)

A petroleum-geology puzzle game for people in the field. Read a synthetic
seismic section and the basin history, decide where to drill, and run a small
exploration company until the money runs out.

Throwaway spike: no tests, no saved progress, no purchases yet.

## Run it
Open this folder in Godot 4.7 and press Play (portrait, 480x960 base).

## How a prospect is made (`scripts/basin.gd`)
Difficulty rises with the prospect number (1 to 5).
1. Stratigraphy: overburden, regional seal, 2-3 reservoir sands (one may pinch
   out), a carrier sand on a source rock, basement; above a possible
   unconformity, a younger package whose basal bed is a seal or a thief sand.
2. History: 1-3 folds (anticlines, sometimes a syncline), 1-3 normal faults
   dipping either way (from difficulty 2, often a conjugate pair forming a
   horst or a graben whose antithetic fault ends against the master), optional erosion with an older tilt (angular
   unconformity), regional tilt. Each event has its own age.
3. Fault seal: sand-on-sand contacts across a fault leak unless the shale gouge
   ratio (shale share of the strata that slid past) exceeds 0.55.
4. Traps: a priority flood from the outlets gives every sand cell its spill
   level; cells above it are inside a closure.
5. Timing: the section is rebuilt as it stood at peak charge; closures that did
   not exist then stay dry, and the event that completed them is named.
6. Charge: finite volume from the mature kitchen (source below the oil window,
   scaled by source quality), migrated by invasion percolation. Traps nearest
   the kitchen fill first; later ones are underfilled or empty.

## Wells

Tap the section to set the well's total depth (TD); drag the rig in the sky to
deviate it. Wells kick off at 400 m and build to at most 60°, so you can drill
high and tight along a fault from a surface location off to the side. A well
costs a fixed rig fee plus a rate per km of measured depth. The bore is drawn as
a log: water blue, oil bright green, gas bright red, coal black, shale grey.

## Getting fired

Three dry holes in a row and the board fires you: the run ends. A discovery,
or a well that hits a field you already found, resets the count. The count
carries across prospects, and passing does not reset it.

## Regions
Chosen when a company starts.
- **Rift & fold belt**: the classic basin above. Oil only. Wells $12M.
- **Gulf of Thailand**: hot, densely faulted rift. 4-8 closely spaced normal
  faults (Oligocene-Early Miocene rifting, a few reactivated late), stacked
  thin fluvial channel sands that pinch out sideways, coals (bright on seismic,
  like gas sands), lacustrine synrift source, shallow oil window with a gas
  window below it, late charge. Faults that cut mature source feed the sands
  along them, deepest first. Gas is placed before oil, so gas takes the nearest
  traps and pushes oil onward (differential entrapment). Wells $7M; many small,
  stacked discoveries.

## Economics

Gulf of Thailand values follow field numbers: a well costs about $3M
($1.2M rig + $0.5M/km), break-even is about 160 Mboe or 0.8 Bcf, so oil nets
$18.75/boe and gas $3.75/Mcf (5 Mcf/boe). One section cell holds 12 kboe, so a
typical single sand is near break-even and wells pay from stacked pay. Oil is
quoted in Mboe/MMboe, gas in Bcf. `tools/payout.gd` reports value per level.
The rift & fold belt keeps its abstract scale (1 MMboe per cell, $12M wells).

## Web build
`GODOT=/path/to/godot tools/build_web.sh` exports to `../build/web`, splits the
engine binary in two and embeds the .pck as JS so the page can be hosted as an
artifact.

Fonts: Barlow, SIL Open Font License (`fonts/OFL.txt`).
