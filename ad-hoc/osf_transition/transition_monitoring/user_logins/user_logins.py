import csv
import time
import pytz

from datetime import datetime
from django.utils import timezone
from django.db.models import Count, Q
from tqdm import tqdm


def add_user_metrics(results, user_type, project_type, project_count,
                     logged_in_count, total_count):

    percentage = (
        logged_in_count / total_count * 100
        if total_count else 0
    )

    results.append({
        "user_type": user_type,
        "project_type": project_type,
        "project_count": project_count,
        "metric": "count",
        "value": logged_in_count
    })

    results.append({
        "user_type": user_type,
        "project_type": project_type,
        "project_count": project_count,
        "metric": "percentage",
        "value": round(percentage, 2)
    })

def get_total_users_since_transition(backup_cutoff):

    end_y, end_m, end_d = map(int, backup_cutoff.split("-"))
    end = timezone.datetime(end_y, end_m, end_d, tzinfo=pytz.utc)
    start = timezone.datetime(2026, 8, 9, tzinfo=pytz.utc)

    print("Counting users that have logged in since...")
    t0 = time.time()

    total_logged_in_users = OSFUser.objects.filter(
        date_last_login__gte=start,
        date_last_login__lt=end
    ).annotate(
        total_project_count=Count(
            "nodes",
            filter=Q(nodes__type="osf.node"),
            distinct=True
        ),
        private_project_count=Count(
            "nodes",
            filter=Q(
                nodes__type="osf.node",
                nodes__is_public=False
            ),
            distinct=True
        )
    )

    total_login_count = total_logged_in_users.count()

    print(f"Total users who logged in: {total_login_count} (took {time.time() - t0:.2f}s)")

    print("Counting total users by project count...")
    t0 = time.time()

    total_users = OSFUser.objects.filter(
        created__lt=end
    ).annotate(
        total_project_count=Count(
            "nodes",
            filter=Q(nodes__type="osf.node"),
            distinct=True
        ),
        private_project_count=Count(
            "nodes",
            filter=Q(
                nodes__type="osf.node",
                nodes__is_public=False
            ),
            distinct=True
        )
    )

    total_user_count = total_users.count()

    print(
        f"Total user base: {total_user_count} "
        f"(took {time.time() - t0:.2f}s)"
    )

    results = []

    # overall logged-in users
    add_user_metrics(
        results,
        "total",
        "all",
        "all",
        total_login_count,
        total_user_count
    )

    print("Calculating logged-in user percentages...")
    t0 = time.time()

    # all projects
    logged_in_any_projects = total_logged_in_users.filter(
        total_project_count__gt=0
    ).count()

    total_any_projects = total_users.filter(
        total_project_count__gt=0
    ).count()

    logged_in_more_than_5_projects = total_logged_in_users.filter(
        total_project_count__gt=5
    ).count()

    total_more_than_5_projects = total_users.filter(
        total_project_count__gt=5
    ).count()

    # private projects
    logged_in_any_private_projects = total_logged_in_users.filter(
        private_project_count__gt=0
    ).count()

    total_any_private_projects = total_users.filter(
        private_project_count__gt=0
    ).count()

    logged_in_more_than_5_private_projects = total_logged_in_users.filter(
        private_project_count__gt=5
    ).count()

    total_more_than_5_private_projects = total_users.filter(
        private_project_count__gt=5
    ).count()

    add_user_metrics(
        results, "total", "all", ">0",
        logged_in_any_projects, total_any_projects
    )

    add_user_metrics(
        results, "total", "all", ">5",
        logged_in_more_than_5_projects, total_more_than_5_projects
    )

    add_user_metrics(
        results, "total", "private", ">0",
        logged_in_any_private_projects, total_any_private_projects
    )

    add_user_metrics(
        results, "total", "private", ">5",
        logged_in_more_than_5_private_projects,
        total_more_than_5_private_projects
    )

    print(f"Finished total user metrics (took {time.time() - t0:.2f}s)")

    return results

def get_admin_users_since_transition(backup_cutoff):

    end_y, end_m, end_d = map(int, backup_cutoff.split("-"))
    end = timezone.datetime(end_y, end_m, end_d, tzinfo=pytz.utc)
    start = timezone.datetime(2026, 8, 9, tzinfo=pytz.utc)

    print("Counting admin users that have logged in since...")
    t0 = time.time()

    logged_in_users = OSFUser.objects.filter(
        date_last_login__gte=start,
        date_last_login__lt=end
    )

    users_any_admin_projects = 0
    users_more_than_5_admin_projects = 0
    users_any_private_admin_projects = 0
    users_more_than_5_private_admin_projects = 0

    pbar = tqdm(total=logged_in_users.count())

    for user in logged_in_users.iterator(chunk_size=1000):
        nodes = Node.objects.filter(
            _contributors=user,
            type="osf.node"
        ).only(
            "id",
            "is_public"
        )

        admin_project_count = 0
        private_admin_project_count = 0

        for node in nodes:
            permissions = node.get_permissions(user)

            if "admin" in permissions:
                admin_project_count += 1

                if not node.is_public:
                    private_admin_project_count += 1

        if admin_project_count > 0:
            users_any_admin_projects += 1

        if admin_project_count > 5:
            users_more_than_5_admin_projects += 1

        if private_admin_project_count > 0:
            users_any_private_admin_projects += 1

        if private_admin_project_count > 5:
            users_more_than_5_private_admin_projects += 1

        pbar.update(1)

    pbar.close()

    print(f"Finished logged-in admin user counts (took {time.time() - t0:.2f}s)")

    print("Counting total users by admin project count...")
    t0 = time.time()

    total_users = OSFUser.objects.filter(
        created__lt=end
    )

    total_any_admin_projects = 0
    total_more_than_5_admin_projects = 0
    total_any_private_admin_projects = 0
    total_more_than_5_private_admin_projects = 0

    pbar = tqdm(total=total_users.count())

    for user in total_users.iterator(chunk_size=1000):
        nodes = Node.objects.filter(
            _contributors=user,
            type="osf.node"
        ).only(
            "id",
            "is_public"
        )

        admin_project_count = 0
        private_admin_project_count = 0

        for node in nodes:
            permissions = node.get_permissions(user)

            if "admin" in permissions:
                admin_project_count += 1

                if not node.is_public:
                    private_admin_project_count += 1

        if admin_project_count > 0:
            total_any_admin_projects += 1

        if admin_project_count > 5:
            total_more_than_5_admin_projects += 1

        if private_admin_project_count > 0:
            total_any_private_admin_projects += 1

        if private_admin_project_count > 5:
            total_more_than_5_private_admin_projects += 1

        pbar.update(1)

    pbar.close()

    print(f"Finished total admin user counts (took {time.time() - t0:.2f}s)")

    print("Calculating logged-in user percentages...")
    t0 = time.time()

    results = []

    add_user_metrics(
        results, "admin", "all", ">0",
        users_any_admin_projects, total_any_admin_projects
    )

    add_user_metrics(
        results, "admin", "all", ">5",
        users_more_than_5_admin_projects,
        total_more_than_5_admin_projects
    )

    add_user_metrics(
        results, "admin", "private", ">0",
        users_any_private_admin_projects,
        total_any_private_admin_projects
    )

    add_user_metrics(
        results, "admin", "private", ">5",
        users_more_than_5_private_admin_projects,
        total_more_than_5_private_admin_projects
    )

    print(f"Finished admin user metrics (took {time.time() - t0:.2f}s)")

    return results

def count_weekly_user_logins(backup_cutoff):

    print("\nPull aggregated node and user actions...")

    print("    Count users who logged in since transition...")
    total_user_results = get_total_users_since_transition(backup_cutoff)

    print("\n    Count admin users who logged in since transition...")
    admin_user_results = get_admin_users_since_transition(backup_cutoff)

    user_results = total_user_results + admin_user_results

    filename = "/tmp/weekly_user_login_counts.csv"

    fieldnames = [
        "user_type",
        "project_type",
        "project_count",
        "metric",
        "value"
    ]

    with open(filename, "w", newline="") as file:
        writer = csv.DictWriter(file, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(user_results)

    print(f"\nUser login metrics written to {filename}")