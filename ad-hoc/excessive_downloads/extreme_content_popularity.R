library(readr)
library(dplyr)
library(tidyr)
library(lubridate)
library(slider)

downloads_all <- read_csv("~/Desktop/download_events_1207.csv")

# Extreme popularity of OSF content

# File download quantity (2 hrs vs 24 hrs) ----
# same file successfully downloaded x times
## 2-9, 10-25, 26-99, 100+ times

files_attempts_data <- downloads_all %>%
  filter(
    download_type == "file",
    object_id != "/",
    !is.na(created)
  ) %>%
  select(
    object_id,
    created,
    successful_download,
    download_type
  ) %>%
  arrange(object_id, created)

get_file_occurrences <- function(data, window, window_label) {
  data %>%
    group_by(object_id) %>%
    mutate(
      occurrence_id = assign_occurrence(created, window)
    ) %>%
    group_by(object_id, occurrence_id) %>%
    summarise(
      downloads = n(),
      .groups = "drop"
    ) %>%
    mutate(window = window_label)
}