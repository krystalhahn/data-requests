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

write_sheet(help_guide_metrics,
            transition_sheet_url,
            sheet = "Help guides")