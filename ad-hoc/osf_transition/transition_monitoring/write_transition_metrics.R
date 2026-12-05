# DOWNLOADS ----

## generate metrics ----
get_download_metrics <- function(
    download_data_path,
    cadence,
    start,
    end,
    cumulative = FALSE
) {
  
  library(readr)
  library(dplyr)
  library(tidyr)
  library(lubridate)
  
  downloads_all <- read_csv(download_data_path)
  
  # helper function: download count buckets
  
  get_count_bucket <- function(x) {
    case_when(
      x < 10 ~ "<10 downloads",
      x < 50 ~ "10+ downloads",
      x < 100 ~ "50+ downloads",
      x < 500 ~ "100+ downloads",
      x >= 500 ~ "500+ downloads"
    )
  }
  
  # helper function: download size buckets
  
  get_size_bucket <- function(x) {
    case_when(
      is.na(x) ~ "NA GB",
      x < 5 ~ "<5 GB",
      x < 10 ~ "5+ GB",
      x < 25 ~ "10+ GB",
      x < 50 ~ "25+ GB",
      x < 100 ~ "50+ GB",
      x < 500 ~ "100+ GB",
      x >= 500 ~ "500+ GB"
    )
  }
  
  # helper function: aggregate download metric
  
  aggregate_download_metric <- function(
    data,
    group_var,
    metric_name,
    complete_combinations = FALSE,
    include_percent = FALSE
  ) {
    
    result <- data %>%
      mutate(
        zip_completed = factor(
          zip_completed,
          levels = c(TRUE, FALSE, NA)
        )
      ) %>%
      group_by(.data[[group_var]], zip_completed) %>%
      summarise(
        count = n(),
        size_gb = round(
          sum(size_bytes, na.rm = TRUE) / 1e9,
          2
        ),
        .groups = "drop"
      )
    
    if (complete_combinations) {
      result <- result %>%
        complete(
          !!sym(group_var),
          zip_completed,
          fill = list(
            count = 0,
            size_gb = 0
          )
        )
    }
    
    if (include_percent) {
      result <- result %>%
        mutate(
          percent_total = round(
            count / sum(count) * 100,
            2
          )
        )
    }
    
    result %>%
      rename(attribute = all_of(group_var)) %>%
      mutate(
        metric = metric_name,
        attribute_2 = case_when(
          zip_completed == TRUE ~ "zip_completed",
          zip_completed == FALSE ~ "zip_not_completed",
          is.na(zip_completed) ~ NA_character_
        )
      ) %>%
      select(
        metric,
        attribute,
        attribute_2,
        count,
        size_gb,
        any_of("percent_total")
      )
  }
  
  # helper function: aggregate bucket metric
  
  aggregate_bucket_metric <- function(
    data,
    id_var,
    bucket_var,
    metric_name,
    bucket_levels
  ) {
    
    # calculate total downloads and total size for each user/project before assigning it to a bucket
    totals <- data %>%
      filter(!is.na(.data[[id_var]])) %>%
      group_by(.data[[id_var]]) %>%
      summarise(
        total_count = n(),
        total_gb = if (all(is.na(size_bytes))) {
          NA_real_
        } else {
          sum(size_bytes, na.rm = TRUE) / 1e9
        },
        .groups = "drop"
      )
    
    # assign each user/project to a bucket
    totals <- totals %>%
      mutate(
        attribute = if (bucket_var == "count") {
          get_count_bucket(total_count)
        } else {
          get_size_bucket(total_gb)
        },
        attribute = factor(
          attribute,
          levels = bucket_levels
        )
      )
    
    # count users/projects in each bucket
    # complete() ensures buckets with zero users/projects are retained as 0
    totals %>%
      count(attribute, name = "value") %>%
      complete(
        attribute = factor(
          bucket_levels,
          levels = bucket_levels
        ),
        fill = list(value = 0)
      ) %>%
      mutate(
        metric = metric_name,
        attribute = as.character(attribute),
        attribute_2 = NA_character_,
        measure = "count"
      ) %>%
      select(
        metric,
        attribute,
        attribute_2,
        measure,
        value
      )
  }
  
  # weekly metrics
  
  if (cadence == "weekly") {
    
    start_week <- as.POSIXct(start, tz = "UTC")
    end_week <- as.POSIXct(end, tz = "UTC")
    
    week_starts <- seq(
      from = start_week,
      to = end_week - days(7),
      by = "1 week"
    )
    
    # calculate metrics for each week
    
    get_one_week <- function(week_start) {
      
      week_end <- week_start + days(7)
      
      # choose weekly vs. cumulative metrics
      if (cumulative) {
        downloads <- downloads_all %>%
          filter(
            created >= start_week,
            created < week_end
          )
      } else {
        downloads <- downloads_all %>%
          filter(
            created >= week_start,
            created < week_end
          )
      }
      
      # by download type
      
      by_download_type <- aggregate_download_metric(
        downloads,
        "download_type",
        "download_type",
        include_percent = TRUE
      )
      
      # by user type
      
      by_user_type <- downloads %>%
        mutate(
          user_type = case_when(
            is.na(user_guid) ~ "non-user",
            !is.na(user_guid) ~ "user"
          )
        ) %>%
        aggregate_download_metric(
          "user_type",
          "user_type",
          include_percent = TRUE
        )
      
      # by resource type
      
      by_resource_type <- downloads %>%
        mutate(
          resource_type = case_when(
            resource_type == "osf.node" ~ "node",
            resource_type == "osf.registration" ~ "registration",
            resource_type == "osf.preprint" ~ "preprint",
            resource_type == "osf.draftnode" ~ "draftnode"
          )
        ) %>%
        aggregate_download_metric(
          "resource_type",
          "resource_type",
          include_percent = TRUE
        )
      
      # by storage region
      
      by_storage_region <- aggregate_download_metric(
        downloads,
        "storage_region",
        "storage_region",
        include_percent = TRUE
      )
      
      # by storage provider
      
      by_storage_provider <- aggregate_download_metric(
        downloads,
        "storage_provider",
        "storage_provider",
        complete_combinations = TRUE,
        include_percent = TRUE
      )
      
      # user buckets
      
      by_user_bucket_count <- aggregate_bucket_metric(
        downloads,
        id_var = "user_guid",
        bucket_var = "count",
        metric_name = "user_bucket_by_count",
        bucket_levels = c(
          "<10 downloads",
          "10+ downloads",
          "50+ downloads",
          "100+ downloads",
          "500+ downloads"
        )
      )
      
      by_user_bucket_size <- aggregate_bucket_metric(
        downloads,
        id_var = "user_guid",
        bucket_var = "size",
        metric_name = "user_bucket_by_size",
        bucket_levels = c(
          "<5 GB",
          "5+ GB",
          "10+ GB",
          "25+ GB",
          "50+ GB",
          "100+ GB",
          "500+ GB",
          "NA GB"
        )
      )
      
      # project buckets
      
      project_downloads <- downloads %>%
        filter(resource_type == "osf.node")
      
      by_project_bucket_count <- aggregate_bucket_metric(
        project_downloads,
        id_var = "resource_guid",
        bucket_var = "count",
        metric_name = "project_bucket_by_count",
        bucket_levels = c(
          "<10 downloads",
          "10+ downloads",
          "50+ downloads",
          "100+ downloads",
          "500+ downloads"
        )
      )
      
      by_project_bucket_size <- aggregate_bucket_metric(
        project_downloads,
        id_var = "resource_guid",
        bucket_var = "size",
        metric_name = "project_bucket_by_size",
        bucket_levels = c(
          "<5 GB",
          "5+ GB",
          "10+ GB",
          "25+ GB",
          "50+ GB",
          "100+ GB",
          "500+ GB",
          "NA GB"
        )
      )
      
      # combine metrics
      
      # regular metrics are converted to long format first
      # bucket metrics are already in long format
      regular_metrics <- bind_rows(
        by_download_type,
        by_user_type,
        by_resource_type,
        by_storage_region,
        by_storage_provider
      ) %>%
        pivot_longer(
          cols = c(count, size_gb, percent_total),
          names_to = "measure",
          values_to = "value"
        )
      
      bucket_metrics <- bind_rows(
        by_user_bucket_count,
        by_user_bucket_size,
        by_project_bucket_count,
        by_project_bucket_size
      )
      
      bind_rows(
        regular_metrics,
        bucket_metrics
      ) %>%
        mutate(
          week = format(week_start, "%Y-%m-%d")
        )
    }
    
    # calculate metrics for every week
    
    bind_rows(
      lapply(week_starts, get_one_week)
    ) %>%
      select(
        metric,
        attribute,
        attribute_2,
        measure,
        week,
        value
      ) %>%
      pivot_wider(
        names_from = week,
        values_from = value
      )
  }
}

download_metrics <- get_download_metrics(
  "~/Desktop/download_events_1130.csv",
  "weekly",
  "2026-11-22",
  "2026-11-29",
  cumulative = FALSE
)

## check metrics ----
# print row counts for metrics, new and existing rows
# should be 0 new rows unless new download fields/dimensions are added

check_download_metrics <- function(
    download_metrics
) {
  
  dl_metrics_n <- nrow(download_metrics)
  print(paste("Download metrics rows: ", dl_metrics_n))
  
  # read existing sheet
  existing_dl_master <- read_sheet(transition_sheet_url, sheet = "Downloads")%>%
    mutate(across(where(is.character), ~ na_if(.x, "NA")))
  
  key_cols <- c("metric", "attribute", "attribute_2", "measure")
  
  # find which rows are new
  new_rows <- download_metrics %>%
    anti_join(existing_dl_master, by = key_cols)
  # unless more fields are captured, downloads should have no new rows
  
  new_rows_n <- nrow(new_rows)
  print(paste("New rows: ", new_rows_n))
  
  # find which rows are existing
  existing_rows <- download_metrics %>%
    semi_join(existing_dl_master, by = key_cols)
  
  existing_rows_n <- nrow(existing_rows)
  print(paste("Existing rows: ", existing_rows_n))
  
  rows_match <- (new_rows_n + existing_rows_n) == dl_metrics_n
  print(paste("Match?: ", rows_match))
  
  # return(existing_dl_master, new_rows, existing_rows)
  
}

check_download_metrics(
  download_metrics
)

write_download_metrics <- function(
    existing_dl_master,
    new_rows,
    existing_rows
) {
  
  current_week <- as.character(floor_date(Sys.Date(), "week", week_start = 7) - weeks(1))
  # 
  # # check that existing rows are in the same order as the existing_master sheet
  # order_check <- existing_rows %>%
  #   select(all_of(key_cols)) %>%
  #   mutate(row_num = row_number()) %>%
  #   left_join(
  #     existing_dl_master %>% mutate(sheet_row = row_number()),
  #     by = key_cols
  #   )
  
  # # flag any mismatches
  # mismatches <- order_check %>% filter(row_num != sheet_row)
  # print(paste("Mismatched rows:", nrow(mismatches)))
  # # mismatches will indicate that rows existing in the master are missing in the weekly metrics 
  
  existing_column <- existing_dl_master %>%
    left_join(existing_rows, by = key_cols) %>%
    select(!!current_week) %>%
    mutate(
      across(
        everything(), ~ 
          replace_na(.x, 0)
      )
    )
  
  new_rows_to_write <- existing_dl_master[0, ] %>%
    mutate(attribute_2 = as.character(attribute_2)) %>%
    bind_rows(
      new_rows %>%
        mutate(attribute_2 = as.character(attribute_2))
    ) %>%
    mutate(
      across(
        -all_of(key_cols),
        ~ tidyr::replace_na(.x, 0)
      )
    )
  
  # helper function to generate column letter
  col_to_letter <- function(n) {
    paste0(LETTERS[(n - 1) %% 26 + 1])  # works for single letter columns
  }
  
  first_empty_col <- ncol(existing_dl_master) + 1
  
  # write current week values to existing rows only
  # same order as the sheet (so previous steps are crucial)
  range_write(
    transition_sheet_url,
    existing_column,
    sheet = "Downloads",
    range = paste0(col_to_letter(first_empty_col), "1"), 
    col_names = TRUE
  )
  
  # append new rows at the bottom
  if (nrow(new_rows) > 0) {
    last_row <- nrow(existing_dl_master) + 1
    range_write(
      transition_sheet_url,
      new_rows_to_write,
      sheet = "Downloads",
      range = paste0("A", last_row + 1),
      col_names = FALSE
    )
  }
  
}

## write metrics ----

write_download_metrics <- function(
    download_metrics
) {
  
  # read existing sheet
  existing_dl_master <- read_sheet(transition_sheet_url, sheet = "Downloads")%>%
    mutate(across(where(is.character), ~ na_if(.x, "NA")))
  
  key_cols <- c("metric", "attribute", "attribute_2", "measure")
  
  # find which rows are new
  new_rows <- download_metrics %>%
    anti_join(existing_dl_master, by = key_cols)
  # unless more fields are captured, downloads should have no new rows
  
  # find which rows are existing
  existing_rows <- download_metrics %>%
    semi_join(existing_dl_master, by = key_cols)
  
  current_week <- as.character(floor_date(Sys.Date(), "week", week_start = 7) - weeks(1))
  
  # check that existing rows are in the same order as the existing_master sheet
  order_check <- existing_rows %>%
    select(all_of(key_cols)) %>%
    mutate(row_num = row_number()) %>%
    left_join(
      existing_dl_master %>% mutate(sheet_row = row_number()),
      by = key_cols
    )
  
  # # flag any mismatches
  # mismatches <- order_check %>% filter(row_num != sheet_row)
  # print(paste("Mismatched rows:", nrow(mismatches)))
  # # mismatches will indicate that rows existing in the master are missing in the weekly metrics 
  
  existing_column <- existing_dl_master %>%
    left_join(existing_rows, by = key_cols) %>%
    select(!!current_week) %>%
    mutate(
      across(
        everything(), ~ 
          replace_na(.x, 0)
      )
    )
  
  new_rows_to_write <- existing_dl_master[0, ] %>%
    mutate(attribute_2 = as.character(attribute_2)) %>%
    bind_rows(
      new_rows %>%
        mutate(attribute_2 = as.character(attribute_2))
    ) %>%
    mutate(
      across(
        -all_of(key_cols),
        ~ tidyr::replace_na(.x, 0)
      )
    )
  
  # helper function to generate column letter
  col_to_letter <- function(n) {
    paste0(LETTERS[(n - 1) %% 26 + 1])  # works for single letter columns
  }
  
  first_empty_col <- ncol(existing_dl_master) + 1
  
  # write current week values to existing rows only
  # same order as the sheet (so previous steps are crucial)
  range_write(
    transition_sheet_url,
    existing_column,
    sheet = "Downloads",
    range = paste0(col_to_letter(first_empty_col), "1"), 
    col_names = TRUE
  )
  
  # append new rows at the bottom
  if (nrow(new_rows) > 0) {
    last_row <- nrow(existing_dl_master) + 1
    range_write(
      transition_sheet_url,
      new_rows_to_write,
      sheet = "Downloads",
      range = paste0("A", last_row + 1),
      col_names = FALSE
    )
  }
}

write_download_metrics(
  download_metrics
)

# HELP DESK CONVERSATIONS ----

## generate metrics ----

get_conversation_metrics <- function(
    conversations_data_path,
    cadence,
    start,
    end,
    cumulative = FALSE
) {
  
  library(jsonlite)
  library(readr)
  library(dplyr)
  library(tidyr)
  library(purrr)
  library(stringr)
  library(lubridate)
  
  conversations_all <- fromJSON(
    conversations_data_path,
    flatten = TRUE
  ) %>%
    mutate(
      createdAt = as.POSIXct(createdAt, tz = "UTC"),
      
      # count customer vs. desk messages in each thread
      customer_threads = map_int(
        threads,
        ~ sum(.x$type == "customer", na.rm = TRUE)
      ),
      desk_threads = map_int(
        threads,
        ~ sum(.x$type == "message", na.rm = TRUE)
      ),
      
      # convert tags list to character vector
      tags = map_chr(
        tags,
        ~ if (length(.x) == 0) NA_character_
        else paste(.x, collapse = "; ")
      )
    ) %>%
    distinct(id, createdAt, .keep_all = TRUE)
  
  # unnest customFields
  custom_fields_wide <- conversations_all %>%
    select(id, customFields) %>%
    unnest_longer(customFields) %>%
    unnest_wider(customFields) %>%
    pivot_wider(
      names_from = name,
      values_from = text
    )
  
  conversations_all <- conversations_all %>%
    select(-customFields) %>%
    left_join(custom_fields_wide, by = "id") %>%
    filter(
      Product != "Other", 
      Product != "N/a", 
      `Main Themes` != "Other", 
      `Main Themes` != "N/A",
      !str_detect(tags, "remove_report") | is.na(tags)
    )
  
  # helper function for aggregating a conversation metric
  aggregate_conversation_metric <- function(
    data,
    group_var,
    metric_name,
    levels = NULL
  ) {
    
    # apply factor levels if specified
    if (!is.null(levels)) {
      data <- data %>%
        mutate(
          "{group_var}" := factor(
            .data[[group_var]],
            levels = levels
          )
        )
    }
    
    data %>%
      group_by(.data[[group_var]]) %>%
      summarise(
        total_count = n(),
        transition_count = sum(
          `OSF Transition` == "OSF Transition",
          na.rm = TRUE
        ),
        transition_percent = round(
          transition_count / total_count * 100,
          2
        ),
        .groups = "drop"
      ) %>%
      rename(attribute = all_of(group_var)) %>%
      mutate(
        metric = metric_name,
        attribute_2 = NA_character_
      ) %>%
      select(
        metric,
        attribute,
        attribute_2,
        total_count,
        transition_count,
        transition_percent
      )
  }
  
  if (cadence == "weekly") {
    
    start_week <- as.POSIXct(start, tz = "UTC")
    end_week <- as.POSIXct(end, tz = "UTC")
    
    # generate weekly start dates
    week_starts <- seq(
      from = start_week,
      to = end_week - lubridate::days(7),
      by = "1 week"
    )
    
    # function to calculate metrics for one week
    get_one_week <- function(week_start) {
      
      week_end <- week_start + days(7)
      
      # weekly vs. cumulative data
      if (cumulative) {
        conversations <- conversations_all %>%
          filter(
            createdAt >= start_week,
            createdAt < week_end
          )
      } else {
        conversations <- conversations_all %>%
          filter(
            createdAt >= week_start,
            createdAt < week_end
          )
      }
      
      # overall
      
      overall <- conversations %>%
        summarise(
          total_count = n(),
          transition_count = sum(`OSF Transition` == "OSF Transition", na.rm = TRUE),
          transition_percent = round(transition_count / total_count * 100, 2)) %>%
        mutate(
          metric = "overall",
          attribute = NA_character_,
          attribute_2 = NA_character_,
        ) %>%
        select(metric, attribute, attribute_2, total_count, transition_count, transition_percent)
      
      # by Attitude towards OSF
      
      by_attitude <- aggregate_conversation_metric(
        conversations,
        "Attitude towards OSF",
        "attitude",
        levels = c("Positive", "Neutral", "Negative")
      )
      
      # by Product
      
      by_product <- conversations %>%
        mutate(
          Product = case_when(
            Product == "API/ Integrations" ~ "API/Integrations",
            Product == "Support/ Help Center" ~ "Support/Help Center",
            .default = Product
          )
        ) %>%
        aggregate_conversation_metric(
          "Product",
          "product"
        )
      
      # by Main Themes
      
      by_main_theme <- aggregate_conversation_metric(
        conversations,
        "Main Themes",
        "main_theme"
      )
      
      # by OSF Transition Theme
      
      by_transition_theme <- aggregate_conversation_metric(
        conversations,
        "OSF Transition Theme",
        "transition_theme"
      )
      
      # combine metrics
      
      bind_rows(
        overall,
        by_attitude,
        by_product,
        by_main_theme,
        by_transition_theme
      ) %>%
        pivot_longer(
          cols = c(total_count, transition_count, transition_percent),
          names_to = "measure",
          values_to = "value"
        ) %>%
        mutate(
          week = format(week_start, "%Y-%m-%d")
        )
    }
    
    # calculate metrics for every week
    weekly_metrics <- bind_rows(
      lapply(
        week_starts,
        get_one_week
      )
    ) %>%
      select(
        metric,
        attribute,
        attribute_2,
        measure,
        week,
        value
      ) %>%
      pivot_wider(
        names_from = week,
        values_from = value
      ) %>%
      mutate(
        metric = factor(
          metric,
          levels = c(
            "overall",
            "attitude",
            "product",
            "main_theme",
            "transition_theme"
          )
        ),
        attribute = if_else(
          metric == "attitude",
          factor(
            attribute,
            levels = c("Positive", "Neutral", "Negative")
          ),
          factor(attribute)
        )
      ) %>%
      arrange(metric, attribute)
    
    return(weekly_metrics)
  }
}

conversation_metrics <- get_conversation_metrics(
  conversations_data_path = "~/Desktop/helpscout_conversations_1130.json",
  cadence = "weekly",
  start = "2026-11-22",
  end = "2026-11-29",
  cumulative = FALSE
)

## write metrics ----

write_conversation_metrics <- function(
    conversation_metrics
) {
  
  ## set transition_sheet_url
  existing_conv_master <- read_sheet(transition_sheet_url, sheet = "Help desk conversations") %>%
    mutate(across(where(is.character), ~ na_if(.x, "NA")))
  
  new_rows <- conversation_metrics %>%
    anti_join(existing_conv_master, by = key_cols)
  
  existing_rows <- conversation_metrics %>%
    semi_join(existing_conv_master, by = key_cols)
  
  current_week <- as.character(floor_date(Sys.Date(), "week", week_start = 7) - weeks(1))
  
  # get current week's column for existing rows
  # backfill NA values with 0
  existing_column <- existing_conv_master %>%
    left_join(existing_rows, by = key_cols) %>%
    select(!!current_week) %>%
    mutate(
      across(
        everything(),
        ~ replace_na(.x, 0)
      )
    )
  
  # get current week's new rows
  # backfill NA values with 0
  new_rows_to_write <- existing_conv_master[0, ] %>%
    mutate(attribute_2 = as.character(attribute_2)) %>%
    bind_rows(
      new_rows %>%
        mutate(attribute_2 = as.character(attribute_2))
    ) %>%
    mutate(
      across(
        -all_of(key_cols),
        ~ tidyr::replace_na(.x, 0)
      )
    )
  
  # helper function to generate column letter
  col_to_letter <- function(n) {
    paste0(LETTERS[(n - 1) %% 26 + 1])  # works for single letter columns
  }
  
  first_empty_col <- ncol(existing_conv_master) + 1
  
  # write current week values to existing rows only
  # same order as the sheet (so previous steps are crucial)
  range_write(
    transition_sheet_url,
    existing_column,
    sheet = "Help desk conversations",
    range = paste0(col_to_letter(first_empty_col), "1"), 
    col_names = TRUE
  )
  
  # append new rows at the bottom
  if (nrow(new_rows) > 0) {
    last_row <- nrow(existing_conv_master) + 1
    range_write(
      transition_sheet_url,
      new_rows_to_write,
      sheet = "Help desk conversations",
      range = paste0("A", last_row + 1),
      col_names = FALSE
    )
  }
  
}

write_conversation_metrics(
  conversation_metrics
)

# BEACON PAGES ----

## generate metrics ----
get_beacon_metrics <- function(
    conversations_data_path,
    cadence,
    start,
    end,
    cumulative = FALSE
) {
  
  library(jsonlite)
  library(readr)
  library(dplyr)
  library(tidyr)
  library(purrr)
  library(stringr)
  library(lubridate)
  library(rvest)
  library(cld3)
  
  conversations_all <- fromJSON(
    conversations_data_path,
    flatten = TRUE
  ) %>%
    mutate(
      created = as.POSIXct(createdAt, tz = "UTC"),
      
      # count customer vs. desk messages in each thread
      customer_threads = map_int(
        threads,
        ~ sum(.x$type == "customer", na.rm = TRUE)
      ),
      desk_threads = map_int(
        threads,
        ~ sum(.x$type == "message", na.rm = TRUE)
      ),
      
      # convert tags list to character vector
      tags = map_chr(
        tags,
        ~ if (length(.x) == 0) {
          NA_character_
        } else {
          paste(.x, collapse = "; ")
        }
      )
    ) %>%
    distinct(id, createdAt, .keep_all = TRUE) %>%
    select(-createdAt)
  
  
  # unnest customFields
  custom_fields_wide <- conversations_all %>%
    select(id, customFields) %>%
    unnest_longer(customFields) %>%
    unnest_wider(customFields) %>%
    pivot_wider(
      names_from = name,
      values_from = text
    )
  
  
  conversations_all <- conversations_all %>%
    select(-customFields) %>%
    left_join(
      custom_fields_wide,
      by = "id"
    ) %>%
    filter(
      Product != "Other",
      Product != "N/a",
      `Main Themes` != "Other",
      `Main Themes` != "N/A",
      !str_detect(tags, "remove_report") | is.na(tags)
    )
  
  
  # helper function: aggregate metrics by page
  aggregate_metric <- function(
    data,
    page_var,
    metric_name
  ) {
    
    data %>%
      group_by(.data[[page_var]]) %>%
      summarise(
        total_count = n(),
        transition_count = sum(
          `OSF Transition` == "OSF Transition",
          na.rm = TRUE
        ),
        transition_percent = round(
          transition_count / total_count * 100,
          2
        ),
        .groups = "drop"
      ) %>%
      rename(
        attribute = all_of(page_var)
      ) %>%
      mutate(
        attribute = str_trim(attribute)
      ) %>%
      pivot_longer(
        cols = c(
          total_count,
          transition_count,
          transition_percent
        ),
        names_to = "measure",
        values_to = "value"
      ) %>%
      mutate(
        metric = metric_name,
        attribute_2 = NA_character_
      ) %>%
      select(
        metric,
        attribute,
        attribute_2,
        measure,
        value
      )
  }
  
  
  # helper function: extract a beacon field
  get_beacon_field <- function(html, field) {
    
    if (is.null(html)) {
      return(NA_character_)
    }
    
    cells <- html %>%
      rvest::html_elements("td") %>%
      rvest::html_text2()
    
    value <- cells[match(field, cells) + 1]
    
    if (length(value) == 0 || is.na(value)) {
      return(NA_character_)
    }
    
    value
  }
  
  
  # helper function: extract Beacon History events
  get_history_events <- function(html) {
    
    if (is.null(html)) {
      return(character(0))
    }
    
    html %>%
      rvest::html_elements(
        ".c-BeaconHistoryTimelineListItem"
      ) %>%
      rvest::html_text2()
  }
  
  
  # helper function: get the first matching History event
  get_first_history_event <- function(html, pattern) {
    
    events <- get_history_events(html) %>%
      stringr::str_subset(pattern)
    
    if (length(events) == 0) {
      return(NA_character_)
    }
    
    first(events)
  }
  
  
  # helper function: get the last matching History event
  get_last_history_event <- function(html, pattern) {
    
    events <- get_history_events(html) %>%
      stringr::str_subset(pattern)
    
    if (length(events) == 0) {
      return(NA_character_)
    }
    
    last(events)
  }
  
  
  # helper function: extract page name
  get_page_name <- function(x, prefix = NULL) {
    
    if (!is.null(prefix)) {
      x <- stringr::str_remove(x, paste0("^", prefix))
    }
    
    stringr::str_extract(
      x,
      ".*?(?= / https?://)"
    )
  }
  
  
  # helper function: extract page link
  get_page_link <- function(x) {
    
    stringr::str_extract(
      x,
      "https?://\\S+"
    )
  }
  
  
  # helper function: standardize search page names
  clean_search_page_name <- function(name, link) {
    dplyr::if_else(
      startsWith(name, "Search results for"),
      "Search results...",
      name
    )
  }
  
  
  # extract beacon page info
  cl_beacon_pages <- conversations_all %>%
    filter(source_type == "beacon-v2") %>%
    mutate(
      
      # get the first note body
      beacon_history = purrr::map_chr(
        threads,
        ~ .x %>%
          filter(type == "note") %>%
          slice_min(createdAt, n = 1) %>%
          pull(body) %>%
          first()
      ),
      
      # parse beacon HTML
      beacon_html = purrr::map(
        beacon_history,
        ~ if (is.na(.x)) {
          NULL
        } else {
          rvest::read_html(.x)
        }
      ),
      
      # page where the beacon was opened
      beacon_opened = purrr::map_chr(
        beacon_html,
        get_first_history_event,
        pattern = "^Beacon opened on"
      ),
      
      beacon_page_name = get_page_name(
        beacon_opened,
        prefix = "Beacon opened on "
      ),
      
      beacon_page_link = get_page_link(
        beacon_opened
      ),
      
      # Site Information
      beacon_id = purrr::map_chr(
        beacon_html,
        get_beacon_field,
        field = "Beacon ID"
      ),
      
      beacon_current_page = purrr::map_chr(
        beacon_html,
        get_beacon_field,
        field = "Current Page"
      ),
      
      beacon_current_page_name = get_page_name(
        beacon_current_page
      ),
      
      beacon_current_page_link = get_page_link(
        beacon_current_page
      ),
      
      # last page viewed in Beacon History
      beacon_last_page = purrr::map_chr(
        beacon_html,
        get_last_history_event,
        pattern = "^Viewed "
      ),
      
      beacon_last_page_name = get_page_name(
        beacon_last_page,
        prefix = "Viewed"
      ),
      
      beacon_last_page_link = get_page_link(
        beacon_last_page
      )
    ) %>%
    select(-beacon_html)
  
  
  # build page name/link lookup
  page_name_link_key <- cl_beacon_pages %>%
    select(
      beacon_page_name,
      beacon_page_link,
      beacon_current_page_name,
      beacon_current_page_link,
      beacon_last_page_name,
      beacon_last_page_link
    ) %>%
    pivot_longer(
      everything(),
      names_to = c("page_type", ".value"),
      names_pattern = "beacon_(page|current_page|last_page)_(name|link)"
    ) %>%
    select(
      page_name = name,
      page_link = link
    ) %>%
    distinct() %>%
    mutate(
      cleaned_page_link = stringr::str_extract(
        page_link,
        "https?://[^#?\\s]+"
      ),
      lang = detect_language(page_name)
    ) %>%
    distinct(
      page_name,
      cleaned_page_link,
      lang
    ) %>%
    group_by(cleaned_page_link) %>%
    mutate(
      eng_page_name = page_name[lang == "en"][1]
    ) %>%
    ungroup() %>%
    mutate(
      eng_page_name = dplyr::case_when(
        is.na(eng_page_name) & page_name == "Edite seu rascunho de registro (Edit Your Draft Registration) - OSF Support" ~ "Edit Your Draft Registration - OSF Support",
        is.na(eng_page_name) & page_name == "OSF'ye Başlarken (Getting started on the OSF, Turkish) - OSF Support" ~ "Getting started on the OSF - OSF Support",
        stringr::str_detect(page_name, fixed("Comentarios en un Proyecto en OSF")) ~ "Comment on a project - OSF Support",
        stringr::str_detect(page_name, "Sign in to OSF") ~ "Sign in to OSF - OSF Support",
        TRUE ~ eng_page_name
      ),
      cleaned_page_link = dplyr::case_when(
        cleaned_page_link == "https://help.osf.io/article/330-create-a-preregistration" ~ "https://help.osf.io/article/330-welcome-to-registrations",
        cleaned_page_link == "https://help.osf.io/article/330-registrations" ~ "https://help.osf.io/article/330-welcome-to-registrations",
        TRUE ~ cleaned_page_link
      )
    ) %>%
    distinct()
  
  
  # clean beacon page data
  beacon_pages_cleaned <- cl_beacon_pages %>%
    select(
      -beacon_page_link,
      -beacon_current_page_link,
      -beacon_last_page_link
    ) %>%
    left_join(
      page_name_link_key %>%
        rename(
          beacon_page_link = cleaned_page_link,
          beacon_page_name_eng = eng_page_name
        ),
      by = c(
        "beacon_page_name" = "page_name"
      )
    ) %>%
    left_join(
      page_name_link_key %>%
        rename(
          beacon_current_page_link = cleaned_page_link,
          beacon_current_page_name_eng = eng_page_name
        ),
      by = c(
        "beacon_current_page_name" = "page_name"
      )
    ) %>%
    left_join(
      page_name_link_key %>%
        rename(
          beacon_last_page_link = cleaned_page_link,
          beacon_last_page_name_eng = eng_page_name
        ),
      by = c(
        "beacon_last_page_name" = "page_name"
      )
    ) %>%
    mutate(
      beacon_page_name_eng = clean_search_page_name(
        beacon_page_name_eng,
        beacon_page_link
      ),
      beacon_current_page_name_eng = clean_search_page_name(
        beacon_current_page_name_eng,
        beacon_current_page_link
      ),
      beacon_last_page_name_eng = clean_search_page_name(
        beacon_last_page_name_eng,
        beacon_last_page_link
      ),
      beacon_last_page_name_eng = coalesce(
        beacon_last_page_name_eng,
        beacon_page_name_eng
      )
    ) %>%
    select(
      -beacon_page_name,
      -beacon_current_page_name,
      -beacon_last_page_name,
      -lang,
      -lang.x,
      -lang.y
    )
  
  
  # weekly metrics
  if (cadence == "weekly") {
    
    start_week <- as.POSIXct(
      start,
      tz = "UTC"
    )
    
    end_week <- as.POSIXct(
      end,
      tz = "UTC"
    )
    
    # Generate weekly start dates
    week_starts <- seq(
      from = start_week,
      to = end_week - lubridate::days(7),
      by = "1 week"
    )
    
    
    # Calculate metrics for one week
    get_one_week <- function(week_start) {
      
      week_end <- week_start + days(7)
      
      
      # Weekly vs. cumulative data
      if (cumulative) {
        
        conversations <- beacon_pages_cleaned %>%
          filter(
            created >= start_week,
            created < week_end
          )
        
      } else {
        
        conversations <- beacon_pages_cleaned %>%
          filter(
            created >= week_start,
            created < week_end
          )
      }
      
      
      # page beacon was opened on
      opened_pages <- aggregate_metric(
        conversations,
        "beacon_page_name_eng",
        "beacon_page_opened"
      )
      
      
      # page beacon request was submitted on
      submitted_pages <- aggregate_metric(
        conversations,
        "beacon_last_page_name_eng",
        "beacon_page_submitted"
      )
      
      
      # Combine metrics
      bind_rows(
        opened_pages,
        submitted_pages
      ) %>%
        mutate(
          week = format(
            week_start,
            "%Y-%m-%d"
          )
        )
    }
    
    
    # calculate metrics for every week
    weekly_metrics <- bind_rows(
      lapply(
        week_starts,
        get_one_week
      )
    ) %>%
      select(
        metric,
        attribute,
        attribute_2,
        measure,
        week,
        value
      ) %>%
      pivot_wider(
        names_from = week,
        values_from = value
      ) %>%
      mutate(
        metric = factor(
          metric,
          levels = c(
            "beacon_page_opened",
            "beacon_page_submitted"
          )
        )
      ) %>%
      arrange(
        metric,
        attribute
      )
    
    return(weekly_metrics)
  }
}

beacon_metrics <- get_beacon_metrics(
  conversations_data_path = "~/Desktop/helpscout_conversations_1130.json",
  cadence = "weekly",
  start = "2026-11-22",
  end = "2026-11-29",
  cumulative = FALSE
)

## write metrics ----

write_beacon_metrics <- function(
    beacon_metrics
) {
  
  ## set transition_sheet url
  existing_beacon_master <- read_sheet(transition_sheet_url, sheet = "Beacon pages") %>%
    mutate(across(where(is.character), ~ na_if(.x, "NA")))
  
  # find which rows are new
  new_rows <- beacon_metrics %>%
    anti_join(existing_beacon_master, by = key_cols)
  # pages that haven't come up so far
  
  # find which rows are existing
  existing_rows <- beacon_metrics %>%
    semi_join(existing_beacon_master, by = key_cols)
  
  current_week <- as.character(floor_date(Sys.Date(), "week", week_start = 7) - weeks(1))
  
  # get current week's column for existing rows
  # backfill NA values with 0
  existing_column <- existing_beacon_master %>%
    left_join(existing_rows, by = key_cols) %>%
    select(!!current_week) %>%
    mutate(
      across(
        everything(),
        ~ replace_na(.x, 0)
      )
    )
  
  # get current week's new rows
  # backfill NA values with 0
  new_rows_to_write <- existing_beacon_master[0, ] %>%
    mutate(attribute_2 = as.character(attribute_2)) %>%
    bind_rows(
      new_rows %>%
        mutate(attribute_2 = as.character(attribute_2))
    ) %>%
    mutate(
      across(
        -all_of(key_cols),
        ~ tidyr::replace_na(.x, 0)
      )
    )
  
  # helper function to generate column letter
  col_to_letter <- function(n) {
    paste0(LETTERS[(n - 1) %% 26 + 1])  # works for single letter columns
  }
  
  first_empty_col <- ncol(existing_beacon_master) + 1
  
  # write current week values to existing rows only
  # same order as the sheet (so previous steps are crucial)
  range_write(
    transition_sheet_url,
    existing_column,
    sheet = "Beacon pages",
    range = paste0(col_to_letter(first_empty_col), "1"), 
    col_names = TRUE
  )
  
  # append new rows at the bottom
  if (nrow(new_rows) > 0) {
    last_row <- nrow(existing_beacon_master) + 1
    range_write(
      transition_sheet_url,
      new_rows_to_write,
      sheet = "Beacon pages",
      range = paste0("A", last_row + 1),
      col_names = FALSE
    )
  }
  
}

write_beacon_metrics(beacon_metrics)

# HELP GUIDES ----
# maybe change once we want to update columns rather than whole sheet

## generate metrics ----
get_help_guide_metrics <- function(
    toparticle_data_path,
    cumulative_data_path,
    week_range,
    cumulative_date
) {
  
  library(readr)
  library(dplyr)
  
  # topArticle views in date range
  toparticle_views <- fromJSON(
    toparticle_data_path,
    flatten = TRUE
  )
  
  # cumulative views for all articles
  cumulative_views <- fromJSON(
    cumulative_data_path,
    flatten = TRUE
  )
  
  # write to sheet
  ## set transition_sheet_url
  existing_hg_master <- read_sheet(transition_sheet_url, sheet = "Help guides") %>%
    mutate(across(where(is.character), ~ na_if(.x, "NA")))
  
  updated_hg_master <- existing_hg_master %>%
    left_join(toparticle_views %>%
                select(name, views) %>%
                rename(!!week_range := views),
              by = c("attribute" = "name")
    ) %>%
    left_join(cumulative_views %>%
                select(name, viewCount) %>%
                rename(!!cumulative_date := viewCount),
              by = c("attribute" = "name")
    ) %>%
    select(metric, attribute, attribute_2, measure, 
           all_of(contains("-")), !!week_range, 
           all_of(contains("cumulative")), !!cumulative_date) %>%
    arrange(desc(!!cumulative_date))
  
  return(updated_hg_master)
}

help_guide_metrics <- get_help_guide_metrics(
  "~/Desktop/helpscout_article_views_22-28.json",
  "~/Desktop/helpscout_articles_1128.json",
  "11/22-11/28",
  "11/28 cumulative"
)

## write metrics ----
write_sheet(help_guide_metrics,
            transition_sheet_url,
            sheet = "Help guides")
