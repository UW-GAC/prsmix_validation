version 1.0

task get_samples_by_cluster {

    input {
        File cluster_file
        File phenotype_file
        Int min_samples_per_cluster
    }

    command <<<
    R << RSCRIPT
    library(tidyverse)
    library(data.table)

    clusters = read_tsv("~{cluster_file}") %>% select(IID, best_cluster)
    phenotype_file = read_tsv("~{phenotype_file}") %>% select(IID)
    clusters = clusters %>% filter(IID %in% phenotype_file[["IID"]])

    clusters %>% group_by(best_cluster) %>% count()
    clist = clusters %>% group_by(best_cluster) %>% mutate(n=n()) %>% filter(n >= ~{min_samples_per_cluster}) %>% group_split()
    lapply(clist, nrow)

    # Write out files for each cluster
    for (i in seq_along(clist)) {
        cluster = clist[[i]]
        cluster_name = unique(cluster[["best_cluster"]])
        writeLines(as.character(cluster[["IID"]]), paste0("sample_include_cluster_", cluster_name, ".txt"))
    }
    RSCRIPT
    >>>

    output {
        Array[File] sample_include_files = glob("sample_include_*.txt")
    }

    runtime {
        docker: "us-central1-docker.pkg.dev/all-of-us-rw-prod/aou-rw-gar-remote-repo-docker-prod/uwgac/pgsmetrics:0.1.3"
        disks: "local-disk 10 SSD"
        memory: "4G"
        cpu: "1"
    }
}


# Add a cluster_id column to a data frame
task add_cluster_id_to_data_frame {
    input {
        String sample_include_filename
        File data_file
        String output_filename = "data_with_cluster.txt"
    }

    command <<<
    R << RSCRIPT
    library(tidyverse)
    cluster_id = str_match("~{sample_include_filename}", "cluster_([:digit:]+).txt")[1,2]
    read_tsv("~{data_file}") %>% mutate(cluster_id = cluster_id) %>% write_tsv("~{output_filename}")
    RSCRIPT
    >>>

    output {
        File data_with_cluster = "~{output_filename}"
    }

    runtime {
        docker: "us-central1-docker.pkg.dev/all-of-us-rw-prod/aou-rw-gar-remote-repo-docker-prod/rocker/tidyverse:4.6.1"
        disks: "local-disk 10 SSD"
        memory: "4G"
        cpu: "1"
    }
}


# Combine
task combine_data_frame_across_clusters {
    input {
        Array[File] data_files
        String output_filename = "combined_data.txt"
    }

    command <<<
    R << RSCRIPT
    library(tidyverse)
    files = str_split("~{sep=' ' data_files}", " ")[[1]]
    data = lapply(files, read_tsv, show_col_types = FALSE) %>% bind_rows()
    write_tsv(data, "~{output_filename}")
    RSCRIPT
    >>>

    output {
        File combined_data_fiile = "~{output_filename}"
    }

    runtime {
        docker: "us-central1-docker.pkg.dev/all-of-us-rw-prod/aou-rw-gar-remote-repo-docker-prod/uwgac/pgsmetrics:0.1.3"
        disks: "local-disk 10 SSD"
        memory: "4G"
        cpu: "1"
    }
}
