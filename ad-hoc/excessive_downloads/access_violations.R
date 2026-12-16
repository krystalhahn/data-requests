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
downloads_actors <- downloads_all %>%
  mutate(
    object_id = paste(
      coalesce(resource_guid, ""),
      coalesce(path, ""),
      sep = "/"
    )
  ) %>%
  select(-user_region, -source_area, -storage_provider, -download_channel) %>%
  {
    bind_rows(
      filter(., !is.na(user_id)) %>%
        mutate(
          actor_type = "Authenticated",
          actor_id = as.character(user_guid)
        ),
      
      filter(., is.na(user_id), !is.na(ip)) %>%
        mutate(
          actor_type = "Unauthenticated (IP)",
          actor_id = ip
        ),
      
      filter(., is.na(user_id), !is.na(user_agent)) %>%
        mutate(
          actor_type = "Unauthenticated (User Agent)",
          actor_id = user_agent
        )
    )
  }

## Short term (2 hrs) vs Long term (24 hrs) ----
# same file or zip (folder or project) successfully downloaded 0 (?) times
# 1, 2, 3, 4, 5+ times
downloads_actors <- downloads_actors %>%
  mutate(
    successful_download = case_when(
      download_type %in% c("folder_zip", "project") ~ zip_completed,
      TRUE ~ NA
    )
  )

### Authenticated users first ----
downloads_authenticated <- downloads_actors %>%
  filter(actor_type == "Authenticated")

# helper function counting total downloads within specified time window
rolling_count <- function(date, window) {
  slide_index_dbl(
    rep(1L, length(date)),
    date,
    sum,
    .before = window
  )
}

# helper function calculating rolling sum over specified time window
rolling_sum <- function(x, date, window) {
  slide_index_dbl(
    x,
    date,
    ~ if (all(is.na(.x))) NA_real_ else sum(.x, na.rm = TRUE),
    .before = window
  )
}

# helper function to calculate metrics for specified time window
rolling_metrics <- function(data, window) {
  data %>%
    mutate(
      attempts = rolling_count(created, window),
      
      successful = rolling_sum(
        successful_download, created, window
      ),
      
      unsuccessful = rolling_sum(
        1L - successful_download, created, window
      ),
      
      volume = rolling_sum(
        size_bytes, created, window
      ),
      
      successful_volume = rolling_sum(
        if_else(successful_download == 1L, size_bytes, NA_real_),
        created, window
      )
    )
}

downloads_authenticated <- downloads_authenticated %>%
  arrange(created) %>%
  group_by(actor_type, actor_id) %>%
  rolling_metrics(hours(2)) %>%
  rename_with( 
    ~ paste0(.x, "_2h"), 
    c(attempts, successful, unsuccessful, volume, successful_volume)
  ) %>%
  rolling_metrics(hours(24)) %>%
  rename_with(
    ~ paste0(.x, "_24h"), 
    c(attempts, successful, unsuccessful, volume, successful_volume)
  ) %>%
  ungroup() %>%
  mutate(
    volume_gb_2h = volume_2h / 1e9,
    successful_volume_gb_2h = successful_volume_2h / 1e9,
    volume_gb_24h = volume_24h / 1e9,
    successful_volume_gb_24h = successful_volume_24h / 1e9
  )