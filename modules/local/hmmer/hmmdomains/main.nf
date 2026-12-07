// Picks the best profile per stretch of sequence, where HMMER_HMMRANK picks one per sequence
process HMMER_HMMDOMAINS {
    tag "$meta.id"
    label 'process_medium'

    conda "${moduleDir}/environment.yml"
    container "${workflow.containerEngine in ['singularity', 'apptainer'] && !task.ext.singularity_pull_docker_container
        ? 'https://community-cr-prod.seqera.io/docker/registry/v2/blobs/sha256/09/091592d745d06c281c369762662c9d3a76d531b080825f3c575eb344525509e9/data'
        : 'community.wave.seqera.io/library/r-base_r-dplyr_r-readr_r-stringr_r-tidyr:212611794e6c2564'}"

    input:
    tuple val(meta), path(domtblouts)   // HMMER_HMMSEARCH.out.domain_summary
    val max_overlap                     // fraction of the shorter envelope two hits may share and still both be kept

    output:
    tuple val(meta), path("*.hmmdomains.tsv.gz"),       emit: domains
    tuple val(meta), path("*.hmmarchitectures.tsv.gz"), emit: architectures
    path "versions.yml", emit: versions, topic: versions

    when:
    task.ext.when == null || task.ext.when

    script:
    def prefix = task.ext.prefix ?: "${meta.id}"

    """
    #!/usr/bin/env Rscript
    library(readr)
    library(dplyr)
    library(tidyr)
    library(stringr)

    # d0..d8 name unused --domtblout columns

    read_domtbl <- function(fname) {
        read_fwf(
            fname, fwf_cols(content = c(1, NA)),
            col_types = cols(content = col_character()), comment = '#'
        ) %>%
            filter(! str_detect(content, '^ *#')) %>%
            separate(
                content,
                c(
                    'accno', 'd0', 'tlen', 'model', 'd1', 'qlen', 'd2', 'd3', 'd4', 'd5', 'd6',
                    'cevalue', 'ievalue', 'score', 'd7',
                    'hmm_from', 'hmm_to', 'ali_from', 'ali_to', 'env_from', 'env_to', 'd8', 'rest'
                ),
                '\\\\s+', extra = 'merge', convert = FALSE
            ) %>%
            transmute(
                profile = basename(fname) %>% str_remove('\\\\.domtbl\\\\.gz\$'),
                accno, model,
                across(c(tlen, qlen, hmm_from, hmm_to, ali_from, ali_to, env_from, env_to), as.integer),
                across(c(cevalue, ievalue, score), as.double)
            )
    }

    domains <- bind_rows(lapply(list.files(pattern = '\\\\.domtbl\\\\.gz\$'), read_domtbl)) %>%
        # An hmm file may hold several models
        group_by(profile) %>%
        mutate(label = if (n_distinct(model) > 1) paste(profile, model, sep = ':') else profile) %>%
        ungroup()

    domains <- domains[
        order(
            domains[['accno']], -domains[['score']], domains[['ievalue']],
            domains[['profile']], domains[['model']]
        ),
    ]

    # Envelope coordinates: ali bounds under-count how much sequence a domain occupies
    from   <- domains[['env_from']]
    to     <- domains[['env_to']]
    len    <- to - from + 1L
    keep   <- logical(nrow(domains))
    blocks <- rle(domains[['accno']])[['lengths']]
    ends   <- cumsum(blocks)
    starts <- ends - blocks + 1L

    for (b in seq_along(starts)) {
        if (blocks[b] == 1L) {
            keep[starts[b]] <- TRUE
            next
        }
        kept <- integer(0)
        for (i in starts[b]:ends[b]) {
            if (!length(kept) || all(
                pmax(0L, pmin(to[i], to[kept]) - pmax(from[i], from[kept]) + 1L) / pmin(len[i], len[kept]) <= ${max_overlap}
            )) {
                kept <- c(kept, i)
            }
        }
        keep[kept] <- TRUE
    }

    resolved <- domains[keep, ] %>%
        arrange(accno, env_from) %>%
        group_by(accno) %>%
        mutate(i = row_number(), n = n()) %>%
        ungroup() %>%
        transmute(
            accno, i, n, profile, model, label, score, cevalue, ievalue, tlen, qlen,
            hmm_from, hmm_to, hmm_len = hmm_to - hmm_from + 1L,
            ali_from, ali_to, ali_len = ali_to - ali_from + 1L,
            env_from, env_to, env_len = env_to - env_from + 1L
        )

    write_tsv(resolved, '${prefix}.hmmdomains.tsv.gz')

    # One dash per twentieth of uncovered sequence, at least one per gap

    dashes <- function(gap, tlen) {
        ifelse(gap > 0L, pmax(1L, as.integer(round(gap / tlen * 20))), 0L)
    }

    resolved %>%
        group_by(accno) %>%
        mutate(
            # Hits may overlap or nest, so measure from the furthest end so far
            reach = lag(cummax(env_to), default = 0L),
            new = pmax(0L, env_to - pmax(env_from - 1L, reach)),
            piece = paste0(
                strrep('-', dashes(env_from - reach - 1L, tlen)),
                '<', label, '>',
                if_else(i == n, strrep('-', dashes(tlen - max(env_to), tlen)), '')
            )
        ) %>%
        summarise(
            tlen = tlen[1], n_domains = n(), covered = sum(new),
            architecture = paste(label, collapse = '|'),
            sketch = paste(piece, collapse = ''),
            .groups = 'drop'
        ) %>%
        write_tsv('${prefix}.hmmarchitectures.tsv.gz')

    pkgs <- c('dplyr', 'readr', 'stringr', 'tidyr')
    writeLines(
        c(
            "\\"${task.process}\\":",
            paste0("    r-base: ", paste0(R.Version()[c("major","minor")], collapse = ".")),
            paste0("    r-", pkgs, ": ", sapply(pkgs, function(p) as.character(packageVersion(p))))
        ),
        "versions.yml"
    )
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"

    """
    echo 'accno\ti\tn\tprofile\tmodel\tlabel\tscore\tcevalue\tievalue\ttlen\tqlen\thmm_from\thmm_to\thmm_len\tali_from\tali_to\tali_len\tenv_from\tenv_to\tenv_len' > ${prefix}.hmmdomains.tsv
    gzip ${prefix}.hmmdomains.tsv

    echo 'accno\ttlen\tn_domains\tcovered\tarchitecture\tsketch' > ${prefix}.hmmarchitectures.tsv
    gzip ${prefix}.hmmarchitectures.tsv

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        r-base: \$(Rscript -e "cat(strsplit(R.version[['version.string']], ' ')[[1]][3])")
        r-dplyr: \$(Rscript -e "cat(as.character(packageVersion('dplyr')))")
        r-readr: \$(Rscript -e "cat(as.character(packageVersion('readr')))")
        r-stringr: \$(Rscript -e "cat(as.character(packageVersion('stringr')))")
        r-tidyr: \$(Rscript -e "cat(as.character(packageVersion('tidyr')))")
    END_VERSIONS
    """
}
