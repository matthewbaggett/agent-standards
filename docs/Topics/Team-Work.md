# Team work: Lead and junior sessions

How a lead session and its juniors split work, check it, hand it over, and merge it. The problems
come from one hardware and firmware project. Import this page only when more than one session
works on a project. The forge rules are in [VCS.md](VCS.md). The roles of a room are in
[Dev-Session.md](Dev-Session.md).

## Split

| Rule | Detail |
|---|---|
| One owner for each area | For example: case, routing, printer, renders, merges |
| One writer for each file set | A change in another area goes to its owner, with the exact change |
| One lead keeps the shared files | Schematics, libraries, scripts, shared pages |
| Start the work that others depend on first | Limits and formats come before the work that uses them |
| Agree a format before two sides write code | Write the design note and the spec first. Name and hold each part that waits on the owner |
| Give each junior a worktree, a written work list, and a gate | Put the room rules in the first brief, not later |
| Share long notes in one folder | Messages carry a pointer, not the whole text |

## Check

| Rule | Detail |
|---|---|
| Measure the baseline again before you plan | Old notes go stale |
| A report is not proof | The lead runs the checks again on the merged files |
| Run the gate on the newest commit | Run it where the pipeline runs it, not only on your own computer |
| Say what no one tested | Turn each item that a test can prove into a test |
| Check the saved file | A tool that repairs its input while it checks hides the fault |
| Never loosen a check to make it pass | Leave a check red when the fault belongs to another owner |

## Hand over

- Send the branch, the exact commit, what changed, what you checked, and what you did not.
- Say when a newer commit is ready. The receiver takes only the named one.
- Tell the merge session before you push more to a branch that it holds.
- Send a picture with each change that a person can see.
- For a render, send the commit, the command, and what the picture must show.
- Keep a design study and its swatches off the main branch until the owner agrees.
- Show a security design to the owner before you build it. Code ahead of that answer must fail closed.

## Merge

- One session merges. It pushes one branch at a time and waits for each run to pass.
- When the main branch fails, stop all merges and read the log first.
- Run a job again only when the cause is outside the code.
- Read each commit message. A closing word can close an issue that still has open items.

## Approvals

- A download, a print, and a publish need the words of the owner.
- A yes that another session passes on does not count.
- Ask with the size and the source of a download.
- Check a large quoted approval in the transcript.
- When a guard blocks an action, report it. Do not do it another way.

## Shared heavy machines

A film, a mesh build, or a load test can run a machine hot enough to stop other work.

| Rule | The fault that taught it |
|---|---|
| Give one session the queue of long renders, and tell every session | A session that no one told still ran its own renders |
| Cap memory and processors, lower the priority, and name each container | A render with no cap helped to reset a computer |
| Stop a long job on high temperature, and let it resume | A render with no guard runs on while the machine overheats |
| Check what still runs after you stop a wrapper script, and test the guard | A script replaced during a run left it with no guard for minutes |
| Say so before a load test or a restart | A load test on the GPU stopped the render of another session |
| Check exit codes and frame counts | A stopped render showed as done |
| Stop only your own jobs | Other jobs belong to other sessions |
| Show stills, then a rough draft, and make the final film only on a yes | Open notes made a final render useless |

## Proof without hardware

- A pass on an emulator shows agreement with your model of the chip. Say so.
- When firmware uses a chip feature that the model lacks, add it to the model first, with a test.
- Ask the owner to confirm the order of physical assembly before you animate or document it.

## Problems and fixes

| Problem | Fix | Rule |
|---|---|---|
| A clearance report used old part places | Read the current files, and correct the report | Name the data behind a result. Correct a wrong report at once |
| A search for a rule found nothing, because a line break split the quote | Read the commit that added it | One search does not prove that a rule is missing |
| Each case of a test failed the same way | The test read its start state too early | When all cases fail alike, check the test first |
| A hook refused a commit chained with other steps. A later edit in that chain never ran | Do each step again | Commit in its own call. After a refusal, redo every step |
| A new session was not permitted | Use a helper agent with its own worktree | Take the allowed path, and say so |
| A tool failed on a clean copy, since a folder did not exist | The tool makes the folder | A tool makes its own folders |
| A value for a remote host stayed in the shell and broke a build | Put it on the one command | Give remote values to one command, not to the whole shell |
| A second batch deleted the output of the first | Write into the folder that exists | Check that each expected file exists |
| A screen showed a blank for a sign | Add the sign to the font | Look at the frames, not only at the test results |
| A new object on a map stood in front of another | Move it | Look at each new thing from the view of the player |
