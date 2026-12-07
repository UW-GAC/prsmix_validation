version 1.0

workflow pgs_catalog_rsq {
    input {
        File score_file
        File phenotype_file
        String trait_name
        Array[String] score_names
        String? covariates
        File? sample_include_file
    }

    call fit_model {
        input:
            score_file = score_file,
            phenotype_file = phenotype_file,
            trait_name = trait_name,
            score_names = score_names,
            covariates = covariates
    }

    output {
        File adjusted_scores = fit_model.adjusted_scores
    }

}


task fit_model {

    input {
        File score_file
        File phenotype_file
        String trait_name
        Array[String] score_names
        String? covariates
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
        
        # Set up covariate string.
        covariates = str_split("~{sep=' ' covariates}", " ")[[1]]
        covariate_string = ~{if defined(covariates) then " + str_replace(covariates, ',', '+') " else ""} \

        # Loop over scores, fit a model, and calculate R-squared.
        results_list = list()
        for (i in seq_along(overlapping_scores)) {
            score_name = overlapping_scores[i]
            print(paste("Fitting model for score:", score_name))
            model_formula = "~{trait_name} ~ {covariate_string} {score_name}" %>% glue()
            lmr = lm(model_formula, data=model_data)
            r_squared = summary(lmr)[["r.squared"]]
            results_list[[score_name]] = r_squared
        }

        # Convert to a tibble and write to an output file.
        results = results_list %>% as_vector() %>% enframe(name="score", value="r_squared")
        write_tsv(results, "pgs_catalog_rsq_results.txt")

        RSCRIPT
        >>>

    output {
        File adjusted_scores = "pgs_catalog_rsq_results.txt"
    }

    runtime {
        docker: "us-central1-docker.pkg.dev/all-of-us-rw-prod/aou-rw-gar-remote-repo-docker-prod/rocker/tidyverse:4.6.1"
        disks: "local-disk ~{disk_size} SSD"
        memory: "~{mem_gb}G"
    }

}
