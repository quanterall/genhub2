# D1: dehost's cost is the host index's load, not the alignment

Status: **open**, 24 December 2026. Measured; no decision taken. Related: the mapped sketch file
([`acceptance/RESULTS.md`](../../acceptance/RESULTS.md), section 8), which was the same shape of problem one order
of magnitude smaller.

## Context

`dehost` (FS 3.2, 3.4) removes the human read pairs before anything else sees them, and runs at the lab only
because its input is patient data. It is the first step of every `reads` job. The default method is Hostile with
its index of the T2T human genome and HLA alleles, masked where it resembles RefSeq viruses and phages; the index
file on genhub2.quanterall.com is **7,722,923,076 bytes**.

Measured on the build host (119 GB, with the site and other services running), minimap2 2.24 with `-ax sr -t 4`
against that index, reporting its own timings:

| read pairs | index loaded at | total | peak RSS |
| --- | --- | --- | --- |
| 200 | 13.350 s | 14.342 s | 7.77 GB |
| 20,000 | 13.707 s | 15.036 s | 7.78 GB |
| 200, under memory pressure | 20.525 s | 42.911 s | 6.34 GB |

**A hundred times more reads cost 0.7 s.** The load is 91 to 93 per cent of the task, and it is paid again for every
sample: `gh_pipeline:tasks(dehost, ...)` emits one task per job, and a `reads` job holds exactly one pair. A lab
running 24 samples spends about five and a half minutes loading the same index 24 times.

Two details worth keeping:

- **It is not simply disk reading.** minimap2 reports a CPU fraction of 0.48 while loading, so about half of those
  seconds are its own work building the index in memory and the rest is waiting. The two warm runs above are
  back to back and differ by 0.36 s, while this host holds 12 GB of page cache against 99 GB in use, so the index
  cannot be relied on to stay cached either.
- **What was measured is the minimap2 stage alone.** The default path runs `hostile clean --aligner minimap2
  --index ...`, which runs minimap2 underneath with the same index; the task then also runs samtools. So the
  numbers above are the load, not the whole task, and `gh_dehost:resources/1`'s `memory_mb => 12000` is not shown to
  be too generous by a 7.78 GB peak in one stage of it.

## Why there is no setting that fixes this

Batching several samples into one invocation would pay the load once for all of them. It cannot be done inside a
job: a `reads` job carries one pair (`[R1, R2] = [valid(R) || R <- V]`). Batching therefore has to happen **across
jobs**, and the job service has no layer for it -- each job runs its steps independently through `gh_jobs:run/1`.
Adding one means a queue that holds dehost tasks from several jobs, releases them as a single task, and splits the
result back per sample.

That is not only an architectural change. Two things follow from it that are not ours to settle here:

1. **It trades away per-sample isolation.** One task per sample is what makes a crash fail one sample and gives each
   sample its own provenance record. A batch fails together and is one record covering several samples.
2. **It puts several patients' reads through one OS process.** Dehost is the step that exists because its input is
   patient data. Whether samples may share a process is a data-handling decision for whoever operates the lab, not
   a performance trade-off.

## The options, with what each costs

| option | effect | cost |
| --- | --- | --- |
| batch across jobs | one load for N samples; the only option that removes the repetition | a queue in the job service, batched provenance, and the two decisions above |
| a smaller Hostile index | the load falls with the file | changes the method; needs revalidating against Hostile's published claims about keeping viral reads |
| the GRCh38 minimap2 path (`host.mmi`, already in `gh_dehost`) | a smaller index | a correctness regression: the methods table keeps Hostile as the default because GRCh38's analysis set contains EBV and removes viral reads |
| tune `resources/1` so more dehosts overlap | the loads overlap instead of serialising, without touching the method | needs the whole task measured first, not one stage of it; the 12 GB reservation may be right |
| nothing | correct, and slow in proportion to the samples | five and a half minutes per 24 samples, at the lab |

minimap2 2.24 has no option to map the index instead of reading it, and no server mode, so the fix that worked for
the sketch file is not available here: that code is ours, this is not.

## Decision

None yet. The measurement is recorded so the next person does not have to take it again, and so that a change to
this step is argued against numbers rather than against an impression of where the time goes.
