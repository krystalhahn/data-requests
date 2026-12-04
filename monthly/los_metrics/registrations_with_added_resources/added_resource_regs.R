library(readr)
library(tidyverse)
library(dplyr)
library(stringr)
library(googlesheets4)
library(tibble)
library(purrr)
library(tidyr)

# current month's public registrations (etc. parameters)
all_reg <- read_csv("~/Desktop/all_registrations_for_los_2026-10-03.csv")

public_reg <- all_reg %>%
  filter(is_public, !is_deleted, !is.na(date_registered), moderation_state == "accepted", (spam_status != 2 | is.na(spam_status))) %>%
  mutate(has_output = str_detect(connected_outputs, "DATA|CODE|MATERIALS|SUPPLEMENTS"),
         has_outcome = str_detect(connected_outputs, "PAPERS")) %>%
  mutate(is_los = has_output & has_outcome)

# resource data for all of current month's registrations (not just public, etc.)
reg_resources <- read_csv("~/Desktop/registration_resources_created_json_2026-10-03.csv")

# capture resource data for only public regs
public_reg_resources <- public_reg %>%
  select(reg_guid, date_created, connected_outputs, has_output, has_outcome, is_los) %>%
  left_join(reg_resources, by = "reg_guid")

# parse connected resources and identify new artifacts
output_types <- c("DATA", "ANALYTIC_CODE", "MATERIALS", "SUPPLEMENTS")

resources_checked <- public_reg_resources %>%
  mutate(
    connected_resources = map(
      connected_resources,
      ~ {
        if (is.na(.x) || .x == "" || .x == "[]") {
          list()
        } else {
          fromJSON(.x, simplifyVector = FALSE)
        }
      }
    ),
    new_artifacts = map(
      connected_resources,
      ~ keep(
        .x,
        \(artifact) {
          created <- ymd_hms(
            artifact$created,
            tz = "UTC"
          )
          
          !is.na(created) && created >= cutoff_date
        }
      )
    ),
    output_added = map_lgl(
      new_artifacts,
      ~ any(map_chr(.x, "type") %in% output_types)
    ),
    outcome_added = map_lgl(
      new_artifacts,
      ~ any(map_chr(.x, "type") == "PAPERS")
    )
  )

# identify regs where either output and/or outcome was added in the last month
added_resource_reg <- resources_checked %>%
  filter(output_added | outcome_added)

# only run if interested in whether registrations were new or just qualified in the last month ----
public_reg_prev <- read_csv("~/Desktop/all_registrations_for_los_reconciled_2026-09-01.csv") %>%
  filter(is_public, !is_deleted, !is.na(date_registered), moderation_state == "accepted", (spam_status != 2 | is.na(spam_status))) %>%
  mutate(has_output = str_detect(connected_outputs, "DATA|CODE|MATERIALS|SUPPLEMENTS"),
         has_outcome = str_detect(connected_outputs, "PAPERS")) %>%
  mutate(is_los = has_output & has_outcome)

added_resource_reg_exp <- added_resource_reg_json %>%
  mutate(is_new_reg = date_created > cutoff_date,
         just_qualified = !reg_guid %in% public_reg_08$reg_guid)

table(added_resource_reg_exp$is_new_reg)

table(added_resource_reg_exp$made_eligible)
# how many reg were made public/not deleted/registered/accepted/nonspam this month

# export reg GUIDs to pull additional resource data
added_resource_reg_guids <- added_resource_reg %>% select(reg_guid)

write_csv(added_resource_reg_guids, "~/Desktop/added_resource_reg_guids.csv")

# pull additional resource fields: title, DOI, type
added_resource_reg_exp <- read_csv("~/Desktop/added_resource_regs.csv") %>%
  left_join(public_reg %>% 
              select(reg_guid, institution, template, registry, funder, subject, subject_parent),
            by = "reg_guid")

# set added_resource_reg_sheet
write_sheet(added_resource_reg_exp, added_resource_reg_sheet)