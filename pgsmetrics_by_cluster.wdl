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

        call cluster_tasks.add_cluster_id_to_data_frame as add_cluster_id_to_pgs_metrics {
            input:
                sample_include_filename = sample_include_file,
                data_file = run_metrics.pgs_metrics,
                #effect_metrics_file = run_metrics.effect_metrics
                output_filename = "pgs_metrics_with_cluster.txt"
        }

        call cluster_tasks.add_cluster_id_to_data_frame as add_cluster_id_to_effect_metrics {
            input:
                sample_include_filename = sample_include_file,
                data_file = run_metrics.effect_metrics,
                output_filename = "effect_metrics_with_cluster.txt"
        }

    }

    call cluster_tasks.combine_data_frame_across_clusters as combine_pgs_metrics {
        input:
            data_files = add_cluster_id_to_pgs_metrics.data_with_cluster,
            output_filename = "pgs_metrics_by_cluster.tsv"
    }

    call cluster_tasks.combine_data_frame_across_clusters as combine_effect_metrics {
        input:
            data_files = add_cluster_id_to_effect_metrics.data_with_cluster,
            output_filename = "effect_metrics_by_cluster.tsv"
    }

    output {
        File combined_pgs_metrics = combine_pgs_metrics.combined_data_file
        File combined_effect_metrics = combine_effect_metrics.combined_data_file
        Array[File] full_pgs_metrics = run_metrics.full_pgs_metrics
    }

}
