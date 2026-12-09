version 1.0

import "https://raw.githubusercontent.com/UW-GAC/prsmix_validation/refs/heads/best-pgs-catalog-score-wdl/cluster_tasks.wdl" as cluster_tasks

workflow pgs_catalog_rsq {
    input {
        File score_file
        File phenotype_file
        File cluster_file
        String trait_name
        Array[String] score_names
        String covariates
        File? sample_include_file
    }

    # All samples together
    call fit_model {
        input:
            score_file = score_file,
            phenotype_file = phenotype_file,
            trait_name = trait_name,
            score_names = score_names,
            covariates = covariates
    }

    # By cluster
    call cluster_tasks.get_samples_by_cluster {
        input:
            cluster_file = cluster_file,
            phenotype_file = phenotype_file,
            min_samples_per_cluster = 50
    }

    scatter(sample_include_file in get_samples_by_cluster.sample_include_files) {
        call fit_model as fit_model_by_cluster {
            input:
                score_file = score_file,
                phenotype_file = phenotype_file,
                trait_name = trait_name,
                score_names = score_names,
                sample_include_file = sample_include_file,
                covariates = covariates
        }

        call cluster_tasks.add_cluster_id_to_data_frame {
            input:
                sample_include_filename = sample_include_file,
                data_file = fit_model_by_cluster.rsq_file,
                output_filename = "pgs_catalog_rsq_results_with_cluster.tsv"
        }
    }

    call cluster_tasks.combine_data_frame_across_clusters {
        input:
            data_files = add_cluster_id_to_data_frame.data_with_cluster,
            output_filename = "pgs_catalog_rsq_results_by_cluster.tsv"
    }   

    output {
        File rsq_file = fit_model.rsq_file
        File rsq_file_by_cluster = combine_data_frame_across_clusters.combined_data_file
    }

}


task fit_model {

    input {
        File score_file
        File phenotype_file
        String trait_name
        Array[String] score_names
        String covariates
        File? sample_include_file
        Int mem_gb = 32
    }

    Int disk_size = ceil(2*(size(score_file, "GB") + size(phenotype_file, "GB"))) + 10

    command <<<
        R << RSCRIPT
        library(tidyverse)
        library(glue)
        library(data.table)

        requested_scores = str_split("~{sep=' ' score_names}", " ")[[1]]

        tmp = read_tsv("~{score_file}", n_max=0, show_col_types=F)
        head(names(tmp))

        overlapping_scores = intersect(names(tmp), requested_scores)
        print(overlapping_scores)

        scores = fread("~{score_file}", select=c("IID", overlapping_scores)) %>%
            as_tibble()

        # Read in phenotype file and join with scores.
        model_data = read_tsv("~{phenotype_file}", show_col_types=F) %>%
            inner_join(scores, by="IID")
        print("Number of samples: {n}" %>% glue(n=nrow(model_data)))

        # If a sample include file is provided, filter the model data to only include those samples.
        sample_include_file = '~{if defined(sample_include_file) then "\~{sample_include_file}" else ""}'
        if (sample_include_file != "") {
            sample_include = readLines(sample_include_file)
            model_data = model_data %>% filter(IID %in% sample_include)
            print("Remaining samples after filtering: {n}" %>% glue(n=nrow(model_data)))
        } else {
            print("No sample include file provided. Using all samples: {n}" %>% glue(n=nrow(model_data)))
        }

        # Set up covariate string.
        covariates = str_replace_all("~{covariates}", ",", " + ")[[1]]

        # Loop over scores, fit a model, and calculate R-squared.
        results_list = list()
        for (i in seq_along(overlapping_scores)) {
            score_name = overlapping_scores[i]
            print(paste("Fitting model for score:", score_name))
            model_formula = "~{trait_name} ~ {score_name} + {covariates}" %>% glue()
            lmr = lm(model_formula, data=model_data)
            r_squared = summary(lmr)[["r.squared"]]
            results_list[[score_name]] = r_squared
        }

        # Convert to a tibble and write to an output file.
        results = results_list %>% as_vector() %>% enframe(name="score", value="r_squared")
        write_tsv(results, "pgs_catalog_rsq_results.tsv")

        RSCRIPT
        >>>

    output {
        File rsq_file = "pgs_catalog_rsq_results.tsv"
    }

    runtime {
        docker: "us-central1-docker.pkg.dev/all-of-us-rw-prod/aou-rw-gar-remote-repo-docker-prod/rocker/tidyverse:4.6.1"
        disks: "local-disk ~{disk_size} SSD"
        memory: "~{mem_gb}G"
    }

}
