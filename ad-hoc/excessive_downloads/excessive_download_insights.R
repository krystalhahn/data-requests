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