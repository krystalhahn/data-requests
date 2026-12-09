library(readr)
library(dplyr)
library(tidyr)
library(lubridate)
library(slider)

downloads_all <- read_csv("~/Desktop/download_events_1130.csv")

colnames(downloads_all)

# Tracking access violations ----

# BY USER ----
# authenticated user vs unauthenticated user (by IP) vs unauthenticated user (by user agent)
downloads_actors <- bind_rows(
  downloads_all %>%
    filter(!is.na(user_id)) %>%
    mutate(
      actor_type = "Authenticated",
      actor_id = as.character(user_id)
    ),
  
  downloads_all %>%
    filter(is.na(user_id), !is.na(ip)) %>%
    mutate(
      actor_type = "Unauthenticated (IP)",
      actor_id = ip
    ),
  
  downloads_all %>%
    filter(is.na(user_id), !is.na(user_agent)) %>%
    mutate(
      actor_type = "Unauthenticated (User Agent)",
      actor_id = user_agent
    )
)

## Short term (2 hrs) ----
# same file or zip (folder or project) successfully downloaded 0 (?) times
# 1, 2, 3, 4, 5+ times
downloads_actors <- downloads_actors %>%
  mutate(
    successful = case_when(
      download_type %in% c("folder_zip", "project") ~ zip_completed,
      TRUE ~ NA
    )
  )