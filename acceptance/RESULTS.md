# Phase A acceptance: results

GenHub2 on one node (an NVIDIA DGX Spark, 10 of its 20 cores), with PQCF's local executor, 14 November 2026.
Results file: [`results/phase-a-dgx-spark-2026-11-14T0031Z.json`](results/phase-a-dgx-spark-2026-11-14T0031Z.json).
How it is run: [`run.sh`](run.sh) and [`gh_acceptance.erl`](gh_acceptance.erl). The genomes it used are listed in
[`held-out.tsv`](held-out.tsv) and [`sars-cov-2.tsv`](sars-cov-2.tsv).

**All 20 checks hold.**

## Reference database

All 19,607 complete viral genomes in NCBI RefSeq, from NCBI Datasets, each labelled with its species, genus and
family from NCBI Taxonomy. They are sketched with MinHash (K = 21, 1,000 hashes a genome; Mash, Ondov et al. 2016,
[doi:10.1186/s13059-016-0997-x](https://doi.org/10.1186/s13059-016-0997-x)).
The snapshot (13 November 2026), its accession list, checksums and how to check a rebuilt copy:
[REFERENCE-DATA.md](REFERENCE-DATA.md).

## 1. The SARS-CoV-2 example (FS section 13)

| input | result | time |
| --- | --- | --- |
| NC_045512.2 (Wuhan-Hu-1) uploaded as a genome | *Betacoronavirus pandemicum*; 0 mutations against itself; lineage B, clade 19A | 1.4 s end to end |
| reads: 20,000 pairs simulated from the GenBank genome PX916490.1 (BQ.1.1; its record names Bulgaria), plus 20,000 human pairs (GRCh38 chr1:150-160 Mb) | all 20,000 human pairs removed and all 20,000 viral pairs kept; consensus at 200x depth covers 99.2% of the genome and equals the source at every called base; *Betacoronavirus pandemicum*; lineage BQ.1.1 | 49 s, of which 47 s is loading the 8.7 GB human index to remove human reads |

Each step is a PQCF task, and its result is stored in Mnesia with its provenance record: the task's hash, the code's
checksum, the node and the times.

## 2. Held-out genomes from NCBI Virus

- **The set:** 600 GenBank genomes requested, 20 each from 30 viruses that matter to Bulgarian labs, including
  Crimean-Congo haemorrhagic fever, West Nile, tick-borne encephalitis and Dobrava-Belgrade viruses. None is a
  RefSeq record.
- **Left out:** 3 genomes identical to a RefSeq genome, and 4 that NCBI Datasets did not return. 593 were
  classified.
- **The call:** the species of the nearest RefSeq genome by Mash distance.

| | species | genus | family |
| --- | --- | --- | --- |
| all 593 | 564 (95.1%) | 572 of 573 (99.8%) | 591 (99.7%) |
| high confidence (identity >= 0.95): 275 | 274 (99.6%) | 100% | 100% |
| medium (0.85-0.95): 185 | 182 (98.4%) | 100% | 100% |
| low (< 0.85): 132 | 108 (81.8%) | 100% | 131 (99.2%) |
| unclassified (no shared hashes): 1 | 0 | 0 | 0 |

The 29 species misses:
- **18 are hepatitis E naming:** NCBI files these GenBank genomes under the species node "Hepatitis E virus", while
  the RefSeq genome carries the current ICTV species name, *Paslahepevirus balayani*. GenHub2 named the right virus,
  but the labels differ. The table counts them as misses.
- **5 tick-borne encephalitis genomes** were nearest to Spanish goat encephalitis virus (identity 0.80-0.85).
- **4 rotavirus A segments** were nearest to rotaviruses of other species, all at low confidence.
- **1 rabies genome** was nearest to another lyssavirus.
- **1 human metapneumovirus genome** shared no hashes with any reference.

These are the limits of nucleotide MinHash for divergent genomes. A protein-level classifier was added for them
(section 2b).

Classifying the 593 genomes took 0.55 s.

## 2b. Classification by proteins, for MinHash's weak calls

Every held-out genome was also classified by its proteins: DIAMOND blastx (Buchfink et al. 2021,
[doi:10.1038/s41592-021-01101-x](https://doi.org/10.1038/s41592-021-01101-x)) against all 720,495 proteins of the
complete RefSeq viral genomes. Each region of the genome votes for its best hit's species by bit score.
- **The protein database:** for genes without a protein record (among them the rabies and Zaire ebolavirus RefSeq
  genomes), NCBI's protein file holds the coding sequence; those 1,462 records are translated (standard code).
- **The combination:** GenHub2 uses the protein call where MinHash's is low or missing, and MinHash's elsewhere.

| species right | MinHash alone | proteins alone | combined |
| --- | --- | --- | --- |
| all 593 | 564 (95.1%) | 547 (92.2%) | **572 (96.5%)** |
| MinHash high confidence: 275 | 274 | 255 | 274 |
| MinHash medium: 185 | 182 | 183 | 182 |
| MinHash low: 132 | 108 | 108 | **115** |
| MinHash unclassified: 1 | 0 | 1 | **1** |

- **Family:** right for all 593 when combined, up from 591.
- **Proteins alone are worse at high confidence:** closely related species share near-identical proteins, which is
  why the protein call only replaces MinHash's weak calls.
- **Time:** the protein search of all 593 genomes took 34 s.

## 3. 1,000 SARS-CoV-2 genomes: our mutations against Nextclade's

The genomes: the 138 complete SARS-CoV-2 genomes whose GenBank records name Bulgaria (Entrez `Bulgaria[All Fields]`),
and 862 published in June of 2020-2024 (197 Pango lineages). Mutations against Wuhan-Hu-1 come from minimap2 (Li 2018,
[doi:10.1093/bioinformatics/bty191](https://doi.org/10.1093/bioinformatics/bty191)). They are compared with
Nextclade's (Aksamentov et al. 2021, [doi:10.21105/joss.03773](https://doi.org/10.21105/joss.03773)), genome by
genome.

- **885 of 1,000 genomes have identical substitutions.** Of the 843 genomes Nextclade rates "good", 745 are
  identical.
- **The 104 differing substitutions in the good genomes all lie at known aligner differences:**
  - **96 at the genome ends.** minimap2 clips mismatches at the ends of an alignment, while Nextclade aligns to the
    end.
  - **8 within 10 bases of an indel**, where the two aligners place the same change differently (for example around
    the 9-base deletion at 28362-28370).
  - None lies elsewhere.
- **Time:** 1.5 s for our mutations, 5.1 s for Nextclade.

## 4. The specification's targets (FS 3.5), measured

| target | measured | |
| --- | --- | --- |
| a 10 MB upload processed in under 5 s | 4.5 s for 327 genomes (9.99 MB): validate 0.17 s, classify 0.50 s, mutations 1.04 s, lineage 2.80 s | met |
| 1,000 sequences classified in under 60 s | 0.69 s (10 PQCF tasks of 100 genomes) | met |
| trees of 1,000 sequences in under 5 minutes | neighbour-joining (Saitou and Nei 1987, [doi:10.1093/oxfordjournals.molbev.a040454](https://doi.org/10.1093/oxfordjournals.molbev.a040454)) of the 1,000 genomes and the reference: 4.0 s | met |
| (no target) maximum likelihood | FastTree 2 (Price et al. 2010, [doi:10.1371/journal.pone.0009490](https://doi.org/10.1371/journal.pone.0009490)), 10 threads: 703 s | measured |

Separate timing runs of FastTreeMP on the same alignment:
- default options: 690 s;
- `-nosupport`: 550 s;
- `-nosupport -fastest`: 488 s.

A maximum-likelihood tree of 1,000 complete SARS-CoV-2 genomes therefore takes 8-12 minutes on 10 cores. Speeding
that up is work for later phases: the trees could be spread over the federation, or a new genome could be placed in
an existing tree.

**Reproducibility:** both trees came out byte for byte the same in two runs (Newick SHA-256 `b06e5e9f...` for
neighbour-joining, `4c441ab1...` for FastTree).

## 5. The gateway, MQTT, exports and monitoring (FS 3.1, 4.2-4.4, 5.4)

[`gh_gateway_check.erl`](gh_gateway_check.erl), run by [`run_gateway.sh`](run_gateway.sh) against EMQX 5.8.9, on a site
with no earlier jobs.
- **18 November 2026, with accounts, placement, aggregates, sharing, metrics, Beacon, alert settings and one's own
  account, and the structure viewer's link:** **all 48 checks hold**
  ([`results/gateway-dgx-spark-2026-11-18T2223Z.json`](results/gateway-dgx-spark-2026-11-18T2223Z.json); the check of
  encryption at rest in `warn` mode: this test machine's disk is not encrypted).
  - The 13 below now run as an analyst who logged in through the API.
  - 8 more cover accounts and the audit log (at the end of this section).
  - 1 covers placement: the site's SARS-CoV-2 tree is built from phase A's 1,000 public genomes, and the genome
    job places its genome in it (step `place`, UShER). Wuhan-Hu-1 lands in lineage B with parsimony 0, with 7
    equally good placements among identical genomes.
  - The first run found that UShER does not place a genome named like a sample already in the tree (here the
    reference itself). GenHub2 now gives each genome a name of its own for UShER, and maps the results back.
  - 5 cover the aggregated counts of phase D at the site: the genome job is uploaded with a region and collection
    date ([RESULTS-PHASE-D.md](RESULTS-PHASE-D.md), "At a site").
  - 8 cover sharing (below).
  - 5 cover Beacon (below).
  - 2 cover the structure viewer's link (`gh_viewer`, TechUPGRADE's external integration protocol v1, Ed25519):
    - it is signed and short-lived, for the genome with A23403G, and carries `S:D614G`;
    - it is verified with the public key and the entry point's address alone, as the viewer verifies it;
    - it is checked as the viewer checks it, and carries no job or sample names;
    - an unknown genome is refused, researchers get no link, and every link is audited.
  - 3 cover one's own account:
    - one's sessions are listed, and the others ended;
    - a password change is refused with a wrong code and done with the right one;
    - an admin's reset ends the user's sessions and gives a new password and one-time secret;
    - all of it is audited.
  - 2 cover alert thresholds and notifications: only an admin changes them, values are checked, and changes are
    audited. Each new lineage of the merged counts is published once on `genhub/alerts`, as it appears: B when the
    genome job with metadata is first counted, then Z.9 with the other site's import.
  - 1 covers the metrics for Prometheus (`/metrics`): refused without the scrape token or with a wrong one, served
    with it, with counts only (no user, job or genome names).
- **14 November 2026, before accounts:** all 13
  ([`results/gateway-dgx-spark-2026-11-14T0102Z.json`](results/gateway-dgx-spark-2026-11-14T0102Z.json)).

- **The page:** the page and its script are served.
- **A job through the API:** NC_045512.2 is uploaded and analysed. It comes back as *Betacoronavirus pandemicum*;
  the job is listed, and the uploaded file is served back unchanged.
- **MQTT:** an outside subscriber to `genhub/#` received the job on the specification's topics:
  `genhub/sequences/new`, `genhub/tasks/status`, `genhub/results/classification` (which names the species),
  `genhub/results/mutations`, `genhub/results/knowledge` and `genhub/alerts`.
- **WebSocket:** the browser's WebSocket received the same topics.
- **A job requested on MQTT:** a message on `genhub/sequences/new`, published as a sequencer's integration would,
  started a job, and it finished.
- **Exports:** the CSV names the species, the PDF is a PDF, and the JSON is the job.
- **A tree job of both genomes:** it finished, its SVG is drawn, and its leaves are the reference and the two
  genomes, each named after its job.
- **Monitoring:** two SARS-CoV-2 analyses, with lineage B first seen in the first job.
- **Alerts:** the first species and the first lineage raised one alert each, for the first job only.
- **Refused:**
  - a job for a file that is not in the store: 400;
  - an unknown kind of job: 400;
  - an upload over 100 MB: 413;
  - an unknown job: 404;
  - a tree of one sequence: 400.

**Accounts and the audit log** (FS 3.1, 3.4), the 8 checks added on 17 November:
- **Without a session:** the page is served; the API and the WebSocket answer 401.
- **Refused logins and requests:** a wrong one-time code, 401; a changing request without the header
  `x-genhub2: 1`, 403.
- **Roles:**
  - an analyst cannot see the users or the audit log (403);
  - a researcher sees the site's counts, and nothing else: jobs, uploads and the WebSocket answer 403.
- **Sessions:** logout ends the session.
- **Administration:** an admin creates a user, who logs in with the one-time secret shown once; disabling the user
  ends their session.
- **The audit log** holds every kind of record the check expects:
  - the logins, also the refused one;
  - the upload, the job submissions (the one started on MQTT too, as `mqtt`);
  - the export and the file download;
  - the alerts (as `system`);
  - the researcher's refused request;
  - the user's creation and disabling, the logout.

  Its chain of 42 records is whole.

**Sharing** (FS 3.3, 3.4; phase C, the part inside a lab), the 7 checks added on 17 November and 1 on 18 November:
- **Approval:** an admin approves a dataset of the two genome jobs, with consent DUO:0000042 (general research use,
  [GA4GH DUO](https://www.ga4gh.org/product/data-use-ontology-duo/)). An analyst cannot; an unknown DUO code and a
  tree job are refused.
- **Through GA4GH DRS** ([GA4GH](https://www.ga4gh.org/product/data-repository-service-drs/)), as a researcher:
  - the dataset is a bundle of two files, `genomes.fasta` and `results.json`;
  - each file's DRS id and checksum are its SHA-256, and each download matches them.
- **Anonymised:**
  - the genomes are renamed after the dataset (`<dataset>-1`, `-2`), with no job id and no sample name, not even
    the reference's own;
  - the results give the week of collection (2026-W46) and the region, not the date.
- **Where and when:** the dataset reports its source (the site), its 2 genomes, their country and region (BG, BG-22)
  and the range of collection weeks (2026-W46). All of it comes from its own anonymised results.
- **Only what is approved:** a file outside approved datasets (the uploaded genome itself) is not served (404).
  Once the dataset is withdrawn, it and its files are gone (404).
- **Audit:** the dataset's creation and withdrawal, and every DRS object read and download, are in the audit log.

**Beacon** ([GA4GH Beacon v2](https://www.ga4gh.org/product/beacon/)), the 5 checks added on 18 November:
- **The test data:** a copy of the reference with one substitution, A23403G (spike D614G), analysed and shared with
  the first genome job as a new dataset.
- **As a researcher:**
  - A23403G is found (`start=23402`, 0-based as in Beacon v2), and a substitution no genome has is not;
  - the filter `lineage:B` finds the dataset;
  - the dataset withdrawn in the sharing part is never searched;
  - asked for counts, the researcher still gets yes or no only.
- **As an analyst:** the count, 1.
- **Refused (400):** no query, a bad start, a bad base, an unknown filter.
- **Listings and audit:** the approved datasets (with their DUO consent) and the lineages as filtering terms are
  listed, and every query is in the audit log.

**The page** was looked at in Chromium:
- 14 November: at 1280 px and at a phone's 390 px (no horizontal scrolling); the PDF report and the tree drawings too.
- 17 November, with accounts: the login form, an admin's page and a researcher's page, at 1280 px and 390 px. This
  found and fixed two things:
  - the analyses showed under the login form, because the layout overrode `hidden`;
  - the tree-method list was 7 px wider than a phone's screen.

  Logging out brings the login form back, and the page is exactly 390 px wide on a phone.
- 18 November, the spec's remaining page functions (FS 3.1):
  - **Manual entry:** a sequence typed as RNA (3,000 bases of Wuhan-Hu-1, with U) was validated as RNA, classified
    as SARS-CoV-2, and stored with its region and collection date. A "DNA" sequence with a U is refused in the page.
  - **Trends:** the trends table counted it by week and lineage, and the merged alerts listed its lineage as new.
  - **Settings:** an admin saved new alert thresholds; an analyst does not see the form. At 1280 and 390 px, with no
    horizontal scrolling.
  - **Interactive trees:** a neighbour-joining tree with 20 bootstrap replicates, built on the page from three
    uploaded genomes (7 leaves with the earlier runs' genomes and the reference, 4 support values). Zoom in and fit
    change the view. Finding a job highlights its genome (1 of 7). Clicking the genome opens its analysis. A reload
    keeps the tree, because the address now carries the selected job. At 390 px, no horizontal scrolling.
  - **Results, the viewer, choosing, Beacon, export:**
    - a genome with A23403G, uploaded with its region and date, shows its amino-acid change (S:D614G) and its
      mutation list (A23403G);
    - with a viewer configured, Structure view opens it with a signed link that verifies and carries no names, and
      Copy changes copies `S:D614G`;
    - an admin ticked that one analysis and shared it with two DUO codes, and the dataset shows its source, country,
      region and week;
    - Beacon found A23403G only after sharing (no before, yes after);
    - the aggregates download is a `genhub2-aggregates/1` file;
    - at 390 px, no horizontal scrolling.

## 6. The added methods, each against what it adds to

[`gh_methods_check.erl`](gh_methods_check.erl), run by [`run_methods.sh`](run_methods.sh), on phase A's data, 14 November
2026. Results: [`results/methods-dgx-spark-2026-11-14T0044Z.json`](results/methods-dgx-spark-2026-11-14T0044Z.json).
**All 9 checks hold.**

### Maximum-likelihood trees: VeryFastTree

VeryFastTree (Piñeiro et al. 2020, [doi:10.1093/gigascience/giaa055](https://doi.org/10.1093/gigascience/giaa055)) is
FastTree's algorithm, parallel.

| tree of the 1,000 SARS-CoV-2 genomes and the reference | time (10 cores) |
| --- | --- |
| neighbour-joining (gh2k) | 3.5 s |
| FastTree 2.1.11, 10 threads | 698 s |
| **VeryFastTree 4.0.5, 10 threads** | **250 s**, within the 5-minute target |

Does VeryFastTree's tree agree with FastTree's? It writes no branch of 1e-4 substitutions per site or shorter, so it
orders near-identical genomes arbitrarily and always has 991 splits. FastTree has far fewer once its zero-length
branches are collapsed. So the measure is how many of FastTree's splits each other tree contains:

| FastTree's branches shorter than | FastTree's splits | found in VeryFastTree's tree | found in neighbour-joining's |
| --- | --- | --- | --- |
| 1e-05 | 431 | 415 (96%) | 370 (86%) |
| 5e-05 | 251 | 249 (99%) | 211 (84%) |
| 0.0001 | 162 | 162 (100%) | 123 (76%) |

The Robinson-Foulds distance between the two whole trees ([doi:10.1016/0025-5564(81)90043-2](https://doi.org/10.1016/0025-5564(81)90043-2)),
592 (normalised 0.42), is almost all VeryFastTree's extra resolution of
identical genomes.

### Placement in an existing tree: UShER

UShER (Turakhia et al. 2021, [doi:10.1038/s41588-021-00862-7](https://doi.org/10.1038/s41588-021-00862-7)):
- **The tree:** a mutation-annotated tree built from 900 of the 1,000 SARS-CoV-2 genomes (a
  neighbour-joining tree, 3.2 s; building the mutation-annotated tree, 2.0 s),
  labelled with their Nextclade lineages.
- **The placement:** the other 100 genomes, every tenth, placed into it.
- **Results:**
  - all 100 were placed, in 0.8 s for all of them;
  - **69 got exactly their Nextclade lineage**;
  - 84 got their lineage or a parent or child of it (BA.5 for BA.5.2.1).

UShER labels a clade at its root by the samples it was given. 900 genomes spread over five years are thin for the
fine lineages; a site's own growing tree is what it is for.

### Lineages beyond SARS-CoV-2: Nextclade's datasets

The bundle holds 22 datasets:
- SARS-CoV-2;
- influenza HA: H1N1pdm, H3N2, B/Victoria, B, B/Yamagata;
- RSV A and B, mpox, Ebola, measles, hMPV, rubella, mumps, West Nile;
- dengue 1-4, from the community collection.

`nextclade sort --all-matches` sends each held-out genome to the best-scoring dataset the bundle holds.
- **Result:** 178 of the 593 genomes reached a dataset, and every one got a clade. **None reached another
  virus's dataset.**
- **Reached a dataset, by virus:**
  - SARS-CoV-2 18 of 18, mpox 20 of 20, RSV 20 of 20, dengue
    20 of 20;
  - Ebola 19 of 19, West Nile 19 of 19, hMPV 19 of 20;
  - measles 18 of 20, mumps 17 of 20, rubella 6 of 20, influenza B
    2 of 20.
- **Influenza:** the held-out influenza records are mostly segments other than HA, which these datasets do not
  cover. Influenza A reached none.
- **The other 18 viruses** have no dataset here.
- The first run of this check, before `--all-matches`, reached only 121 genomes. Sort's best match was often a dataset
  the bundle does not hold (e.g. `sars-cov-2/BA.2.86`).

### Host removal: Hostile against GRCh38

Hostile (Constantinides et al. 2023, [doi:10.1093/bioinformatics/btad728](https://doi.org/10.1093/bioinformatics/btad728))
uses the T2T human genome with HLA alleles, masked where it resembles RefSeq viruses and phages. The sample: 10,000
read pairs each of SARS-CoV-2, Epstein-Barr virus (NC_007605.1) and human (GRCh38 chr1:150-160 Mb).

| pairs kept | SARS-CoV-2 | EBV | human | time |
| --- | --- | --- | --- | --- |
| minimap2 against GRCh38's analysis set | 10,000 | 0 | 0 | 20 s |
| **Hostile** | 10,000 | **9,951** | 2 | 12 s |

GRCh38's analysis set contains the EBV genome, so removing reads that match it removes a human virus with them.
Hostile is now GenHub2's default.

### Amplicon primers: iVar

iVar (Grubaugh et al. 2019, [doi:10.1186/s13059-018-1618-7](https://doi.org/10.1186/s13059-018-1618-7)). The test:
- **The amplicons:** ARTIC V4.1 amplicons (98; 90 without missing bases) simulated over the
  BQ.1.1 genome PX916490.1, with every read's primer bases taken from the primer, as in PCR.
- **The genome against the primers:** it differs from the primers at 9
  sites.
- **Untrimmed:** reads carrying a primer base disagree there with the overlapping amplicon's reads, and the
  consensus leaves **9 bases N** where the genome has a base.
- **Trimmed** (`ivar trim -e`): 0 N and 0 wrong
  bases, the genome exactly.

### Mixed samples: Kraken 2 + Bracken

Kraken 2 (Wood et al. 2019, [doi:10.1186/s13059-019-1891-0](https://doi.org/10.1186/s13059-019-1891-0)) and Bracken
(Lu et al. 2017, [doi:10.7717/peerj-cs.104](https://doi.org/10.7717/peerj-cs.104)), with the prebuilt viral database
k2_viral_20241228. The sample:
- 6,000 read pairs of SARS-CoV-2, 3,000 of influenza A and 1,000 of RSV;
- 2,000 human read pairs.

| species | in the mixture | Bracken |
| --- | --- | --- |
| Betacoronavirus pandemicum | 60% | 59.6% |
| Alphainfluenzavirus influenzae | 30% | 29.8% |
| Orthopneumovirus hominis | 10% | 9.9% |

There was one false species: BeAn 58058 virus 0.7%,
almost certainly from some of the human reads. Classifying the 12,000 pairs took 0.9 s.

## 7. The joint test with TechUPGRADE's structure view

[`gh_joint_check.erl`](gh_joint_check.erl), run by [`run_joint.sh`](run_joint.sh). It tests TechUPGRADE's external
integration protocol v1, which must pass before a laboratory uses the view (their EXT-57).

**What ran:** a GenHub2 test site with the test key `genhub2-test-2026a` (Ed25519; issuer
`test.genhub2.quanterall.com`), against TechUPGRADE's test installation at `https://techupgrade2.quanterall.com`.
The site opened the view `genhub2.structures` for four public genomes:

| Genome | Dataset | Sent |
|---|---|---|
| the reference NC_045512.2 with A23403G | `sars-cov-2` | `S:D614G` only; lineage B |
| [ON544943](https://www.ncbi.nlm.nih.gov/nuccore/ON544943) | `sars-cov-2` | 65 amino-acid changes; lineage BA.2 |
| [PP_0030E57](https://pathoplexus.org/seq/PP_0030E57) | `rsv-a` | 41 changes; clade A.D.3.11 |
| [PP_002XZ5U](https://pathoplexus.org/seq/PP_002XZ5U) | `rsv-b` | 28 changes, among them F:S211N; clade B.D.E.1 |

The last three are example sequences of Nextclade's datasets: SARS-CoV-2 at tag 2026-10-28--15-04-26Z, RSV-A and
RSV-B at 2026-04-14--11-55-23Z.

- **19 November 2026, push mode: all 14 checks hold**
  ([`results/joint-push-dgx-spark-2026-11-19T2001Z.json`](results/joint-push-dgx-spark-2026-11-19T2001Z.json)).
  - **GenHub2's own checks.** Before anything is sent, each genome's link is checked here, as the viewer checks it,
    with the public key only. That means:
    - the signature;
    - `aud`;
    - the dataset;
    - the mutations signed are exactly the result's;
    - no sample or job names.
  - **Refused here:** a tampered link and an expired one.
  - **Pushed to the viewer:** each of the four hand-offs went to `/ext/push` and got a handle that opens the view.
  - **Refused by the viewer:** a tampered payload and an expired one, each signed with the test key, both with
    `400 {"error": "refused"}`.
  - **Plain HTTP:** requests to `/ext/push` and `/ext/open` are refused with 400 and not redirected. These were
    empty requests only.
  - The handles are kept out of the result file. Each is good once, for ten minutes.
  - **In a browser:** a person opened each of the four handles, and the view showed each genome's changes.
    - A handle opened a second time was refused (`no_handle` in TechUPGRADE's log), as it should be.
    - For BA.2 and RSV-B, the handles first used were opened twice, so the view was confirmed with fresh handles
      from a second run of the same test.
- **What a pass means:** the hand-off is sound. It does **not** mean the biology has been checked. That is the
  independent virologist's review of each dataset, which has not happened yet; until it has, the view says so.
- **What TechUPGRADE ran on its side:** the refusals only it can drive, such as a withdrawn key, a handle used twice,
  and what a view session may reach. Their result is published with their test.
- **20 November 2026, genhub2.quanterall.com's own key: all 14 checks hold**
  ([`results/joint-push-dgx-spark-2026-11-20T0740Z.json`](results/joint-push-dgx-spark-2026-11-20T0740Z.json)).
  - The key: `genhub2-quanterall-2026a`, issuer `genhub2.quanterall.com`, registered by TechUPGRADE as a production
    key on an installation no longer in test mode.
  - The same test as above, run with `VIEWER_KID` and `VIEWER_ISS`.
  - The site switched the view on only after this passed.
- **19 November 2026, earlier:** the same test in dry mode (nothing sent), 8 of 8
  ([`results/joint-dry-dgx-spark-2026-11-19T1937Z.json`](results/joint-dry-dgx-spark-2026-11-19T1937Z.json)).

## 8. The mapped sketch file (GH2SKT02)

A classify or screen task runs gh2k as its own program (FS 4.2: a tool's crash fails one task, never the node), so
every task read the whole sketch file and rebuilt it as a string and two vectors per reference before answering
anything. The search itself is a binary search over the sorted index. The file is now written in fixed-width
sections, each starting at a multiple of 8 bytes, and a reader maps it and uses those sections in place.

Measured on this machine (an NVIDIA DGX Spark, aarch64), 24 December 2026, on the site's own RefSeq viral bundle
(372 MB, 389,696,665 bytes; 19,607 references, 19,450,519 index entries), the same data in both formats, five runs
each with the page cache warm for both files. The queries are three complete genomes from the site's own test set,
and the same three repeated to 300; the first row answers none, so it is the cost of opening the file alone.

| queries | before | after |
| --- | --- | --- |
| none (the file alone) | 0.45, 0.41, 0.43, 0.41, 0.36 s | 0.00 s, five times |
| 3 genomes | 0.46, 0.46, 0.39, 0.43, 0.42 s | 0.01 s, five times |
| 300 genomes | 0.42, 0.40, 0.47, 0.47, 0.51 s | 0.05 s, five times |

Resident memory, either format and whatever the queries: 764 MB before, 119 MB after for the 3 genomes and 129 MB
for the 300. A screen of 40,000 simulated read pairs (`gh2k simulate`, seed 7) went from 1.23 s to 0.22 s at 96 MB.

**The first row is the whole of it:** answering nothing cost what answering 300 genomes cost, so what the second
bought was the file, not the search.

**With the cache under contention** the same measurement on the same files gave 0.94 to 1.25 s before, against 0.02
to 0.12 s after; those are the figures in the commit that made the change. Which of the two a site sees depends on
what else the machine is doing to its page cache. The figures above, taken with nothing else running, are the
narrower and the fairer ones.

- **The answers do not change.** Every line above is byte for byte what the format before it gives, checked against
  the gh2k built before this change as well as the one built after it. The 0.22 s left in screen is the sketching of
  40,000 reads, which is the work itself.
- **What cost the second:** not the search but the load, paid once per task and again for every task. Spreading a
  job over more PQCF tasks therefore multiplied it: ten tasks meant ten loads and about 7.5 GB, where one meant one.
  Sharding a classification is worth measuring only now.
- **The resident cost is shared.** The pages are the kernel's page cache, so the tasks running on a node share them
  instead of each holding a copy, and what a task keeps of its own is the pages its queries touch.
- **Older bundles still load.** A file in the format before it (GH2SKT01) is read by parsing it, as before.
  `gh2k remap IN OUT` rewrites one in the mapped format without re-sketching the reference genomes (2.4 s for the
  372 MB bundle above): the references, their hashes and their order are copied as they are, so a query's hits and
  distances do not change. The rewritten file is a different file, so the bundle's content hash changes, and a site
  adopts it as it applies any reference change, with the site stopped.

## 9. Classification against a known divergence

Section 2 measures the species calls against NCBI Virus's labels, and puts the 29 misses down to the limits of
nucleotide MinHash for divergent genomes. That is an inference from the misses it happened to see. With
`gh2k mutate` (`native/gh2k/src/evolve.rs`) the divergence is set rather than observed, so the limits can be
measured instead.

Four genomes were substituted along branches of 0 to 0.3 substitutions a site under Jukes and Cantor's model, three
seeds each, and classified against the site's own RefSeq bundle: 96 classifications, which the mapped sketch file
(section 8) makes a few seconds' work. The genomes are Wuhan-Hu-1 with one substitution (so its nearest reference is
itself, at identity 1.0000), a SARS-CoV-2 isolate (ON544943, 0.9972), an RSV A genome (PQ737359.1, 0.9608) and an
RSV B genome (LC817403.1, 0.9631).

**The estimate against the truth.** For the genome that starts at identity 1.0000, the expected share of differing
sites is known exactly -- 3/4 (1 - e^(-4d/3)) -- so the identity MinHash reports can be compared with the identity
there really is:

| branch length | sites differing | identity expected | identity estimated, three seeds | largest error |
| --- | --- | --- | --- | --- |
| 0 | 0.0000 | 1.0000 | 1.0000, 1.0000, 1.0000 | 0.0000 |
| 0.02 | 0.0197 | 0.9803 | 0.9781, 0.9793, 0.9798 | 0.0021 |
| 0.05 | 0.0484 | 0.9516 | 0.9448, 0.9477, 0.9492 | 0.0068 |
| 0.10 | 0.0936 | 0.9064 | 0.8932, 0.9038, 0.9044 | 0.0132 |
| 0.15 | 0.1360 | 0.8640 | 0.8523, 0.8543, 0.8562 | 0.0118 |
| 0.20 | 0.1756 | 0.8244 | 0.8083, 0.8132, 0.8132 | 0.0162 |
| 0.25 | 0.2126 | 0.7874 | 0.7370, 0.7562, 0.7805 | 0.0504 |
| 0.30 | 0.2473 | 0.7527 | 0.7040, 0.7562, and no shared hashes at all | 0.0487 |

So the identity GenHub2 reports is within 0.017 of the truth out to 0.2 substitutions a site, always a little under,
and past that it is both further out and less steady: at 0.3 one of the three seeds shared no hash with any
reference.

**What the call does.** Across all four genomes and three seeds, whether the nearest reference stayed the one the
genome was mutated from:

| branch length | nearest reference kept | no shared hashes | identity, all twelve |
| --- | --- | --- | --- |
| 0 | 12 of 12 | 0 | 0.9608-1.0000 |
| 0.02 | 12 of 12 | 0 | 0.9407-0.9798 |
| 0.05 | 12 of 12 | 0 | 0.9102-0.9509 |
| 0.10 | 11 of 12 | 0 | 0.8614-0.9056 |
| 0.15 | 11 of 12 | 0 | 0.7805-0.8580 |
| 0.20 | 11 of 12 | 0 | 0.7370-0.8132 |
| 0.25 | 9 of 12 | 1 | 0.7040-0.7805 |
| 0.30 | 8 of 12 | 3 | 0.7040-0.7699 |

The one that moves first is the RSV A genome, at 0.10: it starts at identity 0.9608, so it has the least room before
another reference is nearer. The SARS-CoV-2 isolate never moves, because its reference is very close to begin with.

**What this says about the confidence levels** (`gh_classify`: high at 0.95, medium at 0.85). High survives to about
0.05 substitutions a site and medium to about 0.15, while the call itself survives to 0.20 for three of the four
genomes. **The confidence falls well before the answer does:** at 0.20 every call is low, and eleven of twelve still
name the reference the genome came from. That is the regime the protein classifier covers (section 2b), and here it
is a second opinion on calls that were mostly right rather than a correction of calls that were wrong.

**What this does not measure.** The genomes are substituted under the same model GenHub2's distance assumes, with no
insertions or deletions, no variation of rate between sites and no selection; real divergence has all three, and
`gh2k mutate`'s `INDEL` was left at 0 here on purpose, to leave the branch length the only thing that changed.
"Keeps the nearest reference" is a statement about how far MinHash reaches, not about whether an answer is right: a
genome a quarter diverged from SARS-CoV-2 is not SARS-CoV-2, and at that distance the honest answer is the
unclassified one. And this is one bundle on one machine; the thresholds are the site's, not a property of MinHash.
