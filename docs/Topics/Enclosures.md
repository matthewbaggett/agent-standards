# Enclosures and printed cases

Rules for a case that you model in code or in Computer-Aided Design (CAD) and then print. Each
rule has the fault that taught it. Import this page only in a project with a case. The board has
its own page, [Electronics-PCB.md](Electronics-PCB.md). For approvals and shared machines, see
[Team-Work.md](Team-Work.md).

## How far to trust this page

The rules come from one handheld device project with OpenSCAD, one slicer, and one filament
printer. Its owner asked for them here before a second project confirmed them. Each rule has a
proof word.

| Proof | Meaning |
|---|---|
| Print | Seen on a printed test piece |
| Slice | Seen in the machine code of the slicer. Not printed |
| Model | Seen in the model only |

**No full case passed a fit test with its real parts.** No board exists.

## Model

| Rule | The fault that taught it | Proof |
|---|---|---|
| Take the datum from the part that the user touches. Place the board from that part | A moved face left a plug opening behind | Model |
| Read board sizes from one shared file. Check the other copies | The case and the board held different socket places | Model |
| Put a clearance round each opening. A cut that equals the part does not fit it | A socket opening had a gap of 0.00 mm | Model |
| Model the mating plug with its grip, not only the socket | The grip hit the end face, and the plug stopped 0.52 mm short | Model |
| Model a cell with its tolerance and swell room, and its lead and plug | A bare cell fits where a real pack does not | Model |
| Intersect each pair of shells and parts after each change | The board corners sat 1.46 mm inside the front wall | Model |
| Check that each part can go in, along a real path. Search tilts and slides | A part fitted in the closed model. A check of a few fixed paths said it had no way in, and was wrong | Model |
| Hold each board in each direction | A board with notches had no stop toward one side. A cable plug could push it out | Model |
| Do not thin a screw boss to clear a board. Notch the board | A relief left 0.84 mm of plastic round a pilot hole | Model |
| Make a snap bead in runs on the straight sides, not as a closed ring | A closed ring can not give way at its curved ends | Model |
| State the limits of each study: flex, shrink, and wear are not in a rigid model | A clip passed a beam estimate that no print tested | Model |
| After each cut, look for walls under about 0.4 mm | A cut round a screw boss left a wall of 0.11 to 0.21 mm. It split | Print |
| Print a coupon of the joint between the shells before you fix the case width | Thin rims tore off at two widths. No one has a proven fix yet | Print |
| Move the case to clear a part. Never cut the model of a part to hide a clash | A cut part passes the check and not the build | Policy |
| Take part places from the board files, never from typed copies | A cable check passed on old part places. The true result was a clash | Model |
| Vary the length and fold of a flexible part before you move a board for it | A rigid model of it gave small false touches | Model |
| Take drawing sizes from the model, and fail the build on a mismatch | A print drawing kept six old figures | Model |
| Run each cut past the face that it meets | Cuts that ended on a face left hundreds of bodies with no volume | Model |
| Count the bodies and the open edges of each exported mesh by script | A wider rim left a second, empty body in one shell | Model |
| Check each moving part, cable, and plug on every frame of a motion | End poses passed while screws went through a shell | Model |
| Cut a section through every snap clip | One clip had no hook | Model |

## Traps in `OpenSCAD`

| Trap | Fix |
|---|---|
| `use` does not carry `$fn` | Set `$fn` in each file that uses the model |
| `use` gives modules and functions, not variables | Share a value file, or check for drift |
| A moving image tag can change a mesh | Pin the image by digest |

## Print: Check the sliced file

The slicer does not print the model. Check its output.

| Rule | The fault that taught it | Proof |
|---|---|---|
| Choose the print orientation before you design ribs and lips. Write it in one file | Orientation sets layer direction and support | Slice |
| Give slopes 45 degrees or more, so that they need no support | A mating face printed half on support | Slice |
| Check how full each screw boss prints | Bosses printed 66 percent full. More infill on the bosses only fixed it | Slice |
| Change only infill in a local modifier, not the wall count | A wall setting in the modifier broke the wall loops of the shell | Slice |
| Make a lip more than 2 or 3 layers high | A low lip prints and is weak | Slice |
| Keep walls at 1 mm or more, and chamfer knife edges | Thin tips and the last 0.1 to 0.3 mm of an edge did not print | Slice |
| Expect holes a little under size | Tool paths differ from the model by about 0.05 mm | Slice |
| Block support out of ports and slots, then check the bridges | Support filled small openings | Slice |
| Never overlap two exact copies of a mesh | The slicer printed nothing where they met | Slice |
| Check a support file by itself for beads over air | A check that looked only at slicer supports passed files that failed on the printer | Print |
| Keep your own added pads out of the reference slice | The reference grew with the change, so each area number was wrong | Slice |
| Close thin slits in the slicer one part at a time | The setting that fixed one shell fused 9 gaps on the other, one at a snap clip | Slice |
| Check how much of each thin edge the brim touches | The slicer brim touched 4 to 8 percent of some thin strips | Slice |
| Keep supports inside the shell apart from supports outside it, on every layer | Joined supports are hard to remove | Slice |

## Print: Supports and the plate

| Rule | The fault that taught it | Proof |
|---|---|---|
| Test support removal on a coupon | Default tree supports came off in large sheets, left pieces in crevices, and marked the ribs | Print |
| Let each support piece come out straight, into open air | Trapped supports are hard to remove | Slice |
| Expect thin ribs, lips, and rims to tear off with supports | Ribs, a lip stub, and rims of 1.0 and 1.4 mm tore off | Print |
| Give thin supports time to cool: slow them, and give each layer a least time | Thin trunks with layers under 1 s came out as loose loops. The cause is not proven | Print |
| Make a support wall two lines wide | A wall from 0.42 to 0.7 mm prints on itself with too much plastic | Slice |
| Give a narrow strip that stands alone on the plate a brim | Small strips did not print | Print |

## Print: Run the printer

| Rule | The fault that taught it | Proof |
|---|---|---|
| Never start a print without the yes of the owner. First check by camera: the plate sits in place with nothing on it, and the printer is idle | A print uses material and a machine that moves | Policy |
| Drive a printer through one control path only | Two controllers can act on one machine at once | Policy |
| Do not read a `complete` status as a good print. Look at the part | A part came loose and ran into strands. The printer still reported success | Print |
| A camera that sends pictures does not judge them | The watch sent each picture and did not flag the moved part | Print |
| Clear and wash the plate between runs | Parts came off the plate. The cause was never isolated | Print |
| Prime after the purge if the start code retracts | A first line stayed dry for about 25 mm | Print |
| Do not tie support pads to thin rims of the part | The rim tore off with the supports | Print |
| Look at pictures during the print, with the head parked out of the way | The head hid the part | Print |
| Tune wall overlap on a coupon to close pinholes | More overlap removed most pinholes where a top meets a wall | Print |

## Coupons

A coupon is a small test piece cut from the real shell.

| Rule | The fault that taught it | Proof |
|---|---|---|
| Print coupons before a full set | A coupon takes about 20 minutes. It found that a rim tears off | Print |
| Cut coupons from the real shell, with a raised id on each | A generic test shape does not have the real faces and supports | Model |
| Change one value at a time | Three values changed in one run, so the success had no known cause | Print |
| Write down each result, and the state of the bed and filament | No one can use a result that has no record | Print |
| Use a coupon for each screw boss, and drive the screw several times | A hand calculation gave a margin under 1 for one plastic | Model |

A fit belongs to one process. A value for filament printing does not carry to resin or powder
printing. Print a test pair for each process.

## Pictures

| Rule | The fault that taught it |
|---|---|
| Show the printed surface, built from the sliced file, beside the ideal model | The ideal render hides layer steps and support scars |
| Mark each picture of a thing that does not exist yet | A render reads as a photo |
| Do not claim light, fit, or strength from a render | A render proves none of them |
| Rebuild meshes from the commit that you render, and name that commit | Films made from old meshes needed a second run |
| Open each output. Do not trust the exit code | A step deleted a file, failed to make it again, and passed |
| Give square views too, with titles that say what they show | A perspective view alone hides a fit |
| Take positions in drawing scripts from the board files | A typed position showed a fault that did not exist |
