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

# assign downloads to non-overlapping occurrences
assign_occurrence <- function(date, window) {
  
  occurrence_id <- integer(length(date))
  
  if (length(date) == 0) {
    return(occurrence_id)
  }
  
  occurrence <- 1L
  occurrence_start <- date[1]
  
  occurrence_id[1] <- occurrence
  
  if (length(date) < 2) {
    return(occurrence_id)
  }
  
  for (i in 2:length(date)) {
    
    if (date[i] > occurrence_start + window) {
      occurrence <- occurrence + 1L
      occurrence_start <- date[i]
    }
    
    occurrence_id[i] <- occurrence
  }
  
  occurrence_id
}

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

# only attempts because file download success is not recorded
files_attempts_2h <- get_file_occurrences(
  files_attempts_data, hours(2), "2h"
)
gc()

files_attempts_24h <- get_file_occurrences(
  files_attempts_data, hours(24), "24h"
)
gc()

files_summary <- bind_rows(
  
  bind_rows(files_attempts_2h, files_attempts_24h) %>%
    mutate(type = "attempt"),
  
) %>%
  mutate(
    bucket = factor(
      case_when(
        downloads >= 2 & downloads <= 9 ~ "2-9",
        downloads >= 10 & downloads <= 25 ~ "10-25",
        downloads >= 26 & downloads <= 99 ~ "26-99",
        downloads >= 100 ~ "100+"
      ),
      levels = c("2-9", "10-25", "26-99", "100+")
    ),
    window = factor(window, levels = c("2h", "24h"))
  ) %>%
  filter(!is.na(bucket)) %>%
  count(type, window, bucket, name = "count") %>%
  complete(
    type = c("attempt"),
    window = c("2h", "24h"),
    bucket = c("2-9", "10-25", "26-99", "100+"),
    fill = list(count = 0)
  ) %>%
  select(type, window, bucket, count) %>%
  arrange(type, window, bucket)

# set summary_sheet to gsheet link
write_sheet(files_summary %>% rename(file_count = count), summary_sheet, "file_count_summary")