library(readr)
library(dplyr)
library(tidyr)
library(lubridate)
library(slider)

downloads_all <- read_csv("~/Desktop/download_events_1207.csv")

colnames(downloads_all)

downloads_all <- downloads_all %>%
  mutate(
    object_id = paste(
      coalesce(resource_guid, ""),
      coalesce(path, ""),
      sep = "/"
    ),
    successful_download = case_when(
      download_type %in% c("folder_zip", "project") ~ zip_completed,
      TRUE ~ NA
    )
  )

# Tracking access violations ----

# BY USER ----
# authenticated user vs unauthenticated user (by IP) vs unauthenticated user (by user agent)
downloads_auth <- downloads_all %>%
  filter(!is.na(user_id)) %>%
  mutate(actor_id = as.character(user_guid))

downloads_ip <- downloads_all %>%
  filter(is.na(user_id), !is.na(ip)) %>%
  mutate(actor_id = ip)

downloads_ua <- downloads_all %>%
  filter(is.na(user_id), !is.na(user_agent)) %>%
  mutate(actor_id = user_agent)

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

get_occurrences <- function(data, window, window_label) {
  
  data %>%
    arrange(created) %>%
    group_by(actor_id, object_id) %>%
    mutate(
      occurrence_id = assign_occurrence(created, window)
    ) %>%
    group_by(actor_id, object_id, occurrence_id) %>%
    summarise(
      attempts = n(),
      successful = sum(successful_download == TRUE, na.rm = TRUE),
      .groups = "drop"
    ) %>%
    mutate(window = window_label)
}

attempts_2h_0 <- get_occurrences(
  downloads_auth %>%
    filter(object_id != "/", !is.na(created)),
  hours(2),
  "2h"
)

attempts_24h_0 <- get_occurrences(
  downloads_auth %>%
    filter(object_id != "/", !is.na(created)),
  hours(24),
  "24h"
)

successful_2h_0 <- get_occurrences(
  downloads_auth %>%
    filter(
      object_id != "/",
      !is.na(created),
      download_type %in% c("folder_zip", "project")
    ),
  hours(2),
  "2h"
)

successful_24h_0 <- get_occurrences(
  downloads_auth %>%
    filter(
      object_id != "/",
      !is.na(created),
      download_type %in% c("folder_zip", "project")
    ),
  hours(24),
  "24h"
)
