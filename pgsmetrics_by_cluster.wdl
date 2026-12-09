version 1.0

import "https://raw.githubusercontent.com/UW-GAC/prsmix_validation/refs/heads/main/pgsmetrics.wdl" as pgsmetrics
import "https://raw.githubusercontent.com/UW-GAC/prsmix_validation/refs/heads/best-pgs-catalog-score-wdl/cluster_tasks.wdl" as cluster_tasks

workflow pgsmetrics_by_cluster {
    input {
        File cluster_file
        Int min_samples_per_cluster=50
        File score_file
        File phenotype_file
        String trait_name
        String? covariates
    }

    call cluster_tasks.get_samples_by_cluster {
        input:
            cluster_file = cluster_file,
            phenotype_file = phenotype_file,
            min_samples_per_cluster = min_samples_per_cluster
    }

    scatter(sample_include_file in get_samples_by_cluster.sample_include_files) {
        call pgsmetrics.run_metrics {
            input:
                score_file = score_file,
                phenotype_file = phenotype_file,
                covariates = covariates,
                sample_include_file = sample_include_file,
                trait_name = trait_name
        }

        call add_cluster_id {
            input:
                sample_include_filename = sample_include_file,
                pgs_metrics_file = run_metrics.pgs_metrics,
                effect_metrics_file = run_metrics.effect_metrics
        }
    }

    call combine_across_clusters {
        input:
            pgs_metrics_files = add_cluster_id.pgs_metrics_with_cluster,
            effect_metrics_files = add_cluster_id.effect_metrics_with_cluster
    }

    output {
        File combined_pgs_metrics = combine_across_clusters.combined_pgs_metrics
        File combined_effect_metrics = combine_across_clusters.combined_effect_metrics
        Array[File] full_pgs_metrics = run_metrics.full_pgs_metrics
    }

}


task add_cluster_id {
    input {
        String sample_include_filename
        File pgs_metrics_file
        File effect_metrics_file
    }

    command <<<
    R << RSCRIPT
    library(tidyverse)
    cluster_id = str_match("~{sample_include_filename}", "cluster_([:digit:]+).txt")[1,2]
    read_tsv("~{pgs_metrics_file}") %>% mutate(cluster_id = cluster_id) %>% write_tsv("pgs_metrics_with_cluster.txt")
    read_tsv("~{effect_metrics_file}") %>% mutate(cluster_id = cluster_id) %>% write_tsv("effect_metrics_with_cluster.txt")
    RSCRIPT
    >>>

    output {
        File pgs_metrics_with_cluster = "pgs_metrics_with_cluster.txt"
        File effect_metrics_with_cluster = "effect_metrics_with_cluster.txt"
    }

    runtime {
        docker: "us-central1-docker.pkg.dev/all-of-us-rw-prod/aou-rw-gar-remote-repo-docker-prod/uwgac/pgsmetrics:0.1.3"
        disks: "local-disk 10 SSD"
        memory: "4G"
        cpu: "1"
    }
}

task combine_across_clusters {
    input {
        Array[File] pgs_metrics_files
        Array[File] effect_metrics_files
    }

    command <<<
    R << RSCRIPT
    library(tidyverse)
    files = str_split("~{sep=' ' pgs_metrics_files}", " ")[[1]]
    pgs_metrics = lapply(files, read_tsv, show_col_types = FALSE) %>% bind_rows()
    files = str_split("~{sep=' ' effect_metrics_files}", " ")[[1]]
    effect_metrics = lapply(files, read_tsv, show_col_types = FALSE) %>% bind_rows()
    write_tsv(pgs_metrics, "combined_pgs_metrics.txt")
    write_tsv(effect_metrics, "combined_effect_metrics.txt")
    RSCRIPT
    >>>

    output {
        File combined_pgs_metrics = "combined_pgs_metrics.txt"
        File combined_effect_metrics = "combined_effect_metrics.txt"
    }

    runtime {
        docker: "us-central1-docker.pkg.dev/all-of-us-rw-prod/aou-rw-gar-remote-repo-docker-prod/uwgac/pgsmetrics:0.1.3"
        disks: "local-disk 10 SSD"
        memory: "4G"
        cpu: "1"
    }
}
