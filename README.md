# GenHub2

Rapid classification of DNA and RNA viruses for genetic labs, on the FVLLMP federation of lab nodes. GenHub2 is the
first application built on [PQCF](https://github.com/quanterall/pqcf).

| layer | what |
| --- | --- |
| L0, FVLLMP | the lab nodes (NVIDIA DGX Spark), each lab's own; mutual-TLS gates between them; no central point |
| L1, PQCF | tasks as plain data, executors (this node, the owner's nodes, federation peers), provenance of every result |
| L2, GenHub2 | this repository: the analyses, the job service, the store, later the gateway, MQTT (EMQX) and sharing |

## Status: phase A, one node (done)

Built:
- **The analyses, each a PQCF task** (a module implementing the `pq_task` behaviour, run by PQCF's executors):

  | task | module | does | tools |
  | --- | --- | --- | --- |
  | `validate` | `gh_validate` | checks and normalises an uploaded FASTA/FASTQ file (gzipped or not); RNA as cDNA | `gh2k` |
  | `dehost` | `gh_dehost` | removes the human read pairs; runs at the lab only | minimap2, samtools |
  | `screen` | `gh_screen` | the nearest references of a read set, to choose the consensus reference | `gh2k` |
  | `consensus` | `gh_consensus` | the sample's genome from its reads | minimap2, samtools |
  | `classify` | `gh_classify` | species, genus, family, nearest references, confidence | `gh2k` |
  | `mutations` | `gh_mutations` | substitutions, insertions, deletions against a reference genome | minimap2 |
  | `lineage` | `gh_lineage` | SARS-CoV-2 clade and Pango lineage | Nextclade |
  | `tree` | `gh_tree` | neighbour-joining or approximate maximum-likelihood tree | `gh2k`, FastTree |
  | `knowledge` | `gh_knowledge` | links to public records, trials and literature, marked as information only | none |
  | `fetch_public` | `gh_fetch` | a public file from NCBI or ENA, into the store | none |

- **`gh2k`, the Rust kernels** (`native/gh2k`, run as a supervised external program): FASTA/FASTQ validation,
  MinHash sketches and nearest-reference search
  ([Mash](https://doi.org/10.1186/s13059-016-0997-x)), neighbour-joining
  ([Saitou and Nei 1987](https://doi.org/10.1093/oxfordjournals.molbev.a040454)) on Jukes-Cantor distances, and a
  seeded read simulator for tests.
- **The site's store**, keyed by content hash (`gh_store`). Tasks, results and provenance records refer to data by
  its SHA-256.
- **Reference bundles** (`gh_refs`, `gh_refdb`):
  - every complete viral genome in NCBI RefSeq, with its taxonomy from NCBI Taxonomy;
  - the human genome's minimap2 index;
  - Nextclade's SARS-CoV-2 dataset at a pinned tag.
- **The job service** (`gh_jobs`, `gh_pipeline`): a genome or read-pair upload runs as a job of steps. Each step runs
  its tasks through PQCF's executor, and each result is stored in Mnesia with its provenance record. A restarted
  node resumes unfinished jobs from their last completed step.
  - Genome: `validate`, `classify`, `mutations`, `lineage`, `knowledge`.
  - Reads: `validate`, `dehost`, `screen`, `consensus`, `classify`, `mutations`, `lineage`, `knowledge`.
- **The acceptance test** (`acceptance/`): the SARS-CoV-2 example, a held-out set from NCBI Virus, and the
  specification's timing targets, measured. All 17 checks hold ([`acceptance/RESULTS.md`](acceptance/RESULTS.md)):
  - **reads:** human reads removed and the consensus exact;
  - **held-out genomes:** species right for 96.5% with proteins for MinHash's weak calls (95.1% by MinHash alone),
    99.6% at high confidence;
  - **1,000 SARS-CoV-2 genomes:** our mutations agree with Nextclade's except at the genome ends and next to indels;
  - **targets:** a 10 MB upload in 4.5 s, 1,000 genomes classified in 0.7 s, a neighbour-joining tree of 1,000
    in 4 s.

- **The gateway** (`gh_web`, cowboy): the web page (`priv/www`: upload, analyses, results, related knowledge,
  provenance, live events) and the API: `POST /api/uploads`, `POST /api/jobs`, `GET /api/jobs[/:id]`,
  `GET /api/jobs/:id/:export`, `POST /api/trees`, `GET /api/summary`, `GET /api/files/:hash`, and a WebSocket `/ws`
  with every event of the site. The gateway listens on this machine by default.
- **MQTT inside the site** (`gh_mqtt`): every event is published to the site's EMQX 5.8.9 broker, QoS 1, on the
  specification's topics:
  - `genhub/sequences/new` and `genhub/sequences/processed`;
  - `genhub/results/classification`, `genhub/results/mutations` and `genhub/results/knowledge`;
  - `genhub/tasks/status`.

  A message on `genhub/sequences/new` from another publisher, for example a sequencer's integration, starts a job.
- **Exports** (`gh_export`): CSV, PDF and JSON of a job's results; phylogenetic trees as SVG and Newick.
- **Trees from the page:** a tree job of the genomes of chosen analyses, by neighbour-joining, FastTree or
  VeryFastTree, drawn in the page.
- **Monitoring at the site** (`gh_monitor`): counts by species, lineage and week, each with the job and date it was
  first seen. A finished job that brings a species or lineage the site has not seen before raises an alert on
  `genhub/alerts`. Exchanging these counts between sites, without sequences, is phase D.
- **The gateway check** passes all 13 of its checks against a real EMQX 5.8.9
  ([`acceptance/RESULTS.md`](acceptance/RESULTS.md)).

## Status: phase B, a lab's nodes (two local nodes done)

- **The executor per step** (`gh_jobs`, `gh_pipeline:placement/1`): steps on the lab's raw data (validate, dehost,
  kraken, screen, consensus) run on the site's node. The others run on the site's executor: `local`, or
  `{nodes, [Node, ...]}`, the lab's own Erlang nodes.
- **Worker nodes** (`{role, worker}`): they run only the tasks the site sends them, with their own store, and fetch
  inputs and reference bundles from the site by hash.
- **Trees in parts** (`gh_phylo`, gh2k): align in chunks, the distance matrix in tiles, neighbour-joining on the
  tiles, bootstrap replicates one task each, and support values on the tree. The page asks for up to 1,000 replicates
  and draws the supports.
- **The acceptance test:** two nodes give exactly one node's results, nearly twice as fast (1.87-1.97). The tree from
  tiles is byte for byte phase A's. All 20 checks hold ([`acceptance/RESULTS-PHASE-B.md`](acceptance/RESULTS-PHASE-B.md),
  how to reproduce: [`acceptance/REPRODUCE-PHASE-B.md`](acceptance/REPRODUCE-PHASE-B.md)).

## Status: the FVLLMP federation (started)

- **Tasks through the federation:** GenHub2 sends tasks to the FVLLMP node it runs on, which runs them on itself or
  on a peer: GA4GH TES and content-addressed data (`gh_fed`, `gh_fedexec`, executor setting `federation`).
- **The first container tasks:** distance tiles and bootstrap replicates, in the arm64 `genhub2-task` image.
- **GenHub2's tasks on DGX-2:** distance tiles and bootstrap replicates sent from DGX-1 ran on DGX-2, with results
  byte for byte one node's; the tree from the federation's tiles is phase A's. All 7 checks hold
  ([`acceptance/FEDERATION.md`](acceptance/FEDERATION.md)).

## Status: accounts, roles and the audit log (17 November 2026)

- **Accounts with two factors** (`gh_accounts`, `gh_totp`): a login needs the password and a one-time code from an
  authenticator app (TOTP, [RFC 6238](https://doi.org/10.17487/RFC6238)).
  - Passwords are kept only as PBKDF2-SHA256 hashes, 600,000 iterations ([RFC 8018](https://doi.org/10.17487/RFC8018)).
  - A code is accepted once, and five failed logins lock an account for 15 minutes.
  - A session is a random token in a cookie (HttpOnly, SameSite=Strict), and the site keeps only its hash. It ends
    after 30 minutes idle, 12 hours, at logout, or when its user is disabled.
- **Roles:** `admin` (everything, and the users and the audit log), `analyst` (uploads, analyses, trees, results,
  monitoring), `researcher` (the site's counts; the datasets shared with them, once sharing exists).
  - Every API endpoint and the WebSocket check the session's role.
  - Changing requests also need the header `x-genhub2: 1`, against requests forged by other sites.
- **The audit log** (`gh_audit`): logins, uploads, analyses (also those started on MQTT), data views, exports and
  downloads, alerts, refusals and administration, each with who, what and when. Each record carries the SHA-256 of the
  one before, so a record changed or removed afterwards shows (`GET /api/audit/verify`).
- **The page:** a login form, sections by role, and for admins the users and the audit log.
- **Placement in the site's tree:** the step `place` of genome and read jobs (UShER), once the site has built its
  SARS-CoV-2 tree.
- **The gateway check:** all 27 checks hold then (34 with sharing), 8 of them for accounts and the audit log, 1 for
  placement, 5 for the aggregated counts
  ([`acceptance/RESULTS.md`](acceptance/RESULTS.md), section 5).

## Status: monitoring from aggregated counts (phase D, inside the labs)

- **Sample metadata:** uploads carry a region (ISO 3166-2) and a collection date, for the whole upload or per
  sequence.
- **Aggregates** (`gh_agg`): a site's counts per week, region, lineage and mutation, with no sequences or sample
  names. They are exported and imported through the gateway, and merged the same way at every site.
- **Alerts from the merged counts:** a new lineage; a mutation rising in frequency.
- **The check:** three simulated sites with phase A's genomes and a lineage planted at one. After the exchange, every
  site raises the same alert for it; before it, only the planted site sees it; without it, none. All 6 checks hold
  ([`acceptance/RESULTS-PHASE-D.md`](acceptance/RESULTS-PHASE-D.md)). Between labs, the counts will travel through the
  federation.

## Status: phase E, the first learned model, measured and not adopted

A multinomial naive Bayes classifier on 6-mers (the RDP classifier's approach), trained on all RefSeq viral genomes,
was tested against GenHub2's classical classification on phase A's 593 held-out genomes, with the rule set before
the test. It got 416 species right, against 572 for GenHub2 today. On MinHash's weak calls, where a model was meant
to help, it got 46 of 132, against 115. **Not adopted** ([`acceptance/RESULTS-PHASE-E.md`](acceptance/RESULTS-PHASE-E.md)).

## Status: the page, against the specification (FS 3.1)

- **Uploads:** files, or a sequence typed or pasted with a DNA/RNA choice; optional region and collection date.
- **Interactive trees:** zoom, move, find a job or genome, click a genome to open its analysis; bootstrap support
  at the branches.
- **Results:** each genome's mutation list, and its amino-acid changes (Nextclade's). A Copy changes button works
  with any viewer.
- **The TechUPGRADE structure view** (`gh_viewer`), through TechUPGRADE's external integration protocol v1:
  - a Structure view button on SARS-CoV-2, RSV-A and RSV-B results hands the genome's changes to the view
    `genhub2.structures`;
  - the hand-off is signed with the site's own key: Ed25519 preferred (`scripts/genhub2-admin.sh ... viewer_key`;
    only the public key is sent to TechUPGRADE), HS256 for a test site;
  - it is valid for 10 minutes and unique per link (`jti`), bound to the viewer's entry point (`aud`), and carries no
    sample, job or user names;
  - push mode by default: the payload is sent server to server over TLS, so it never enters an address;
  - the key's id travels outside the payload as well, so the viewer chooses the key before reading anything it
    cannot yet trust, then checks that the two ids match;
  - every hand-off is audited.
  - Test vectors for the other side: [`acceptance/viewer-test-vectors.json`](acceptance/viewer-test-vectors.json).
- **Choosing analyses:** a tree or a shared dataset is made of the ticked analyses; datasets take a description and
  several consent codes.
- **Discovery:** Beacon search by mutation (A23403G) or lineage.
- **Exchange:** a download of the site's aggregates, to send to another lab until the federation carries them.
- **One's own account:** open sessions, with the others ended in one click; a password change (password, a
  one-time code and the new password); an admin's reset of a user who lost their phone or password (a new password
  and one-time secret, every session ended, the account unlocked).
- **Monitoring:** trends by week, lineage and region from the aggregated counts; the alerts of the merged counts;
  alert thresholds and whether new alerts are published (MQTT and open pages), set by an admin (`/api/settings`,
  `gh_settings`, audited); importing another site's aggregates.

## Status: sharing under GA4GH (phase C, inside the lab)

- **Datasets the lab approves** (`gh_share`): an admin shares finished analyses with consent coded in the
  [Data Use Ontology](https://www.ga4gh.org/product/data-use-ontology-duo/) (DUO), and can withdraw them.
- **Anonymised:** genomes renamed after the dataset, results with the week of collection instead of the date, no
  job or sample names. Raw reads are never shared.
- **Served through [GA4GH DRS](https://www.ga4gh.org/product/data-repository-service-drs/) 1.4:** each file is an
  object whose id and checksum are its SHA-256; a dataset is a bundle. Nothing outside an approved dataset is served,
  and every access is in the audit log.
- **Discovery through [GA4GH Beacon v2](https://www.ga4gh.org/product/beacon/)** (`gh_beacon`), over the approved
  datasets only:
  - by substitution (`/beacon/g_variants?referenceName=NC_045512.2&start=23402&referenceBases=A&alternateBases=G`)
    and by lineage (`filters=lineage:B`);
  - researchers get yes or no per dataset, the lab's own roles also counts.
- **What a dataset says about itself:** its source lab, genomes, countries and regions, and collection weeks, from
  its own anonymised results; shown on the page, in `/api/datasets` and in Beacon's datasets.
- **The gateway check:** all 46 checks hold now, 8 of them for sharing and 5 for Beacon.
- **With the federation (phase C proper):** GA4GH Passports for researchers of other labs, and Beacon queries across
  labs.

Next:
- **GA4GH Passports and Beacon across labs**, with the federation (phase C, the part inside a lab), then the federation's part of phases C and D.

## Methods

Each method is a PQCF task. Each one added to the first set was measured against what it adds to, on the same data,
in [`acceptance/gh_methods_check.erl`](acceptance/gh_methods_check.erl) (results in
[`acceptance/RESULTS.md`](acceptance/RESULTS.md)).

| step | methods | added |
| --- | --- | --- |
| host removal | minimap2 against GRCh38; [Hostile](https://doi.org/10.1093/bioinformatics/btad728) against T2T + HLA, masked for viruses (default) | Hostile: keeps viral reads that GRCh38's analysis set would remove (it contains EBV) |
| read composition | [Kraken 2](https://doi.org/10.1186/s13059-019-1891-0) + [Bracken](https://doi.org/10.7717/peerj-cs.104), prebuilt viral database | species and their shares in mixed samples |
| primer trimming | [iVar](https://doi.org/10.1186/s13059-018-1618-7) `trim -e`, with a named scheme (ARTIC V4.1) | amplicon sequencing: primer bases kept out of the consensus |
| classification | MinHash ([Mash](https://doi.org/10.1186/s13059-016-0997-x)) against RefSeq; for MinHash's weak calls, [DIAMOND](https://doi.org/10.1038/s41592-021-01101-x) blastx against all RefSeq viral proteins | proteins: divergent viruses that nucleotide matching misses |
| lineages | [Nextclade](https://doi.org/10.21105/joss.03773): SARS-CoV-2, influenza HA, RSV A/B, mpox, Ebola, measles, dengue, hMPV, rubella, mumps, West Nile; `nextclade sort` picks the dataset | lineages beyond SARS-CoV-2 |
| trees | neighbour-joining (gh2k); [FastTree](https://doi.org/10.1371/journal.pone.0009490); [VeryFastTree](https://doi.org/10.1093/gigascience/giaa055); bootstrap replicates ([Felsenstein 1985](https://doi.org/10.1111/j.1558-5646.1985.tb00420.x)) for neighbour-joining | VeryFastTree: maximum likelihood of 1,000 genomes in 250 s (FastTree 700 s), within the 5-minute target; replicates: support for every branch, one task each |
| placement | [UShER](https://doi.org/10.1038/s41588-021-00862-7) into a mutation-annotated tree, labelled with lineages; the step `place` of genome and read jobs, once the site has built its SARS-CoV-2 tree (`scripts/genhub2-admin.sh ... build_usher_tree FASTA`) | a new genome placed in seconds, without rebuilding the tree |

## Synthetic data, with a known answer

`gh2k` makes test data whose truth is known, seeded so the same arguments give the same files:

```sh
gh2k mutate IN.fa RATE INDEL SEED OUT    # a genome at a known distance from another
gh2k evolve TREE.nwk ROOT.fa SEED OUT    # the root sequence down a tree, as an alignment of its leaves
gh2k simulate GENOME.fa PAIRS LEN INSERT ERR SEED OUT [SPIKE.fa SPIKE_PAIRS]   # paired reads
```

Both substitute under Jukes and Cantor's model, which is the model `nj.rs` inverts, so an alignment from `evolve`
is one neighbour-joining can be asked to recover: `gh2k nj` on it should return the tree it was generated from.
A branch length is expected substitutions a site, so a site differs across it with probability 3/4 (1 - e^(-4d/3));
each command reports what it actually did, so a test compares against the counts and not against the rate it asked
for. `evolve` substitutes only, so every sequence keeps the root's sites and the output is an alignment; `mutate`
also inserts and deletes, so its output is a genome. `simulate` turns any of them into reads.

## Certified by Lean 4

GenHub2's results are measurements, and Lean certifies none of them. What it certifies are the logical claims
underneath:

- `gh_audit:verify/0` catches any change to the audit log, given a record hash that does not collide;
- remapping a reference bundle's sketch file changes no answer a query gives;
- one hash names one content across a lab's nodes and the federation's sites;
- the estimator a classification's distance is taken from is the definition it is meant to be;
- the two distance formulas behave as a distance should, where their guards admit them;
- neighbour-joining's last step and its reduction are exact, and its criterion picks a pair the tree really joins.

The certificates are checked
valid with [lean-check](https://github.com/quanterall/erlang-lean4), as PQCF's are, and what is **outside** the
certified base -- every accuracy figure, every timing, the confidence thresholds, and everything downstream of
minimap2, Nextclade, DIAMOND or FastTree -- is named in the manifest.

[`docs/lean/`](docs/lean/): the certificates, how to run them, and
[`MANIFEST.md`](docs/lean/certificates/MANIFEST.md).

## Build and test

```sh
docker build -t pqcf-dev ~/pqcf && docker build -t pqcf-variants ~/pqcf/research/variants/docker
docker build -t genhub2-dev docker
docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:$PWD" -w "$PWD" -e HOME="$PWD/.cache-home" genhub2-dev rebar3 eunit
sh acceptance/run.sh <GRCh38 minimap2 index> <GRCh38 FASTA>
sh acceptance/run_gateway.sh          # starts emqx/emqx:5.8.9 on 127.0.0.1:21883 for the check, then stops it
sh acceptance/run_phase_b.sh          # two nodes on this machine (after run.sh, which builds the bundles)
sh acceptance/run_federation.sh       # tasks through the FVLLMP node this machine runs (acceptance/FEDERATION.md)
sh acceptance/run_monitoring.sh       # monitoring from aggregated counts, three simulated sites (after run.sh)
sh acceptance/run_model.sh            # phase E: a learned model against the classical classification (after run.sh)
```

To run a site: set `{genhub2, [{http, #{ip => ..., port => ...}}, {mqtt, #{host => "127.0.0.1", port => 1883}}]}` and
start the `genhub2` application. The page is then at the gateway's address.

Before the first start, make the first admin while the site is stopped:

```sh
sh scripts/genhub2-admin.sh data/mnesia add_user NAME admin    # asks for the password, not echoed
```

It prints the admin's one-time secret, once, to add to an authenticator app. The admin then adds the other users on
the page. Behind TLS, also set `secure_cookies => true` in `http`.

**Reference data from NCBI:** a site keeps its RefSeq snapshot until its operator checks NCBI for changes and applies
them, with the site stopped: `scripts/genhub2-admin.sh data/mnesia check_references`, then `apply_references`
([`acceptance/REFERENCE-DATA.md`](acceptance/REFERENCE-DATA.md), "Updating").

**The sketch file's format:** `gh2k` writes the reference sketches in a mapped format (GH2SKT02) that a task reads
in place instead of parsing, which is what a classification costs on a built bundle
([`acceptance/RESULTS.md`](acceptance/RESULTS.md), section 8). A site whose bundle was built before it adopts it
with the site stopped: `scripts/genhub2-admin.sh data/mnesia remap_references`. The sketches, the references and
their order are copied as they are, so a query's hits and distances do not change; the bundle before is kept as
`refseq_viral.previous`, and writing its hash back into `bundles/refseq_viral` undoes it.

**Encryption at rest** (FS 3.4, 6.2): put the site's data directory, and its Mnesia directory, on an encrypted
volume (Linux dm-crypt with LUKS, AES-256-XTS by default), set up by the machine's owner.
- **The check:** at start GenHub2 checks that both are on one (`gh_storage`: the directory's block device, or a
  device it is built on, is dm-crypt). By default (`storage_encryption => required`) it does not start otherwise.
- **The result:** shown on the admin's page, logged in the audit log, and reported as the metric
  `genhub2_storage_encrypted`.
- **Other settings:** `warn` starts anyway with a warning. The acceptance tests use it, because they run on public
  data on a test machine whose disk is not encrypted. `off` skips the check.
- **Not covered:** ZFS or other native filesystem encryption is not recognised; such a site uses `warn` and documents
  its own encryption.

Metrics for Prometheus: set `metrics_token` (a random string of 32 bytes or more), and scrape `/metrics` with
`Authorization: Bearer <metrics_token>`. Without the setting, `/metrics` is off.

## Licence

Apache License 2.0 (see `LICENSE` and `NOTICE`). The external programs GenHub2 calls keep their own licences, and none
is linked into GenHub2: minimap2, samtools, Nextclade, Kraken 2, Hostile, UShER (MIT); MAFFT (BSD); FastTree, VeryFastTree, DIAMOND, iVar,
Bracken (GPL). The libraries in the release are permissive:
cowboy, cowlib, ranch, gun (ISC), getopt (BSD), emqtt (Apache 2.0); EMQX 5.8.9 (Apache 2.0) runs as its own service.
