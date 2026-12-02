# example argument
provider = PreprintProvider.objects.get(name = 'PsyArXiv')

def get_ppp_admins(provider, n=None, batch_size=500):
    import csv
    from tqdm import tqdm

    filename = f'/tmp/{provider._id}_preprint_admins.csv'

    COL_HEADERS = [
        'preprint_guid_ver',
        'preprint_guid',
        'preprint_version',
        'is_published', 
        'user_guid',
        'email_address',
        'permissions'
    ]

    preprints = Preprint.objects.filter(
        provider=provider,
        is_public=True,
        machine_state='accepted'
    ).distinct().prefetch_related('_contributors')

    if n is not None:
        preprints = preprints[:n]

    total = preprints.count()
    skipped = 0

    with open(filename, 'w', newline='') as f:
        writer = csv.DictWriter(f, fieldnames=COL_HEADERS)
        writer.writeheader()

        for p in tqdm(
            preprints.iterator(chunk_size=batch_size),
            total=total
        ):

            if not p._id or '_' not in p._id:
                skipped += 1
                continue

            preprint_guid, preprint_version = p._id.split('_', 1)

            admin_contributors = [
                c for c in p._contributors.all()
                if p.is_admin_contributor(c)
            ]

            for c in admin_contributors:
                writer.writerow({
                    'preprint_guid_ver': p._id,
                    'preprint_guid': preprint_guid,
                    'preprint_version': preprint_version,
                    'is_published': p.is_published,
                    'user_guid': c._id,
                    'email_address': c.username,
                    'permissions': list(p.get_permissions(c))
                    # is_admin_contributor()
                })

    print(f'Skipped preprints with missing or unexpected IDs: {skipped}')
    print(f'Output written to {filename}')