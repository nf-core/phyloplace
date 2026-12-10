//
// Subworkflow with functionality specific to the nf-core/phyloplace pipeline
//

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    IMPORT FUNCTIONS / MODULES / SUBWORKFLOWS
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

include { UTILS_NFSCHEMA_PLUGIN     } from '../../nf-core/utils_nfschema_plugin'
include { paramsSummaryMap          } from 'plugin/nf-schema'
include { samplesheetToList         } from 'plugin/nf-schema'
include { paramsHelp                } from 'plugin/nf-schema'
include { completionEmail           } from '../../nf-core/utils_nfcore_pipeline'
include { completionSummary         } from '../../nf-core/utils_nfcore_pipeline'
include { UTILS_NFCORE_PIPELINE     } from '../../nf-core/utils_nfcore_pipeline'
include { UTILS_NEXTFLOW_PIPELINE   } from '../../nf-core/utils_nextflow_pipeline'

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    SUBWORKFLOW TO INITIALISE PIPELINE
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

workflow PIPELINE_INITIALISATION {

    take:
    version             // boolean: Display version and exit
    validate_params     // boolean: Boolean whether to validate parameters against the schema at runtime
    monochrome_logs     // boolean: Do not use coloured log outputs
    nextflow_cli_args   //   array: List of positional nextflow CLI args
    outdir              //  string: The output directory where the results will be saved
    id                  //  string: From params.id
    queryseqfile        //  string: From params.queryseqfile
    refseqfile          //  string: From params.refseqfile
    refphylogeny        //  string: From params.refphylogeny
    model               //  string: From params.model
    taxonomy            //  string: From params.taxonomy
    hmmfile             //  string: From params.hmmfile
    alignmethod         //  string: From params.alignmethod
    min_query_columns   // integer: From params.min_query_columns, used for rows that don't set it
    min_reference_coverage // float: From params.min_reference_coverage, used for rows that don't set it
    phyloplace_input    //  string: Path to phyloplace input samplesheet
    phylosearch_input   //  string: Comma-separated paths to phylosearch target sheets
    phylosearch_targets //  string: Comma-separated target names to keep from the phylosearch target sheets, or null for all
    search_fasta        //  string: From params.search_fasta
    help                // boolean: Display help message and exit
    help_full           // boolean: Show the full help message
    show_hidden         // boolean: Show hidden parameters in the help message

    main:

    ch_versions = channel.empty()

    //
    // Print version and exit if required and dump pipeline parameters to JSON file
    //
    UTILS_NEXTFLOW_PIPELINE (
        version,
        true,
        outdir,
        workflow.profile.tokenize(',').intersect(['conda', 'mamba']).size() >= 1
    )

    //
    // Validate parameters and generate parameter summary to stdout
    //

    def before_text = ""
    def after_text = ""
    before_text = """
-\033[2m----------------------------------------------------\033[0m-
                                        \033[0;32m,--.\033[0;30m/\033[0;32m,-.\033[0m
\033[0;34m        ___     __   __   __   ___     \033[0;32m/,-._.--~\'\033[0m
\033[0;34m  |\\ | |__  __ /  ` /  \\ |__) |__         \033[0;33m}  {\033[0m
\033[0;34m  | \\| |       \\__, \\__/ |  \\ |___     \033[0;32m\\`-._,-`-,\033[0m
                                        \033[0;32m`._,._,\'\033[0m
\033[0;35m  nf-core/phyloplace ${workflow.manifest.version}\033[0m
-\033[2m----------------------------------------------------\033[0m-
"""
    after_text = """${workflow.manifest.doi ? "\n* The pipeline\n" : ""}${workflow.manifest.doi.tokenize(",").collect { doi -> "    https://doi.org/${doi.trim().replace('https://doi.org/','')}"}.join("\n")}${workflow.manifest.doi ? "\n" : ""}
* The nf-core framework
    https://doi.org/10.1038/s41587-020-0439-x

* Software dependencies
    https://github.com/nf-core/phyloplace/blob/master/CITATIONS.md
"""
    if (monochrome_logs) {
        before_text = before_text.replaceAll(/\033\[[0-9;]*m/, '')
    }

    command = "nextflow run ${workflow.manifest.name} -profile <docker/singularity/.../institute> --input samplesheet.csv --outdir <OUTDIR>"

    UTILS_NFSCHEMA_PLUGIN (
        workflow,
        validate_params,
        null,
        help,
        help_full,
        show_hidden,
        before_text,
        after_text,
        command,
        null
    )

    //
    // Check config provided to the pipeline
    //
    UTILS_NFCORE_PIPELINE (
        nextflow_cli_args
    )

    //
    // Custom validation for pipeline parameters
    //
    validateInputParameters()

    //
    // If provided, create channel from either of the two types of input file provided through phyloplace_input or phylosearch_input
    //

    // Check mandatory parameters and construct the input channel for the pipeline
    ch_phylosearch_data = channel.empty()
    ch_sequence_fasta   = channel.empty()
    ch_phyloplace_data  = channel.empty()

    if ( phylosearch_targets && !( phylosearch_input && search_fasta ) ) {
        log.warn "--phylosearch_targets is ignored unless both --phylosearch_input and --search_fasta are given"
    }

    if ( phylosearch_input && search_fasta ) {
        ch_phylosearch_data = channel.fromList(combinePhylosearchSheets(phylosearch_input, phylosearch_targets, "${projectDir}/assets/schema_phylosearch_input.json"))
            .map { vmeta, vhmm, vextract_hmm, vrefseqfile, vrefphylogeny, vmodel, valignmethod, vtaxonomy, vreftreename, vmin_query_columns, vmin_reference_coverage ->
                [
                    meta: vmeta,
                    data: [
                        alignmethod:            valignmethod ?: 'clustalo',
                        hmm:                    vhmm,
                        extract_hmm:            vextract_hmm,
                        refseqfile:             vrefseqfile,
                        refphylogeny:           vrefphylogeny,
                        model:                  vmodel,
                        taxonomy:               vtaxonomy,
                        reftreename:            vreftreename,
                        min_query_columns:      numberOrDefault(vmin_query_columns, min_query_columns),
                        min_reference_coverage: numberOrDefault(vmin_reference_coverage, min_reference_coverage)
                    ]
                ]
            }
        channel.fromPath(search_fasta)
            .set { ch_sequence_fasta }
    } else if ( phyloplace_input ) {
        ch_phyloplace_data = channel.fromList(samplesheetToList(phyloplace_input, "${projectDir}/assets/schema_phyloplace_input.json"))
            .map { vmeta, vqueryseqfile, vrefseqfile, vrefphylogeny, vhmmfile, vmodel, valignmethod, vtaxonomy, vreftreename, vmin_query_columns, vmin_reference_coverage ->
                if ( vhmmfile && valignmethod == 'mafft' ) {
                    log.warn "Row '${vmeta.id}' sets alignmethod to 'mafft' but also provides hmmfile -- hmmfile is only used by the hmmer alignment branch, so alignmethod will be 'hmmer' for this row instead."
                }
                [
                    meta: vmeta,
                    data: [
                        alignmethod:            vhmmfile ? 'hmmer' : (valignmethod ?: 'clustalo'),
                        queryseqfile:           vqueryseqfile,
                        refseqfile:             vrefseqfile,
                        hmmfile:                vhmmfile,
                        refphylogeny:           vrefphylogeny,
                        model:                  vmodel,
                        taxonomy:               vtaxonomy,
                        reftreename:            vreftreename,
                        min_query_columns:      numberOrDefault(vmin_query_columns, min_query_columns),
                        min_reference_coverage: numberOrDefault(vmin_reference_coverage, min_reference_coverage)
                    ]
                ]
            }
    } else if ( id && queryseqfile && refseqfile && refphylogeny && model ) {
        if ( hmmfile && alignmethod == 'mafft' ) {
            log.warn "--alignmethod is 'mafft' but --hmmfile was also given -- hmmfile is only used by the hmmer alignment branch, so alignmethod will be 'hmmer' instead."
        }
        channel.of([
            meta: [ id: id ],
            data: [
                alignmethod:            hmmfile ? 'hmmer' : alignmethod,
                queryseqfile:           file(queryseqfile),
                refseqfile:             file(refseqfile),
                refphylogeny:           file(refphylogeny),
                hmmfile:                hmmfile     ? file(hmmfile)  : [],
                model:                  model,
                taxonomy:               taxonomy    ? file(taxonomy) : [],
                reftreename:            null,
                min_query_columns:      min_query_columns,
                min_reference_coverage: min_reference_coverage
            ]
        ])
            .set { ch_phyloplace_data }
    } else if ( phylosearch_input ) {
        exit 1, "For phylosearch mode, you need to provide an input target sheet with --phylosearch_input *and* a fasta file with --search_fasta"
    } else {
        exit 1, "For phyloplace mode, you need to provide an input sample sheet with --phyloplace_input or the corresponding info with individual parameters"
    }

    emit:
    phyloplace_data  = ch_phyloplace_data
    phylosearch_data = ch_phylosearch_data
    sequence_fasta   = ch_sequence_fasta
    versions         = ch_versions
}

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    SUBWORKFLOW FOR PIPELINE COMPLETION
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/

workflow PIPELINE_COMPLETION {

    take:
    email           //  string: email address
    email_on_fail   //  string: email address sent on pipeline failure
    plaintext_email // boolean: Send plain-text email instead of HTML
    outdir          //    path: Path to output directory where results will be published
    monochrome_logs // boolean: Disable ANSI colour codes in log output
    multiqc_report  //  string: Path to MultiQC report

    main:
    summary_params = paramsSummaryMap(workflow, parameters_schema: "nextflow_schema.json")
    def multiqc_reports = multiqc_report.toList()

    //
    // Completion email and summary
    //
    workflow.onComplete {
        if (email || email_on_fail) {
            completionEmail(
                summary_params,
                email,
                email_on_fail,
                plaintext_email,
                outdir,
                monochrome_logs,
                multiqc_reports.isBound() ? multiqc_reports.getVal() : [],
            )
        }

        completionSummary(monochrome_logs)

    }

    workflow.onError {
        log.error "Pipeline failed. Please refer to troubleshooting docs for common issues: https://nf-co.re/docs/running/troubleshooting"
    }
}

/*
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    FUNCTIONS
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
*/
//
// Read the sheets in a comma-separated list, require unique target names and keep only the comma-separated `targets`, if given
//
def combinePhylosearchSheets(String sheets, String targets, String schema) {
    def rows = sheets.tokenize(',').collectMany { sheet -> samplesheetToList(sheet, schema) }
    def ids  = rows.collect { row -> row[0].id }

    def duplicated = ids.countBy { tid -> tid }.findAll { _tid, n -> n > 1 }.keySet()
    if ( duplicated ) {
        error "Target names must be unique across all --phylosearch_input files, but these occur more than once: ${duplicated.join(', ')}"
    }

    if ( !targets ) {
        return rows
    }

    def wanted  = targets.tokenize(',')
    def unknown = wanted - ids
    if ( unknown ) {
        error "--phylosearch_targets names targets that are not in --phylosearch_input: ${unknown.join(', ')}"
    }
    return rows.findAll { row -> row[0].id in wanted }
}

// An empty cell of a numeric sheet column arrives as an empty list, not as null.
// Test for a number rather than truthiness: a row value of 0 must override a nonzero default.
def numberOrDefault(value, default_value) {
    return value instanceof Number ? value : default_value
}

//
// Check and validate pipeline parameters
//
def validateInputParameters() {
}

//
// Generate methods description for MultiQC
//
def toolCitationText() {
    // Can use ternary operators to dynamically construct based conditions, e.g. params["run_xyz"] ? "Tool (Foo et al. 2023)" : "",
    // Uncomment function in methodsDescriptionText to render in MultiQC report
    def citation_text = [
            "Tools used in the workflow included:",
            "HMMER (Eddy 2011),",
            "Clustal Omega (Sievers et al. 2011),",
            "MAFFT (Katoh et al. 2002),",
            "EPA-NG (Barbera et al. 2019),",
            "Gappa (Czech et al. 2020),",
            "DuckDB (Raasveldt and Mühleisen 2019),",
            "R (R Core Team 2026),",
            "tidyverse (Wickham et al. 2019),",
            "Biopython (Cock et al. 2009),",
            "MultiQC (Ewels et al. 2016)."
        ].join(' ').trim()

    return citation_text
}

def toolBibliographyText() {
    // Can use ternary operators to dynamically construct based conditions, e.g. params["run_xyz"] ? "<li>Author (2023) Pub name, Journal, DOI</li>" : "",
    // Uncomment function in methodsDescriptionText to render in MultiQC report
    def reference_text = [
            "<li>Eddy, Sean R. “Accelerated Profile HMM Searches.” PLoS Comput Biol 7, no. 10 (October 20, 2011): e1002195. https://doi.org/10.1371/journal.pcbi.1002195.</li>",
            "<li>Sievers, F., Wilm, A., Dineen, D., Gibson, T. J., Karplus, K., Li, W., Lopez, R., McWilliam, H., Remmert, M., Söding, J., Thompson, J. D., & Higgins, D. G. (2011). Fast, scalable generation of high-quality protein multiple sequence alignments using Clustal Omega. Molecular Systems Biology, 7(1), 539. https://doi.org/10.1038/msb.2011.75</li>",
            "<li>Katoh, Kazutaka, Kazuharu Misawa, Kei‐ichi Kuma, and Takashi Miyata. “MAFFT: A Novel Method for Rapid Multiple Sequence Alignment Based on Fast Fourier Transform.” Nucleic Acids Research 30, no. 14 (July 15, 2002): 3059–66. https://doi.org/10.1093/nar/gkf436.</li>",
            "<li>Barbera, Pierre, Alexey M Kozlov, Lucas Czech, Benoit Morel, Diego Darriba, Tomáš Flouri, and Alexandros Stamatakis. “EPA-Ng: Massively Parallel Evolutionary Placement of Genetic Sequences.” Systematic Biology 68, no. 2 (March 1, 2019): 365–69. https://doi.org/10.1093/sysbio/syy054.</li>",
            "<li>Czech, Lucas, Pierre Barbera, and Alexandros Stamatakis. “Genesis and Gappa: Processing, Analyzing and Visualizing Phylogenetic (Placement) Data.” Bioinformatics 36, no. 10 (May 1, 2020): 3263–65. https://doi.org/10.1093/bioinformatics/btaa070.</li>",
            "<li>Raasveldt, M., & Mühleisen, H. (2019). DuckDB: an Embeddable Analytical Database. Proceedings of the 2019 International Conference on Management of Data, 1981–1984. https://doi.org/10.1145/3299869.3320212</li>",
            "<li>R Core Team (2026). R: A Language and Environment for Statistical Computing. R Foundation for Statistical Computing, Vienna, Austria. https://doi.org/10.32614/R.manuals.</li>",
            "<li>Wickham, H., Averick, M., Bryan, J., et al. (2019). Welcome to the tidyverse. Journal of Open Source Software, 4(43), 1686. https://doi.org/10.21105/joss.01686</li>",
            "<li>Cock, P. J. A., Antao, T., Chang, J. T., et al. (2009). Biopython: freely available Python tools for computational molecular biology and bioinformatics. Bioinformatics, 25(11), 1422–1423. https://doi.org/10.1093/bioinformatics/btp163</li>",
            "<li>Ewels, P., Magnusson, M., Lundin, S., & Käller, M. (2016). MultiQC: summarize analysis results for multiple tools and samples in a single report. Bioinformatics , 32(19), 3047–3048. doi: 10.1093/bioinformatics/btw354</li>"
        ].join(' ').trim()

    return reference_text
}

def methodsDescriptionText(mqc_methods_yaml) {
    // Convert  to a named map so can be used as with familiar NXF ${workflow} variable syntax in the MultiQC YML file
    def meta = [:]
    meta.workflow = workflow.toMap()
    meta["manifest_map"] = workflow.manifest.toMap()

    // Pipeline DOI
    if (meta.manifest_map.doi) {
        // Using a loop to handle multiple DOIs
        // Removing `https://doi.org/` to handle pipelines using DOIs vs DOI resolvers
        // Removing ` ` since the manifest.doi is a string and not a proper list
        def temp_doi_ref = ""
        def manifest_doi = meta.manifest_map.doi.tokenize(",")
        manifest_doi.each { doi_ref ->
            temp_doi_ref += "(doi: <a href=\'https://doi.org/${doi_ref.replace("https://doi.org/", "").replace(" ", "")}\'>${doi_ref.replace("https://doi.org/", "").replace(" ", "")}</a>), "
        }
        meta["doi_text"] = temp_doi_ref.substring(0, temp_doi_ref.length() - 2)
    } else meta["doi_text"] = ""
    meta["nodoi_text"] = meta.manifest_map.doi ? "" : "<li>If available, make sure to update the text to include the Zenodo DOI of version of the pipeline used. </li>"

    // Tool references
    meta["tool_citations"] = ""
    meta["tool_bibliography"] = ""

    meta["tool_citations"] = toolCitationText().replaceAll(", \\.", ".").replaceAll("\\. \\.", ".").replaceAll(", \\.", ".")
    meta["tool_bibliography"] = toolBibliographyText()


    def methods_text = mqc_methods_yaml.text

    def engine =  new groovy.text.SimpleTemplateEngine()
    def description_html = engine.createTemplate(methods_text).make(meta)

    return description_html.toString()
}
