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

# get occurrences based on 2h or 24h window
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

## user download count ----
# same file or zip (folder or project) successfully downloaded __ times
# 1, 2, 3, 4, 5+ times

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

auth_count_summary_0 <- bind_rows(
  
  bind_rows(attempts_2h_0, attempts_24h_0) %>%
    mutate(
      type = "attempt",
      download_count = attempts
    ),
  
  bind_rows(successful_2h_0, successful_24h_0) %>%
    mutate(
      type = "successful",
      download_count = successful
    )
  
) %>%
  mutate(
    bucket = case_when(
      download_count == 0 ~ "0",
      download_count == 1 ~ "1",
      download_count == 2 ~ "2",
      download_count == 3 ~ "3",
      download_count == 4 ~ "4",
      download_count >= 5 ~ "5+"
    )
  ) %>%
  count(type, window, bucket, name = "count") %>%
  complete(
    type = c("attempt", "successful"),
    window = c("2h", "24h"),
    bucket = c("0", "1", "2", "3", "4", "5+"),
    fill = list(count = 0)
  ) %>%
  select(type, window, bucket, count) %>%
  arrange(type, window, bucket)

# set summary_sheet to gsheet link
write_sheet(auth_count_summary_0, summary_sheet)

## user download volume ----
# total download volume per IP/user is __ GB
# 50-99, 100-249, 250-499, 500-749, 750-999 GB, 1TB+

auth_volume_data <- downloads_auth %>%
  filter(
    object_id != "/",
    !is.na(created)
  ) %>%
  select(
    actor_id,
    created,
    size_bytes, 
    successful_download
  ) %>%
  arrange(actor_id, created)

auth_volume_successful_data <- auth_volume_data %>%
  filter(successful_download == TRUE)

get_volume_summary <- function(data, window, window_label, type) {
  data %>%
    group_by(actor_id) %>%
    mutate(occurrence_id = assign_occurrence(created, window)) %>%
    group_by(actor_id, occurrence_id) %>%
    summarise(
      volume_gb = sum(size_bytes, na.rm = TRUE) / 1e9,
      .groups = "drop"
    ) %>%
    mutate(
      bucket = cut(
        volume_gb,
        breaks = c(50, 100, 250, 500, 750, 1000, Inf),
        labels = c(
          "50-99 GB",
          "100-249 GB",
          "250-499 GB",
          "500-749 GB",
          "750-999 GB",
          "1TB+"
        ),
        right = FALSE
      )
    ) %>%
    filter(!is.na(bucket)) %>%
    count(bucket, name = "count") %>%
    mutate(
      type = type,
      window = window_label
    )
}

auth_attempt_volume_2h <- get_volume_summary(
  auth_volume_data, hours(2), "2h", "attempt"
)

auth_attempt_volume_24h <- get_volume_summary(
  auth_volume_data, hours(24), "24h", "attempt"
)

auth_successful_volume_2h <- get_volume_summary(
  auth_volume_successful_data, hours(2), "2h", "successful"
)

auth_successful_volume_24h <- get_volume_summary(
  auth_volume_successful_data, hours(24), "24h", "successful"
)

auth_volume_summary <- bind_rows(
  auth_attempt_volume_2h,
  auth_attempt_volume_24h,
  auth_successful_volume_2h,
  auth_successful_volume_24h
) %>%
  complete(
    type,
    window,
    bucket = factor(
      c("50-99 GB", "100-249 GB", "250-499 GB",
        "500-749 GB", "750-999 GB", "1TB+"),
      levels = c("50-99 GB", "100-249 GB", "250-499 GB",
                 "500-749 GB", "750-999 GB", "1TB+")
    ),
    fill = list(count = 0)
  ) %>%
  arrange(type, window, bucket)

write_sheet(auth_volume_summary, summary_sheet)

## user concurrent download count ----
# user has __ concurrent downloads (within one minute)
# 2, 3, 4, 5+ downloads

# assign concurrency group ID to each download
assign_concurrent <- function(date) {
  
  group_id <- integer(length(date))
  
  if (length(date) == 0) {
    return(group_id)
  }
  
  group <- 1L
  group_start <- date[1]
  
  group_id[1] <- group
  
  if (length(date) < 2) {
    return(group_id)
  }
  
  for (i in 2:length(date)) {
    
    if (date[i] >= group_start + seconds(60)) {
      group <- group + 1L
      group_start <- date[i]
    }
    
    group_id[i] <- group
  }
  
  group_id
}

# summarize concurrent download counts and 5+ count events
get_concurrent_results <- function(data, type) {
  
  event_data <- data %>%
    mutate(event_row = row_number()) %>%
    filter(!is.na(created))
  
  # if only successful is specified
  if (type == "successful") {
    event_data <- event_data %>%
      filter(successful_download == TRUE)
  }
  
  # assign concurrency IDs using only necessary columns
  event_data <- event_data %>%
    select(event_row, actor_id, created) %>%
    arrange(actor_id, created) %>%
    group_by(actor_id) %>%
    mutate(concurrent_id = assign_concurrent(created)) %>%
    ungroup()
  
  # count downloads per concurrency group
  concurrent_downloads <- event_data %>%
    count(actor_id, concurrent_id, name = "downloads")
  
  # summarize groups containing 2+ downloads
  concurrent_summary <- concurrent_downloads %>%
    filter(downloads >= 2) %>%
    mutate(
      bucket = factor(
        case_when(
          downloads == 2 ~ "2",
          downloads == 3 ~ "3",
          downloads == 4 ~ "4",
          downloads >= 5 ~ "5+"
        ),
        levels = c("2", "3", "4", "5+")
      )
    ) %>%
    count(bucket, name = "count") %>%
    complete(
      bucket = factor(
        c("2", "3", "4", "5+"),
        levels = c("2", "3", "4", "5+")
      ),
      fill = list(count = 0)
    ) %>%
    arrange(bucket)
  
  # identify original event rows belonging to 5+ groups
  events_5 <- event_data %>%
    semi_join(
      concurrent_downloads %>%
        filter(downloads >= 5) %>%
        select(actor_id, concurrent_id),
      by = c("actor_id", "concurrent_id")
    ) %>%
    select(event_row, concurrent_id)
  
  list(
    summary = concurrent_summary,
    events = events_5
  )
}

concurrent_attempts <- get_concurrent_results(
  downloads_auth,
  "attempt"
)

concurrent_successful <- get_concurrent_results(
  downloads_auth,
  "successful"
)

concurrent_summary <- bind_rows(
  concurrent_attempts$summary %>%
    mutate(type = "attempt"),
  
  concurrent_successful$summary %>%
    mutate(type = "successful")
) %>%
  select(type, bucket, count) %>%
  arrange(type, bucket)

write_sheet(concurrent_summary %>% rename(auth_count = count),
            summary_sheet,
            "user_concurrent_count")