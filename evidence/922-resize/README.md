# #922 — resizing a member's box: the UX

Taken 2026-11-30 from the real floor page (branch `feat/member-size`, commit 1ff156f), driven by Playwright (`walk.js`) against a demo fleet on the floor suite's stub box:

- **Members:** `la-familia-triage` (running, role default s), `la-familia-builder` (running, its line asks `size=l` while the box carries m) and `la-familia-reviewer` (stopped).
- **Off the roster:** `dan-claude` on the same host, at 8/16GiB/120GiB, which counts toward the room.
- **The host:** pinned at 16 CPU and 64 GiB. A fake `incus` reports a 500 GiB btrfs pool, 212 GiB used.

Every command shown in the job panels is the real `crew resize` running against that stub.

## 1. A running member whose line asks more than its box carries

![builder pending](01-builder-size-pending.png)

The line is read: what the box **carries** (4 cpu / 8GiB / 60GiB, running), what its line **asks** (size=l), and **PENDING** in amber because they differ. The presets show their figures, `l` is preselected because the line names it, and the host's room sits underneath.

## 2. Choosing a size, with a graceful restart

![l chosen, restart ticked](02-builder-l-with-restart-chosen.png)

Picking a preset fills the custom fields with its figures; typing a figure picks *custom*. The restart option only appears for a running box.

## 3. The plan first

![plan](03-builder-plan.png)

**Show the plan** runs `crew resize la-familia-builder --size l --restart --dry-run` as a floor job. The confirm button names exactly what will run, and the collector refuses a confirmation that differs from the plan.

## 4. Confirmed: the graceful restart applies it

![resized](04-builder-resized-with-restart.png)

The same drain `crew restart` runs: the box is stopped, the line's size is applied while it's stopped, and the box is started again. The read-back says it now carries 8 cpu / 16GiB / 120GiB.

## 5. The page re-reads itself when the job ends

![after](05-builder-after.png)

No PENDING mark any more, and the host's running memory went from 44% to 56%.

## 6. A stopped member takes a custom size at once

![reviewer stopped](06-reviewer-stopped.png)
![custom plan](07-reviewer-custom-plan.png)
![custom applied](08-reviewer-custom-applied.png)

No restart is needed or offered: a stopped box takes the size at once, and it applies when the box next starts.

## 7. Refused before anything is written: a smaller disk

![refused](09-refused-smaller-disk.png)

`s` (30GiB) against a box carrying 80GiB fails in the plan, and the page says there's nothing to confirm. No local storage driver shrinks a root disk.

## 8. Phone width (412 px)

![phone](10-triage-size-phone.png)

## The full member page

![member page](00-builder-member-page.png)

## `crew host`, before and after

Before ([crew-host-before.txt](crew-host-before.txt)):

```
host: 16 cpu · memory 64GiB (35GiB available) · pool default 500GiB (212GiB used)

  box                        state     cpu   memory     disk  its line asks
  la-familia-triage          running     2     4GiB    30GiB  the same (role default)
  la-familia-builder         running     4     8GiB    60GiB  8 cpu / 16GiB / 120GiB — PENDING, applies at its next restart
  la-familia-reviewer        stopped     4     8GiB    60GiB  the same (role default)
  dan-claude                 running     8    16GiB   120GiB  (not on this fleet's roster)

allotted, every box:  cpu 18 of 16 · memory 36GiB of 64GiB · disk 270GiB of a 500GiB pool
allotted, running:    cpu 14 · memory 28GiB of 64GiB
```

After ([crew-host-after.txt](crew-host-after.txt)):

```
  la-familia-builder         running     8    16GiB   120GiB  the same (size=l)
  la-familia-reviewer        stopped     6    12GiB    80GiB  the same (size=6/12GiB/80GiB)

allotted, every box:  cpu 24 of 16 · memory 48GiB of 64GiB · disk 350GiB of a 500GiB pool
allotted, running:    cpu 18 · memory 36GiB of 64GiB
```

The CLI verb behind all of it:

    crew resize <box> [--size s|m|l|xl|default] [--cpu <n>] [--memory <size>] [--disk <size>]
                      [--restart [--force-after <hours>]] [--force] [--dry-run]
