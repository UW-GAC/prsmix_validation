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
