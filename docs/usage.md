# nf-core/phyloplace: Usage

## :warning: Please read this documentation on the nf-core website: [https://nf-co.re/phyloplace/usage](https://nf-co.re/phyloplace/usage)

> _Documentation of pipeline parameters is generated automatically from the pipeline schema and can no longer be found in markdown files._

## Introduction

This pipeline performs "phylogenetic placement" of query sequences on to a reference phylogeny, or sequence search followed by phylogenetic placement.
With this method, the likelihoods of placing query sequences in the reference phylogeny are calculated on a one-by-one basis.
This means that a full phylogeny is not estimated, which is perfect e.g. when sequences come from PCR amplicons or are fragments from metagenomes, but also when the number of query sequences is very large.
One of the outputs from the pipeline is nevertheless a full phylogeny containing both query and reference sequences, but this is produced by grafting the query sequences on to the reference phylogeny in their most likely positions.

Placement is performed with the [EPA-NG](https://github.com/Pbdas/epa-ng/blob/master/README.md) program after query sequences have been aligned to the reference alignment.

The pipeline can either take parameters on the command line (or in a `params.yaml` file, see below) to perform a single placement, or a sample sheet that can accommodate parameters for several placements.
There are two different types of sheets: a sample sheet for direct phylogenetic placement (`--phyloplace_input`) and a target sheet for search followed by phylogenetic placement (`--phylosearch_input`).
Each row of a target sheet is a search target: a profile to search with, and optionally the reference phylogeny to place its hits on.

Sample and target sheets can be CSV (`.csv`), TSV (`.tsv`), YAML (`.yml` or `.yaml`) or JSON (`.json`) files, and the format is taken from the file extension.
A YAML or JSON sheet is a list of entries, each with the same keys as the columns of the CSV sheet.
In YAML and JSON the values keep their type, so `min_bitscore` must be a number (`30`, not `"30"`), while CSV and TSV sheets can't tell the difference.
The examples below use CSV.

## Parameter input

At minimum, four parameters are required:

1. `--queryseqfile`: A fasta formatted file with sequences to place.
2. `--refseqfile`: Reference sequences, several popular formats supported e.g. aligned fasta and phylip. The sequences need to be aligned, except with `--hmmfile`, where they must be unaligned.
   The same exception applies to the `hmmfile` column of a sample sheet, but not to the `hmm` column of a target sheet, see below.
3. `--refphylogeny`: Reference phylogeny.
4. `--model`: Evolutionary model used when estimating the phylogeny, e.g. "LG+F+R6".

A few more parameters can be used to control execution, see the [parameter documentation](https://nf-co.re/phyloplace/parameters).

## Samplesheet input for phylogenetic placement

Each of the four parameters mentioned above can be specified as columns in a sample sheet instead.
In addition, a `sample` column needs to be present and the columns `taxonomy`, `alignmethod`, `hmmfile` and `reftreename` referring to the parameters with the same names can be included.
As with `--hmmfile`, a row with an `hmmfile` is aligned with `hmmer` and needs unaligned reference sequences.
The columns `min_query_columns` and `min_reference_coverage` set the thresholds described in [Filtering query sequences before placement](#filtering-query-sequences-before-placement) for one row.

```bash
--phyloplace_input '[path to samplesheet file]'
```

```csv title="phyloplace_sheet.csv"
sample,queryseqfile,refseqfile,refphylogeny,model,taxonomy,alignmethod
pp0,q0.faa,ref0.alnfaa,ref0.newick,LG,ref0.taxonomy,clustalo
pp1,q1.faa,ref1.alnfaa,ref1.newick,LG+F+R6,ref1.taxonomy,clustalo
```

## Target sheet input for search followed by phylogenetic placement

This mode of the pipeline starts by searching a fasta file with a set of HMMER `hmm` files.
The results are then passed to phylogenetic placement.
The target sheet for this mode hence needs to contain paths to `hmm` files plus the phylogenetic placement information.

The `hmm` file is used for the search only, never for aligning, so it does not imply `alignmethod` `hmmer` the way `hmmfile` does in a sample sheet.
`refseqfile` is therefore always an alignment of the reference sequences in a target sheet, also with `alignmethod` `hmmer`, which then builds its own profile from that alignment.
A row without a value in `alignmethod` is aligned with `clustalo`, the default of `--alignmethod`.

> [!NOTE]
> A row without a reference tree and its associated files is used for searching only, not for placement; its hits still appear in the result table.
> In the example below, the `rnr` row is only searched for, while the other two are both searched for and placed.

The placement columns are the same as in the sample sheet for phylogenetic placement only.
Further optional columns:

- `extract_hmm`: the name of one profile to extract from a multi-profile `hmm` file, instead of searching with the whole file.
- `min_bitscore`: the minimum bit score for a hit to this profile, passed to `hmmsearch` as `--incT`.
- `min_query_columns` and `min_reference_coverage`: the thresholds described in [Filtering query sequences before placement](#filtering-query-sequences-before-placement), for the sequences found with this profile.

In addition to the target sheet, this mode requires that a fasta file to search is provided via the `--search_fasta` parameter.

```bash
--phylosearch_input '[path to target sheet file]' --search_fasta '[path to fasta file]'
```

```csv title="phylosearch_sheet.csv"
target,hmm,refseqfile,refphylogeny,model,taxonomy,alignmethod
ring-hydrox,PF00848.hmm,PF00848.alnfaa,PF00848.newick,LG+F+I,PF00848.taxonomy.tsv,mafft
meth-dehydr,PF00389.hmm,PF00389.alnfaa,PF00389.newick,LG+F+I,PF00389.taxonomy.tsv,
rnr,PF00788.hmm,,,,,
```

Here `ring-hydrox` is aligned with `mafft`, while the empty `alignmethod` of `meth-dehydr` means `clustalo`.

### Several target sheets and selecting targets

`--phylosearch_input` takes a comma-separated list of target sheets, which are combined into one.
This makes it possible to use a shared collection of reference phylogenies together with a sheet of your own profiles.
The sheets in a list can have different formats.

```bash
--phylosearch_input 'collection.csv,my_profiles.csv' --search_fasta '[path to fasta file]'
```

Target names must be unique across all sheets.
If a name occurs more than once, the pipeline stops and lists the duplicates.

All targets in the sheets are searched for by default.
To use only some of them, list their names in `--phylosearch_targets`.
Every name must exist in the sheets.

```bash
--phylosearch_input 'collection.csv,my_profiles.csv' --phylosearch_targets 'ring-hydrox,rnr'
```

Hits are ranked across all profiles that are searched for, so leaving a target out can change which sequences end up with another target.

Relative paths in a sheet are resolved against the directory you launch Nextflow from, not the location of the sheet.
A sheet that is shared between users should therefore use absolute paths or URLs.

## Summarising several profiles on one reference tree

Several rows can deliberately place onto one and the same reference phylogeny.
Hierarchical HMM profiles are the usual reason: a class-level profile, plus the subclass profiles that exist to keep sequences from being misclassified at class level, all place onto the class-level reference tree.
On its own that gives one grafted tree, one classification and one heat tree per profile, for hits that conceptually belong on a single tree.

An optional `reftreename` column groups such rows.
Rows sharing a value are summarised jointly **in addition to** individually: their placements are merged into one jplace file, which is then grafted, classified and heat-treed once, giving `<reftreename>.joint.*` outputs alongside the per-row ones.

```csv title="phylosearch_sheet.csv"
target,hmm,refseqfile,refphylogeny,model,taxonomy,reftreename
NrdA,NrdA.hmm,NrdA.alnfaa,NrdA.newick,LG+F+I,NrdA.taxonomy.tsv,NrdA
NrdAe,NrdAe.hmm,NrdA.alnfaa,NrdA.newick,LG+F+I,NrdA.taxonomy.tsv,NrdA
NrdAr,NrdAr.hmm,NrdA.alnfaa,NrdA.newick,LG+F+I,NrdA.taxonomy.tsv,NrdA
NrdJ,NrdJ.hmm,NrdJ.alnfaa,NrdJ.newick,LG+F+I,NrdJ.taxonomy.tsv,
```

The column works the same way in sample sheets and target sheets.

A few things worth knowing about this:

- Grouped rows have to place onto the same reference phylogeny.
  `gappa` will not merge placements made on different trees, and the run fails with `Input jplace files have differing reference trees.` if they were.
  They do not have to share an `alignmethod` though -- rows aligned with `hmmer` and with `mafft` merge fine, as long as the reference phylogeny is the same.
- Grouped rows also have to agree on `taxonomy`, since one joint classification can only use one taxonomy file.
  If they disagree, the pipeline fails validation before running anything, naming the rows and what each declared.
  Rows that derive taxonomy from their reference sequences' own FASTA headers count as agreeing, since they take it from the same place.
- A group needs at least two rows.
  A `reftreename` used by a single row produces no joint output, since it would only duplicate that row's own.
- Rows that leave `reftreename` empty keep their per-row outputs only, so adding the column to an existing sheet changes nothing until it is filled in.
- One sequence can be hit by more than one profile in a group.
  It is then placed once per profile and appears once per placement in the joint outputs, under the same name each time.

## Deriving taxonomy from FASTA headers

`--taxonomy` is optional.
If it's omitted and `--refseqfile` is FASTA, taxonomy is instead derived from each reference sequence's own header, following [GTDB](https://gtdb.ecogenomic.org/)'s own single-file convention: the id followed by a space, and the taxonomy string (taxonomic ranks separated by ";").

```fasta title="refseqfile.fasta"
>ref_seq_1 Bacteria;Proteobacteria;Gammaproteobacteria;Enterobacterales;Enterobacteriaceae;Escherichia;Escherichia coli
ACGT...
```

A few things worth knowing about this:

- If both `--taxonomy` and embedded header text are present (through `--refseqfile`), the taxonomy file wins -- a warning is logged though.
- Reference sequence headers are stripped down to a bare id afterwards, regardless of which source was used, since some downstream tools keep the whole header line as the sequence/leaf name rather than just the first token.
- This only applies when `--refseqfile` is FASTA -- other formats HMMER tools accept (e.g. aligned Phylip) have no room for embedded taxonomy text and still need a separate `--taxonomy` file.
- The samplesheet formats above support multiple rows, each with its own `refseqfile`/`taxonomy` pair -- this applies per row, not once globally.
- If neither a `--taxonomy` file nor embedded header text is available, the pipeline proceeds without taxonomic classification -- this is not an error.

## Compressed input files

Every sequence, tree, profile and taxonomy file the pipeline reads may be gzipped, whether it is named in a samplesheet or given as an individual parameter.
This covers `--queryseqfile`, `--refseqfile`, `--refphylogeny`, `--hmmfile`, `--taxonomy` and `--search_fasta`, along with the samplesheet columns of the same names.
The sheets themselves (`--phyloplace_input`, `--phylosearch_input`) are the exception and must not be compressed.
Mixing compressed and uncompressed files in one run is fine, including within a single samplesheet row.

Compression is detected from the `.gz` suffix, so a gzipped file has to keep it: `refseqs.faa.gz`, not `refseqs.faa`.

## Filtering query sequences before placement

EPA-NG cannot place a query sequence that has no residue in the columns of the alignment that the reference sequences occupy, and stops the whole run when it meets one.
This happens, for example, with a fragment that is aligned to a region where all reference sequences have gaps.
The pipeline therefore checks every query sequence after alignment and drops those that fall below two thresholds:

- `--min_query_columns` (default `1`): the minimum number of residues a query sequence must have in the columns occupied by the reference sequences.
  The default only removes sequences that EPA-NG cannot place at all.
- `--min_reference_coverage` (default `0`, i.e. off): the minimum fraction of those columns in which a query sequence must have a residue.
  A fraction of `0.5` keeps only sequences that cover at least half of the reference alignment.
  Placements of sequences covering little of the reference alignment are often uninformative, so this is a way to avoid them.

Both thresholds can also be set per row, in columns with the same names in a `--phyloplace_input` sample sheet or a `--phylosearch_input` target sheet.
An empty cell uses the value of the parameter, and a `0` in the `min_reference_coverage` column switches the filter off for that row even if the parameter is set.
The columns are numeric: in YAML and JSON sheets the values must be numbers, not strings.

Which characters count as residues depends on the alphabet, which is detected from the reference alignment.
If at least 90% of its non-gap characters are `A`, `C`, `G`, `T`, `U` or `N`, it is taken to be nucleotides, and `N` and `?` are then counted as gaps.
Otherwise it is taken to be protein, where `N` is asparagine and counts as a residue.
In both, `-` and `.` are gaps.
EPA-NG reads `N`, `X`, `O` and `?` as gaps in either alphabet, so a sequence with residues in the occupied columns that are all of those cannot be placed either, and is dropped.

A warning is written for each sample that loses query sequences, and `filterquery/<sample>.filterquery.tsv` lists every query sequence with its numbers (see the [output documentation](output.md#filtering-of-query-sequences)).
A sample where no query sequence passes is not placed and has no placement outputs, but the other samples are not affected.

## Saving the per-domain hit table

By default the pipeline keeps `hmmsearch`'s per-sequence hit table (`--tblout`) but not its per-domain one.
Add `--save_domtblout` to also write the per-domain table, as one gzipped `*.domtbl.gz` file per profile in the `hmmer` output directory.

```bash
--phylosearch_input '[path to target sheet file]' --search_fasta '[path to fasta file]' --save_domtblout
```

The per-domain table is the only `hmmsearch` output that carries alignment coordinates, so it is what you need to work out how much of a profile a hit covers, or to find a gene split over several adjacent ORFs where no single ORF covers enough of the profile to be classified on its own.
Setting the flag also adds coordinate and length columns to the ranked summary in `*.hmmrank.tsv.gz`, which is usually the easier place to read them off; see the [output documentation](output.md) for what each column means.

## Domain architectures

The ranked summary in `*.hmmrank.tsv.gz` answers "which profile fits this sequence best", which is the wrong question for a sequence carrying more than one domain: a protein with two different domains matched by two different profiles collapses to whichever profile scored higher overall, and the second domain disappears.
Setting `--save_domtblout` therefore also produces a domain-level view, in `*.hmmdomains.tsv.gz` and `*.hmmarchitectures.tsv.gz`, which asks the question per stretch of sequence instead.

Hits are taken best-scoring first, and a weaker hit is kept only where it stays clear of every hit already kept.
"Clear" allows a little overlap, since neighbouring domains commonly share a few residues, and is measured as a fraction of the shorter of the two envelopes so the tolerance means the same thing for a short profile as for a long one.
`--domain_max_overlap` sets that fraction, 0.2 by default:

```bash
--phylosearch_input '[path to target sheet file]' --search_fasta '[path to fasta file]' --save_domtblout --domain_max_overlap 0.3
```

Two profiles describing the same domain -- homologous profiles from the same family, say -- overlap almost entirely, so the higher-scoring one takes that stretch and the other is dropped.
Two genuinely different domains do not overlap, so both survive and the sequence gets a two-element architecture.
Raise the value towards 1 to keep competing profiles that describe the same stretch, or lower it towards 0 to demand strictly separate domains.

Note that which profile wins is decided per stretch, not per sequence, so one sequence can be claimed by different profiles in different places.
_Mycolicibacterium smegmatis_ QcrCC carries two cytochrome c domains that both `PF00034` and `PF13442` match, and the two profiles win one domain each; the architecture summary renders that as

```
accno                   tlen  n_domains  covered  architecture      sketch
tr|A0R050|A0R050_MYCS2  268   2          153      PF00034|PF13442   ----<PF00034>--<PF13442>---
```

The `architecture` column is the one to group or join on; the `sketch` is meant for reading, where each dash stands for a twentieth of the sequence no profile claimed.

All hits in the per-domain table take part, including weak ones, and a target's `min_bitscore` does not remove any.
A sequence can therefore get domains that are only noise.
A single `score` cutoff applied to `*.hmmdomains.tsv.gz` afterwards removes them, but `i`, `n` and the `architecture`, `n_domains`, `covered` and `sketch` columns still count them, so recompute those from the remaining rows.
Filtering afterwards on `ievalue`, or with a different cutoff per profile, can leave a stretch empty, since a hit that fails may already have displaced one that would pass.

The label of a domain includes the model name (`profile:model`) only when hits to more than one model of the profile file occur in the run.
For a file with several models, the same sequence can thus be labelled differently in two runs, so compare such runs on the `profile` and `model` columns instead.

## Placements kept per query sequence

EPA-NG keeps at most seven placements for each query sequence, and discards those with a likelihood weight ratio below 0.01.
A query sequence whose weight is spread over many branches, for example a short or divergent one, therefore keeps placements that add up to far less than 1.
The accumulated likelihood weight (`aLWR`) that `gappa examine assign` reports in the `*.taxonomy.*` files then stays low, even when all the kept placements are in the same clade.
The normalised fraction (`afract` in `*.taxonomy.per_query.tsv`) is not affected.

To keep more of the weight, use `--epang_filter_max` and `--epang_filter_acc_lwr`:

```bash
--epang_filter_max 20 --epang_filter_acc_lwr 0.99
```

`--epang_filter_acc_lwr` sets the accumulated weight after which EPA-NG discards further placements of a query sequence, and `--epang_filter_max` the most it keeps, so raise both to see an effect.
Neither is set by default, which leaves EPA-NG's own limits.
They apply to all placements of a run, not to single rows of a sample or target sheet.
More placements make the `*.jplace.gz` files and the Gappa results larger.

## Running the pipeline

Run the pipeline with command line parameters specifying the placement parameters as follows:

```bash
nextflow run nf-core/phyloplace --refphylogeny reference.newick --refseqfile reference.alnfaa --queryseqfile query.faa --model LG+F --taxonomy taxonomy.tsv --outdir results -profile docker
```

With a placement samplesheet as follows:

```bash
nextflow run nf-core/phyloplace --phyloplace_input phyloplace_sheet.csv --outdir results -profile docker
```

Or in search and place mode as follows:

```bash
nextflow run nf-core/phyloplace --phylosearch_input phylosearch_sheet.csv --search_fasta unknowns.faa --outdir results -profile docker
```

This will launch the pipeline with the `docker` configuration profile. See below for more information about profiles.

Note that the pipeline will create the following files in your working directory:

```bash
work                # Directory containing the nextflow working files
<OUTDIR>            # Finished results in specified location (defined with --outdir)
.nextflow_log       # Log file from Nextflow
# Other nextflow hidden files, eg. history of pipeline runs and old logs.
```

If you wish to repeatedly use the same parameters for multiple runs, rather than specifying each flag in the command, you can specify these in a params file.

Pipeline settings can be provided in a `yaml` or `json` file via `-params-file <file>`.

> [!WARNING]
> Do not use `-c <file>` to specify parameters as this will result in errors. Custom config files specified with `-c` must only be used for [tuning process resource specifications](https://nf-co.re/docs/running/run-pipelines#configuring-pipelines), other infrastructural tweaks (such as output directories), or module arguments (args).

The above pipeline run specified with a params file in yaml format:

```bash
nextflow run nf-core/phyloplace -profile docker -params-file params.yaml
```

with:

```yaml title="params.yaml"
phylosearch_input: './phylosearch_sheet.csv'
outdir: './results/'
search_fasta: './unknowns.faa'
<...>
```

You can also generate such `YAML`/`JSON` files via [nf-core/launch](https://nf-co.re/launch).

### Updating the pipeline

When you run the above command, Nextflow automatically pulls the pipeline code from GitHub and stores it as a cached version. When running the pipeline after this, it will always use the cached version if available - even if the pipeline has been updated since. To make sure that you're running the latest version of the pipeline, make sure that you regularly update the cached version of the pipeline:

```bash
nextflow pull nf-core/phyloplace
```

### Reproducibility

It is a good idea to specify the pipeline version when running the pipeline on your data. This ensures that a specific version of the pipeline code and software are used when you run your pipeline. If you keep using the same tag, you'll be running the same version of the pipeline, even if there have been changes to the code since.

First, go to the [nf-core/phyloplace releases page](https://github.com/nf-core/phyloplace/releases) and find the latest pipeline version - numeric only (eg. `1.3.1`). Then specify this when running the pipeline with `-r` (one hyphen) - eg. `-r 1.3.1`. Of course, you can switch to another version by changing the number after the `-r` flag.

This version number will be logged in reports when you run the pipeline, so that you'll know what you used when you look back in the future. For example, at the bottom of the MultiQC reports.

To further assist in reproducibility, you can use share and reuse [parameter files](#running-the-pipeline) to repeat pipeline runs with the same settings without having to write out a command with every single parameter.

> [!TIP]
> If you wish to share such profile (such as upload as supplementary material for academic publications), make sure to NOT include cluster specific paths to files, nor institutional specific profiles.

## Core Nextflow arguments

> [!NOTE]
> These options are part of Nextflow and use a _single_ hyphen (pipeline parameters use a double-hyphen)

### `-profile`

Use this parameter to choose a configuration profile. Profiles can give configuration presets for different compute environments.

Several generic profiles are bundled with the pipeline which instruct the pipeline to use software packaged using different methods (Docker, Singularity, Podman, Shifter, Charliecloud, Apptainer, Conda) - see below.

> [!IMPORTANT]
> We highly recommend the use of Docker or Singularity containers for full pipeline reproducibility, however when this is not possible, Conda is also supported.

The pipeline also dynamically loads configurations from [https://github.com/nf-core/configs](https://github.com/nf-core/configs) when it runs, making multiple config profiles for various institutional clusters available at run time. For more information and to check if your system is supported, please see the [nf-core/configs documentation](https://github.com/nf-core/configs#documentation).

Note that multiple profiles can be loaded, for example: `-profile test,docker` - the order of arguments is important!
They are loaded in sequence, so later profiles can overwrite earlier profiles.

If `-profile` is not specified, the pipeline will run locally and expect all software to be installed and available on the `PATH`. This is _not_ recommended, since it can lead to different results on different machines dependent on the computer environment.

- `test`
  - A profile with a complete configuration for automated testing
  - Includes links to test data so needs no other parameters
- `docker`
  - A generic configuration profile to be used with [Docker](https://docker.com/)
- `singularity`
  - A generic configuration profile to be used with [Singularity](https://sylabs.io/docs/)
- `podman`
  - A generic configuration profile to be used with [Podman](https://podman.io/)
- `shifter`
  - A generic configuration profile to be used with [Shifter](https://nersc.gitlab.io/development/shifter/how-to-use/)
- `charliecloud`
  - A generic configuration profile to be used with [Charliecloud](https://charliecloud.io/)
- `apptainer`
  - A generic configuration profile to be used with [Apptainer](https://apptainer.org/)
- `wave`
  - A generic configuration profile to enable [Wave](https://seqera.io/wave/) containers. Use together with one of the above (requires Nextflow `24.03.0-edge` or later).
- `conda`
  - A generic configuration profile to be used with [Conda](https://conda.io/docs/). Please only use Conda as a last resort i.e. when it's not possible to run the pipeline with Docker, Singularity, Podman, Shifter, Charliecloud, or Apptainer.

### `-resume`

Specify this when restarting a pipeline. Nextflow will use cached results from any pipeline steps where the inputs are the same, continuing from where it got to previously. For input to be considered the same, not only the names must be identical but the files' contents as well. For more info about this parameter, see [this blog post](https://www.nextflow.io/blog/2019/demystifying-nextflow-resume.html).

You can also supply a run name to resume a specific run: `-resume [run-name]`. Use the `nextflow log` command to show previous run names.

### `-c`

Specify the path to a specific config file (this is a core Nextflow command). See the [nf-core website documentation](https://nf-co.re/usage/configuration) for more information.

## Custom configuration

### Resource requests

Whilst the default requirements set within the pipeline will hopefully work for most people and with most input data, you may find that you want to customise the compute resources that the pipeline requests. Each step in the pipeline has a default set of requirements for number of CPUs, memory and time. For most of the pipeline steps, if the job exits with any of the error codes specified [here](https://github.com/nf-core/rnaseq/blob/4c27ef5610c87db00c3c5a3eed10b1d161abf575/conf/base.config#L18) it will automatically be resubmitted with higher resources request (2 x original, then 3 x original). If it still fails after the third attempt then the pipeline execution is stopped.

To change the resource requests, please see the [max resources](https://nf-co.re/docs/running/configuration/nextflow-for-your-system#set-max-resources) and [customise process resources](https://nf-co.re/docs/running/configuration/nextflow-for-your-system#customize-process-resources) section of the nf-core website.

### Custom Containers

In some cases, you may wish to change the container or conda environment used by a pipeline steps for a particular tool. By default, nf-core pipelines use containers and software from the [biocontainers](https://biocontainers.pro/) or [bioconda](https://bioconda.github.io/) projects. However, in some cases the pipeline specified version maybe out of date.

To use a different container from the default container or conda environment specified in a pipeline, please see the [updating tool versions](https://nf-co.re/docs/running/configuration/nextflow-for-your-system#update-tool-versions) section of the nf-core website.

### Custom Tool Arguments

A pipeline might not always support every possible argument or option of a particular tool used in pipeline. Fortunately, nf-core pipelines provide some freedom to users to insert additional parameters that the pipeline does not include by default.

To learn how to provide additional arguments to a particular tool of the pipeline, please see the [customising tool arguments](https://nf-co.re/docs/running/configuration/nextflow-for-your-system#modifying-tool-arguments) section of the nf-core website.

### nf-core/configs

In most cases, you will only need to create a custom config as a one-off but if you and others within your organisation are likely to be running nf-core pipelines regularly and need to use the same settings regularly it may be a good idea to request that your custom config file is uploaded to the `nf-core/configs` git repository. Before you do this please can you test that the config file works with your pipeline of choice using the `-c` parameter. You can then create a pull request to the `nf-core/configs` repository with the addition of your config file, associated documentation file (see examples in [`nf-core/configs/docs`](https://github.com/nf-core/configs/tree/master/docs)), and amending [`nfcore_custom.config`](https://github.com/nf-core/configs/blob/master/nfcore_custom.config) to include your custom profile.

See the main [Nextflow documentation](https://www.nextflow.io/docs/latest/config.html) for more information about creating your own configuration files.

If you have any questions or issues please send us a message on [Slack](https://nf-co.re/join/slack) on the [`#configs` channel](https://nfcore.slack.com/channels/configs).

## Running in the background

Nextflow handles job submissions and supervises the running jobs. The Nextflow process must run until the pipeline is finished.

The Nextflow `-bg` flag launches Nextflow in the background, detached from your terminal so that the workflow does not stop if you log out of your session. The logs are saved to a file.

Alternatively, you can use `screen` / `tmux` or similar tool to create a detached session which you can log back into at a later time.
Some HPC setups also allow you to run nextflow within a cluster job submitted your job scheduler (from where it submits more jobs).

## Nextflow memory requirements

In some cases, the Nextflow Java virtual machines can start to request a large amount of memory.
We recommend adding the following line to your environment to limit this (typically in `~/.bashrc` or `~/.bash_profile`):

```bash
NXF_OPTS='-Xms1g -Xmx4g'
```
