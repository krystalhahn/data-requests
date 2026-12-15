import csv
from functools import wraps
import sys
import time
from datetime import datetime, timedelta
from django.utils import timezone
import pytz

from tqdm import tqdm
from django.db import connection
from django.contrib.contenttypes.models import ContentType
from django.db.models import Count, OuterRef, Q, Subquery, F, Func, Max, Value

import json
import requests
import os
import io


def timeit(func):
    """Decorator to measure the execution time of a function (in minutes)."""

    @wraps(func)
    def wrapper(*args, **kwargs):
        start = time.perf_counter()
        result = func(*args, **kwargs)
        end = time.perf_counter()
        elapsed = end - start
        print(f"Function '{func.__name__}' executed in {elapsed / 60:.2f} mins")
        return result

    return wrapper

@timeit
def fetch_helpscout_api_conversations(start_date):
    HELP_SCOUT_TOKEN = os.environ["HELP_SCOUT_TOKEN"]

    BASE_URL = "https://api.helpscout.net/v2/conversations/"

    headers = {
        "Authorization": f"Bearer {HELP_SCOUT_TOKEN}",
        "Content-Type": "application/json",
    }

    all_conversations = []
    page = 1

    while True:

        response = requests.get(
            BASE_URL,
            headers=headers,
            params={
                "page": page,
                "status": "all",
                "query": f"(createdAt:[{start_date}T00:00:00Z TO *])",
                "embed": "threads",
            }
        )

        response.raise_for_status()

        data = response.json()

        conversations = data.get("_embedded", {}).get("conversations", [])

        # check pagination information
        page_info = data.get("page", {})
        total_pages = page_info.get("totalPages", 1)

        # print total pages after first request
        if page == 1:
            print(f"Total pages: {total_pages}")

        # keep only the fields we want
        for conversation in conversations:

            threads = [
                {
                    "id": thread.get("id"),
                    "type": thread.get("type"),
                    "status": thread.get("status"),
                    "body": thread.get("body"),
                    "createdAt": thread.get("createdAt"),
                }
                for thread in conversation.get("_embedded", {}).get("threads", [])
            ]

            custom_fields = [
                {
                    "name": field.get("name"),
                    "text": field.get("text"),
                }
                for field in conversation.get("customFields", [])
            ]

            tags = [
                tag.get("tag")
                for tag in conversation.get("tags", [])
            ]

            source = conversation.get("source", {})

            slim_conversation = {
                "id": conversation.get("id"),
                "threadsCount": conversation.get("threads"),
                "threads": threads,
                "status": conversation.get("status"),
                "subject": conversation.get("subject"),
                "preview": conversation.get("preview"),
                "createdAt": conversation.get("createdAt"),
                "tags": tags,
                "customFields": custom_fields,
                "source_type": source.get("type"),
                "source_via": source.get("via"),
            }

            all_conversations.append(slim_conversation)

        # stop after the last page
        if page >= total_pages:
            break

        page += 1


    print(f"\nDone. Total conversations: {len(all_conversations)}")


    # save as JSON
    with open("/tmp/helpscout_conversations.json", "w") as f:
        json.dump(all_conversations, f, indent=2)

    print("Output written to /tmp/helpscout_conversations.json")

@timeit
def fetch_helpscout_api_article_views(backup_cutoff):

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

    print("\nOutput written to /tmp/helpscout_article_views.json")

def print_section(title, number):
    print("\n" + "━" * 50)
    print(f"  {number}. {title.upper()}")
    print("━" * 50)

def try_extraction(description, func, *args, **kwargs):
    print(f"\n{description}")

    try:
        func(*args, **kwargs)
    except Exception as e:
        print(f"    ERROR: {e}")

@timeit
def main(backup_cutoff):
    print("Starting weekly Help Scout data extraction...\n")

    start_date = (
        datetime.strptime(backup_cutoff, "%Y-%m-%d") - timedelta(weeks=2)
    ).strftime("%Y-%m-%d")

    print_section("HELP DESK CONVERSATIONS", 1)
    try_extraction("Pull help desk conversations...", 
                    fetch_helpscout_api_conversations, start_date)

    print_section("HELP GUIDES", 2)
    try_extraction("Pull help desk article views...", 
                    fetch_helpscout_api_article_views, backup_cutoff)

    print("\nWeekly Help Scout data extraction completed.")

if __name__ == "__main__":
    try:
        main(backup_cutoff)
    except KeyboardInterrupt:
        print("Interrupted!")