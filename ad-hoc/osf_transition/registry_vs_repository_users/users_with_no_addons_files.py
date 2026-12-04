def get_user_addons_files():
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

    from osf.models import (
        BaseFileNode,
        Guid,
        Node,
        OSFUser,
        Registration,
    )

    output_path = '/tmp/registry_repository_users.csv'

    fieldnames = [
        'guid',
        'full_name',
        'username',
        'has_valid_nodes',
        'has_node_with_addons_files',
        'has_registrations',
    ]

    # 1. Identify non-default addon relationships
    print('[1/6] Identifying non-default addon relationships...', flush=True)

    excluded_addons = {
        'addons_osfstorage_node_settings',
        'addons_forward_node_settings',
        'addons_wiki_node_settings',
    }

    addon_fields = [
        field.name
        for field in Node._meta.get_fields()
        if field.name.startswith('addons_')
        and field.name not in excluded_addons
    ]

    no_addons_condition = Q()

    for addon in addon_fields:
        no_addons_condition &= Q(**{f'{addon}__isnull': True})

    print(
        f'      Found {len(addon_fields)} non-default addon relationships.',
        flush=True,
    )

    # 2. Define valid projects
    print('[2/6] Defining valid projects...', flush=True)

    valid_nodes = Node.objects.filter(
        type='osf.node',
        _contributors=OuterRef('pk'),
        deleted__isnull=True,
    ).exclude(
        spam_status__in=[1, 2]
    )

    # 3. Define active file objects
    print('[3/6] Defining active file objects...', flush=True)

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

    print('      Active file-object conditions defined.', flush=True)

    # 4. Identify projects with addons or files
    print('[4/6] Defining projects with addons or files...', flush=True)

    nodes_with_addons_or_files = valid_nodes.annotate(
        has_file_objects=Exists(active_file_objects)
    ).filter(
        ~no_addons_condition | Q(has_file_objects=True)
    )

    print('      Project conditions defined.', flush=True)

    # 5. Define valid registrations
    print('[5/6] Defining valid registrations...', flush=True)

    valid_regs = Registration.objects.filter(
        type='osf.registration',
        _contributors=OuterRef('pk'),
        deleted__isnull=True,
    ).exclude(
        spam_status__in=[1, 2]
    )

    print('      Registration conditions defined.', flush=True)

    # 6. Build user export queryset
    print('[6/6] Building user export queryset...', flush=True)

    target_users = (
        OSFUser.objects
        .filter(
            Exists(valid_nodes)
        )
        .annotate(
            has_valid_nodes=Value(
                True,
                output_field=BooleanField(),
            ),
            has_node_with_addons_files=Exists(
                nodes_with_addons_or_files
            ),
            has_registrations=Exists(valid_regs),
        )
    )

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

    print('      User export queryset ready.', flush=True)

    # 7. Export users
    print('[7/7] Starting CSV export...', flush=True)
    print(f'      Output file: {output_path}', flush=True)

    exported_count = 0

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
            desc='Exporting users',
        ):
            writer.writerow({
                'guid': user.guid,
                'full_name': user.fullname,
                'username': user.username,
                'has_valid_nodes': user.has_valid_nodes,
                'has_node_with_addons_files': (
                    user.has_node_with_addons_files
                ),
                'has_registrations': user.has_registrations,
            })

            exported_count += 1

    print(f'Export complete: {output_path}', flush=True)
    print(f'Total users exported: {exported_count:,}', flush=True)
