import csv
import io
from tqdm import tqdm
from django.db.models import F


def get_orcid(ext_id):
    if ext_id and ext_id.get('ORCID'):
        return list(ext_id['ORCID'].keys())[0]
    return None


def export_account_merges():
    filename = '/tmp/account_merges.csv'
    fieldnames = ['primary_guid', 'primary_fullname', 'primary_username', 'primary_orcid',
        'secondary_guid', 'secondary_fullname', 'secondary_username', 'secondary_orcid']

    output = io.StringIO()
    writer = csv.DictWriter(output, fieldnames)
    writer.writeheader()

    merge_data = OSFUser.objects.filter(
        merged_by__isnull=False
    ).values(
        # Primary (merged into)
        primary_guid=F('merged_by__guids___id'),
        primary_fullname=F('merged_by__fullname'),
        primary_username=F('merged_by__username'),
        primary_external_identity=F('merged_by__external_identity'),

        # Secondary (merged from)
        secondary_guid=F('guids___id'),
        secondary_fullname=F('fullname'),
        secondary_username=F('username'),
        secondary_external_identity=F('external_identity'),
    )

    for row in tqdm(
        merge_data.iterator(chunk_size=2000),
        total=merge_data.count(),
        desc='Exporting account merges'
    ):
        row['primary_orcid'] = get_orcid(
            row.pop('primary_external_identity')
        )
        row['secondary_orcid'] = get_orcid(
            row.pop('secondary_external_identity')
        )

        writer.writerow(row)

    with open(filename, 'w', newline='', encoding='utf-8') as writeFile:
        writeFile.write(output.getvalue())

    print(f'Exported {merge_data.count():,} merge relationships to {file_path}')