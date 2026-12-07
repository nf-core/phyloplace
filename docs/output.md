# nf-core/phyloplace: Output

## Introduction

This document describes the output produced by the pipeline. Most of the plots are taken from the MultiQC report, which summarises results at the end of the pipeline.

The directories listed below will be created in the results directory after the pipeline has finished. All paths are relative to the top-level results directory.

## Pipeline overview

The pipeline is built using [Nextflow](https://www.nextflow.io/) and processes data using the following steps:

- [HMMER](#hmmer) - If the pipeline is run in "search and place" mode, an initial HMMER search is performed to identify query sequences for placement
- [Taxonomy](#taxonomy) - If `--refseqfile` is FASTA and no `--taxonomy` file is given, taxonomy is derived from the reference sequences' own headers
- [Alignment](#alignment) - Align query sequences to the reference alignment
- [Filtering of query sequences](#filtering-of-query-sequences) - Drop query sequences that EPA-NG cannot place, or that cover too little of the reference alignment
- [Placement](#placement) - Place query sequences in the reference phylogeny
- [Summary](#summary) - Summarise placement with a grafted tree, a classification and a heattree
- [MultiQC](#multiqc) - Aggregate report describing results and QC from the whole pipeline
- [Pipeline information](#pipeline-information) - Report metrics generated during the workflow execution

### Taxonomy

When `--refseqfile` is FASTA and `--taxonomy` is not given, taxonomy is instead derived from each reference sequence's own header (see [the usage documentation](usage.md#deriving-taxonomy-from-fasta-headers)).
Headers are stripped down to a bare id in the process, regardless of whether taxonomy came from a header or an explicit `--taxonomy` file.

<details markdown="1">
<summary>Output files</summary>

- `resolvetaxonomy/`
  - `*.resolved.tax`: Resolved taxonomy: two tab-separated columns, `id` and `taxonomy` (the taxonomy string itself, `;`-separated ranks).
  - `*.resolved.*`: Reference sequences, same format as `--refseqfile`, headers stripped to a bare id.
  - `*.warnings.txt`: One line per warning (e.g. records with no taxonomy from either source); empty if none.

</details>

### Alignment

Alignment of query sequences is done either with [HMMER](http://hmmer.org/), [Clustal Omega](http://www.clustal.org/omega/) or [MAFFT](https://mafft.cbrc.jp/alignment/software/).

#### HMMER

In the "search and place" mode of the pipeline, `hmmsearch` output files as well as a `*.hmmrank.tsv.gz` summarising the search, are output.

When using HMMER as the alignment program, a profile is first built, which is then used to align _both_ the query and reference sequences, hence the presence of alignment files for the reference sequences in the output.
The reference sequences are realigned because a profile built from an alignment will rarely reflect the structure of that alignment in all parts.
In particular, gappy positions in the original alignment will typically not be covered by the profile.
These positions are often not phylogenetically informative or reliable.
The MAFFT alignment strategy keeps the structure of the original reference alignment.

<details markdown="1">
<summary>Output files</summary>

- `hmmer/`
  - `*.query.hmmalign.sto.gz`: Query sequences aligned to reference HMM, in [Stockholm format](https://sonnhammer.sbc.su.se/Stockholm.html).
  - `*.query.hmmalign.masked.sthlm.gz`: Masked query sequence alignment, in Stockholm format.
  - `*.query.hmmalign.masked.afa.gz`: Masked query sequence alignment, in Fasta format.
  - `*.ref.hmmalign.sto.gz`: Reference sequences aligned to reference HMM, in [Stockholm format](https://sonnhammer.sbc.su.se/Stockholm.html).
  - `*.ref.hmmalign.masked.sthlm.gz`: Masked reference sequence alignment, in Stockholm format.
  - `*.ref.hmmalign.masked.afa.gz`: Masked reference sequence alignment, in Fasta format.
  - `*.ref.hmmbuild.txt`: Log from HMM profile build.
  - `*.ref.hmm.gz`: HMM profile made from the reference alignment, if not provided using the `hmmfile` parameter.
  - `*.ref.unaligned.afa.gz`: "Unaligned", i.e. without gap characters, reference sequences in Fasta format.
  - `*.hmm`: Profiles extracted from a multi-profile `hmm` file with the `extract_hmm` target sheet column, in "search and place" mode.
  - `*.tbl.gz`: Per-sequence hit table (`--tblout`) for individual `hmmsearch` runs in "search and place" mode.
  - `*.domtbl.gz`: Per-domain hit table (`--domtblout`) for individual `hmmsearch` runs in "search and place" mode, only written when `--save_domtblout` is set.
    Unlike the per-sequence table, this one carries alignment coordinates for each domain, which are needed to work out profile coverage or to find genes split over several ORFs.
  - `*.txt.gz`: Standard, human-readable, format results for individual `hmmsearch` runs in "search and place" mode.
  - `*.tblout.tsv.gz`, `*.domtblout.tsv.gz`: The per-sequence and per-domain hit tables of all profiles, combined into one tab-separated file each; the per-domain one only when `--save_domtblout` is set.
  - `*.hmmrank.tsv.gz`: Summarised `hmmsearch` results, one row per sequence and profile, ranking the profiles that matched each sequence.
    When `--save_domtblout` is set, each row also carries the sequence and profile lengths (`tlen`, `qlen`) and, for each of the `hmm`, `ali` and `env` coordinate sets, the match bounds (`x_from`, `x_to`), the covered length (`x_len`) and the number of separate stretches it falls into (`x_n_islands`) -- e.g. profile coverage is `hmm_len / qlen`.
    Rows whose hit cleared the per-sequence threshold but has no domain records of its own (possible, since `--domtblout` uses a stricter per-domain threshold) carry `NA` in all of these columns instead.
  - `*.hmmdomains.tsv.gz`: Domain-level summary, one row per retained domain, only written when `--save_domtblout` is set.
    Where `*.hmmrank.tsv.gz` asks which profile fits a sequence best, this asks which profile fits each _stretch_ of it best, so a sequence carrying several domains keeps one row per domain rather than collapsing to a single hit.
    Each row carries the sequence, the domain's position `i` of `n` along it, the winning profile and model, the domain's own score and E-values, the sequence and profile lengths, and `from`, `to` and `len` for each of the `hmm`, `ali` and `env` coordinate sets.
    See `--domain_max_overlap` for how competing profiles are resolved.
    No score or E-value threshold is applied; see the [usage documentation](usage.md) before filtering the rows.
  - `*.hmmarchitectures.tsv.gz`: One row per sequence summarising the above: the sequence, its length, how many domains were retained, how many residues they cover between them, the architecture -- those domains' labels in order along the sequence, joined by `|` -- and a sketch of the same arrangement.
    Sequences with the same domain arrangement get the same architecture string, so it groups directly.
    The label is the profile name, or `profile:model` where one profile file holds several models and the name alone wouldn't say what matched.
    The sketch draws that arrangement for reading rather than parsing, each domain in angle brackets and each dash a twentieth of the sequence left uncovered (only the gaps are to scale), so a two-domain protein comes out as something like `----<PF00034>--<PF13442>---`.
    A gap shorter than a twentieth still gets one dash rather than disappearing, and domains kept despite overlapping have no gap between them to draw.
- `duckdb/`
  - `*.tblout.parquet`, `*.domtblout.parquet`: The same combined hit tables, in Parquet format.
- `seqtk/`
  - `*.fa.gz`: The sequences whose best hit was each profile, in Fasta format. These are the query sequences for placement.

</details>

#### Clustal Omega

Clustal Omega aligns the query sequences to the reference alignment as a profile.
Since the resulting alignment contains both query and reference sequences it needs to be split, which is done with EPA-NG, which places two files in the `epang` directory.

<details markdown="1">
<summary>Output files</summary>

- `clustalo/`
  - `*.aln.gz`: Full alignment, containing both reference and query sequences.
- `epang/`
  - `*.query.fasta.gz`: Aligned query sequences in Fasta format.
  - `*.reference.fasta.gz`: Aligned reference sequences in Fasta format.

</details>

#### MAFFT

When MAFFT is used for alignment, it is run with the `--keeplength` option to ensure the structure of the query alignment is identical to the reference alignment.
Since the resulting alignment contains both query and reference sequences it needs to be split, which is done with EPA-NG, which places two files in the `epang` directory.

<details markdown="1">
<summary>Output files</summary>

- `mafft/`
  - `*.fas.gz`: Full alignment, containing both reference and query sequences.
- `epang/`
  - `*.query.fasta.gz`: Aligned query sequences in Fasta format.
  - `*.reference.fasta.gz`: Aligned reference sequences in Fasta format.

</details>

### Filtering of query sequences

Before placement, query sequences that fall below `--min_query_columns` or `--min_reference_coverage` are dropped, see the [usage documentation](usage.md#filtering-of-query-sequences-before-placement).

<details markdown="1">
<summary>Output files</summary>

- `filterquery/`
  - `*.filterquery.tsv`: One row per query sequence, with the number of columns of the alignment occupied by the reference sequences (`reference_columns`), the number of those columns in which the query has a residue (`query_columns`), the fraction (`reference_coverage`), the number of those columns in which the query has a residue that EPA-NG does not treat as a gap (`unambiguous_columns`), and whether the sequence was `kept` (`true` or `false`).

</details>

### Placement

Phylogenetic placement of query sequences is performed with [EPA-NG](https://github.com/Pbdas/epa-ng).

<details markdown="1">
<summary>Output files</summary>

- `epang/`
  - `*.epa_info.log`: Log file from phylogenetic placement with EPA-NG.
  - `*.epa_result.jplace.gz`: Main result file from EPA-NG in jplace format.

</details>

### Summary

A number of summary operations are performed with [Gappa](https://github.com/lczech/gappa) after placement.
First, the query sequences are grafted on to the reference tree to produce a comprehensive tree containing all sequences.
Second, the "heattree" function is called which produces phylogenies in different formats with branches coloured to indicate the number of placed sequences in various parts of the tree.
Third, if a classification of the reference sequences is available (see [Taxonomy](#taxonomy)), a classification of query sequences is performed.

<details markdown="1">
<summary>Output files</summary>

- `gappa/`
  - `*.graft.newick`: Full phylogeny with query sequences grafted on to the reference phylogeny.
  - `*.heattree.*`: Files from calling `gappa examine heat-tree`, see the [Gappa documentation](https://github.com/lczech/gappa/wiki/Subcommand:-heat-tree) for details.
  - `*.taxonomy.*`: Classification files from calling `gappa examine assign`, see the [Gappa documentation](https://github.com/lczech/gappa/wiki/Subcommand:-assign) for details.

</details>

When rows of a sample or target sheet share a `reftreename` (see [Summarising several profiles on one reference tree](usage.md#summarising-several-profiles-on-one-reference-tree)), the same three summaries are also produced once for the group as a whole, on top of the per-row ones above.
The group's placements are first merged into a single jplace file, since `gappa examine graft` summarises each jplace file it is given separately, and then grafted, classified and heat-treed from that.

<details markdown="1">
<summary>Output files</summary>

- `gappa/`
  - `*.joint.merge.jplace.gz`: The group's placements merged into one jplace file, one per `reftreename`.
  - `*.joint.graft.newick`: Full phylogeny with the query sequences of every profile in the group grafted on to the shared reference phylogeny.
  - `*.joint.heattree.*`: As `*.heattree.*`, but counting the placements of the whole group.
  - `*.joint.taxonomy.*`: As `*.taxonomy.*`, but classifying the whole group's query sequences at once. Only produced when the group has a taxonomy.

</details>

A sequence hit by more than one profile in the group is placed once per profile, so it appears once per placement in these files, under the same name each time.

### MultiQC

<details markdown="1">
<summary>Output files</summary>

- `multiqc/`
  - `multiqc_report.html`: a standalone HTML file that can be viewed in your web browser.
  - `multiqc_data/`: directory containing parsed statistics from the different tools used in the pipeline.
  - `multiqc_plots/`: directory containing static images from the report in various formats.

</details>

[MultiQC](http://multiqc.info) is a visualization tool that generates a single HTML report summarising all samples in your project. Most of the pipeline QC results are visualised in the report and further statistics are available in the report data directory.

Results generated by MultiQC collate pipeline QC from supported tools e.g. FastQC. The pipeline has special steps which also allow the software versions to be reported in the MultiQC output for future traceability. For more information about how to use MultiQC reports, see <http://multiqc.info>.

### Pipeline information

<details markdown="1">
<summary>Output files</summary>

- `pipeline_info/`
  - Reports generated by Nextflow: `execution_report.html`, `execution_timeline.html`, `execution_trace.txt` and `pipeline_dag.dot`/`pipeline_dag.svg`.
  - Reports generated by the pipeline: `pipeline_report.html`, `pipeline_report.txt` and `software_versions.yml`. The `pipeline_report*` files will only be present if the `--email` / `--email_on_fail` parameters are used when running the pipeline.
  - Reformatted samplesheet files used as input to the pipeline: `samplesheet.valid.csv`.
  - Parameters used by the pipeline run: `params.json`.

</details>

[Nextflow](https://docs.seqera.io/platform-cloud/reports/overview) provides excellent functionality for generating various reports relevant to the running and execution of the pipeline. This will allow you to troubleshoot errors with the running of the pipeline, and also provide you with other information such as launch commands, run times and resource usage.
