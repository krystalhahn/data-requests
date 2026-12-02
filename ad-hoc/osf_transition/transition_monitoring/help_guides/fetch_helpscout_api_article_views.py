# example argument
# python3 ~/fetch_helpscout_api_article_views.py backup_cutoff

import json
import requests
import os
import sys
from datetime import datetime, timedelta

backup_cutoff = sys.argv[1]

HELP_SCOUT_TOKEN = os.environ["HELP_SCOUT_TOKEN"]

BASE_URL = "https://api.helpscout.net/v2/reports/docs"

cutoff = datetime.strptime(backup_cutoff, "%Y-%m-%d")

START_DATE = (cutoff - timedelta(days=7)).strftime("%Y-%m-%dT00:00:00Z")
END_DATE = (cutoff - timedelta(days=1)).strftime("%Y-%m-%dT23:59:59Z")

PREVIOUS_START_DATE = (cutoff - timedelta(days=14)).strftime("%Y-%m-%dT00:00:00Z")
PREVIOUS_END_DATE = (cutoff - timedelta(days=8)).strftime("%Y-%m-%dT23:59:59Z")

headers = {
    "Authorization": f"Bearer {HELP_SCOUT_TOKEN}",
    "Content-Type": "application/json",
}

response = requests.get(
    BASE_URL,
    headers=headers,
    params={
        "start": START_DATE,
        "end": END_DATE,
        "previousStart": PREVIOUS_START_DATE,
        "previousEnd": PREVIOUS_END_DATE,
    }
)

response.raise_for_status()

data = response.json()

print(f"Date range: {START_DATE} to {END_DATE}")
print(f"Articles returned: {len(data.get('topArticles', []))}")

# keep article-level statistics
articles = []

for article in data.get("topArticles", []):

    articles.append({
        "id": article.get("id"),
        "name": article.get("name"),
        "collectionId": article.get("collectionId"),
        "siteId": article.get("siteId"),
        "views": article.get("count"),
        "previousCount": article.get("previousCount"),
        "deltaPercent": article.get("deltaPercent")
    })

print(f"\nArticles with views: {len(articles)}")

# print the first few
for article in articles[:5]:
    print(
        f"{article['name']}: "
        f"{article['views']} views"
    )


# save as JSON
with open("/tmp/helpscout_article_views.json", "w") as f:
    json.dump(articles, f, indent=2)

print("\nSaved to /tmp/helpscout_article_views.json")