library(readr)
library(dplyr)
library(tidyr)
library(tidyverse)
library(lubridate)

account_merges <- read_csv("~/Desktop/account_merges.csv")

account_merges_wide <- account_merges %>%
  arrange(primary_guid, secondary_guid) %>%
  group_by(primary_guid) %>%
  mutate(
    identity_position = if_else(
      row_number() == 1,
      "secondary",
      paste0("identity_", row_number() + 1)
    )
  ) %>%
  ungroup() %>%
  pivot_wider(
    id_cols = c(
      primary_guid,
      primary_fullname,
      primary_username,
      primary_orcid
    ),
    names_from = identity_position,
    values_from = c(
      secondary_guid,
      secondary_fullname,
      secondary_username,
      secondary_orcid
    ),
    names_glue = "{identity_position}_{str_remove(.value, '^secondary_')}"
  ) %>%
  select(
    primary_guid, primary_fullname, primary_username, primary_orcid,
    secondary_guid, secondary_fullname, secondary_username, secondary_orcid,
    order(match(
      names(.),
      unlist(lapply(
        3:max(as.integer(str_extract(names(.), "(?<=identity_)\\d+")), na.rm = TRUE),
        \(i) paste0("identity_", i, c("_guid", "_fullname", "_username", "_orcid"))
      ))
    ))
  )

write_sheet(account_merges_wide, sheet_url, sheet = "2026-12-07")

format_summary <- merged_accounts %>%
  select(
    secondary_fullname,
    secondary_username,
    secondary_orcid
  ) %>%
  pivot_longer(
    everything(),
    names_to = "column",
    values_to = "value"
  ) %>%
  mutate(
    format = case_when(
      is.na(value) | value == "" ~ "Missing",
      str_detect(value, "^[[:alnum:]]{5}$") ~ "GUID",
      str_detect(value, "^[0-9]{4}-[0-9]{4}-[0-9]{4}-[0-9]{4}$") ~ "ORCID",
      str_detect(value, "@") ~ "Email",
      TRUE ~ "Other"
    )
  ) %>%
  count(column, format, name = "count") %>%
  pivot_wider(
    names_from = format,
    values_from = count,
    values_fill = 0
  )
