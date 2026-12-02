import csv
from tqdm import tqdm
from django.db import connection
from django.contrib.contenttypes.models import ContentType
from datetime import datetime, timedelta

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

start_date = (
    datetime.strptime(backup_cutoff, "%Y-%m-%d") - timedelta(weeks=2)
).strftime("%Y-%m-%d")

@timeit
def get_download_events(start_date):

    filename = "/tmp/download_events.csv"

    user_content_type_id = ContentType.objects.get_for_model(OSFUser).id
    abstractnode_content_type_id = ContentType.objects.get_for_model(AbstractNode).id

    with connection.cursor() as cursor:

        # get total number of download events from start_date onward for pbar
        cursor.execute("""
            SELECT COUNT(*)
            FROM osf_downloadevent
            WHERE created >= %s;
        """, [start_date])

        total = cursor.fetchone()[0]

        # get all download events and corresponding user/resource information
        cursor.execute("""
            SELECT
                de.*,
                ug._id AS user_guid,
                CASE
                    WHEN an.id IS NOT NULL THEN an.type
                    ELSE 'osf.preprint'
                END AS resource_type
            FROM osf_downloadevent de

            LEFT JOIN osf_osfuser u
                ON de.user_id = u.id

            LEFT JOIN osf_guid ug
                ON u.id = ug.object_id
                AND ug.content_type_id = %s

            LEFT JOIN osf_guid rg
                ON de.resource_guid = rg._id
                AND rg.content_type_id = %s

            LEFT JOIN osf_abstractnode an
                ON rg.object_id = an.id

            WHERE de.created >= %s

            ORDER BY de.id;
        """, [
            user_content_type_id,
            abstractnode_content_type_id,
            start_date,
        ])

        # get column names
        fieldnames = [column[0] for column in cursor.description]

        with open(filename, "w", newline="") as file:
            writer = csv.writer(file)
            writer.writerow(fieldnames)

            # process rows in batches
            with tqdm(total=total, desc="Writing download events") as pbar:
                while True:
                    rows = cursor.fetchmany(10000)

                    if not rows:
                        break

                    writer.writerows(rows)
                    pbar.update(len(rows))

    print(f"Output written to {filename}")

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

        # # print progress every 10 pages
        # if page % 10 == 0:
        #     print(
        #         f"Fetched page {page} "
        #         f"({len(all_conversations)} conversations so far)"
            )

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
def main(backup_cutoff):
    print("Starting weekly data extraction...\n")

    print("Pull download data...")
    get_download_events(start_date)

    print("\nWeekly data extraction completed.")

if __name__ == "__main__":
    try:
        main(backup_cutoff)
    except KeyboardInterrupt:
        print("Interrupted!")