from django.db.models import Exists, OuterRef
from django.db.models import Q

# identify nodes that have no addons (excluding osfstorage)
# forward and wiki addons added because these also seem to exist by default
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

base_nodes = Node.objects.filter(
    type='osf.node',
    deleted__isnull=True,
).exclude(spam_status__in=[1, 2])

base_nodes.count()

# both no addons or files
nodes_without_addons_files = base_nodes.filter(
    no_addons_condition,
    files__isnull=True,
)
nodes_without_addons_files.count()

# just no addons
nodes_without_addons = base_nodes.filter(
    no_addons_condition,
)

nodes_without_addons.count()

# just no files
nodes_without_files = base_nodes.filter(
    files__isnull=True,
)
nodes_without_files.count()
# no files without files (node.files)
# because nodes have a folder by default

# just no "file" BaseFileNodes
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

nodes_without_files = base_nodes.filter(
    ~Exists(active_file_objects)
)

nodes_without_files.count()

# both no addons or "file" BaseFileNodes
nodes_without_addons_files = base_nodes.filter(
    no_addons_condition,
    ~Exists(active_file_objects)
)

nodes_without_addons_files.count()

# count users that have only projects with no addons
valid_nodes = Node.objects.filter(
    type='osf.node',
    _contributors=OuterRef('pk'),
    deleted__isnull=True,
).exclude(
    spam_status__in=[1, 2]
)

users_without_addons_files = OSFUser.objects.annotate(
    has_node=Exists(valid_nodes),
    has_node_with_addons_files=Exists(
        valid_nodes.exclude(
            pk__in=nodes_without_addons_files.values('pk')
        )
    )
).filter(
    has_node=True,
    has_node_with_addons_files=False,
)

users_without_addons_files.count()

users_with_nodes = OSFUser.objects.annotate(
    has_node=Exists(valid_nodes),
).filter(
    has_node=True
)

users_with_nodes.count()

valid_regs = Registration.objects.filter(
    _contributors=OuterRef('pk'),
    deleted__isnull=True,
).exclude(
    spam_status__in=[1, 2]
)

target_users = users_without_addons_files.annotate(
    has_reg=Exists(valid_regs)
)

reg_users_without_addons_files = target_users.filter(
    has_reg=True
)