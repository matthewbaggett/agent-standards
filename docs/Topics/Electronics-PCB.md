# Electronics and circuit boards

Rules for a project with a Printed Circuit Board (PCB). Each rule has the fault that taught it.
Import this page only in a project with a board. The case has its own page,
[Enclosures.md](Enclosures.md).

## How far to trust this page

The rules come from one handheld device project. Its owner asked for them here before a second
project confirmed them.

**The project has no board yet.** No rule about a real board has proof from hardware.
The faults came from data sheets, design tools, and models.

## Standing rules for an agent

| Rule | The fault that taught it |
|---|---|
| Never claim a physical result. A person solders, measures, and orders | A model that passes each check still has no measured part |
| Say what proves a value: a guess, files that agree, a data sheet, or a measured part. Write "verified" for the last one only | Two files agreed on a size that no person had measured |
| A person gives the word to order. An agent does not order | An order costs money, and no one can undo it |
| Give one writer to each design file. Give shared files, such as libraries and scripts, to one lead | Git can not merge a binary design file, and two writers clash on a shared one |
| When you test firmware on a model of a chip, say that a pass agrees with the model only | A model is one reading of the manual. Wake time, current, and bus timing need a board |

## Shared facts

| Rule | The fault that taught it |
|---|---|
| Keep each shared size in one file, with its source. Check each copy in code | The design tool said 1.6 mm thick. The case model used 1.0 mm |
| Derive each keep-out and height limit from the case model. Do not type them in | Copied keep-outs went stale in days and gave 41 findings |
| Draw the case again in each check run | A stale copy of the case passes a board that no longer fits |
| Check in both directions. A board number inside the case model must match the board | The case held its own copy of socket and connector places |
| Run in continuous integration (CI) each check that you trust | A clash check had 16 findings with no reason. The pipeline did not run it |
| Give a written reason to each accepted finding. Fail on a finding with no reason | Of those 16 findings, 13 were real faults |
| Plant a fault and see the check fail before you trust it | A check that never failed proves nothing |
| Write derived limits back to the file that the board script reads | A later rebuild would restore the old keep-outs |
| Compare keep-outs both ways: drawn but not needed, and needed but not drawn | Old areas stay, and new parts of the case have none |
| Check heights with the real three-dimensional shape, not a box round the footprint | Boxes reported clashes at socket corners that the shapes do not have |
| Record each clearance that rests on a model that no one has confirmed | One cable model was wrong, so one clearance is in doubt |
| Prove that a check reads its input | Height layers with no name were never read. That check compared nothing |
| Delete the old outputs before each check run, and fail on an error, not only on a warning | A script searched the log for warnings. A failed assert wrote an error, so it measured the mesh of the run before |
| Run the design rule check after the three-dimensional fit check | A socket moved to clear a battery passed the fit check. The rule check found three pads in a screw notch |
| Give a connector its body size in a fit check, not its courtyard | A courtyard 17.1 mm long stood for a body of 14.1 mm, and gave false clashes |
| Check a part with each height limit at or over its height, starting at the smallest | A placer used the limits under the part height. It checked a 0.9 mm part with the 0.5 mm layer only |

## Choose parts and rails

| Rule | The fault that taught it |
|---|---|
| Compare the default start order of a Power Management Integrated Circuit (PMIC) with the rail order that the processor needs | A standard PMIC started 3.3 V with the core rails. The processor data sheet says that this can damage it |
| For each bus or supply that leaves a powered part, ask what a device with no power does to it | A plugged module with no power would hold the I2C bus low, and could feed current back into the pads |
| Check each pin limit with its rail off. A pin that goes to a switched rail moves with it | A sensor select pin sat on a switched rail. The limit of that pin follows another rail |
| Confirm in the reference design that a pad does the job. A pin list is not enough | A pad pair looked free for I2C and did not support that port |
| Keep signals off the boot strap pins | A data line sat on a pin that selects the boot mode |
| Check that a wake line goes to a pin that can wake the chip | An interrupt pin could not wake the processor from deep sleep |
| Wire each unused converter as the data sheet shows, or prove that it is off by default | Two open converters started by default. Their low voltage guard then turned off the whole PMIC |
| Find the default charge current. Plan the order of first power and first firmware around it | A blank controller leaves the charger at its default. Fit no cell before you flash it |
| Give each programmable chip a way to flash it, and test that way on a bench first | A flash path over one wire and a long cable is still not proven |
| Check each supply pin, each bus pull-up, and each connector pin order before layout | A first review found a supply pin with no supply, no pull-ups, and a reversed socket |
| First prove that an imported design matches its source. Then fix its faults | An import copies each fault of the source |

## Footprints and data sheets

| Rule | The fault that taught it |
|---|---|
| Compare each footprint with the drawing of the maker | Four sensors sat 180 degrees wrong. Two Light Emitting Diode (LED) footprints did not match |
| Read the data sheet of the part that you fit, not of a near relative | The file held the sheet of a sibling chip with one different pin |
| Do not trust a three-dimensional (3D) model for height or for pin 1 | A socket model was 3.25 mm high. The data sheet view gave 3.16 mm on a 0.08 mm stand-off |
| Date each stock and price claim. Check again on the order day | A part number from a web search showed no stock |
| Check that the footprint size matches the order code. Say if a size code is metric or imperial | Two coils with a 0201 order code had a footprint of the 1608 metric size, which is 0603 imperial |
| Before you design around a chip, check that the assembler has stock you can buy. A part page is not stock | A board used a main chip with no stock and a large least order. Its power chip had one left |
| Read the pin table again when you move to another package of the same chip | A small package of one switch numbers its pins in a new way. A check caught it in time |
| Copy a published antenna exactly, and tune it in the closed case | A case, a battery, and a screen near an antenna all shift its tune |

## Connectors and flat cables

| Rule | The fault that taught it |
|---|---|
| Count the ways before you choose the connector | 14 ways could not carry the split. 24 ways hit the battery. 22 ways forced a shared serial bus |
| Count the current of each contact, ground returns included. Use the data sheet of the exact socket, and its lower rating when all contacts carry current | One supply contact had a margin of 9 mA. A first table used the sheet of another socket series |
| Check the pin count direction of both sockets, and the contact side of the cable | Two sockets counted in opposite directions. Pin n met pin 15 minus n |
| Compare the cable with what the socket maker asks for: bare contact length, stiffener length, and thickness | The planned cable had 3 mm of bare contact and 4 mm of stiffener. The socket needs at least 3.5 and 4.5 |
| Draw the cable route in the case model again after a part moves to the other face | A moved socket put the cable through other parts |
| State a value as a guess when no data sheet gives it, such as the bend radius | The cable data sheet gave no bend radius |

## Layout and scripts

| Rule | The fault that taught it |
|---|---|
| List the scripts that rebuild a board. Do not run them after hand work | A rebuild script strips the hand routing |
| Count the open links before and after a new step in front of the autorouter | Wiring short links and ground vias first left about 95 links open |
| Gate each board commit on the Design Rule Check (DRC) of the saved file, with no new zone fill, and on the schematic match | The fab export does not fill zones again. A check that did passed, and the export held 5 errors |
| Fill and save zones with one pinned version of the design tool, before the check | A stale fill showed 192 false errors. A fill with another patch release left 2 copper slivers |
| Compare the via count of each net before and after a scripted edit | New copper over a ground via renamed the via to a signal net on save |
| Run the connection check after each nudge | A moved power trunk cut off a pad that it touched by overlap only |
| Route a differential pair as one object, and give it the path first | Tuning one line alone forced a second layout beside its partner |
| Match pair lengths after the corners are round, and again after each edit | A pair that matched before the rounding did not match after it |
| Leave a pad from an end, and keep a via clear of the pad | Tracks that ran along a pad side left narrow slits in the copper |
| Leave room for half the track width past each end near a keep-out | The round end of an antenna feed went into a no copper area |
| Stitch ground vias last, after the signal routes | Islands that the fill removes look like voids. Some had no room for a via |
| After a script saves a board, compare the project settings file and restore it | A save rewrote the net classes, and one check ran with the wrong classes |
| Plot the copper after a clean check. Look for notches, slots, and stubs with code | A board with 52 notches passed the design rule check |
| Give a home-made router every clearance rule, holes included | It used the copper gap only and made 15 hole errors |
| Reroute one net, then try its neighbours as a small group | One net stayed 19.8 mm long alone, and fell to 9.7 mm in a group |
| Do not reroute by machine a net whose width changes along its run | One width for the whole net changes its current limit |
| Check the labels after a part moves or grows | Two labels ran under parts, and the check did not report them |
| Run the check at all severities, and drive the warnings to zero. Match library footprints to the board, and sync fields from the schematic | Over 100 old warnings on each board hid real faults |
| Keep a copy with sharp corners as the edit source. Round the corners from it, and check again | Someone rounded the corners in place. The next edit first needed curve fitting to undo it |
| Check the polarity and pin 1 marks after a silkscreen cleanup | A cleanup removed marks from 48 footprints, some of them polarity marks |
| Commit a file upgrade of the design tool alone | A newer tool rewrites the file when it opens it |
| Choose a design tool that can run its checks with no window | One tool had no command line, so no pipeline could check its rules |
| After a move between tools, compare order numbers, values, and rules | A trial import kept places and nets. It lost order numbers, values, and rules |

## Before an order

Decide the assembly tier before layout. The smallest part and the use of both faces set it. At
one maker, a 0201 part forced the dearer tier.

- [ ] Compare the limits of the maker with the board: pad size, ring, part gap, and silkscreen line.
- [ ] Check that the board files, parts list, and placement files match the design.
- [ ] A person checks each part turn in the placement preview of the maker.
- [ ] Order the parts that you solder by hand on their own list.
- [ ] Check each bought part, such as a cable, beside the data sheet of the part it mates with.
- [ ] Close each open item, or get a written yes from the owner to accept it.
