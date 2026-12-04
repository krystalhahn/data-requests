def get_users_with_no_addons_files():
    import csv
    from tqdm import tqdm

    from django.contrib.contenttypes.models import ContentType
    from django.db.models import (
        BooleanField,
        Exists,
        OuterRef,
        Q,
        Subquery,
        Value,
    )

    from osf.models import BaseFileNode, Guid, Node, OSFUser, Registration

    output_path = '/tmp/registry_repository_users.csv'

    fieldnames = [
        'guid',
        'full_name',
        'email_address',
        'has_any_node_without_addons_all_basefilenodes',
        'has_any_node_without_addons_file_objects',
        'has_only_nodes_without_addons_all_basefilenodes',
        'has_only_nodes_without_addons_file_objects',
        'has_reg',
    ]

    # 1. Identify non-default addon relationships
    print('[1/7] Identifying non-default addon relationships...')

    addon_fields = [
        field.name
        for field in Node._meta.get_fields()
        if field.name.startswith('addons_')
        and field.name != 'addons_osfstorage_node_settings'
    ]

    no_addons_condition = Q()
    for addon in addon_fields:
        no_addons_condition &= Q(**{f'{addon}__isnull': True})

    print(f'      Found {len(addon_fields)} non-default addon relationships.')

    # 2. Define qualifying projects
    print('[2/7] Defining qualifying projects...')

    base_nodes = Node.objects.filter(
        type='osf.node',
        deleted__isnull=True,
    ).exclude(spam_status__in=[1, 2])

    print('      Counting qualifying projects...')
    qualifying_node_count = base_nodes.count()
    print(f'      Qualifying projects: {qualifying_node_count:,}')

    # 3. Define active BaseFileNode objects and file objects
    print('[3/7] Defining active file objects...')

    node_content_type = ContentType.objects.get_for_model(Node)

    active_basefilenodes = BaseFileNode.objects.filter(
        target_content_type=node_content_type,
        target_object_id=OuterRef('pk'),
        deleted__isnull=True,
        purged__isnull=True,
    )

    active_file_objects = active_basefilenodes.filter(
        type__iregex=r'file$',
    )

    print('      File-object conditions defined.')

    # 4. Identify projects without non-default addons and file objects
    print('[4/7] Identifying projects without non-default addons...')

    nodes_without_addons_all = (
        base_nodes
        .filter(no_addons_condition)
        .annotate(
            has_basefilenodes=Exists(active_basefilenodes),
        )
        .filter(has_basefilenodes=False)
    )

    print(
        '      Counting projects without addons or any active '
        'BaseFileNode objects...'
    )
    all_basefilenode_subset_count = nodes_without_addons_all.count()

    print(
        '      Projects without addons or active BaseFileNode objects: '
        f'{all_basefilenode_subset_count:,}'
    )

    if all_basefilenode_subset_count != 0:
        raise RuntimeError(
            'The all-BaseFileNode subset is no longer empty. '
            'Review the query before exporting with the optimized logic.'
        )

    nodes_without_addons_files = (
        base_nodes
        .filter(no_addons_condition)
        .annotate(
            has_file_objects=Exists(active_file_objects),
        )
        .filter(has_file_objects=False)
    )

    print('      Collecting project IDs in the file-object subset...')

    file_subset_ids = list(
        nodes_without_addons_files.values_list('pk', flat=True)
    )

    print(
        '      Projects without addons or active file objects: '
        f'{len(file_subset_ids):,}'
    )

    # 5. Define per-user project and registration checks
    print('[5/7] Defining user-level project and registration checks...')

    valid_nodes = base_nodes.filter(
        _contributors=OuterRef('pk'),
    )

    valid_regs = Registration.objects.filter(
        _contributors=OuterRef('pk'),
        deleted__isnull=True,
    ).exclude(spam_status__in=[1, 2])

    nodes_outside_file_subset = valid_nodes.exclude(
        pk__in=file_subset_ids,
    )

    print('      User-level checks defined.')

    # 6. Build the user export queryset
    print('[6/7] Building the user export queryset...')

    target_users = (
        OSFUser.objects
        .annotate(
            has_reg=Exists(valid_regs),
            has_node=Exists(valid_nodes),
            has_any_node_without_addons_all_basefilenodes=Value(
                False,
                output_field=BooleanField(),
            ),
            has_any_node_without_addons_file_objects=Exists(
                valid_nodes.filter(pk__in=file_subset_ids),
            ),
            has_node_outside_file_subset=Exists(
                nodes_outside_file_subset,
            ),
        )
        .filter(
            Q(has_node=True) | Q(has_reg=True),
        )
    )

    print(
        '      Counting users with at least one qualifying project '
        'or registration...'
    )
    target_user_count = target_users.count()

    print(f'      Users to export: {target_user_count:,}')

    user_content_type = ContentType.objects.get_for_model(OSFUser)

    export_users = (
        target_users
        .annotate(
            guid=Subquery(
                Guid.objects.filter(
                    content_type=user_content_type,
                    object_id=OuterRef('pk'),
                )
                .order_by('pk')
                .values('_id')[:1]
            )
        )
        .only(
            'fullname',
            'username',
        )
        .order_by('pk')
    )

    # 7. Export users
    print('[7/7] Starting CSV export...')
    print(f'      Output file: {output_path}')

    with open(output_path, 'w', newline='', encoding='utf-8') as csvfile:
        writer = csv.DictWriter(
            csvfile,
            fieldnames=fieldnames,
        )
        writer.writeheader()
        csvfile.flush()

        users = export_users.iterator(chunk_size=2000)

        for user in tqdm(
            users,
            total=target_user_count,
            desc='Exporting users',
        ):
            has_node = user.has_node
            has_node_outside_file_subset = (
                user.has_node_outside_file_subset
            )

            writer.writerow({
                'guid': user.guid,
                'full_name': user.fullname,
                'email_address': user.username,
                'has_any_node_without_addons_all_basefilenodes': False,
                'has_any_node_without_addons_file_objects': (
                    user.has_any_node_without_addons_file_objects
                ),
                'has_only_nodes_without_addons_all_basefilenodes': False,
                'has_only_nodes_without_addons_file_objects': (
                    has_node and not has_node_outside_file_subset
                ),
                'has_reg': user.has_reg,
            })

    print(f'Export complete: {output_path}')
